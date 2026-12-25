import '../domain/calendar_models.dart';

/// Phạm vi đưa sang lịch điện thoại. Cả hai đều đọc qua chính API Lịch biểu (`/calendar/items`), máy chủ chặn theo quyền xem:
/// - [mine]: lịch của chính mình (không gửi `userIds` → máy chủ chỉ trả người đang đăng nhập);
/// - [all]: mọi người trong `scope.people` (đúng phạm vi mà màn Lịch biểu đang hiện mặc định, tối đa 200 người).
enum CalendarSyncScope {
  mine,
  all;

  static CalendarSyncScope parse(String? raw) => raw == 'all' ? CalendarSyncScope.all : CalendarSyncScope.mine;
}

/// Khoảng thời gian đồng bộ: 30 ngày trước → 180 ngày sau (tính theo ngày ở máy). Ngoài khoảng này thì gỡ khỏi điện thoại.
class CalendarSyncWindow {
  static const daysBack = 30;
  static const daysAhead = 180;

  final DateTime from;
  final DateTime to;

  const CalendarSyncWindow(this.from, this.to);

  factory CalendarSyncWindow.around(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return CalendarSyncWindow(
      DateTime(today.year, today.month, today.day - daysBack),
      DateTime(today.year, today.month, today.day + daysAhead + 1),
    );
  }
}

/// Một sự kiện sẽ ghi vào lịch điện thoại (đã quy đổi từ một mục Lịch biểu).
class PhoneEventDraft {
  /// Khoá ổn định theo mục ERP: cùng khoá giữa các lần đồng bộ thì là cùng một sự kiện trên máy (sửa thay vì tạo mới).
  final String key;
  final String title;
  final DateTime start;
  final DateTime end;
  final bool allDay;
  final String? description;
  final String? location;
  final String? url;

  const PhoneEventDraft({
    required this.key,
    required this.title,
    required this.start,
    required this.end,
    required this.allDay,
    this.description,
    this.location,
    this.url,
  });

  /// Dấu nội dung: đổi khi bất kỳ trường nào ghi sang máy đổi → cần sửa sự kiện trên máy.
  String get signature => [
        title,
        allDay ? 'D' : 'T',
        allDay ? _ymd(start) : start.toUtc().toIso8601String(),
        allDay ? _ymd(end) : end.toUtc().toIso8601String(),
        description ?? '',
        location ?? '',
        url ?? '',
      ].join('\u001f');

  static String _ymd(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// Dấu nhận ra sự kiện do app tạo (dòng cuối phần ghi chú). App chỉ sửa/xoá theo id đã lưu, dấu này để người dùng nhận biết.
const String calendarSyncMarker = 'SVN ERP';

/// Quy đổi các mục Lịch biểu (đã lọc quyền ở máy chủ) thành sự kiện cho lịch điện thoại.
///
/// - Lịch bị che (`masked`) giữ đúng tiêu đề che của máy chủ ("Bận"), không có liên kết/phòng/loại.
/// - Một lịch họp có nhiều người trong phạm vi chỉ ghi MỘT lần (máy chủ trả mỗi người một mục).
/// - [CalendarSyncScope.mine]: lịch điều xe chỉ lấy chuyến của chính mình (máy chủ trả mọi chuyến cho người xem được Lịch).
Map<String, PhoneEventDraft> phoneEventsFromItems(
  List<CalendarItem> items, {
  required String selfUserId,
  required CalendarSyncScope scope,
  required String webBaseUrl,
}) {
  final self = selfUserId.toLowerCase();
  final base = webBaseUrl.replaceAll(RegExp(r'/+$'), '');
  final out = <String, PhoneEventDraft>{};
  for (final item in items) {
    final owner = (item.ownerUserId ?? '').toLowerCase();
    final isSelf = owner.isEmpty || owner == self;
    if (item.source == 'DISPATCH' && scope == CalendarSyncScope.mine && !isSelf) continue;
    if (scope == CalendarSyncScope.mine && !isSelf && item.source != 'HOLIDAY' && item.source != 'DISPATCH') continue;

    final key = _keyOf(item);
    if (key.isEmpty || out.containsKey(key)) continue;

    var title = item.title.trim();
    if (item.masked && title.isEmpty) title = 'Bận';
    final prefixOwner = !isSelf &&
        (item.masked || const {'LEAVE', 'TRIP'}.contains(item.source)) &&
        (item.ownerName ?? '').trim().isNotEmpty &&
        !title.startsWith('${item.ownerName!.trim()}:');
    if (prefixOwner) title = '${item.ownerName!.trim()}: $title';
    if (title.isEmpty) title = calendarSyncMarker;

    final DateTime start;
    final DateTime end;
    if (item.allDay) {
      final s = item.startAt.toLocal();
      final last = item.effectiveEndLocal;
      start = DateTime(s.year, s.month, s.day);
      final lastDay = DateTime(last.year, last.month, last.day);
      // Lịch cả ngày trên máy: ngày kết thúc là mốc loại trừ (ngày sau ngày cuối).
      end = DateTime(lastDay.year, lastDay.month, lastDay.day + 1);
      if (!end.isAfter(start)) continue;
    } else {
      start = item.startAt.toLocal();
      final e = item.endAt.toLocal();
      end = e.isBefore(start) ? start : e;
    }

    final lines = <String>[
      if (!item.masked && (item.eventTypeName ?? '').trim().isNotEmpty) item.eventTypeName!.trim(),
      calendarSyncMarker,
    ];
    out[key] = PhoneEventDraft(
      key: key,
      title: title,
      start: start,
      end: end,
      allDay: item.allDay,
      description: lines.join('\n'),
      location: item.masked ? null : _blankToNull(item.roomName),
      url: item.masked ? null : _linkOf(item, base),
    );
  }
  return out;
}

String _keyOf(CalendarItem item) {
  final ref = (item.eventId ?? '').trim();
  if (item.source == 'EVENT' && !item.masked && ref.isNotEmpty) {
    // Lịch lặp: mỗi lần lặp một sự kiện (theo `occurrenceStart`); lịch một lần: theo id, dời giờ thì sửa chứ không tạo mới.
    final at = (item.occurrenceStart ?? '').trim();
    return at.isNotEmpty ? 'E:$ref@$at' : 'E:$ref';
  }
  if (item.id.trim().isNotEmpty) return item.id.trim();
  return '';
}

String? _linkOf(CalendarItem item, String base) {
  if (base.isEmpty) return null;
  final ref = (item.eventId ?? '').trim();
  if (item.source == 'EVENT' && ref.isNotEmpty) {
    final at = (item.occurrenceStart ?? '').trim();
    return Uri.parse('$base/calendar').replace(queryParameters: {'event': ref, if (at.isNotEmpty) 'at': at}).toString();
  }
  if (item.source == 'DISPATCH' && ref.isNotEmpty) {
    return Uri.parse('$base/calendar')
        .replace(queryParameters: {'dispatch': ref, 'at': item.startAt.toUtc().toIso8601String()})
        .toString();
  }
  return '$base/calendar';
}

String? _blankToNull(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();

/// Sự kiện app đã ghi lên máy: id trên máy + dấu nội dung lúc ghi.
class SyncedPhoneEvent {
  final String deviceId;
  final String signature;

  const SyncedPhoneEvent(this.deviceId, this.signature);

  Map<String, dynamic> toJson() => {'id': deviceId, 'sig': signature};

  static SyncedPhoneEvent? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    return SyncedPhoneEvent(id, raw['sig']?.toString() ?? '');
  }
}

/// Việc cần làm trên máy để lịch máy khớp ERP.
class CalendarSyncPlan {
  final List<PhoneEventDraft> creates;
  final List<({String deviceId, PhoneEventDraft draft})> updates;
  final List<({String key, String deviceId})> deletes;

  const CalendarSyncPlan({required this.creates, required this.updates, required this.deletes});

  bool get isEmpty => creates.isEmpty && updates.isEmpty && deletes.isEmpty;
}

/// So sánh sự kiện app đã ghi ([current], theo khoá ERP) với danh sách mới từ ERP ([desired]).
CalendarSyncPlan planCalendarSync(Map<String, SyncedPhoneEvent> current, Map<String, PhoneEventDraft> desired) {
  final creates = <PhoneEventDraft>[];
  final updates = <({String deviceId, PhoneEventDraft draft})>[];
  final deletes = <({String key, String deviceId})>[];
  current.forEach((key, synced) {
    if (!desired.containsKey(key)) deletes.add((key: key, deviceId: synced.deviceId));
  });
  desired.forEach((key, draft) {
    final synced = current[key];
    if (synced == null) {
      creates.add(draft);
    } else if (synced.signature != draft.signature) {
      updates.add((deviceId: synced.deviceId, draft: draft));
    }
  });
  return CalendarSyncPlan(creates: creates, updates: updates, deletes: deletes);
}
