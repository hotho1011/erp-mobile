import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/features/chat/presentation/screens/chat_thread_screen.dart';
import 'package:power_quality_analysis/features/connect/data/connect_services.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_models.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/connect_qr_scanner.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/customer_entry_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/customer_login_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/device_login_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/invite_start_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/shell/connect_device_approval.dart';
import 'package:power_quality_analysis/features/connect/presentation/shell/customer_shell.dart';

import 'connect_test_support.dart';

void main() {
  connectTestSetUpAll();
  tearDown(() => ConnectScanners.scanner = const PasteConnectQrScanner());

  testWidgets('link mời: tên điền sẵn -> "Bắt đầu" -> vào chat ngay, KHÔNG OTP; link cá nhân dùng một lần, link chung dùng lại', (tester) async {
    final backend = await setUpConnectEnv();
    await setScreen(tester, width: 360, height: 800);
    final auth = TestAuth();
    await tester.pumpWidget(wrapApp(auth: auth, home: const InviteStartScreen(tenantCode: 'demo', inviteCode: 'KH-ANH')));
    await settle(tester);

    expect(find.byKey(const Key('inviteTenantName')), findsOneWidget);
    expect(find.text('Trò chuyện với Công ty Demo'), findsOneWidget);
    expect(find.text('Nguyễn Văn An · Phòng Kinh doanh'), findsOneWidget, reason: 'tên nhân viên mời');
    expect(tester.widget<TextField>(find.byKey(const Key('inviteNameField'))).controller!.text, 'Anh Khách');

    await tester.tap(find.byKey(const Key('inviteStart')));
    await settle(tester, frames: 12);
    expect(find.byType(CustomerShell, skipOffstage: false), findsOneWidget);
    expect(find.byType(ChatThreadScreen), findsOneWidget, reason: 'Bắt đầu là vào thẳng cuộc trò chuyện');
    expect(find.text('Nguyễn Văn An'), findsWidgets, reason: 'đầu khung chat là tên nhân viên');
    expect(auth.isCustomerSession, isTrue);
    expect(auth.customerSession!.tenantCode, 'demo');
    expect(backend.calls.where((c) => c.contains('Otp') || c.contains('Login') || c.contains('Verify')), isEmpty, reason: 'không có bước OTP');

    // Dùng lại link cá nhân đã dùng: lỗi chung (chống dò), không có thẻ mới.
    final auth2 = TestAuth();
    await tester.pumpWidget(wrapApp(auth: auth2, home: const InviteStartScreen(tenantCode: 'demo', inviteCode: 'KH-ANH')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('inviteStart')));
    await settle(tester);
    expect(find.byKey(const Key('inviteFailed')), findsOneWidget);
    expect(auth2.isCustomerSession, isFalse);

    // Link chung của doanh nghiệp: tự gõ tên, dùng được nhiều lần.
    for (var i = 0; i < 2; i++) {
      final a = TestAuth();
      await tester.pumpWidget(wrapApp(auth: a, home: const InviteStartScreen(tenantCode: 'demo', inviteCode: 'ORG1')));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('inviteNameField')), 'Khách $i');
      await tester.pump();
      await tester.tap(find.byKey(const Key('inviteStart')));
      await settle(tester);
      expect(a.isCustomerSession, isTrue);
    }
  });

  testWidgets('link mời sai/hết hạn: một thông báo chung', (tester) async {
    await setUpConnectEnv();
    await setScreen(tester, width: 360);
    await tester.pumpWidget(wrapApp(auth: TestAuth(), home: const InviteStartScreen(tenantCode: 'khong-co', inviteCode: 'x')));
    await settle(tester);
    expect(find.byKey(const Key('inviteInvalid')), findsOneWidget);
    expect(find.byKey(const Key('inviteStart')), findsNothing);
  });

  testWidgets('màn vào khi không có link: quét/dán link mời, QR từ thiết bị khác; đăng nhập bằng số chỉ hiện khi OA đã cấu hình', (tester) async {
    final backend = await setUpConnectEnv();
    await setScreen(tester, width: 360);
    backend.verificationAvailable = false;
    await tester.pumpWidget(wrapApp(auth: TestAuth(), home: const CustomerEntryScreen()));
    await settle(tester);
    expect(find.byKey(const Key('entryScan')), findsOneWidget);
    expect(find.byKey(const Key('entryDevice')), findsOneWidget);
    expect(find.byKey(const Key('entryPhone')), findsNothing, reason: 'OA chưa cấu hình thì ẩn');
    expect(find.textContaining('mail'), findsNothing, reason: 'không có kênh email');

    expect(find.byKey(const Key('fakeCamera')), findsOneWidget, reason: 'camera quét ngay trên màn');
    expect(tester.widget<FilledButton>(find.byKey(const Key('entryContinue'))).onPressed, isNull, reason: 'chưa có link thì chưa Tiếp tục');

    // Quét được mã không phải link mời.
    fakeCameraScan!('xin-chao');
    await settle(tester);
    expect(find.byKey(const Key('entryError')), findsOneWidget);

    // Dán link sai rồi Tiếp tục.
    await tester.enterText(find.byKey(const Key('entryLink')), 'https://vi.wikipedia.org');
    await tester.pump();
    await tester.tap(find.byKey(const Key('entryContinue')));
    await settle(tester);
    expect(find.byKey(const Key('entryError')), findsOneWidget);

    // Quét đúng -> màn bắt đầu của đúng doanh nghiệp.
    fakeCameraScan!('https://connect.svndts.com/abc/moi/ABC-1');
    await settle(tester);
    expect(find.byType(InviteStartScreen), findsOneWidget);
    expect(find.text('Trò chuyện với ABC Logistics'), findsOneWidget);
    expect(connectLinkFromScan('abc ABC-1')?.inviteCode, 'ABC-1', reason: 'cũng nhận "mã-dn mã-mời" gõ tay');

    backend.verificationAvailable = true;
    await tester.pumpWidget(wrapApp(auth: TestAuth(), home: const CustomerEntryScreen()));
    await settle(tester);
    expect(find.byKey(const Key('entryPhone')), findsOneWidget);
  });

  testWidgets('đăng nhập thiết bị mới bằng QR: máy mới hiện QR + mã, máy cũ duyệt, máy mới nhận thẻ và vào vỏ khách', (tester) async {
    final backend = await setUpConnectEnv();
    await setScreen(tester, width: 360, height: 900);
    final newAuth = TestAuth();
    await tester.pumpWidget(wrapApp(auth: newAuth, home: const DeviceLoginScreen(pollInterval: Duration(milliseconds: 200), deviceName: 'Máy mới')));
    await settle(tester);
    expect(find.byKey(const Key('deviceQr')), findsOneWidget);
    final code = tester.widget<SelectableText>(find.byKey(const Key('deviceCode'))).data!;

    // Máy cũ (có ví hai doanh nghiệp) xem trước rồi duyệt bằng giao diện thật.
    final oldAuth = TestAuth();
    await oldAuth.addWalletSession(kTestSession);
    await oldAuth.addWalletSession(kTestSessionAbc, activate: false);
    await tester.pumpWidget(wrapApp(
      auth: oldAuth,
      home: Builder(builder: (ctx) => Scaffold(body: TextButton(key: const Key('go'), onPressed: () => approveDeviceLogin(ctx, oldAuth, code), child: const Text('go')))),
    ));
    await tester.tap(find.byKey(const Key('go')));
    await settle(tester);
    expect(find.byKey(const Key('approveDeviceName')), findsOneWidget, reason: 'hiện TÊN thiết bị mới để khách xác nhận');
    expect(find.text('203.0.113.x'), findsOneWidget, reason: 'địa chỉ đã che');
    // Chưa gõ mã: không duyệt được; gõ SAI mã cũng không; không tự điền từ link/QR.
    expect(tester.widget<TextField>(find.byKey(const Key('deviceCodeInput'))).controller!.text, isEmpty);
    expect(tester.widget<TextButton>(find.byKey(const Key('deviceApprove'))).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('deviceCodeInput')), 'SAIMA123');
    await tester.pump();
    expect(tester.widget<TextButton>(find.byKey(const Key('deviceApprove'))).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('deviceCodeInput')), code.toLowerCase());
    await tester.pump();
    await tester.tap(find.byKey(const Key('deviceApprove')));
    await settle(tester);
    expect(backend.deviceRequests.values.single.state, ConnectDeviceLoginState.approved);

    // Máy mới nhận được thẻ.
    await tester.pumpWidget(wrapApp(auth: newAuth, home: const DeviceLoginScreen(pollInterval: Duration(milliseconds: 200), deviceName: 'Máy mới')));
    await settle(tester);
    // Màn mới tạo yêu cầu khác: duyệt yêu cầu mới bằng repository rồi chờ poll.
    await ConnectServices.instance.auth.answerDeviceLogin(kTestSession, backend.deviceRequests.values.last.code, approve: true);
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    expect(newAuth.customerWallet.map((s) => s.tenantCode).toSet(), {'demo'}, reason: 'máy mới nhận thẻ của đúng doanh nghiệp đã duyệt');
    expect(find.byType(CustomerShell), findsOneWidget);
  });

  testWidgets('máy cũ từ chối thì máy mới báo bị từ chối', (tester) async {
    final backend = await setUpConnectEnv();
    await setScreen(tester, width: 360, height: 900);
    final newAuth = TestAuth();
    await tester.pumpWidget(wrapApp(auth: newAuth, home: const DeviceLoginScreen(pollInterval: Duration(milliseconds: 200), deviceName: 'Máy mới')));
    await settle(tester);
    await ConnectServices.instance.auth.answerDeviceLogin(kTestSession, backend.deviceRequests.values.single.code, approve: false);
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    expect(find.byKey(const Key('deviceDenied')), findsOneWidget);
    expect(newAuth.isCustomerSession, isFalse);
  });

  testWidgets('đăng nhập bằng số: số sai -> lỗi chung; OTP sai -> lỗi chung; đúng -> gom doanh nghiệp; "Dán mã" chỉ đọc clipboard khi bấm', (tester) async {
    final backend = await setUpConnectEnv();
    await setScreen(tester, width: 360, height: 900);
    var clipboardReads = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        clipboardReads++;
        return <String, dynamic>{'text': 'Mã Zalo của bạn là 123456, đừng chia sẻ'};
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    final auth = TestAuth();
    await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerLoginScreen()));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('phoneField')), 'abc');
    await tester.tap(find.byKey(const Key('phoneNext')));
    await settle(tester);
    expect(find.byKey(const Key('loginError')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('phoneField')), '0901 234 567');
    await tester.tap(find.byKey(const Key('phoneNext')));
    await settle(tester);
    expect(find.byKey(const Key('otpField')), findsOneWidget);
    expect(find.textContaining('09******67'), findsOneWidget, reason: 'số được che');
    expect(clipboardReads, 0, reason: 'không đọc clipboard tự động');

    await tester.enterText(find.byKey(const Key('otpField')), '000000');
    await settle(tester);
    expect(find.byKey(const Key('loginError')), findsOneWidget);
    expect(find.text('Mã không đúng hoặc đã hết hạn. Vui lòng thử lại.'), findsOneWidget);

    // Đếm ngược gửi lại.
    expect(find.textContaining('Gửi lại sau'), findsOneWidget);
    await tester.pump(const Duration(seconds: 46));
    expect(find.text('Gửi lại mã'), findsOneWidget);

    await tester.tap(find.byKey(const Key('otpPaste')));
    await settle(tester, frames: 10);
    expect(clipboardReads, 1, reason: 'chỉ đọc khi khách bấm Dán mã');
    expect(find.byType(CustomerShell), findsOneWidget);
    expect(auth.customerWallet.map((s) => s.tenantCode).toSet(), {'demo', 'abc'});
    expect(find.byKey(const Key('customerThreads')), findsOneWidget, reason: 'hai doanh nghiệp chung MỘT danh sách tin nhắn');
    expect(backend.calls, contains('auth.confirmLogin'));
  });

  testWidgets('tài khoản: xác minh số là TUỲ CHỌN (ẩn khi OA chưa cấu hình); kênh Zalo cần số đã xác minh; thiết bị thu hồi từ xa', (tester) async {
    final backend = await setUpConnectEnv();
    await setScreen(tester, width: 360, height: 1100);
    backend.verificationAvailable = false;
    final auth = TestAuth();
    await auth.addWalletSession(kTestSession);
    await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
    await settle(tester);
    await tester.tap(find.text('Tôi').last);
    await settle(tester);
    expect(find.byKey(const Key('verifyPhoneButton')), findsNothing);
    expect(find.text('Máy này · thiết bị này'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('revoke_dev-2')));
    await tester.tap(find.byKey(const Key('revoke_dev-2')));
    await settle(tester);
    expect(find.byKey(const Key('revoke_dev-2')), findsNothing);
    expect(backend.devices.any((d) => d.id == 'dev-2'), isFalse);
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('notifyZalo'))).onChanged, isNull, reason: 'chưa xác minh số thì không bật Zalo');
  });
}

