import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/app_root.dart';
import 'package:power_quality_analysis/core/network/api_client_helper.dart';
import 'package:power_quality_analysis/core/storage/secure_key_value_store.dart';
import 'package:power_quality_analysis/core/storage/session_vault.dart';
import 'package:power_quality_analysis/features/auth/domain/session_kind.dart';
import 'package:power_quality_analysis/features/auth/presentation/providers/auth_provider.dart';
import 'package:power_quality_analysis/features/chat/presentation/screens/chat_thread_screen.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_links.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/login_choice_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/shell/customer_shell.dart';
import 'package:power_quality_analysis/features/home/presentation/screens/home_screen.dart';
import 'package:power_quality_analysis/features/notifications/data/services/notification_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'connect_test_support.dart';

class RestoringAuth extends AuthProvider {
  RestoringAuth() : super();
  Future<void> restore() => init();
}

void main() {
  connectTestSetUpAll();
  late RecordingHttpOverrides http;
  HttpOverrides? previous;

  setUp(() {
    http = RecordingHttpOverrides();
    previous = HttpOverrides.current;
    HttpOverrides.global = http;
  });
  tearDown(() => HttpOverrides.global = previous);

  testWidgets('(1) phiên khách luôn vào CustomerShell, KHÔNG BAO GIỜ dựng HomeScreen ERP', (tester) async {
    await setUpConnectEnv();
    await setScreen(tester, width: 360);
    final auth = TestAuth();
    await auth.addWalletSession(kTestSession);
    expect(auth.sessionKind, SessionKind.customer);
    expect(auth.isLoggedIn, isFalse, reason: 'cờ đăng nhập ERP phải tắt để mọi cổng ERP tự đóng');

    await tester.pumpWidget(wrapApp(auth: auth, home: rootScreenFor(auth)));
    await settle(tester);

    expect(find.byType(CustomerShell), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Tin nhắn'), findsWidgets);
    expect(find.text('Cuộc gọi'), findsWidgets);
    expect(find.text('Tôi'), findsWidgets);
    expect(rootScreenFor(auth), isA<CustomerShell>());
    await auth.logout();
    expect(rootScreenFor(auth), isA<LoginChoiceScreen>());
    expect(rootScreenFor(auth), isNot(isA<HomeScreen>()));
  });

  testWidgets('(2) không gọi API ERP khi là khách: shell + mọi tab không mở kết nối HTTP nào', (tester) async {
    final backend = await setUpConnectEnv();
    await setScreen(tester, width: 360);
    final auth = TestAuth();
    await auth.addWalletSession(kTestSession);

    await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
    await settle(tester);
    await tester.tap(find.text('Cuộc gọi').last);
    await settle(tester);
    await tester.tap(find.text('Tôi').last);
    await settle(tester);
    await tester.tap(find.text('Tin nhắn').last);
    await settle(tester);

    expect(http.requests, isEmpty, reason: 'phiên khách không được mở kết nối tới ERP: ${http.requests}');
    expect(backend.calls.any((c) => c.startsWith('inbox.')), isFalse, reason: 'khách không gọi Customer Inbox của nhân viên');
    expect(backend.calls.any((c) => c.contains('.staff.')), isFalse);
    expect(ApiClientHelper.blockedForCustomer, isEmpty);
  });

  test('(2b) mọi Dio của ERP (ApiClientHelper) bị chặn từ gốc khi là phiên khách, không ra mạng', () async {
    await setUpConnectEnv();
    final auth = TestAuth();
    await auth.addWalletSession(kTestSession);
    ApiClientHelper.blockedForCustomer.clear();

    final dio = Dio(BaseOptions(baseUrl: 'https://erp.svndts.com'));
    ApiClientHelper.configureDio(dio);
    await expectLater(dio.get('/platform/v1/people'), throwsA(isA<DioException>()));
    expect(ApiClientHelper.blockedForCustomer, ['/platform/v1/people']);
    expect(http.requests, isEmpty);
  });

  test('(2c) NotificationRouter: phiên khách bấm thông báo ERP thì KHÔNG điều hướng; thông báo kênh khách thì được giữ cho vỏ khách', () async {
    await setUpConnectEnv();
    final auth = TestAuth();
    await auth.addWalletSession(kTestSession);
    ConnectLinkInbox.take();
    NotificationRouter.handleAppNotificationTap({'type': 'chat.message', 'conversationId': 'x', 'deepLink': '/modules/finance'});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(ConnectLinkInbox.pending.value, isNull);
    NotificationRouter.handleAppNotificationTap({'type': 'connect.message', 'conversationId': 'conv-group', 'tenantCode': 'demo'});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(ConnectLinkInbox.pending.value?.conversationId, 'conv-group');
    ConnectLinkInbox.take();
  });

  test('(B) ví phiên lưu ở kho an toàn, khôi phục khi mở lại; đăng xuất xoá SẠCH mọi thẻ và gọi máy chủ + gỡ push', () async {
    final store = InMemorySecureKeyValueStore();
    final backend = await setUpConnectEnv();
    SessionVault.resetForTest(store);

    final auth = TestAuth();
    expect(await auth.addWalletSession(kTestSession), isTrue);
    expect(await auth.addWalletSession(kTestSessionAbc, activate: false), isTrue);
    expect(store.data.containsKey('connect_customer_wallet'), isTrue);
    expect((await SharedPreferences.getInstance()).getString(AuthProvider.kConnectLastTenantKey), 'demo');

    final reopened = RestoringAuth();
    await reopened.restore();
    expect(reopened.isCustomerSession, isTrue);
    expect(reopened.customerWallet.map((s) => s.tenantCode), ['demo', 'abc']);
    expect(reopened.customerSession!.tenantCode, 'demo');
    expect(reopened.isLoggedIn, isFalse);
    expect(reopened.permissions, isEmpty);
    expect(reopened.roles, isEmpty);

    await auth.logout();
    expect(auth.isCustomerSession, isFalse);
    expect(auth.customerWallet, isEmpty);
    expect(store.data.containsKey('connect_customer_wallet'), isFalse, reason: 'mọi thẻ phải bị xoá khỏi kho an toàn');
    expect(backend.calls.where((c) => c == 'auth.leave').length, 2, reason: 'thu hồi thẻ của cả hai doanh nghiệp');
    expect(backend.calls, contains('push.unregister'));
  });

  test('(B2) một máy một phiên: đang là khách thì không đăng nhập nhân viên; đang là nhân viên thì không thêm thẻ khách', () async {
    await setUpConnectEnv();
    final auth = TestAuth();
    await auth.addWalletSession(kTestSession);
    expect(await auth.login(email: 'a@demo.vn', password: 'x'), isFalse);

    final staff = TestAuth(staff: true);
    expect(await staff.addWalletSession(kTestSession), isFalse);
    expect(staff.isCustomerSession, isFalse);
  });

  test('(4) AuthProvider.init chuyển cookie phiên từ SharedPreferences sang kho an toàn, xoá bản cũ và mật khẩu đã lưu; không đăng xuất', () async {
    final store = InMemorySecureKeyValueStore();
    SharedPreferences.setMockInitialValues({
      'is_logged_in': true,
      'session_cookies': 'ep_access=abc; ep_refresh=r; ep_csrf=c',
      'saved_login_email': 'a@demo.vn',
      'saved_login_password': 'mat-khau-cu',
      'saved_login_portal': 'tenant',
      'user_id': 'u1',
    });
    SessionVault.resetForTest(store);

    final auth = AuthProvider();
    await auth.init();

    expect(auth.isLoggedIn, isTrue, reason: 'người dùng đang đăng nhập không bị đăng xuất khi migrate');
    expect(auth.cookies, 'ep_access=abc; ep_refresh=r; ep_csrf=c');
    expect(store.data['session_cookies'], 'ep_access=abc; ep_refresh=r; ep_csrf=c');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('session_cookies'), isFalse);
    expect(prefs.containsKey('saved_login_password'), isFalse);
    expect(prefs.containsKey('saved_login_portal'), isFalse);
    expect(prefs.getString('saved_login_email'), 'a@demo.vn');
  });

  testWidgets('(multi) nhiều doanh nghiệp chung MỘT danh sách tin nhắn (tên doanh nghiệp, số chưa đọc); mở chat mỗi doanh nghiệp KHÔNG lẫn dữ liệu', (tester) async {
    final backend = await setUpConnectEnv();
    await setScreen(tester, width: 360, height: 900);
    final auth = TestAuth();
    await auth.addWalletSession(kTestSession, activate: false);
    await auth.addWalletSession(kTestSessionAbc, activate: false);

    await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
    await settle(tester);
    // Không phải chọn doanh nghiệp: mọi hội thoại nằm chung danh sách.
    expect(find.byKey(const Key('customerThreads')), findsOneWidget);
    expect(find.text('Công ty Demo'), findsOneWidget, reason: 'chat 1-1 hiện tên doanh nghiệp');
    expect(find.text('ABC Logistics'), findsOneWidget);
    expect(find.text('Nhóm dự án ABC'), findsOneWidget, reason: 'nhóm hiện tên nhóm');
    expect(find.text('2'), findsWidgets, reason: 'ABC có 2 tin chưa đọc');
    expect(find.byKey(const Key('workspaceSwitcher')), findsNothing, reason: 'không còn bộ chuyển doanh nghiệp');

    await tester.tap(find.text('ABC Logistics'));
    await settle(tester, frames: 10);
    expect(auth.customerSession!.tenantCode, 'abc');
    expect(find.byType(ChatThreadScreen), findsOneWidget);
    expect(find.text('Hàng của chị đã về kho ABC.'), findsWidgets);
    expect(find.text('Chào anh, em cần báo giá lô hàng mới.'), findsNothing, reason: 'tin của Demo không lẫn sang ABC');
    Navigator.of(tester.element(find.byType(ChatThreadScreen))).pop();
    await settle(tester);

    await tester.tap(find.text('Công ty Demo'));
    await settle(tester, frames: 10);
    expect(auth.customerSession!.tenantCode, 'demo');
    expect(find.text('Chào anh, em cần báo giá lô hàng mới.'), findsWidgets);
    expect(find.text('Hàng của chị đã về kho ABC.'), findsNothing, reason: 'tin của ABC không lẫn sang Demo');
    expect(find.textContaining('đang hoạt động'), findsOneWidget, reason: 'đầu khung chat: nhân viên đang hoạt động');
    expect(http.requests, isEmpty);
    expect(backend.calls.any((c) => c.contains('.staff.')), isFalse);
  });

  testWidgets('(push) push mang doanh nghiệp: bấm thông báo của ABC khi đang ở Demo thì chuyển sang ABC và mở đúng hội thoại', (tester) async {
    await setUpConnectEnv();
    await setScreen(tester, width: 360, height: 900);
    final auth = TestAuth();
    await auth.addWalletSession(kTestSession);
    await auth.addWalletSession(kTestSessionAbc, activate: false);
    await auth.setActiveWorkspace('demo');
    await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
    await settle(tester);
    expect(find.text('Nhóm dự án ABC'), findsWidgets);

    NotificationRouter.handleAppNotificationTap({'type': 'connect.message', 'conversationId': 'conv-abc-1', 'tenantCode': 'abc'});
    await settle(tester, frames: 12);

    expect(auth.customerSession!.tenantCode, 'abc');
    expect(find.byType(ChatThreadScreen), findsOneWidget, reason: 'mở đúng hội thoại của doanh nghiệp ABC');
    expect(find.text('Hàng của chị đã về kho ABC.'), findsWidgets);
    expect(find.text('Nhóm dự án ABC'), findsNothing);
  });
}
