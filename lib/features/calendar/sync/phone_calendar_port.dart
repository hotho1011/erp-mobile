import 'package:device_calendar_plus/device_calendar_plus.dart';

import 'calendar_sync_mapping.dart';

/// Quyền Lịch của máy, gom về ba trạng thái app cần.
/// - [granted]: đọc + ghi đầy đủ (cần để sửa/xoá đúng sự kiện app đã tạo).
/// - [notDetermined]: chưa hỏi (Android: từ chối một lần cũng về đây).
/// - [denied]: từ chối / bị hạn chế / iOS chỉ cho "Chỉ thêm sự kiện" (không sửa/xoá được) → mở Cài đặt.
enum PhoneCalendarAccess { granted, notDetermined, denied }

/// Một lịch trên máy (tài khoản Google, iCloud, lịch trên máy...).
class PhoneCalendar {
  final String id;
  final String name;
  final String? accountName;
  final bool isPrimary;
  final bool readOnly;
  final bool hidden;

  const PhoneCalendar({
    required this.id,
    required this.name,
    this.accountName,
    this.isPrimary = false,
    this.readOnly = false,
    this.hidden = false,
  });

  bool get writable => !readOnly;

  /// Tên hiển thị gọn: tên lịch, kèm tài khoản khi khác tên.
  String get label {
    final acc = (accountName ?? '').trim();
    if (acc.isEmpty || acc == name) return name;
    return '$name · $acc';
  }
}

/// Lớp mỏng trên plugin lịch của máy (để test bằng bản giả).
abstract class PhoneCalendarPort {
  Future<PhoneCalendarAccess> access();

  /// Hiện hộp xin quyền của hệ điều hành (nếu còn được hỏi).
  Future<PhoneCalendarAccess> requestAccess();

  Future<void> openSettings();

  Future<List<PhoneCalendar>> calendars();

  Future<String> create(String calendarId, PhoneEventDraft draft);

  /// Ghi đè nội dung sự kiện [deviceId]. Trả `false` nếu sự kiện không còn trên máy (người dùng đã xoá tay).
  Future<bool> update(String deviceId, PhoneEventDraft draft);

  /// Xoá sự kiện [deviceId]; không còn trên máy thì coi như đã xoá.
  Future<void> delete(String deviceId);
}

/// Chọn lịch ghi: lịch đã chọn nếu còn ghi được; không thì lịch mặc định của máy (ghi được, không ẩn, `isPrimary`), rồi lịch ghi được đầu tiên.
PhoneCalendar? pickTargetCalendar(List<PhoneCalendar> all, String? preferredId) {
  final writable = all.where((c) => c.writable).toList();
  if (writable.isEmpty) return null;
  if (preferredId != null && preferredId.isNotEmpty) {
    for (final c in writable) {
      if (c.id == preferredId) return c;
    }
  }
  final visible = writable.where((c) => !c.hidden).toList();
  for (final c in visible) {
    if (c.isPrimary) return c;
  }
  if (visible.isNotEmpty) return visible.first;
  return writable.first;
}

/// Bản chạy thật: `device_calendar_plus` (Android Calendar Provider, iOS EventKit).
class DevicePhoneCalendarPort implements PhoneCalendarPort {
  DeviceCalendar get _plugin => DeviceCalendar.instance;

  static PhoneCalendarAccess _map(CalendarPermissionStatus s) => switch (s) {
        CalendarPermissionStatus.granted => PhoneCalendarAccess.granted,
        CalendarPermissionStatus.notDetermined => PhoneCalendarAccess.notDetermined,
        _ => PhoneCalendarAccess.denied,
      };

  @override
  Future<PhoneCalendarAccess> access() async => _map(await _plugin.hasPermissions());

  @override
  Future<PhoneCalendarAccess> requestAccess() async =>
      _map(await _plugin.requestPermissions(level: CalendarAccessLevel.full));

  @override
  Future<void> openSettings() => _plugin.openAppSettings();

  @override
  Future<List<PhoneCalendar>> calendars() async {
    final list = await _plugin.listCalendars();
    return [
      for (final c in list)
        PhoneCalendar(
          id: c.id,
          name: c.name,
          accountName: c.accountName,
          isPrimary: c.isPrimary,
          readOnly: c.readOnly,
          hidden: c.hidden,
        ),
    ];
  }

  @override
  Future<String> create(String calendarId, PhoneEventDraft draft) => _plugin.createEvent(
        calendarId: calendarId,
        title: draft.title,
        startDate: draft.start,
        endDate: draft.end,
        isAllDay: draft.allDay,
        description: draft.description,
        location: draft.location,
        url: draft.url,
      );

  @override
  Future<bool> update(String deviceId, PhoneEventDraft draft) async {
    Patch<String> patch(String? v) => (v == null || v.isEmpty) ? const Patch.clear() : Patch.set(v);
    try {
      await _plugin.updateEvent(
        eventId: deviceId,
        title: draft.title,
        startDate: draft.start,
        endDate: draft.end,
        isAllDay: draft.allDay,
        description: patch(draft.description),
        location: patch(draft.location),
        url: patch(draft.url),
      );
      return true;
    } on DeviceCalendarException catch (e) {
      if (e.errorCode == DeviceCalendarError.notFound) return false;
      rethrow;
    }
  }

  @override
  Future<void> delete(String deviceId) async {
    try {
      await _plugin.deleteEvent(eventId: deviceId);
    } on DeviceCalendarException catch (e) {
      if (e.errorCode == DeviceCalendarError.notFound) return;
      rethrow;
    }
  }
}
