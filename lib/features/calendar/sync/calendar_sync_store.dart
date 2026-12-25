import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'calendar_sync_mapping.dart';

/// Tuỳ chọn đồng bộ của MỘT tài khoản trên một tenant (người khác đăng nhập máy này không thừa hưởng).
class CalendarSyncSettings {
  final bool enabled;
  final CalendarSyncScope scope;

  /// Lịch trên máy người dùng đã chọn; null = lịch mặc định của máy.
  final String? calendarId;

  const CalendarSyncSettings({this.enabled = false, this.scope = CalendarSyncScope.mine, this.calendarId});

  CalendarSyncSettings copyWith({bool? enabled, CalendarSyncScope? scope, String? calendarId, bool clearCalendar = false}) =>
      CalendarSyncSettings(
        enabled: enabled ?? this.enabled,
        scope: scope ?? this.scope,
        calendarId: clearCalendar ? null : (calendarId ?? this.calendarId),
      );

  Map<String, dynamic> toJson() => {'enabled': enabled, 'scope': scope.name, if (calendarId != null) 'calendarId': calendarId};

  static CalendarSyncSettings fromJson(Object? raw) {
    if (raw is! Map) return const CalendarSyncSettings();
    final cal = raw['calendarId']?.toString();
    return CalendarSyncSettings(
      enabled: raw['enabled'] == true,
      scope: CalendarSyncScope.parse(raw['scope']?.toString()),
      calendarId: (cal == null || cal.isEmpty) ? null : cal,
    );
  }
}

/// Sổ ghi các sự kiện app đã tạo trên máy của một tài khoản: chỉ những id này mới được sửa/xoá.
class CalendarSyncOwnerLedger {
  String? calendarId;
  final Map<String, SyncedPhoneEvent> events;

  CalendarSyncOwnerLedger({this.calendarId, Map<String, SyncedPhoneEvent>? events}) : events = events ?? {};

  Map<String, dynamic> toJson() => {
        if (calendarId != null) 'calendarId': calendarId,
        'events': {for (final e in events.entries) e.key: e.value.toJson()},
      };

  static CalendarSyncOwnerLedger fromJson(Object? raw) {
    if (raw is! Map) return CalendarSyncOwnerLedger();
    final events = <String, SyncedPhoneEvent>{};
    final rawEvents = raw['events'];
    if (rawEvents is Map) {
      rawEvents.forEach((k, v) {
        final e = SyncedPhoneEvent.fromJson(v);
        if (e != null) events[k.toString()] = e;
      });
    }
    final cal = raw['calendarId']?.toString();
    return CalendarSyncOwnerLedger(calendarId: (cal == null || cal.isEmpty) ? null : cal, events: events);
  }
}

/// Lưu trên máy (SharedPreferences). Sổ ghi theo chủ sở hữu `tenant|userId` để đăng xuất / đổi tài khoản / đổi tenant vẫn gỡ được
/// đúng sự kiện của tài khoản cũ, kể cả khi lần gỡ trước bị lỡ (chưa có quyền, app bị tắt giữa chừng).
class CalendarSyncStore {
  static const _settingsPrefix = 'calendar_sync.settings.v1.';
  static const _ledgerKey = 'calendar_sync.ledger.v1';

  Future<CalendarSyncSettings> loadSettings(String owner) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_settingsPrefix$owner');
    if (raw == null) return const CalendarSyncSettings();
    try {
      return CalendarSyncSettings.fromJson(jsonDecode(raw));
    } catch (_) {
      return const CalendarSyncSettings();
    }
  }

  Future<void> saveSettings(String owner, CalendarSyncSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_settingsPrefix$owner', jsonEncode(settings.toJson()));
  }

  /// Toàn bộ sổ ghi: chủ sở hữu → sự kiện app đã tạo.
  Future<Map<String, CalendarSyncOwnerLedger>> loadLedgers() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_ledgerKey);
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {for (final e in decoded.entries) e.key.toString(): CalendarSyncOwnerLedger.fromJson(e.value)};
    } catch (_) {
      return {};
    }
  }

  Future<void> saveLedgers(Map<String, CalendarSyncOwnerLedger> ledgers) async {
    final prefs = await SharedPreferences.getInstance();
    final kept = {for (final e in ledgers.entries) if (e.value.events.isNotEmpty) e.key: e.value.toJson()};
    if (kept.isEmpty) {
      await prefs.remove(_ledgerKey);
    } else {
      await prefs.setString(_ledgerKey, jsonEncode(kept));
    }
  }
}
