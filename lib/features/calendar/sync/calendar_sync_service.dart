import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../core/config/app_environment.dart';
import '../data/calendar_service.dart';
import '../domain/calendar_models.dart';
import 'calendar_sync_mapping.dart';
import 'calendar_sync_store.dart';
import 'phone_calendar_port.dart';

/// Phiên đang dùng app (chỉ tài khoản NHÂN VIÊN; phiên khách / chưa đăng nhập = null).
class CalendarSyncSession {
  final String tenant;
  final String userId;

  /// Còn quyền xem Lịch biểu (`AuthProvider.canViewCalendar`). Mất quyền thì gỡ sự kiện đã đồng bộ.
  final bool canView;

  const CalendarSyncSession({required this.tenant, required this.userId, required this.canView});

  String get owner => '$tenant|${userId.toLowerCase()}';
}

/// Nguồn dữ liệu Lịch biểu: CHÍNH API mà màn Lịch biểu dùng, nên máy chủ quyết phạm vi được xem.
abstract class CalendarSyncSource {
  Future<List<CalendarItem>> items(DateTime from, DateTime to, {List<String>? userIds});

  /// Người trong phạm vi xem (`/calendar/scope`), tối đa 200.
  Future<List<String>> scopeUserIds();
}

class ApiCalendarSyncSource implements CalendarSyncSource {
  final CalendarService _service;

  ApiCalendarSyncSource([CalendarService? service]) : _service = service ?? CalendarService();

  @override
  Future<List<CalendarItem>> items(DateTime from, DateTime to, {List<String>? userIds}) =>
      _service.getItems(from: from, to: to, userIds: userIds);

  @override
  Future<List<String>> scopeUserIds() async {
    final scope = await _service.getScope();
    return scope.people.map((p) => p.userId).where((id) => id.isNotEmpty).take(200).toList();
  }
}

enum CalendarSyncStatus { off, idle, syncing, needsPermission, noCalendar, error }

/// Đồng bộ MỘT CHIỀU Lịch biểu ERP → lịch của điện thoại (lịch mặc định của máy hoặc lịch người dùng chọn).
///
/// - Chỉ sửa/xoá những sự kiện có id trong sổ ghi (app tự tạo); không bao giờ đụng sự kiện cá nhân khác.
/// - Tắt / đăng xuất / đổi tài khoản / đổi tenant / mất quyền xem Lịch: gỡ các sự kiện app đã tạo cho tài khoản đó.
/// - Tự chạy khi mở app, khi quay lại app (cách lần trước ≥ [_autoGap]), khi có thông báo Lịch và sau khi sửa lịch trong app.
/// - Lỗi mạng / máy chủ: giữ nguyên lịch trên máy, lần sau thử lại (không xoá vì thiếu dữ liệu).
class CalendarSyncService extends ChangeNotifier with WidgetsBindingObserver {
  CalendarSyncService({
    PhoneCalendarPort? port,
    CalendarSyncStore? store,
    CalendarSyncSource? source,
    String Function()? webBaseUrl,
    DateTime Function()? clock,
    Duration debounce = const Duration(seconds: 3),
  })  : _port = port ?? DevicePhoneCalendarPort(),
        _store = store ?? CalendarSyncStore(),
        _sourceOverride = source,
        _webBaseUrl = webBaseUrl ?? (() => AppEnvironment.apiBaseUrl),
        _clock = clock ?? DateTime.now,
        _debounce = debounce;

  static CalendarSyncService? _instance;
  static CalendarSyncService get instance => _instance ??= CalendarSyncService();
  @visibleForTesting
  static set debugInstance(CalendarSyncService? value) => _instance = value;

  static const Duration _autoGap = Duration(minutes: 2);
  static const int _saveEvery = 25;

  final PhoneCalendarPort _port;
  final CalendarSyncStore _store;
  final CalendarSyncSource? _sourceOverride;
  CalendarSyncSource? _source;
  final String Function() _webBaseUrl;
  final DateTime Function() _clock;
  final Duration _debounce;

  CalendarSyncSession? _session;
  CalendarSyncSettings _settings = const CalendarSyncSettings();
  CalendarSyncStatus _status = CalendarSyncStatus.off;
  List<PhoneCalendar> _calendars = const [];
  PhoneCalendar? _target;
  DateTime? _lastSyncAt;
  DateTime? _lastAttemptAt;
  bool _observing = false;
  Timer? _debounceTimer;
  Future<void>? _running;
  bool _again = false;

  CalendarSyncSettings get settings => _settings;
  CalendarSyncStatus get status => _status;
  bool get hasSession => _session != null;

  /// Lịch ghi được trên máy (để chọn khi có nhiều hơn một).
  List<PhoneCalendar> get calendars => _calendars;
  PhoneCalendar? get targetCalendar => _target;
  DateTime? get lastSyncAt => _lastSyncAt;

  CalendarSyncSource get _src => _sourceOverride ?? (_source ??= ApiCalendarSyncSource());

  void _setStatus(CalendarSyncStatus s) {
    if (_status == s) return;
    _status = s;
    notifyListeners();
  }

  /// Gắn với phiên đăng nhập (gọi mỗi khi AuthProvider đổi). Phiên đổi chủ → nạp tuỳ chọn của chủ mới rồi đồng bộ
  /// (lần đồng bộ tự gỡ sự kiện của chủ cũ). Phiên null (đăng xuất, phiên khách) → gỡ hết sự kiện app đã tạo.
  Future<void> bindSession(CalendarSyncSession? session) async {
    final prev = _session;
    if (prev?.owner == session?.owner && prev?.canView == session?.canView) return;
    _session = session;
    if (!_observing) {
      _observing = true;
      WidgetsBinding.instance.addObserver(this);
    }
    if (session == null) {
      _settings = const CalendarSyncSettings();
      _lastSyncAt = null;
      _target = null;
      _status = CalendarSyncStatus.off;
      notifyListeners();
      await sync(force: true);
      return;
    }
    if (prev?.owner != session.owner) {
      _settings = await _store.loadSettings(session.owner);
      if (_session?.owner != session.owner) return;
      _lastSyncAt = null;
      _target = null;
      _status = _settings.enabled ? CalendarSyncStatus.idle : CalendarSyncStatus.off;
      notifyListeners();
    }
    await sync(force: true);
  }

  /// Bật: xin quyền Lịch (hộp thoại hệ thống) rồi đồng bộ. Trả trạng thái quyền để màn hình báo / mở Cài đặt.
  Future<PhoneCalendarAccess> enable() async {
    final session = _session;
    if (session == null) return PhoneCalendarAccess.denied;
    var access = await _port.access();
    if (access != PhoneCalendarAccess.granted) access = await _port.requestAccess();
    if (access != PhoneCalendarAccess.granted) {
      _setStatus(CalendarSyncStatus.needsPermission);
      return access;
    }
    await _saveSettings(_settings.copyWith(enabled: true));
    _setStatus(CalendarSyncStatus.idle);
    await sync(force: true);
    return access;
  }

  /// Tắt: gỡ mọi sự kiện app đã tạo cho tài khoản này.
  Future<void> disable() async {
    if (_session == null) return;
    await _saveSettings(_settings.copyWith(enabled: false));
    _lastSyncAt = null;
    _setStatus(CalendarSyncStatus.off);
    await sync(force: true);
  }

  Future<void> setScope(CalendarSyncScope scope) async {
    if (_session == null || scope == _settings.scope) return;
    await _saveSettings(_settings.copyWith(scope: scope));
    await sync(force: true);
  }

  /// Đổi lịch ghi: sự kiện cũ được chuyển (gỡ ở lịch cũ, tạo ở lịch mới).
  Future<void> setCalendar(String calendarId) async {
    if (_session == null || calendarId == _settings.calendarId) return;
    await _saveSettings(_settings.copyWith(calendarId: calendarId));
    await sync(force: true);
  }

  Future<void> openSettings() => _port.openSettings();

  /// Lịch ERP vừa đổi (sửa trong app, thông báo Lịch): đồng bộ sau một nhịp ngắn, gộp nhiều tín hiệu liền nhau.
  void notifyRemoteChange() {
    if (_session == null || !_settings.enabled) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_debounce, () => unawaited(sync(force: true)));
  }

  /// Tín hiệu realtime `notification.created` / `summary-updated`: chỉ đồng bộ khi là thông báo của Lịch biểu.
  void onRealtimeNotification(Map<String, dynamic> payload) {
    if (isCalendarNotification(payload)) notifyRemoteChange();
  }

  static bool isCalendarNotification(Map<String, dynamic> payload) {
    bool hit(Object? v) {
      final s = v?.toString().toLowerCase() ?? '';
      return s == 'calendar' || s.startsWith('calendar-') || s.startsWith('calendar.') || s.startsWith('core.calendar');
    }

    bool check(Map m) => hit(m['module']) || hit(m['category']) || hit(m['type']) || hit(m['sourceModule']);
    if (check(payload)) return true;
    final nested = payload['notification'];
    return nested is Map && check(nested);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(sync());
  }

  /// Đồng bộ ngay ([force]) hoặc chỉ khi đã lâu chưa chạy. Một lượt một lúc; gọi chồng thì chạy thêm một lượt sau.
  Future<void> sync({bool force = false}) async {
    // Tự chạy (quay lại app): bỏ qua nếu vừa chạy xong ổn; đang thiếu quyền / lỗi thì luôn thử lại (vd. vừa cấp quyền trong Cài đặt).
    if (!force && _status == CalendarSyncStatus.idle && _lastAttemptAt != null && _clock().difference(_lastAttemptAt!) < _autoGap) return;
    if (_running != null) {
      _again = true;
      return _running;
    }
    final completer = Completer<void>();
    _running = completer.future;
    try {
      do {
        _again = false;
        _lastAttemptAt = _clock();
        try {
          await _syncOnce();
        } catch (e) {
          debugPrint('[CalendarSync] $e');
          if (_session != null && _settings.enabled) _setStatus(CalendarSyncStatus.error);
        }
      } while (_again);
    } finally {
      _running = null;
      completer.complete();
    }
  }

  Future<void> _saveSettings(CalendarSyncSettings next) async {
    final session = _session;
    if (session == null) return;
    _settings = next;
    notifyListeners();
    await _store.saveSettings(session.owner, next);
  }

  Future<void> _syncOnce() async {
    final session = _session;
    final ledgers = await _store.loadLedgers();
    final keepOwner = (session != null && session.canView && _settings.enabled) ? session.owner : null;

    // 1. Gỡ sự kiện của chủ khác (tài khoản/tenant cũ) và của chính chủ khi đã tắt / mất quyền xem.
    final stale = ledgers.keys.where((o) => o != keepOwner && ledgers[o]!.events.isNotEmpty).toList();
    if (stale.isNotEmpty) {
      if (await _port.access() == PhoneCalendarAccess.granted) {
        for (final owner in stale) {
          await _removeAll(ledgers, owner);
        }
      }
      // Không có quyền: giữ sổ ghi, lần sau có quyền thì gỡ tiếp.
    }
    if (session == null || keepOwner == null) {
      if (session != null && _settings.enabled && !session.canView) _setStatus(CalendarSyncStatus.off);
      return;
    }

    // 2. Quyền + lịch ghi.
    if (await _port.access() != PhoneCalendarAccess.granted) {
      _setStatus(CalendarSyncStatus.needsPermission);
      return;
    }
    _setStatus(CalendarSyncStatus.syncing);
    final all = await _port.calendars();
    _calendars = all.where((c) => c.writable).toList();
    final target = pickTargetCalendar(all, _settings.calendarId);
    _target = target;
    if (target == null) {
      _setStatus(CalendarSyncStatus.noCalendar);
      return;
    }
    final ledger = ledgers.putIfAbsent(keepOwner, CalendarSyncOwnerLedger.new);
    if (ledger.events.isNotEmpty && ledger.calendarId != null && ledger.calendarId != target.id) {
      await _removeAll(ledgers, keepOwner);
    }
    ledger.calendarId = target.id;

    // 3. Dữ liệu ERP (máy chủ lọc theo quyền). Lỗi → dừng, không đụng lịch trên máy.
    final window = CalendarSyncWindow.around(_clock());
    final userIds = _settings.scope == CalendarSyncScope.all ? await _src.scopeUserIds() : null;
    final items = await _src.items(window.from, window.to, userIds: (userIds == null || userIds.isEmpty) ? null : userIds);
    if (_session?.owner != keepOwner || !_settings.enabled) return; // đổi phiên / tắt trong lúc tải: lượt sau xử lý.
    final desired = phoneEventsFromItems(
      items,
      selfUserId: session.userId,
      scope: _settings.scope,
      webBaseUrl: _webBaseUrl(),
    );

    // 4. Áp chênh lệch.
    final plan = planCalendarSync(ledger.events, desired);
    var ops = 0;
    var failed = 0;
    Future<void> checkpoint() async {
      if (++ops % _saveEvery == 0) await _store.saveLedgers(ledgers);
    }

    try {
      for (final d in plan.deletes) {
        try {
          await _port.delete(d.deviceId);
          ledger.events.remove(d.key);
        } catch (e) {
          failed++;
          debugPrint('[CalendarSync] delete ${d.key}: $e');
        }
        await checkpoint();
      }
      for (final u in plan.updates) {
        try {
          final ok = await _port.update(u.deviceId, u.draft);
          final id = ok ? u.deviceId : await _port.create(target.id, u.draft);
          ledger.events[u.draft.key] = SyncedPhoneEvent(id, u.draft.signature);
        } catch (e) {
          failed++;
          debugPrint('[CalendarSync] update ${u.draft.key}: $e');
        }
        await checkpoint();
      }
      for (final c in plan.creates) {
        try {
          final id = await _port.create(target.id, c);
          ledger.events[c.key] = SyncedPhoneEvent(id, c.signature);
        } catch (e) {
          failed++;
          debugPrint('[CalendarSync] create ${c.key}: $e');
        }
        await checkpoint();
      }
    } finally {
      await _store.saveLedgers(ledgers);
    }
    if (failed > 0) {
      _setStatus(CalendarSyncStatus.error);
      return;
    }
    _lastSyncAt = _clock();
    _status = CalendarSyncStatus.idle;
    notifyListeners();
  }

  /// Gỡ mọi sự kiện app đã tạo cho [owner]; sự kiện xoá lỗi thì giữ trong sổ để lần sau thử lại.
  Future<void> _removeAll(Map<String, CalendarSyncOwnerLedger> ledgers, String owner) async {
    final ledger = ledgers[owner];
    if (ledger == null) return;
    try {
      for (final entry in ledger.events.entries.toList()) {
        try {
          await _port.delete(entry.value.deviceId);
          ledger.events.remove(entry.key);
        } catch (e) {
          debugPrint('[CalendarSync] remove ${entry.key}: $e');
        }
      }
    } finally {
      await _store.saveLedgers(ledgers);
    }
  }
}
