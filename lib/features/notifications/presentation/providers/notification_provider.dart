import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../core/lifecycle/polling_controller.dart';
import '../../../../core/realtime/realtime_service.dart';
import '../../data/models/notification_models.dart';
import '../../data/services/notification_service.dart';
import '../../data/services/push_notification_service.dart';
import '../../../calendar/sync/calendar_sync_service.dart';

class NotificationProvider extends ChangeNotifier {
  final NotificationService _service = NotificationService();

  List<NotificationRecord> _notifications = [];
  NotificationSummary _summary = NotificationSummary();
  List<NotificationPreference> _preferences = [];
  List<NotificationGroup> _groups = [];
  bool _filterUnread = false;
  NotificationModule? _filterModule;
  String? _filterCategory;
  bool _isLoading = false;
  String? _errorMessage;
  PollingController? _polling;
  DateTime _lastPollAt = DateTime.now();
  Timer? _realtimeDebounce;
  VoidCallback? _unsubSummary;
  VoidCallback? _unsubCreated;
  bool _disposed = false;

  List<NotificationRecord> get notifications => _notifications;
  NotificationSummary get summary => _summary;
  int get unreadCount => _summary.unreadCount;
  List<NotificationPreference> get preferences => _preferences;
  List<NotificationGroup> get groups => _groups;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  NotificationProvider() {
    _init();
  }

  /// Kiểm tra cờ `toastEnabled` từ payload realtime — server gắn `toastEnabled: false` thì không bật toast.
  static bool shouldShowRealtimeToast(Map<String, dynamic> payload) {
    if (payload['toastEnabled'] == false || payload['toast_enabled'] == false) {
      return false;
    }
    final nested = payload['notification'];
    if (nested is Map && (nested['toastEnabled'] == false || nested['toast_enabled'] == false)) {
      return false;
    }
    return true;
  }

  /// Optional UI hook to surface realtime toast when allowed.
  void Function(Map<String, dynamic> payload)? onRealtimeToast;

  void _init() {
    refresh();
    // Polling chỉ là dự phòng: dừng hẳn khi app ở nền (FCM + realtime lo), 25 giây khi socket mất, 90 giây khi socket tốt.
    // Quay lại foreground thì chạy bù một lần.
    _polling = PollingController(
      name: 'notifications',
      interval: const Duration(seconds: 25),
      intervalResolver: () => RealtimeService.instance.isConnected ? const Duration(seconds: 90) : const Duration(seconds: 25),
      rescheduleOn: RealtimeService.instance.connection,
      onTick: _pollTick,
    )..start();
    // Mục 6: nhận tín hiệu tổng hợp (`notification.summary-updated`) hoặc thông báo mới (`notification.created`)
    // để làm mới danh sách chuông ngay lập tức (kể cả khi tin nhắn bị xoá/thu hồi làm giảm tổng).
    _unsubSummary = RealtimeService.instance.listen(
      'notification.summary-updated',
      (payload) {
        _scheduleSilentListRefresh();
        if (shouldShowRealtimeToast(payload) && payload['title'] != null) {
          onRealtimeToast?.call(payload);
        }
      },
      onReconnected: _scheduleSilentListRefresh,
    );
    _unsubCreated = RealtimeService.instance.listen(
      'notification.created',
      (payload) {
        _scheduleSilentListRefresh();
        // Thông báo của Lịch biểu (mời họp, đổi/huỷ lịch...): cập nhật lịch đã đồng bộ sang điện thoại.
        CalendarSyncService.instance.onRealtimeNotification(payload);
        if (shouldShowRealtimeToast(payload)) {
          onRealtimeToast?.call(payload);
        }
      },
    );
    PushNotificationService.instance.onNotificationListInvalidated = _scheduleSilentListRefresh;
  }

  Future<void> _pollTick() async {
    final away = DateTime.now().difference(_lastPollAt);
    _lastPollAt = DateTime.now();
    // Vừa quay lại sau thời gian dài ở nền: tải bù cả danh sách; còn lại chỉ hỏi số tổng hợp (nhẹ).
    if (away > const Duration(minutes: 3)) {
      await _fetchListAndSummarySilently();
    } else {
      await _fetchSummarySilently();
    }
  }

  void _scheduleSilentListRefresh() {
    if (_disposed) return;
    _realtimeDebounce?.cancel();
    _realtimeDebounce = Timer(const Duration(milliseconds: 300), () {
      _fetchListAndSummarySilently();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _polling?.dispose();
    _realtimeDebounce?.cancel();
    _unsubSummary?.call();
    _unsubCreated?.call();
    if (PushNotificationService.instance.onNotificationListInvalidated == _scheduleSilentListRefresh) {
      PushNotificationService.instance.onNotificationListInvalidated = null;
    }
    super.dispose();
  }

  Future<void> _fetchListAndSummarySilently() async {
    try {
      final results = await Future.wait([
        _service.getSummary(),
        _service.getNotifications(
          limit: 50,
          unread: _filterUnread ? true : null,
          module: _filterModule,
          category: _filterCategory,
        ),
        _service.getGroups(),
      ]);
      if (_disposed) return;
      _summary = results[0] as NotificationSummary;
      _notifications = results[1] as List<NotificationRecord>;
      final fetchedGroups = results[2] as List<NotificationGroup>;
      if (fetchedGroups.isNotEmpty) _groups = fetchedGroups;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setFilters({
    required bool unread,
    NotificationModule? module,
    String? category,
  }) async {
    _filterUnread = unread;
    _filterModule = module;
    _filterCategory = category;
    _isLoading = true;
    notifyListeners();
    try {
      _notifications = await _service.getNotifications(
        limit: 50,
        unread: _filterUnread ? true : null,
        module: _filterModule,
        category: _filterCategory,
      );
      _errorMessage = null;
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      if (!_disposed) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> refresh() async {
    _isLoading = true;
    notifyListeners();

    try {
      final results = await Future.wait([
        _service.getNotifications(
          limit: 50,
          unread: _filterUnread ? true : null,
          module: _filterModule,
          category: _filterCategory,
        ),
        _service.getSummary(),
        _service.getPreferences(),
        _service.getGroups(),
      ]);

      _notifications = results[0] as List<NotificationRecord>;
      _summary = results[1] as NotificationSummary;
      _preferences = results[2] as List<NotificationPreference>;
      _groups = results[3] as List<NotificationGroup>;
      _errorMessage = null;
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _fetchSummarySilently() async {
    try {
      final newSummary = await _service.getSummary();
      if (newSummary.unreadCount != _summary.unreadCount ||
          newSummary.lastSequence != _summary.lastSequence) {
        _summary = newSummary;
        final latestList = await _service.getNotifications(
          limit: 50,
          unread: _filterUnread ? true : null,
          module: _filterModule,
          category: _filterCategory,
        );
        _notifications = latestList;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> markAsRead(String notificationId) async {
    final idx = _notifications.indexWhere((n) => n.id == notificationId);
    if (idx != -1 && !_notifications[idx].isRead) {
      final item = _notifications[idx];
      _notifications[idx] = NotificationRecord(
        id: item.id,
        module: item.module,
        category: item.category,
        priority: item.priority,
        title: item.title,
        body: item.body,
        deepLink: item.deepLink,
        sourceType: item.sourceType,
        sourceId: item.sourceId,
        aggregateCount: item.aggregateCount,
        readAt: DateTime.now().toIso8601String(),
        createdAt: item.createdAt,
        updatedAt: item.updatedAt,
        sequence: item.sequence,
      );
      _summary = NotificationSummary(
        unreadCount: (_summary.unreadCount > 0) ? _summary.unreadCount - 1 : 0,
        lastSequence: _summary.lastSequence,
      );
      notifyListeners();

      await _service.setRead(notificationId, true);
    }
  }

  Future<void> markAllAsRead() async {
    _notifications = _notifications.map((n) {
      if (n.isRead) return n;
      return NotificationRecord(
        id: n.id,
        module: n.module,
        category: n.category,
        priority: n.priority,
        title: n.title,
        body: n.body,
        deepLink: n.deepLink,
        sourceType: n.sourceType,
        sourceId: n.sourceId,
        aggregateCount: n.aggregateCount,
        readAt: DateTime.now().toIso8601String(),
        createdAt: n.createdAt,
        updatedAt: n.updatedAt,
        sequence: n.sequence,
      );
    }).toList();

    _summary = NotificationSummary(unreadCount: 0, lastSequence: _summary.lastSequence);
    notifyListeners();

    await _service.readAll();
  }

  Future<void> savePreferences(List<NotificationPreference> newPrefs) async {
    _preferences = newPrefs;
    notifyListeners();
    await _service.setPreferences(newPrefs);
  }
}
