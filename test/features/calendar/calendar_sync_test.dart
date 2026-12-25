import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/core/i18n/app_i18n.dart';
import 'package:power_quality_analysis/features/calendar/domain/calendar_models.dart';
import 'package:power_quality_analysis/features/calendar/presentation/widgets/calendar_sync_sheet.dart';
import 'package:power_quality_analysis/features/calendar/sync/calendar_sync_mapping.dart';
import 'package:power_quality_analysis/features/calendar/sync/calendar_sync_service.dart';
import 'package:power_quality_analysis/features/calendar/sync/calendar_sync_store.dart';
import 'package:power_quality_analysis/features/calendar/sync/phone_calendar_port.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _me = 'u-me';
const _boss = 'u-boss';

CalendarItem _item({
  required String id,
  String source = 'EVENT',
  String? eventId,
  String title = 'Họp',
  String? owner = _me,
  String? ownerName,
  DateTime? start,
  DateTime? end,
  bool allDay = false,
  bool masked = false,
  String? room,
  String? occurrenceStart,
  String? typeName,
}) {
  final s = start ?? DateTime(2026, 12, 26, 9);
  return CalendarItem(
    id: id,
    eventId: eventId,
    source: source,
    title: title,
    ownerUserId: owner,
    ownerName: ownerName,
    startAt: s,
    endAt: end ?? s.add(const Duration(hours: 1)),
    allDay: allDay,
    masked: masked,
    color: Colors.blue,
    roomName: room,
    occurrenceStart: occurrenceStart,
    eventTypeName: typeName,
  );
}

/// Lịch điện thoại giả: giữ sự kiện trong bộ nhớ, đếm số lần gọi.
class _FakePhone implements PhoneCalendarPort {
  PhoneCalendarAccess current = PhoneCalendarAccess.notDetermined;
  PhoneCalendarAccess onRequest = PhoneCalendarAccess.granted;
  int requests = 0;
  int openedSettings = 0;
  List<PhoneCalendar> cals = const [
    PhoneCalendar(id: 'holidays', name: 'Ngày lễ', readOnly: true),
    PhoneCalendar(id: 'hidden', name: 'Ẩn', hidden: true, isPrimary: true),
    PhoneCalendar(id: 'personal', name: 'Cá nhân', accountName: 'me@gmail.com', isPrimary: true),
    PhoneCalendar(id: 'work', name: 'Công việc'),
  ];
  final Map<String, ({String calendarId, PhoneEventDraft draft})> events = {};
  int _seq = 0;

  _FakePhone() {
    // Sự kiện cá nhân sẵn có: app không bao giờ được đụng.
    events['own-1'] = (
      calendarId: 'personal',
      draft: PhoneEventDraft(key: 'x', title: 'Sinh nhật mẹ', start: DateTime(2026, 12, 26), end: DateTime(2026, 12, 27), allDay: true),
    );
  }

  Iterable<String> titlesIn(String calendarId) =>
      events.entries.where((e) => e.value.calendarId == calendarId).map((e) => e.value.draft.title);

  @override
  Future<PhoneCalendarAccess> access() async => current;

  @override
  Future<PhoneCalendarAccess> requestAccess() async {
    requests++;
    current = onRequest;
    return current;
  }

  @override
  Future<void> openSettings() async => openedSettings++;

  @override
  Future<List<PhoneCalendar>> calendars() async {
    if (current != PhoneCalendarAccess.granted) throw StateError('no access');
    return cals;
  }

  @override
  Future<String> create(String calendarId, PhoneEventDraft draft) async {
    if (current != PhoneCalendarAccess.granted) throw StateError('no access');
    final id = 'dev-${++_seq}';
    events[id] = (calendarId: calendarId, draft: draft);
    return id;
  }

  @override
  Future<bool> update(String deviceId, PhoneEventDraft draft) async {
    if (current != PhoneCalendarAccess.granted) throw StateError('no access');
    final old = events[deviceId];
    if (old == null) return false;
    events[deviceId] = (calendarId: old.calendarId, draft: draft);
    return true;
  }

  @override
  Future<void> delete(String deviceId) async {
    if (current != PhoneCalendarAccess.granted) throw StateError('no access');
    expect(deviceId, isNot('own-1'), reason: 'không được xoá sự kiện cá nhân');
    events.remove(deviceId);
  }
}

class _FakeSource implements CalendarSyncSource {
  List<CalendarItem> items_ = [];
  List<String> scope = const [_me];
  Object? error;
  final calls = <List<String>?>[];

  @override
  Future<List<CalendarItem>> items(DateTime from, DateTime to, {List<String>? userIds}) async {
    calls.add(userIds);
    if (error != null) throw error!;
    return items_.where((i) => i.endAt.isAfter(from) && i.startAt.isBefore(to)).toList();
  }

  @override
  Future<List<String>> scopeUserIds() async => scope;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('phoneEventsFromItems', () {
    test('lịch hẹn giờ: giữ giờ, phòng, loại, liên kết mở đúng lịch (kèm lần lặp)', () {
      final map = phoneEventsFromItems(
        [_item(id: 'EVENT:e1@2026-12-26T02:00:00.000Z:u-me', eventId: 'e1', room: 'P.101', typeName: 'Họp nội bộ', occurrenceStart: '2026-12-26T02:00:00.000Z')],
        selfUserId: _me,
        scope: CalendarSyncScope.mine,
        webBaseUrl: 'https://erp.svndts.com/',
      );
      final d = map.values.single;
      expect(d.key, 'E:e1@2026-12-26T02:00:00.000Z');
      expect(d.title, 'Họp');
      expect(d.location, 'P.101');
      expect(d.description, 'Họp nội bộ\n$calendarSyncMarker');
      expect(Uri.parse(d.url!).queryParameters, {'event': 'e1', 'at': '2026-12-26T02:00:00.000Z'});
      expect(d.url, startsWith('https://erp.svndts.com/calendar?'));
      expect(d.allDay, isFalse);
    });

    test('cả ngày: ngày kết thúc là ngày sau ngày cuối (cả khi ERP trả 00:00 loại trừ)', () {
      final map = phoneEventsFromItems(
        [
          _item(id: 'LEAVE:1', source: 'LEAVE', title: 'Nghỉ phép', allDay: true, start: DateTime(2026, 12, 28), end: DateTime(2026, 12, 30)),
          _item(id: 'HOLIDAY:1', source: 'HOLIDAY', owner: null, title: 'Tết', allDay: true, start: DateTime(2027, 1, 1), end: DateTime(2027, 1, 1)),
        ],
        selfUserId: _me,
        scope: CalendarSyncScope.mine,
        webBaseUrl: 'https://erp.svndts.com',
      );
      expect(map['LEAVE:1']!.start, DateTime(2026, 12, 28));
      expect(map['LEAVE:1']!.end, DateTime(2026, 12, 30)); // 28 + 29
      expect(map['HOLIDAY:1']!.end, DateTime(2027, 1, 2));
    });

    test('lịch bị che giữ tiêu đề che, không lộ phòng/loại/liên kết', () {
      final map = phoneEventsFromItems(
        [_item(id: 'EVENT:e2:u-boss', eventId: null, title: 'Bận', owner: _boss, ownerName: 'Sếp', masked: true, room: 'P.Kín', typeName: 'Mật')],
        selfUserId: _me,
        scope: CalendarSyncScope.all,
        webBaseUrl: 'https://erp.svndts.com',
      );
      final d = map.values.single;
      expect(d.title, 'Sếp: Bận');
      expect(d.location, isNull);
      expect(d.url, isNull);
      expect(d.description, calendarSyncMarker);
    });

    test('Của tôi: bỏ lịch điều xe / mục của người khác; Mọi người: một cuộc họp nhiều người chỉ ghi một lần', () {
      final items = [
        _item(id: 'EVENT:e3:u-me', eventId: 'e3'),
        _item(id: 'EVENT:e3:u-boss', eventId: 'e3', owner: _boss),
        _item(id: 'DISPATCH:d1', source: 'DISPATCH', eventId: 'd1', owner: _boss, title: '30A · Hà Nội'),
        _item(id: 'DISPATCH:d2', source: 'DISPATCH', eventId: 'd2', owner: _me, title: '30B · HP'),
        _item(id: 'LEAVE:b', source: 'LEAVE', owner: _boss, ownerName: 'Sếp', title: 'Nghỉ phép', allDay: true),
      ];
      final mine = phoneEventsFromItems(items, selfUserId: _me, scope: CalendarSyncScope.mine, webBaseUrl: 'https://x');
      expect(mine.keys.toSet(), {'E:e3', 'DISPATCH:d2'});
      expect(Uri.parse(mine['DISPATCH:d2']!.url!).queryParameters['dispatch'], 'd2');

      final all = phoneEventsFromItems(items, selfUserId: _me, scope: CalendarSyncScope.all, webBaseUrl: 'https://x');
      expect(all.length, 4);
      expect(all['LEAVE:b']!.title, 'Sếp: Nghỉ phép');
    });
  });

  group('planCalendarSync', () {
    test('thêm / sửa khi nội dung đổi / xoá khi ERP không còn', () {
      final a = PhoneEventDraft(key: 'a', title: 'A', start: DateTime(2026, 1, 1, 9), end: DateTime(2026, 1, 1, 10), allDay: false);
      final b = PhoneEventDraft(key: 'b', title: 'B', start: DateTime(2026, 1, 1, 9), end: DateTime(2026, 1, 1, 10), allDay: false);
      final b2 = PhoneEventDraft(key: 'b', title: 'B mới', start: b.start, end: b.end, allDay: false);
      final plan = planCalendarSync(
        {'b': SyncedPhoneEvent('dev-b', b.signature), 'c': const SyncedPhoneEvent('dev-c', 's'), 'a0': SyncedPhoneEvent('dev-a', a.signature)},
        {'a': a, 'b': b2, 'a0': a},
      );
      expect(plan.creates.map((d) => d.key), ['a']);
      expect(plan.updates.single.deviceId, 'dev-b');
      expect(plan.deletes.single.key, 'c');
      expect(planCalendarSync({'b': SyncedPhoneEvent('dev-b', b.signature)}, {'b': b}).isEmpty, isTrue);
    });
  });

  group('pickTargetCalendar', () {
    final cals = _FakePhone().cals;
    test('mặc định: lịch chính ghi được, không ẩn; lịch đã chọn còn thì dùng', () {
      expect(pickTargetCalendar(cals, null)!.id, 'personal');
      expect(pickTargetCalendar(cals, 'work')!.id, 'work');
      expect(pickTargetCalendar(cals, 'holidays')!.id, 'personal'); // chỉ đọc
      expect(pickTargetCalendar(cals, 'mat-roi')!.id, 'personal');
      expect(pickTargetCalendar(const [PhoneCalendar(id: 'r', name: 'r', readOnly: true)], null), isNull);
    });
  });

  group('CalendarSyncService', () {
    late _FakePhone phone;
    late _FakeSource source;
    late CalendarSyncService service;
    var now = DateTime(2026, 12, 25, 10);
    const me = CalendarSyncSession(tenant: 't1', userId: _me, canView: true);

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      phone = _FakePhone();
      source = _FakeSource()
        ..items_ = [
          _item(id: 'EVENT:e1:u-me', eventId: 'e1', title: 'Giao ban'),
          _item(id: 'LEAVE:1', source: 'LEAVE', title: 'Nghỉ phép', allDay: true, start: DateTime(2026, 12, 29), end: DateTime(2026, 12, 29)),
          // Ngoài khoảng 30 ngày trước → 180 ngày sau: không lấy.
          _item(id: 'EVENT:old:u-me', eventId: 'old', start: DateTime(2026, 10, 1, 9)),
        ];
      now = DateTime(2026, 12, 25, 10);
      service = CalendarSyncService(
        port: phone,
        store: CalendarSyncStore(),
        source: source,
        webBaseUrl: () => 'https://erp.svndts.com',
        clock: () => now,
        debounce: Duration.zero,
      );
    });

    Future<Map<String, CalendarSyncOwnerLedger>> ledgers() => CalendarSyncStore().loadLedgers();

    test('chưa bật: không xin quyền, không ghi gì', () async {
      await service.bindSession(me);
      expect(phone.requests, 0);
      expect(phone.events.length, 1);
      expect(service.status, CalendarSyncStatus.off);
    });

    test('bật: xin quyền rồi ghi vào lịch mặc định, chỉ lịch của mình (không gửi userIds), giữ sự kiện cá nhân', () async {
      await service.bindSession(me);
      final access = await service.enable();
      expect(access, PhoneCalendarAccess.granted);
      expect(phone.requests, 1);
      expect(source.calls.last, isNull);
      expect(phone.titlesIn('personal').toSet(), {'Sinh nhật mẹ', 'Giao ban', 'Nghỉ phép'});
      expect(service.status, CalendarSyncStatus.idle);
      expect(service.targetCalendar!.id, 'personal');
      expect(service.calendars.map((c) => c.id), ['hidden', 'personal', 'work']);
      final l = (await ledgers())[me.owner]!;
      expect(l.events.length, 2);
      expect(l.calendarId, 'personal');
      expect((await CalendarSyncStore().loadSettings(me.owner)).enabled, isTrue);
    });

    test('ERP đổi: sửa đúng sự kiện, xoá cái không còn, tạo lại nếu người dùng đã xoá tay', () async {
      await service.bindSession(me);
      await service.enable();
      final giaoBanId = phone.events.entries.firstWhere((e) => e.value.draft.title == 'Giao ban').key;
      final leaveId = phone.events.entries.firstWhere((e) => e.value.draft.title == 'Nghỉ phép').key;

      source.items_ = [
        _item(id: 'EVENT:e1:u-me', eventId: 'e1', title: 'Giao ban (dời)', start: DateTime(2026, 12, 26, 14)),
        _item(id: 'EVENT:e9:u-me', eventId: 'e9', title: 'Mới'),
      ];
      service.onRealtimeNotification({'module': 'calendar', 'title': 'Lịch đã đổi'});
      await Future<void>.delayed(Duration.zero);
      await service.sync(force: true);

      expect(phone.events[giaoBanId]!.draft.title, 'Giao ban (dời)');
      expect(phone.events.containsKey(leaveId), isFalse);
      expect(phone.titlesIn('personal').toSet(), {'Sinh nhật mẹ', 'Giao ban (dời)', 'Mới'});

      phone.events.remove(giaoBanId); // người dùng xoá tay trên máy
      source.items_ = [
        _item(id: 'EVENT:e1:u-me', eventId: 'e1', title: 'Giao ban (dời 2)', start: DateTime(2026, 12, 26, 15)),
        _item(id: 'EVENT:e9:u-me', eventId: 'e9', title: 'Mới'),
      ];
      await service.sync(force: true);
      expect(phone.titlesIn('personal').toSet(), {'Sinh nhật mẹ', 'Giao ban (dời 2)', 'Mới'});
      expect((await ledgers())[me.owner]!.events.length, 2);
    });

    test('lỗi mạng / máy chủ: không xoá gì trên máy', () async {
      await service.bindSession(me);
      await service.enable();
      source.error = Exception('mất mạng');
      await service.sync(force: true);
      expect(phone.events.length, 3);
      expect(service.status, CalendarSyncStatus.error);
    });

    test('tắt: chỉ gỡ sự kiện app đã tạo', () async {
      await service.bindSession(me);
      await service.enable();
      await service.disable();
      expect(phone.events.keys, ['own-1']);
      expect(await ledgers(), isEmpty);
      expect(service.status, CalendarSyncStatus.off);
    });

    test('đăng xuất: gỡ; đăng nhập tài khoản khác: gỡ lịch tài khoản cũ, không tự bật cho người mới', () async {
      await service.bindSession(me);
      await service.enable();
      await service.bindSession(const CalendarSyncSession(tenant: 't1', userId: _boss, canView: true));
      expect(phone.events.keys, ['own-1']);
      expect(service.settings.enabled, isFalse);

      // Người cũ đăng nhập lại: tuỳ chọn của họ vẫn còn → tự đồng bộ lại.
      await service.bindSession(me);
      expect(phone.events.length, 3);

      await service.bindSession(null);
      expect(phone.events.keys, ['own-1']);
      expect(await ledgers(), isEmpty);
    });

    test('đổi tenant cùng userId: là chủ khác, gỡ lịch tenant cũ', () async {
      await service.bindSession(me);
      await service.enable();
      await service.bindSession(const CalendarSyncSession(tenant: 't2', userId: _me, canView: true));
      expect(phone.events.keys, ['own-1']);
    });

    test('mất quyền xem Lịch biểu: gỡ', () async {
      await service.bindSession(me);
      await service.enable();
      await service.bindSession(const CalendarSyncSession(tenant: 't1', userId: _me, canView: false));
      expect(phone.events.keys, ['own-1']);
    });

    test('đăng xuất lúc máy chưa có quyền Lịch: giữ sổ, có quyền lại thì gỡ tiếp', () async {
      await service.bindSession(me);
      await service.enable();
      phone.current = PhoneCalendarAccess.denied;
      await service.bindSession(null);
      expect(phone.events.length, 3);
      expect((await ledgers())[me.owner]!.events.length, 2);
      phone.current = PhoneCalendarAccess.granted;
      await service.bindSession(const CalendarSyncSession(tenant: 't1', userId: _boss, canView: true));
      expect(phone.events.keys, ['own-1']);
    });

    test('từ chối quyền: không bật, báo thiếu quyền, mở được Cài đặt', () async {
      phone.onRequest = PhoneCalendarAccess.denied;
      await service.bindSession(me);
      final access = await service.enable();
      expect(access, PhoneCalendarAccess.denied);
      expect(service.settings.enabled, isFalse);
      expect(service.status, CalendarSyncStatus.needsPermission);
      expect(phone.events.length, 1);
      await service.openSettings();
      expect(phone.openedSettings, 1);
    });

    test('đã bật nhưng quyền bị thu hồi trong Cài đặt: báo thiếu quyền, quay lại app có quyền thì đồng bộ tiếp', () async {
      await service.bindSession(me);
      await service.enable();
      phone.current = PhoneCalendarAccess.denied;
      await service.sync(force: true);
      expect(service.status, CalendarSyncStatus.needsPermission);
      phone.current = PhoneCalendarAccess.granted;
      source.items_ = [...source.items_, _item(id: 'EVENT:e5:u-me', eventId: 'e5', title: 'Thêm')];
      service.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await service.sync(); // chờ lượt đang chạy
      expect(phone.titlesIn('personal'), contains('Thêm'));
    });

    test('quay lại app liền nhau: không gọi máy chủ lại trong 2 phút', () async {
      await service.bindSession(me);
      await service.enable();
      final n = source.calls.length;
      await service.sync();
      expect(source.calls.length, n);
      now = now.add(const Duration(minutes: 3));
      await service.sync();
      expect(source.calls.length, n + 1);
    });

    test('Mọi người: gửi đúng danh sách người trong phạm vi xem', () async {
      source.scope = const [_me, _boss];
      await service.bindSession(me);
      await service.enable();
      await service.setScope(CalendarSyncScope.all);
      expect(source.calls.last, [_me, _boss]);
    });

    test('đổi lịch ghi: chuyển sự kiện sang lịch mới, lịch cũ chỉ còn sự kiện cá nhân', () async {
      await service.bindSession(me);
      await service.enable();
      await service.setCalendar('work');
      expect(phone.titlesIn('personal'), ['Sinh nhật mẹ']);
      expect(phone.titlesIn('work').toSet(), {'Giao ban', 'Nghỉ phép'});
    });
  });

  group('CalendarSyncSheet', () {
    setUpAll(() async => AppI18n.instance.init());

    Future<(CalendarSyncService, _FakePhone)> pump(WidgetTester tester, double width, double scale, {bool deny = false}) async {
      SharedPreferences.setMockInitialValues({});
      final phone = _FakePhone();
      if (deny) phone.onRequest = PhoneCalendarAccess.denied;
      final source = _FakeSource()..items_ = [_item(id: 'EVENT:e1:u-me', eventId: 'e1', title: 'Giao ban')];
      final service = CalendarSyncService(port: phone, source: source, clock: () => DateTime(2026, 12, 25, 10));
      await tester.runAsync(() => service.bindSession(const CalendarSyncSession(tenant: 't1', userId: _me, canView: true)));
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: Size(width, 900), textScaler: TextScaler.linear(scale)),
          child: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: CalendarSyncSheet(service: service, canChooseScope: true))),
        ),
      ));
      return (service, phone);
    }

    for (final width in [320.0, 480.0]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('bật → xin quyền → hiện phạm vi, lịch, trạng thái; không tràn ${width.toInt()}px chữ ${scale}x', (tester) async {
          final (service, phone) = await pump(tester, width, scale);
          expect(find.text('Đồng bộ lịch điện thoại'), findsOneWidget);
          expect(find.text('Của tôi'), findsNothing);
          await tester.runAsync(() async {
            await tester.tap(find.byKey(const ValueKey('calendar-sync-switch')));
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await service.sync(force: true);
          });
          await tester.pump();
          expect(phone.requests, 1);
          expect(find.text('Của tôi'), findsOneWidget);
          expect(find.text('Mọi người'), findsOneWidget);
          expect(find.text('Cá nhân · me@gmail.com'), findsOneWidget);
          expect(find.textContaining('Đã đồng bộ'), findsOneWidget);
          expect(find.text('Đồng bộ ngay'), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('từ chối quyền: một dòng + Mở Cài đặt', (tester) async {
      final (_, phone) = await pump(tester, 320, 1.3, deny: true);
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('calendar-sync-switch')));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(find.text('Chưa có quyền Lịch'), findsOneWidget);
      await tester.tap(find.text('Mở Cài đặt'));
      await tester.pump();
      expect(phone.openedSettings, 1);
      expect(find.text('Của tôi'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  test('nhận ra thông báo của Lịch biểu', () {
    expect(CalendarSyncService.isCalendarNotification({'module': 'calendar'}), isTrue);
    expect(CalendarSyncService.isCalendarNotification({'category': 'calendar-fleet'}), isTrue);
    expect(CalendarSyncService.isCalendarNotification({'notification': {'module': 'Calendar'}}), isTrue);
    expect(CalendarSyncService.isCalendarNotification({'module': 'hrm', 'category': 'leave'}), isFalse);
  });
}
