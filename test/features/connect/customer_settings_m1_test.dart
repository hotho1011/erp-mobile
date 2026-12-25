import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/features/chat/data/models/chat_models.dart';
import 'package:power_quality_analysis/features/chat/presentation/screens/chat_thread_screen.dart';
import 'package:power_quality_analysis/features/connect/data/account/biometric_unlock_service.dart';
import 'package:power_quality_analysis/features/connect/data/account/connect_account_gateway.dart';
import 'package:power_quality_analysis/features/connect/data/account/connect_device_prefs.dart';
import 'package:power_quality_analysis/features/connect/data/account/connect_media_autosave.dart';
import 'package:power_quality_analysis/features/connect/data/account/connect_settings_api.dart';
import 'package:power_quality_analysis/features/connect/data/api/connect_parsers.dart';
import 'package:power_quality_analysis/features/connect/data/connect_chat_mapper.dart';
import 'package:power_quality_analysis/features/connect/data/connect_services.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_account_models.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_models.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_repositories.dart';
import 'package:power_quality_analysis/features/connect/presentation/customer/cx_theme.dart';
import 'package:power_quality_analysis/features/connect/presentation/settings/customer_misc_pages.dart';
import 'package:power_quality_analysis/features/connect/presentation/settings/customer_privacy_page.dart';
import 'package:power_quality_analysis/features/connect/presentation/shell/customer_chat_tab.dart';
import 'package:power_quality_analysis/features/connect/presentation/shell/customer_inbox_controller.dart';
import 'package:power_quality_analysis/features/connect/presentation/shell/customer_shell.dart';
import 'package:power_quality_analysis/features/connect/presentation/shell/customer_shell_slots.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'connect_test_support.dart';

/// Phiên tài khoản giả (bản thật là của M0).
class _FakeGateway implements ConnectAccountGateway {
  _FakeGateway(this.api, {this.termsOutdated = false});
  final MockConnectSettingsApi api;
  final bool termsOutdated;
  int logouts = 0;

  @override
  bool get hasAccount => true;

  @override
  Future<String?> accountToken({bool forceRefresh = false}) async => 'cid1.test';

  @override
  Future<ConnectAccountMe?> me() async => ConnectAccountMe(
    account: api.profile,
    privacy: api.privacy,
    companies: const [ConnectAccountCompany(tenantCode: 'demo', tenantName: 'Công ty Demo', myCompanyName: 'Cty Minh Phát')],
    // Thoả thuận theo API giả: đồng ý ở màn chặn thì lần tải sau đã là bản hiện hành.
    terms: termsOutdated ? api.termsValue : null,
  );

  @override
  Future<List<ConnectAccountCompany>> companies() async => const [];

  @override
  Future<CustomerSession> exchange(String tenantCode) async => kTestSessionAbc;

  @override
  Future<void> logout() async => logouts++;

  @override
  Future<void> forget() async {}
}

class _FakeBio implements BiometricUnlockService {
  bool enabled = false;
  int enables = 0;
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<bool> isEnabled() async => enabled;
  @override
  Future<bool> enable() async {
    enables++;
    return enabled = true;
  }

  @override
  Future<void> disable() async => enabled = false;
}

/// Kho chat giả (lưu ảnh tự động): một trang tin + URL tệp.
class _FakeRepo implements ConnectChatRepository {
  _FakeRepo(this.page);
  final ConnectMessagePage page;
  final events$ = StreamController<ConnectEvent>.broadcast();

  @override
  Future<ConnectMessagePage> loadMessages(String conversationId, {String? beforeId}) async => page;

  @override
  Future<String?> attachmentUrl(String attachmentId, {bool download = false}) async => 'https://files.test/$attachmentId';

  @override
  Stream<ConnectEvent> events() => events$.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ConnectConversation _withMain(ConnectConversation c) => ConnectConversation(
  id: c.id,
  kind: c.kind,
  title: c.title,
  participants: c.participants,
  lastMessage: c.lastMessage,
  lastMessageAt: c.lastMessageAt,
  unreadCount: c.unreadCount,
  myRole: c.myRole,
  isMainChannel: true,
);

void main() {
  connectTestSetUpAll();

  tearDown(() {
    ConnectSettingsApis.debugOverride = null;
    ConnectAccountGateways.resetForTest();
    BiometricUnlockServices.current = const UnavailableBiometricUnlockService();
    CustomerShellSlots.instance = const CustomerShellSlots();
    ConnectDevicePrefs.debugReset();
  });

  group('hợp đồng W1 (giống web connect-settings.ts)', () {
    test('quyền riêng tư: thiếu khoá / sai kiểu về mặc định; áp bản sửa một phần', () {
      final p = ConnectAccountPrivacy.fromJson({'readReceipts': false, 'historyRetention': '6m', 'autoDelete': 'xx', 'friendRequests': 'nobody', 'diaryDefaultVisibility': 'community', 'typingIndicator': 'yes'});
      expect(p.readReceipts, isFalse);
      expect(p.typingIndicator, isTrue, reason: 'sai kiểu -> mặc định');
      expect(p.historyRetention, ConnectHistoryRetention.m6);
      expect(p.autoDelete, ConnectAutoDelete.off);
      expect(p.friendRequestsEveryone, isFalse);
      expect(p.diaryCommunity, isTrue);
      expect(p.toJson()['historyRetention'], '6m');
      final q = p.apply({'autoDelete': '7d'});
      expect(q.autoDelete, ConnectAutoDelete.d7);
      expect(q.readReceipts, isFalse, reason: 'giữ phần không sửa');
      final st = ConnectPrivacyState.fromJson({'privacy': {}, 'autoDeleteAllowed': false, 'ready': false});
      expect((st.autoDeleteAllowed, st.exportAllowed, st.ready), (false, true, false));
    });

    test('độ mạnh mật khẩu như web (màn 10 "Mạnh · ≥ 8 ký tự…"), XOÁ, số điện thoại, dung lượng, tên tệp PDF', () {
      expect(connectPasswordStrength('').score, 0);
      expect(connectPasswordStrength('abc').ok, isFalse);
      expect(connectPasswordStrength('abcdefgh').score, 1);
      expect(connectPasswordStrength('abcdefgH').score, 2);
      expect(connectPasswordStrength('abcdefH1').score, 3);
      expect(connectPasswordStrength('Abcdefgh1234!').score, 4);
      expect(connectPasswordStrength('Abcdefgh1234!').labelKey, 'connect.account.security.strength_strong');
      expect(isConnectAccountDeleteConfirm(' xoá '), isTrue);
      expect(isConnectAccountDeleteConfirm('XOA'), isTrue);
      expect(isConnectAccountDeleteConfirm('XO'), isFalse);
      expect(connectDisplayPhone('+84903123456'), '0903 123 456');
      expect(connectFormatSize(1536), '1.5 KB');
      expect(connectFileNameFromDisposition("attachment; filename=\"a.pdf\"; filename*=UTF-8''tro-chuyen-ABC%20Logistics-2026-12-23.pdf"), 'tro-chuyen-ABC Logistics-2026-12-23.pdf');
      expect(connectFileNameFromDisposition('attachment; filename="../x.pdf"'), '..-x.pdf');
    });

    test('DTO: isMainChannel, expiresAt/autoDeleted; phía khách bỏ tin tự xoá, phía nhân viên hiện "Tin đã tự xoá"', () {
      final c = parseConversation({'id': 'c1', 'kind': 'direct', 'isMainChannel': true, 'people': []}, selfId: 'me');
      expect(c.isMainChannel, isTrue);
      expect(c.copyWith(title: 'x').isMainChannel, isTrue, reason: 'copyWith giữ cờ');
      final m = parseMessage({'id': 'm1', 'conversationId': 'c1', 'senderId': 'cust', 'body': 'Tin đã tự xoá', 'autoDeleted': true, 'expiresAt': '2026-12-20T00:00:00Z', 'attachments': [
        {'id': 'a1', 'fileName': 'x.jpg', 'contentType': 'image/jpeg', 'isImage': true},
      ]});
      expect(m.autoDeleted, isTrue);
      expect(m.expiresAt, DateTime.utc(2026, 12, 20));
      final chat = connectMessageToChat(m);
      expect(chat.isDeleted, isTrue);
      expect(chat.body, kChatAutoDeletedText);
      expect(chat.attachments, isEmpty, reason: 'không còn tệp/nội dung');
      final page = ConnectMessagePage(messages: [m, ConnectMessage(id: 'm2', conversationId: 'c1', senderId: 's', body: 'ok', createdAt: DateTime.utc(2026))], participants: const []);
      expect(page.withoutAutoDeleted().messages.map((x) => x.id), ['m2']);
    });

    test('tên + nhãn kênh (màn 3): "Kênh chính" mang tên doanh nghiệp, "Nhóm của tôi" cho nhóm khách làm trưởng', () {
      const staff = ConnectParticipant(id: 's1', displayName: 'Chị Lan', isStaff: true);
      final main = CustomerThread(session: kTestSessionAbc, conversation: const ConnectConversation(id: 'c', kind: ConnectConversationKind.direct, title: 'Chị Lan', participants: [staff], isMainChannel: true));
      expect(customerChannelName(main), 'ABC Logistics');
      expect(customerChannelTag(main.conversation), CustomerChannelTag.main);
      final own = const ConnectConversation(id: 'g', kind: ConnectConversationKind.group, title: 'Nhóm nội bộ Minh Phát', participants: [], myRole: ConnectRole.owner);
      expect(customerChannelTag(own), CustomerChannelTag.mine);
      expect(customerChannelTag(own.copyWith(myRole: ConnectRole.member)), isNull);
      final known = customerKnownStaff([main, CustomerThread(session: kTestSessionAbc, conversation: own.copyWith(participants: [staff]))]);
      expect(known.single.thread.conversation.id, 'c', reason: '1-1 trước nhóm');
    });
  });

  group('vỏ khách (màn 3, 4, 19)', () {
    testWidgets('1 doanh nghiệp: danh sách kênh với "Kênh chính" (tên doanh nghiệp) + "Nhóm của tôi"; Cá nhân / Đơn hàng là ô cắm', (tester) async {
      final backend = await setUpConnectEnv();
      final demo = backend.tenant('demo');
      demo.conversations['conv-direct'] = _withMain(demo.conversations['conv-direct']!);
      demo.conversations['conv-group'] = demo.conversations['conv-group']!.copyWith(myRole: ConnectRole.owner);
      CustomerShellSlots.instance = CustomerShellSlots(
        personalSpace: (ctx, slot) => const Text('PERSONAL-SLOT'),
        ordersTab: (ctx, slot) => Text('ORDERS-${slot.session?.tenantCode}'),
        extraNewMenuItems: [CustomerNewMenuItem(id: 'friends', emoji: '👥', label: 'Mời bạn bè', onSelected: (_, _) async {})],
      );
      await setScreen(tester, width: 390, height: 860);
      final auth = TestAuth();
      await auth.addWalletSession(kTestSession);
      await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
      await settle(tester, frames: 10);

      final bar = tester.widget<AppBar>(find.descendant(of: find.byKey(const Key('cxChatBar')), matching: find.byType(AppBar)));
      expect(bar.backgroundColor, ConnectCustomerPalette.surface, reason: 'thanh trắng kiểu ERP');
      expect(find.text('Tìm kiếm hội thoại, đơn hàng...'), findsOneWidget);
      final main = find.byKey(const Key('thread_demo/conv-direct'));
      expect(find.descendant(of: main, matching: find.text('Công ty Demo')), findsOneWidget, reason: 'kênh chính mang tên doanh nghiệp');
      expect(find.descendant(of: main, matching: find.text('Kênh chính')), findsOneWidget);
      expect(find.descendant(of: main, matching: find.textContaining('Nguyễn Văn An: ')), findsOneWidget, reason: '"Chị Lan: …" dưới tên');
      expect(find.descendant(of: find.byKey(const Key('thread_demo/conv-group')), matching: find.text('Nhóm của tôi')), findsOneWidget);
      final badge = tester.widget<Container>(find.descendant(of: main, matching: find.byType(Container)).last);
      expect((badge.decoration as BoxDecoration?)?.color, ConnectCustomerPalette.badge, reason: 'huy hiệu đỏ (danger)');

      await tester.tap(find.byKey(const Key('cxNewMenu')));
      await settle(tester);
      expect(find.byKey(const Key('cxNewMenu_staff')), findsOneWidget);
      expect(find.byKey(const Key('cxNewMenu_friends')), findsOneWidget, reason: 'mục cắm của phần khác');
      await tester.tap(find.byKey(const Key('cxNewMenu_staff')));
      await settle(tester);
      await tester.tap(find.text('Nguyễn Văn An').last);
      await settle(tester, frames: 10);
      expect(find.byType(ChatThreadScreen), findsOneWidget, reason: '"Nhắn nhân viên…" mở hội thoại có người đó');
      final threadBar = tester.widget<AppBar>(find.descendant(of: find.byType(ChatThreadScreen), matching: find.byType(AppBar)));
      expect(threadBar.backgroundColor, ConnectCustomerPalette.surface, reason: 'khung chat: thanh trắng chữ tối kiểu ERP');
      expect(Theme.of(tester.element(find.byType(ChatThreadScreen))).colorScheme.primary, ConnectCustomerPalette.accent, reason: 'tin của mình nền màu nhấn của công ty');
      Navigator.of(tester.element(find.byType(ChatThreadScreen))).pop();
      await settle(tester);

      await tester.tap(find.byKey(const Key('cxSegment_1')));
      await settle(tester);
      expect(find.text('PERSONAL-SLOT'), findsOneWidget);
      await tester.tap(find.byKey(const Key('customerTab_orders')));
      await settle(tester);
      expect(find.text('ORDERS-demo'), findsOneWidget);
    });

    testWidgets('Danh bạ: nhân viên đã trao đổi (bấm mở chat), ô cắm Đồng nghiệp / Bạn bè, nút 📞 nhật ký cuộc gọi', (tester) async {
      await setUpConnectEnv();
      CustomerShellSlots.instance = CustomerShellSlots(colleaguesSection: (ctx, slot) => Text('COLLEAGUES-${slot.session?.tenantCode}'), friendsSection: (ctx, slot) => const Text('FRIENDS'));
      await setScreen(tester, width: 390, height: 860);
      final auth = TestAuth();
      await auth.addWalletSession(kTestSession);
      await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
      await settle(tester, frames: 10);
      await tester.tap(find.byKey(const Key('customerTab_contacts')));
      await settle(tester);
      expect(find.text('Nhân viên Công ty Demo'), findsOneWidget);
      expect(find.text('COLLEAGUES-demo'), findsOneWidget);
      expect(find.text('FRIENDS'), findsOneWidget);
      await tester.tap(find.descendant(of: find.byKey(const Key('cxContacts')), matching: find.text('Nguyễn Văn An')));
      await settle(tester, frames: 10);
      expect(find.byType(ChatThreadScreen), findsOneWidget);
    });

    testWidgets('tài khoản ≥ 2 doanh nghiệp: doanh nghiệp chưa mở trên máy thì đổi thẻ tài khoản (exchange) rồi vào', (tester) async {
      await setUpConnectEnv();
      final api = MockConnectSettingsApi();
      ConnectSettingsApis.debugOverride = api;
      ConnectAccountGateways.current = _AbcGateway(api);
      await setScreen(tester, width: 390, height: 860);
      final auth = TestAuth();
      await auth.addWalletSession(kTestSession);
      await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
      await settle(tester, frames: 10);
      expect(find.byKey(const Key('company_abc')), findsOneWidget, reason: 'doanh nghiệp của tài khoản (chưa có thẻ trên máy)');
      expect(find.descendant(of: find.byKey(const Key('company_abc')), matching: find.text('Hàng đã về kho')), findsOneWidget);
      await tester.tap(find.byKey(const Key('company_abc')));
      await settle(tester, frames: 10);
      expect(auth.customerWallet.map((s) => s.tenantCode), contains('abc'));
      expect(find.text('Lê Văn Kho'), findsOneWidget);
    });
  });

  group('Cài đặt (màn 8–11)', () {
    Future<(MockConnectSettingsApi, _FakeGateway, TestAuth)> openSettings(WidgetTester tester, {bool account = true, bool termsOutdated = false}) async {
      await setUpConnectEnv();
      final api = MockConnectSettingsApi();
      ConnectSettingsApis.debugOverride = api;
      final gw = _FakeGateway(api, termsOutdated: termsOutdated);
      if (account) ConnectAccountGateways.current = gw;
      await setScreen(tester, width: 390, height: 1000);
      final auth = TestAuth();
      await auth.addWalletSession(kTestSession);
      await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
      await settle(tester, frames: 10);
      if (termsOutdated) {
        // Thoả thuận chưa đồng ý (Luật BVDLCN 2025): màn chặn hiện trước, đồng ý mới vào.
        expect(find.byKey(const Key('termsGate')), findsOneWidget);
        await tester.tap(find.byKey(const Key('termsGateAgree')));
        await settle(tester, frames: 10);
        expect(api.termsValue.accepted, isTrue);
        expect(find.byKey(const Key('termsGate')), findsNothing);
      }
      await tester.tap(find.byKey(const Key('customerTab_settings')));
      await settle(tester);
      return (api, gw, auth);
    }

    testWidgets('thoả thuận chưa đồng ý: "Không đồng ý" ở màn chặn = đăng xuất', (tester) async {
      await setUpConnectEnv();
      final api = MockConnectSettingsApi();
      ConnectSettingsApis.debugOverride = api;
      final gw = _FakeGateway(api, termsOutdated: true);
      ConnectAccountGateways.current = gw;
      await setScreen(tester, width: 390, height: 1000);
      final auth = TestAuth();
      await auth.addWalletSession(kTestSession);
      await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
      await settle(tester, frames: 10);
      await tester.tap(find.byKey(const Key('termsGateDecline')));
      await settle(tester, frames: 10);
      expect(gw.logouts, 1);
      expect(api.termsValue.accepted, isFalse);
    });

    testWidgets('màn 8: đủ mục theo mẫu + sơ đồ; tên, "Cty … · số"; thoả thuận mới có dấu "!"; Đăng xuất', (tester) async {
      final (_, gw, auth) = await openSettings(tester, termsOutdated: true);
      expect(find.text('Nguyễn Hùng'), findsOneWidget);
      expect(find.text('Cty Minh Phát · 0903 123 456'), findsOneWidget);
      for (final label in [
        'Hồ sơ cá nhân (ảnh, tên)',
        'Bảo mật & mật khẩu',
        'Tin nhắn & quyền riêng tư',
        'Cuộc gọi & họp online',
        'Thông báo',
        'Dung lượng & lưu trữ',
        'Ngôn ngữ: Tiếng Việt',
        'Thoả thuận ứng dụng',
        'Phương thức đăng nhập',
        'Xoá tài khoản',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      // Đã đồng ý ở màn chặn: không còn dấu "!".
      expect(find.descendant(of: find.byKey(const Key('cxSet_terms')), matching: find.text('!')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('logoutButton')));
      await tester.tap(find.byKey(const Key('logoutButton')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('confirmLogout')));
      await settle(tester, frames: 10);
      expect(gw.logouts, 1, reason: 'account/logout');
      expect(auth.customerWallet, isEmpty);
    });

    testWidgets('khách vãng lai: không có thoả thuận / phương thức / xoá tài khoản; "Tạo tài khoản" khi M0 cắm', (tester) async {
      CustomerShellSlots.instance = CustomerShellSlots(claimAccount: (ctx, s) async {});
      await openSettings(tester, account: false);
      expect(find.text('Phạm Quốc Khách'), findsOneWidget);
      expect(find.byKey(const Key('cxSet_terms')), findsNothing);
      expect(find.byKey(const Key('cxSet_delete')), findsNothing);
      expect(find.byKey(const Key('cxSet_claim')), findsOneWidget);
    });

    testWidgets('màn 9: đổi tên + chức danh; đổi số phải có mật khẩu; khách vãng lai chỉ đổi tên trong doanh nghiệp', (tester) async {
      final (api, _, _) = await openSettings(tester);
      await tester.tap(find.byKey(const Key('cxSet_profile')));
      await settle(tester);
      expect(find.text('Email & công ty do ERP quản lý, liên hệ admin để đổi.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('cxProfileName')), 'Nguyễn Văn Hùng');
      await tester.enterText(find.byKey(const Key('cxProfilePhone')), '0903 999 888');
      await settle(tester);
      expect(find.byKey(const Key('cxProfilePhonePassword')), findsOneWidget, reason: 'đổi số thì hiện ô mật khẩu');
      await tester.tap(find.byKey(const Key('cxProfileSave')));
      await settle(tester);
      expect(find.text('Nhập mật khẩu để đổi số điện thoại đăng nhập.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('cxProfilePhonePassword')), 'MatKhau@123');
      await tester.tap(find.byKey(const Key('cxProfileSave')));
      await settle(tester, frames: 10);
      expect(api.calls, containsAllInOrder(['updateProfile', 'changePhone']));
      expect(api.profile.displayName, 'Nguyễn Văn Hùng');
      expect(api.profile.phone, '+84903999888');
    });

    testWidgets('màn 9 (vãng lai): tên lưu bằng PATCH me; ảnh / chức danh / số bị khoá', (tester) async {
      final (api, _, auth) = await openSettings(tester, account: false);
      await tester.tap(find.byKey(const Key('cxSet_profile')));
      await settle(tester);
      expect(tester.widget<TextField>(find.byKey(const Key('cxProfileJob'))).enabled, isFalse);
      expect(tester.widget<TextField>(find.byKey(const Key('cxProfilePhone'))).enabled, isFalse);
      await tester.enterText(find.byKey(const Key('cxProfileName')), 'Khách Mới');
      await tester.tap(find.byKey(const Key('cxProfileSave')));
      await settle(tester, frames: 10);
      expect(api.calls, contains('updateCompanyName'));
      expect(auth.customerSession!.displayName, 'Khách Mới');
    });

    testWidgets('màn 10: thanh độ mạnh, nhập lại phải khớp, cập nhật mật khẩu; OTP khoá "Cần Zalo OA"; Face ID qua BiometricUnlockService', (tester) async {
      final bio = _FakeBio();
      BiometricUnlockServices.current = bio;
      final (api, _, _) = await openSettings(tester);
      await tester.tap(find.byKey(const Key('cxSet_security')));
      await settle(tester);
      expect(find.text('Cần Zalo OA'), findsOneWidget);
      expect(find.text('Thiết bị đăng nhập (2)'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('cxPwCurrent')), 'MatKhau@123');
      await tester.enterText(find.byKey(const Key('cxPwNew')), 'Abcdefgh1234!');
      await settle(tester);
      expect(find.text('Mạnh · ≥ 8 ký tự, gồm chữ hoa, số, ký tự đặc biệt'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('cxPwAgain')), 'Khac');
      await tester.tap(find.byKey(const Key('cxPwSubmit')));
      await settle(tester);
      expect(find.text('Hai mật khẩu mới chưa khớp.'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('cxPwAgain')), 'Abcdefgh1234!');
      await tester.tap(find.byKey(const Key('cxPwSubmit')));
      await settle(tester, frames: 8);
      expect(api.password, 'Abcdefgh1234!');
      expect(find.text('Đã đổi mật khẩu. Các thiết bị khác đã được đăng xuất.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('cxBiometricSwitch')));
      await settle(tester);
      expect(bio.enables, 1);
      expect(tester.widget<CxSwitch>(find.byKey(const Key('cxBiometricSwitch'))).value, isTrue);
      await tester.tap(find.byKey(const Key('cxDevicesRow')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('revoke_s-2')));
      await settle(tester);
      expect(api.calls, contains('revokeSession:s-2'));
      expect(find.byKey(const Key('device_s-2')), findsNothing);
    });

    testWidgets('màn 11: bật/tắt, lưu lịch sử, tự xoá (công ty tắt thì khoá), đánh dấu đã đọc tất cả, xuất PDF, xoá toàn bộ', (tester) async {
      String? sharedName;
      CustomerPrivacyPage.handlePdf = (ctx, bytes, name) async => sharedName = name;
      addTearDown(() => CustomerPrivacyPage.handlePdf = (ctx, b, n) async {});
      final (api, _, _) = await openSettings(tester);
      api.autoDeleteAllowed = false;
      await tester.tap(find.byKey(const Key('cxSet_privacy')));
      await settle(tester);
      for (final label in ['Đọc', 'Lưu', 'Xoá', 'Riêng tư khác', 'Hiện “Đã xem”', 'Hiện trạng thái “đang nhập”', 'Lưu ảnh/file tự động', 'Xuất cuộc trò chuyện (PDF)', 'Xoá toàn bộ cuộc trò chuyện']) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('Chứng từ ERP và nhật ký kiểm toán của công ty vẫn được lưu theo chính sách.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('cxPrivSwitch_readReceipts')));
      await settle(tester);
      expect(api.calls, contains('updateAccountPrivacy:readReceipts'));
      expect(api.privacy.readReceipts, isFalse);
      await tester.tap(find.byKey(const Key('cxPriv_readAll')));
      await settle(tester, frames: 8);
      expect(find.textContaining('Đã đánh dấu đã đọc'), findsOneWidget);

      await tester.tap(find.byKey(const Key('cxPriv_history')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('cxPick_ConnectHistoryRetention.m3')));
      await settle(tester);
      expect(api.privacy.historyRetention, ConnectHistoryRetention.m3);
      expect(find.text('3 tháng ▾'), findsOneWidget);

      expect(find.text('Doanh nghiệp chưa cho phép tự xoá tin nhắn.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('cxPriv_autoDelete')));
      await settle(tester);
      expect(find.byKey(const Key('cxPick_ConnectAutoDelete.d7')), findsNothing, reason: 'công ty tắt tự xoá: ô chọn khoá');

      await tester.ensureVisible(find.byKey(const Key('cxPrivSwitch_autoSave')));
      await tester.tap(find.byKey(const Key('cxPrivSwitch_autoSave')));
      await settle(tester);
      expect(ConnectDevicePrefs.autoSaveMedia, isTrue, reason: 'lưu tự động làm ở máy');

      await tester.ensureVisible(find.byKey(const Key('cxPriv_export')));
      await tester.tap(find.byKey(const Key('cxPriv_export')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('cxExport_conv-direct')));
      await settle(tester, frames: 8);
      expect(api.calls, contains('exportPdf:conv-direct'));
      expect(sharedName, 'tro-chuyen-conv-direct.pdf');

      await tester.ensureVisible(find.byKey(const Key('cxPriv_clearAll')));
      await tester.tap(find.byKey(const Key('cxPriv_clearAll')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('cxClearAllConfirm')));
      await settle(tester, frames: 8);
      expect(api.calls, contains('clearAll:demo'));
      await tester.drag(find.byKey(const Key('cxPrivacy')), const Offset(0, 3000));
      await settle(tester);
      expect(find.text('Đã xoá 3 cuộc trò chuyện ở phía bạn.'), findsOneWidget, reason: 'kết quả hiện ở đầu trang');

    });

    testWidgets('màn 11 (vãng lai): lưu bằng me/privacy; DB doanh nghiệp chưa sẵn sàng thì khoá kèm lời báo', (tester) async {
      final (api, _, _) = await openSettings(tester, account: false);
      api.ready = false;
      await tester.tap(find.byKey(const Key('cxSet_privacy')));
      await settle(tester);
      expect(find.byKey(const Key('cxPrivacyNotReady')), findsOneWidget);
      expect(tester.widget<CxSwitch>(find.byKey(const Key('cxPrivSwitch_typing'))).onChanged, isNull);
      api.ready = true;
      Navigator.of(tester.element(find.byKey(const Key('cxPrivacy')))).pop();
      await settle(tester, frames: 12);
      await tester.tap(find.byKey(const Key('cxSet_privacy')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('cxPrivSwitch_typing')));
      await settle(tester);
      expect(api.calls, contains('updateCompanyPrivacy:typingIndicator'));
    });

    testWidgets('cuộc gọi (theo máy), dung lượng (máy chủ + bộ nhớ đệm), ngôn ngữ, thoả thuận, phương thức, xoá tài khoản', (tester) async {
      final (api, _, auth) = await openSettings(tester);
      api.storageSummary = const ConnectStorageSummary(sentBytes: 2048, sentCount: 1, receivedBytes: 1048576, receivedCount: 2, items: [
        ConnectStorageItem(attachmentId: 'a1', conversationId: 'c', conversationTitle: 'ABC', fileName: 'HoaDon_2210.pdf', sizeBytes: 2048, sent: true),
      ]);
      var cleared = 0;
      CustomerStoragePage.cache = _FakeCache(() => cleared++);
      addTearDown(() => CustomerStoragePage.cache = ConnectLocalCache());

      await tester.tap(find.byKey(const Key('cxSet_calls')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('cxCallSwitch_mic')));
      await settle(tester);
      expect((await SharedPreferences.getInstance()).getStringList(ConnectDevicePrefs.callServiceKey)?.first, '0', reason: 'CallService đọc khoá này khi vào cuộc gọi');
      await tester.tap(find.byKey(const Key('cxCallSwitch_ringtone')));
      await settle(tester);
      expect(ConnectDevicePrefs.ringtone, isFalse);
      await tester.tap(find.byKey(const Key('cxBack')).last);
      await settle(tester, frames: 12);

      await tester.tap(find.byKey(const Key('cxSet_storage')));
      await settle(tester);
      expect(find.text('1 tệp · 2.0 KB'), findsOneWidget);
      expect(find.text('2 tệp · 1.0 MB'), findsOneWidget);
      expect(find.text('HoaDon_2210.pdf'), findsOneWidget);
      await tester.tap(find.byKey(const Key('cxClearCache')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('cxClearCacheConfirm')));
      await settle(tester);
      expect(cleared, 1);
      await tester.tap(find.byKey(const Key('cxBack')).last);
      await settle(tester, frames: 12);

      await tester.tap(find.byKey(const Key('cxSet_language')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('cxLang_en')));
      await settle(tester);
      expect(api.calls, contains('updateProfile'), reason: 'lưu ngôn ngữ vào tài khoản');
      expect(api.profile.language, 'en');
      await tester.tap(find.byKey(const Key('cxLang_vi')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('cxBack')).last);
      await settle(tester, frames: 12);

      await tester.tap(find.byKey(const Key('cxSet_terms')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('cxTermsAccept')));
      await settle(tester);
      expect(api.termsValue.accepted, isTrue);
      await tester.tap(find.byKey(const Key('cxBack')).last);
      await settle(tester, frames: 12);

      await tester.tap(find.byKey(const Key('cxSet_methods')));
      await settle(tester);
      expect(find.text('Số điện thoại + mật khẩu'), findsOneWidget);
      expect(find.text('Đang dùng'), findsWidgets);
      await tester.tap(find.byKey(const Key('cxBack')).last);
      await settle(tester, frames: 12);

      await tester.ensureVisible(find.byKey(const Key('cxSet_delete')));
      await tester.tap(find.byKey(const Key('cxSet_delete')));
      await settle(tester);
      final submit = find.byKey(const Key('cxDeleteSubmit'));
      expect(tester.widget<OutlinedButton>(find.descendant(of: submit, matching: find.byType(OutlinedButton))).onPressed, isNull);
      await tester.enterText(find.byKey(const Key('cxDeleteConfirm')), 'XOÁ');
      await tester.enterText(find.byKey(const Key('cxDeletePassword')), 'MatKhau@123');
      await settle(tester);
      await tester.tap(submit);
      await settle(tester, frames: 10);
      expect(api.calls, contains('deleteAccount'));
      expect(auth.customerWallet, isEmpty, reason: 'xoá xong thì đăng xuất máy này');
    });
  });

  group('lưu ảnh/file tự động (làm ở máy)', () {
    test('bật: lưu ảnh NGƯỜI KHÁC gửi vào thư viện, tệp vào thư mục app; tin của mình / khi tắt thì không', () async {
      await setUpConnectEnv();
      final created = DateTime.utc(2026, 12, 23);
      final page = ConnectMessagePage(participants: const [], messages: [
        ConnectMessage(id: 'm1', conversationId: 'c', senderId: 'staff', body: '', createdAt: created, attachments: const [
          ConnectAttachment(id: 'a1', fileName: 'anh.jpg', contentType: 'image/jpeg', isImage: true),
          ConnectAttachment(id: 'a2', fileName: 'HoaDon.pdf', contentType: 'application/pdf'),
        ]),
        ConnectMessage(id: 'm2', conversationId: 'c', senderId: 'cust-1', body: '', createdAt: created, attachments: const [ConnectAttachment(id: 'a3', fileName: 'cua-toi.jpg', contentType: 'image/jpeg', isImage: true)]),
      ]);
      final repo = _FakeRepo(page);
      var on = false;
      final images = <String>[];
      final files = <String>[];
      final saver = ConnectMediaAutoSave(
        wallet: () => [kTestSession],
        repositoryFor: (_) => repo,
        enabled: () => on,
        download: (url) async => Uint8List.fromList([1, 2, 3]),
        saveImage: (b, n) async => images.add(n),
        saveVideo: (b, n) async => images.add(n),
        saveFile: (b, n) async => files.add(n),
      );
      await saver.handle('demo', const ConnectEvent(ConnectEventKind.message, conversationId: 'c', messageId: 'm1'));
      expect(images, isEmpty, reason: 'tắt thì không tải gì');
      on = true;
      await saver.handle('demo', const ConnectEvent(ConnectEventKind.message, conversationId: 'c', messageId: 'm1'));
      await saver.handle('demo', const ConnectEvent(ConnectEventKind.message, conversationId: 'c', messageId: 'm1'));
      await saver.handle('demo', const ConnectEvent(ConnectEventKind.message, conversationId: 'c', messageId: 'm2'));
      expect(images, ['anh.jpg'], reason: 'một lần, không lưu ảnh của chính mình');
      expect(files, ['HoaDon.pdf']);
      saver.dispose();
    });
  });

  test('ConnectServices mock dùng bản cài đặt giả', () async {
    await setUpConnectEnv();
    expect(ConnectSettingsApis.current, isA<MockConnectSettingsApi>());
    expect(ConnectServices.instance.mockBackend, isNotNull);
  });
}

class _AbcGateway extends _FakeGateway {
  _AbcGateway(super.api);

  @override
  Future<ConnectAccountMe?> me() async => ConnectAccountMe(
    account: api.profile,
    companies: [
      const ConnectAccountCompany(tenantCode: 'demo', tenantName: 'Công ty Demo'),
      ConnectAccountCompany(tenantCode: 'abc', tenantName: 'ABC Logistics', unread: 1, lastMessagePreview: 'Hàng đã về kho', lastMessageAt: DateTime.now()),
    ],
  );
}

class _FakeCache extends ConnectLocalCache {
  _FakeCache(this.onClear);
  final VoidCallback onClear;
  var _size = 4096;

  @override
  Future<int> sizeBytes() async => _size;

  @override
  Future<void> clear() async {
    onClear();
    _size = 0;
  }
}
