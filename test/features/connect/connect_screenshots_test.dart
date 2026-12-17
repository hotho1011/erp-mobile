// Ảnh chụp màn SVN Connect (khách + nhân viên) ở 320 / 390 / 768 px, sáng và tối. Mặc định BỎ QUA (ảnh phụ thuộc font máy);
// chạy khi cần duyệt giao diện:
//   flutter test test/features/connect/connect_screenshots_test.dart --dart-define=CONNECT_SCREENSHOTS=true --update-goldens
// Ảnh ra ở test/features/connect/screenshots/ (không commit).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/core/i18n/app_i18n.dart';
import 'package:power_quality_analysis/features/auth/presentation/providers/auth_provider.dart';
import 'package:power_quality_analysis/features/call/presentation/call_service.dart';
import 'package:power_quality_analysis/features/chat/presentation/providers/chat_provider.dart';
import 'package:power_quality_analysis/features/connect/call/connect_call_log.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/customer_entry_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/invite_start_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/login_choice_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_inbox_view.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_invite_sheet.dart';
import 'package:power_quality_analysis/features/connect/presentation/shell/customer_shell.dart';
import 'package:provider/provider.dart';

import 'connect_test_support.dart';

const bool _enabled = bool.fromEnvironment('CONNECT_SCREENSHOTS');

Future<void> _loadFonts() async {
  Future<ByteData> file(String path) async => ByteData.sublistView(await File(path).readAsBytes());
  final vn = FontLoader('BeVietnamPro');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    vn.addFont(file('assets/fonts/BeVietnamPro-$w.ttf'));
  }
  await vn.load();
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '/home/tho/flutter-3.41';
  final icons = FontLoader('MaterialIcons')..addFont(file('$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

Widget _app({required AuthProvider auth, required Widget home, required bool dark}) => MultiProvider(
  key: UniqueKey(),
  providers: [
    ChangeNotifierProvider<AuthProvider>.value(value: auth),
    ChangeNotifierProvider<ChatProvider>.value(value: FakeChatProvider()),
    ChangeNotifierProvider<AppI18n>.value(value: AppI18n.instance),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(useMaterial3: true, fontFamily: 'BeVietnamPro', colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0D9488), brightness: dark ? Brightness.dark : Brightness.light)),
    home: home,
  ),
);

void main() {
  connectTestSetUpAll();
  setUpAll(() async {
    if (_enabled) await _loadFonts();
  });

  for (final w in [320.0, 390.0, 768.0]) {
    for (final dark in [false, true]) {
      final tag = '${w.toInt()}${dark ? '_dark' : ''}';
      testWidgets('ảnh màn $tag', (tester) async {
        await setUpConnectEnv();
        // Ảnh giống máy thật: đổ bóng mờ (test mặc định vẽ bóng thành viền đặc).
        debugDisableShadows = false;
        // Máy chủ bật gọi (`calls/config.enabled`): nút gọi hiện như thực tế.
        final calls = attachFakeCalls(me: 'cust-1');
        final h = w >= 768 ? 1024.0 : 760.0;
        await setScreen(tester, width: w, height: h);
        Future<void> shot(String name) async {
          await settle(tester, frames: 10);
          await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('screenshots/${name}_$tag.png'));
        }

        // KHÁCH 1: chọn lối.
        await tester.pumpWidget(_app(auth: TestAuth(), home: const LoginChoiceScreen(), dark: dark));
        await shot('k1_chon_loi');
        // KHÁCH 2: quét QR / dán link.
        await tester.pumpWidget(_app(auth: TestAuth(), home: const CustomerEntryScreen(), dark: dark));
        await shot('k2_quet_qr');
        // KHÁCH 3: Trò chuyện với doanh nghiệp.
        await tester.pumpWidget(_app(auth: TestAuth(), home: const InviteStartScreen(tenantCode: 'demo', inviteCode: 'KH-ANH'), dark: dark));
        await shot('k3_bat_dau');
        // KHÁCH 4: Tin nhắn chung mọi doanh nghiệp.
        final auth = TestAuth();
        await auth.addWalletSession(kTestSession);
        await auth.addWalletSession(kTestSessionAbc, activate: false);
        await tester.pumpWidget(_app(auth: auth, home: const CustomerShell(), dark: dark));
        await shot('k4_tin_nhan');
        // KHÁCH: Cuộc gọi, Tôi.
        await ConnectCallLog.instance.add(ConnectCallLogEntry(callId: 'c1', tenantCode: 'demo', conversationId: 'conv-direct', name: 'Nguyễn Văn An', businessName: 'Công ty Demo', video: false, outgoing: false, answered: false, at: DateTime.now()));
        await ConnectCallLog.instance.add(ConnectCallLogEntry(callId: 'c2', tenantCode: 'demo', conversationId: 'conv-direct', name: 'Nguyễn Văn An', businessName: 'Công ty Demo', video: true, outgoing: true, answered: true, at: DateTime.now(), durationSeconds: 312));
        await tester.tap(find.text('Cuộc gọi').last);
        await shot('k6_cuoc_goi');
        await tester.tap(find.text('Tôi').last);
        await shot('k7_toi');
        await tester.tap(find.text('Tin nhắn').last);
        await settle(tester);
        // KHÁCH 5: chat với nhân viên.
        await tester.tap(find.text('Công ty Demo'));
        await shot('k5_chat');

        // NHÂN VIÊN A: tab Khách hàng (phiên cuộc gọi của nhân viên).
        CallService.instance.debugUseController(calls, customer: false);
        final staff = TestAuth(staff: true, grants: {'connect.inbox.view', 'connect.inbox.manage', 'connect.invite.manage'});
        await tester.pumpWidget(_app(auth: staff, home: const Scaffold(body: ConnectInboxView()), dark: dark));
        await shot('nA_khach_hang');
        await tester.tap(find.byKey(const Key('scopeWaiting')));
        await settle(tester);
        await tester.tap(find.byKey(const Key('inbox_conv-group')));
        await shot('nA2_chat_cho_nhan');
        // Chat khách 1-1 của nhân viên: nút gọi + dải trạng thái.
        await tester.pumpWidget(_app(auth: staff, home: const Scaffold(body: ConnectInboxView()), dark: dark));
        await settle(tester);
        await tester.tap(find.byKey(const Key('inbox_conv-direct')));
        await shot('nA3_chat_dang_xu_ly');
        // NHÂN VIÊN B: Mời khách.
        await tester.pumpWidget(_app(auth: staff, home: const Scaffold(body: ConnectInboxView()), dark: dark));
        await settle(tester);
        await tester.tap(find.byKey(const Key('inboxInvite')));
        await settle(tester);
        await tester.enterText(find.byKey(const Key('inviteName')), 'Anh Trần Hùng');
        await shot('nB_moi_khach');
        await tester.tap(find.byKey(const Key('inviteCreate')));
        await settle(tester);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        FocusManager.instance.primaryFocus?.unfocus();
        await shot('nC_qr');
        expect(find.byType(ConnectInviteQrScreen), findsOneWidget);
        debugDisableShadows = true; // trả lại trước khi test kiểm biến vẽ
      }, skip: !_enabled);
    }
  }
}
