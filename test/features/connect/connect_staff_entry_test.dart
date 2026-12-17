import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/features/chat/presentation/screens/communication_hub_screen.dart';
import 'package:power_quality_analysis/features/connect/data/api/api_connect_repositories.dart';
import 'package:power_quality_analysis/features/connect/data/api/staff_connect_api.dart';
import 'package:power_quality_analysis/features/connect/data/connect_inbox_access.dart';
import 'package:power_quality_analysis/features/connect/data/connect_services.dart';
import 'package:power_quality_analysis/features/connect/data/mock/mock_connect_backend.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_models.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_repositories.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_customers_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_inbox_view.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_settings_screen.dart';
import 'package:power_quality_analysis/features/notifications/data/services/notification_target.dart';

import 'connect_test_support.dart';
import 'fake_connect_server.dart';

class _ConfigDirectory extends MockConnectDirectoryRepository {
  _ConfigDirectory(super.backend, this._configure);
  final bool _configure;
  @override
  ConnectDirectoryCaps get caps => ConnectDirectoryCaps(configure: _configure);
}

class _FailingInbox extends MockConnectInboxRepository {
  _FailingInbox(super.backend);
  @override
  Future<ConnectCompanySettings> saveCompanySettings(Map<String, Object?> patch) async => throw Exception('lỗi');
}

void main() {
  connectTestSetUpAll();
  late MockConnectBackend backend;

  setUp(() async {
    backend = await setUpConnectEnv();
    ConnectInboxAccess.resetCache();
  });

  group('API (route mới nối)', () {
    late FakeConnectServer erp;
    late ApiConnectInboxRepository inbox;
    setUp(() {
      erp = FakeConnectServer();
      inbox = ApiConnectInboxRepository(StaffConnectApi(dio: erp.dio('https://erp.test')), selfIdProvider: () => 's1');
    });

    test('GET unread -> số hội thoại chưa đọc', () async {
      erp.reply('GET /api/platform/v1/connect/unread', {'unread': 4});
      expect(await inbox.unreadTotal(), 4);
      erp.reply('GET /api/platform/v1/connect/unread', {});
      expect(await inbox.unreadTotal(), 0);
    });

    test('GET|PUT settings: đọc và gửi từng phần', () async {
      erp.reply('GET /api/platform/v1/connect/settings', {'defaultShareLevel': 'unit', 'ownersMayChangeShare': false, 'allowGroupDm': true, 'notifyOwnerOnDm': true, 'customerPushPreview': false, 'zaloNoticeDailyMax': 200});
      final s = await inbox.companySettings();
      expect(s.defaultShareLevel, ConnectShareLevel.unit);
      expect(s.ownersMayChangeShare, isFalse);
      expect(s.customerPushPreview, isFalse);
      expect(s.zaloNoticeDailyMax, 200);
      erp.on('PUT /api/platform/v1/connect/settings', (r) => FakeReply(200, {'defaultShareLevel': 'company', ...(r.body as Map)}));
      final saved = await inbox.saveCompanySettings({'defaultShareLevel': 'company'});
      expect(erp.requests.last.body, {'defaultShareLevel': 'company'});
      expect(saved.defaultShareLevel, ConnectShareLevel.company);
    });

    test('quyền chỉnh cấu hình lấy từ capabilities.canConfigure', () async {
      final dir = ApiConnectDirectoryRepository(StaffConnectApi(dio: erp.dio('https://erp.test')));
      erp.reply('GET /api/platform/v1/connect/capabilities', {'enabled': true, 'canView': true, 'canConfigure': true});
      await dir.refreshCaps();
      expect(dir.caps.configure, isTrue);
      erp.reply('GET /api/platform/v1/connect/capabilities', {'enabled': true, 'canView': true, 'canConfigure': false});
      await dir.refreshCaps();
      expect(dir.caps.configure, isFalse);
      erp.reply('GET /api/platform/v1/connect/capabilities', {'enabled': false, 'canConfigure': true});
      await dir.refreshCaps();
      expect(dir.caps.configure, isFalse, reason: 'tính năng tắt thì không có quyền');
    });
  });

  group('ConnectInboxAccess', () {
    test('thiếu quyền hoặc chưa bật: chấm chưa đọc về 0 và không gọi máy chủ', () async {
      ConnectInboxAccess.unread.value = 5;
      final n = await ConnectInboxAccess.refreshUnread(TestAuth(staff: true, grants: {}));
      expect(n, 0);
      expect(ConnectInboxAccess.unread.value, 0);
      expect(backend.calls.where((c) => c.startsWith('inbox.')), isEmpty);
    });

    test('đủ quyền + đã bật: lấy số chưa đọc từ máy chủ', () async {
      final auth = TestAuth(staff: true, grants: {'connect.inbox.view'});
      expect(await ConnectInboxAccess.resolve(auth), isTrue);
      final n = await ConnectInboxAccess.refreshUnread(auth);
      expect(n, greaterThan(0));
      expect(ConnectInboxAccess.unread.value, n);
    });

    test('canConfigure chỉ biết sau resolveConfigure, theo máy chủ', () async {
      final auth = TestAuth(staff: true, grants: {'connect.inbox.view'});
      expect(ConnectInboxAccess.canConfigureCached(auth), isFalse);
      expect(await ConnectInboxAccess.resolveConfigure(auth, directory: _ConfigDirectory(backend, true)), isTrue);
      expect(ConnectInboxAccess.canConfigureCached(auth), isTrue);
      expect(await ConnectInboxAccess.resolveConfigure(auth, directory: _ConfigDirectory(backend, false)), isFalse);
    });
  });

  group('màn Cài đặt Khách hàng', () {
    Future<void> pumpSettings(WidgetTester tester, {ConnectInboxRepository? inbox, double width = 400}) async {
      await setScreen(tester, width: width, height: 800);
      await tester.pumpWidget(wrapApp(auth: TestAuth(staff: true, grants: {'connect.inbox.view'}), home: ConnectSettingsScreen(inbox: inbox ?? ConnectServices.instance.inbox)));
      await settle(tester);
    }

    testWidgets('hiện giá trị mặc định, đổi công tắc và mức chia sẻ lưu ngay', (tester) async {
      await pumpSettings(tester);
      expect(find.byKey(const Key('settingsShare')), findsOneWidget);
      await tester.tap(find.text('Toàn công ty'));
      await settle(tester);
      expect((await ConnectServices.instance.inbox.companySettings()).defaultShareLevel, ConnectShareLevel.company);
      await tester.tap(find.byKey(const Key('settingsGroupDm')));
      await settle(tester);
      expect((await ConnectServices.instance.inbox.companySettings()).allowGroupDm, isTrue);
      await tester.tap(find.byKey(const Key('settingsPreview')));
      await settle(tester);
      expect((await ConnectServices.instance.inbox.companySettings()).customerPushPreview, isFalse);
    });

    testWidgets('lưu lỗi thì báo, giá trị cũ giữ nguyên', (tester) async {
      await pumpSettings(tester, inbox: _FailingInbox(backend));
      await tester.tap(find.byKey(const Key('settingsGroupDm')));
      await settle(tester);
      expect(find.byKey(const Key('settingsError')), findsOneWidget);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('settingsGroupDm'))).value, isFalse);
    });

    testWidgets('dấu ? mở trợ giúp ngắn', (tester) async {
      await pumpSettings(tester);
      await tester.tap(find.byKey(const Key('settingsHelp')));
      await settle(tester);
      expect(find.byKey(const Key('settingsHelpText')), findsOneWidget);
    });

    for (final w in [320.0, 360.0, 600.0]) {
      testWidgets('không tràn ở ${w.toInt()}px', (tester) async {
        await pumpSettings(tester, width: w);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('điểm vào ?view= trong tab Khách hàng', () {
    Future<void> pumpInbox(WidgetTester tester, ConnectStaffView view, {Set<String> grants = const {'connect.inbox.view', 'connect.invite.manage', 'connect.inbox.manage'}, bool configure = false}) async {
      ConnectServices.instance.directory = _ConfigDirectory(backend, configure);
      await setScreen(tester, width: 400, height: 900);
      await tester.pumpWidget(wrapApp(auth: TestAuth(staff: true, grants: grants), home: Scaffold(body: ConnectInboxView(initialView: view))));
      await settle(tester, frames: 12);
    }

    testWidgets('customers: mở danh bạ khách', (tester) async {
      await pumpInbox(tester, ConnectStaffView.customers);
      expect(find.byType(ConnectCustomersScreen), findsOneWidget);
    });

    testWidgets('settings: quản trị mở được màn cài đặt; người thường thì không', (tester) async {
      await pumpInbox(tester, ConnectStaffView.settings, configure: true);
      expect(find.byType(ConnectSettingsScreen), findsOneWidget);
      await pumpInbox(tester, ConnectStaffView.settings, configure: false);
      expect(find.byType(ConnectSettingsScreen), findsNothing);
    });

    testWidgets('mục Cài đặt (menu ⋮ của hộp thư) chỉ hiện với quản trị', (tester) async {
      await pumpInbox(tester, ConnectStaffView.inbox, configure: true);
      await tester.tap(find.byKey(const Key('inboxMore')));
      await settle(tester);
      expect(find.byKey(const Key('inboxSettings')), findsOneWidget);
      await pumpInbox(tester, ConnectStaffView.inbox, configure: false);
      await tester.tap(find.byKey(const Key('inboxMore')));
      await settle(tester);
      expect(find.byKey(const Key('inboxSettings')), findsNothing);
      expect(find.byKey(const Key('inboxCustomers')), findsOneWidget, reason: 'danh bạ khách vẫn có');
    });

    testWidgets('invite: thiếu quyền mời khách thì ở lại hộp thư', (tester) async {
      await pumpInbox(tester, ConnectStaffView.invite, grants: {'connect.inbox.view'});
      expect(find.byKey(const Key('inboxInvite')), findsNothing);
      expect(find.byType(ConnectCustomersScreen), findsNothing);
    });
  });

  testWidgets('tab Khách hàng có chấm số chưa đọc theo máy chủ', (tester) async {
    await setScreen(tester, width: 360, height: 800);
    await tester.pumpWidget(wrapApp(
      auth: TestAuth(staff: true, grants: {'connect.inbox.view'}),
      home: CommunicationHubScreen(
        debugInternalView: const SizedBox(),
        debugWorkView: const SizedBox(),
        debugCustomersView: const SizedBox(),
        debugSkipWorkUnread: true,
      ),
    ));
    await settle(tester, frames: 12);
    expect(find.byKey(const Key('customersTabBadge')), findsOneWidget);
    expect(find.text('${ConnectInboxAccess.unread.value}'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('liên kết web /customers', () {
    NotificationTarget parse(String webLink) => NotificationTargetResolver.resolve({'webLink': webLink});

    test('?conversation= mở đúng hội thoại', () {
      final t = parse('/customers?conversation=c-9');
      expect(t.kind, NotificationTargetKind.connectCustomers);
      expect(t.id, 'c-9');
    });
    test('?view= mở đúng màn; không tham số thì hộp thư', () {
      expect(parse('/customers?view=invite').view, 'invite');
      final t = parse('/customers');
      expect(t.kind, NotificationTargetKind.connectCustomers);
      expect(t.id, isNull);
      expect(t.view, isNull);
    });
    test('đường dẫn khác không bị nhận nhầm', () {
      expect(parse('/modules/crm#customers').kind, isNot(NotificationTargetKind.connectCustomers));
      expect(parse('/customers-old').kind, isNot(NotificationTargetKind.connectCustomers));
    });
  });
}
