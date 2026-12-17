import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/features/connect/data/connect_services.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/customer_entry_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/customer_login_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/device_login_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/invite_start_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/login_choice_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_customers_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_inbox_detail_sheet.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_inbox_view.dart';
import 'package:power_quality_analysis/features/connect/presentation/shell/customer_shell.dart';

import 'connect_test_support.dart';

const _widths = [320.0, 360.0, 390.0, 412.0, 600.0, 768.0];

void main() {
  connectTestSetUpAll();

  Future<void> check(WidgetTester tester, String label) async {
    final e = tester.takeException();
    expect(e, isNull, reason: 'tràn/ngoại lệ ở $label: $e');
  }

  for (final w in _widths) {
    for (final keyboard in [0.0, 300.0]) {
      final tag = '${w.toInt()}px${keyboard > 0 ? ' + bàn phím' : ''}';

      testWidgets('không tràn ở $tag: màn chọn lối, màn vào, link mời, đăng nhập bằng số (2 bước), QR thiết bị', (tester) async {
        await setUpConnectEnv();
        await setScreen(tester, width: w, height: 760, keyboard: keyboard);

        await tester.pumpWidget(wrapApp(auth: TestAuth(), home: const LoginChoiceScreen()));
        await settle(tester);
        await check(tester, 'LoginChoice $tag');

        await tester.pumpWidget(wrapApp(auth: TestAuth(), home: const CustomerEntryScreen()));
        await settle(tester);
        await check(tester, 'Entry $tag');

        await tester.pumpWidget(wrapApp(auth: TestAuth(), home: const InviteStartScreen(tenantCode: 'demo', inviteCode: 'KH-ANH')));
        await settle(tester);
        await check(tester, 'InviteStart $tag');

        await tester.pumpWidget(wrapApp(auth: TestAuth(), home: const CustomerLoginScreen()));
        await settle(tester);
        await check(tester, 'Phone $tag');
        await tester.enterText(find.byKey(const Key('phoneField')), '0901234567');
        await tester.tap(find.byKey(const Key('phoneNext')));
        await settle(tester);
        expect(find.byKey(const Key('otpField')), findsOneWidget);
        await check(tester, 'Otp $tag');
        // Ô OTP: 6 ô, mỗi ô cao >= 48 và nằm trọn trong màn.
        for (var i = 0; i < 6; i++) {
          final r = tester.getRect(find.byKey(ValueKey('otpBox$i')));
          expect(r.height, greaterThanOrEqualTo(48));
          expect(r.left, greaterThanOrEqualTo(0));
          expect(r.right, lessThanOrEqualTo(w));
        }
        await tester.enterText(find.byKey(const Key('otpField')), '000000');
        await settle(tester);
        await check(tester, 'OtpError $tag');

        await tester.pumpWidget(wrapApp(auth: TestAuth(), home: const DeviceLoginScreen(deviceName: 'Máy mới')));
        await settle(tester);
        expect(find.byKey(const Key('deviceQr')), findsOneWidget);
        await check(tester, 'DeviceLogin $tag');
      });

      testWidgets('không tràn ở $tag: vỏ khách (Tin nhắn chung, Cuộc gọi, Tôi), khung chat khách, Mời khách + màn QR, tab Khách hàng', (tester) async {
        await setUpConnectEnv();
        await setScreen(tester, width: w, height: 760, keyboard: keyboard);
        final auth = TestAuth();
        await auth.addWalletSession(kTestSession, activate: false);
        await auth.addWalletSession(kTestSessionAbc, activate: false);

        await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
        await settle(tester);
        await check(tester, 'Messages $tag');
        for (final tab in ['Cuộc gọi', 'Tôi', 'Tin nhắn']) {
          await tester.tap(find.text(tab).last);
          await settle(tester);
          await check(tester, '$tab $tag');
        }
        await tester.tap(find.text('Công ty Demo'));
        await settle(tester, frames: 10);
        await check(tester, 'CustomerChat $tag');

        final backend = ConnectServices.instance.mockBackend!;
        backend.orgInviteEnabled = true;
        final staff = TestAuth(staff: true, grants: {'connect.inbox.view', 'connect.inbox.manage', 'connect.invite.manage'});
        await tester.pumpWidget(wrapApp(auth: staff, home: const Scaffold(body: ConnectInboxView())));
        await settle(tester);
        await check(tester, 'StaffInbox $tag');
        await tester.tap(find.byKey(const Key('inboxInvite')));
        await settle(tester);
        await tester.enterText(find.byKey(const Key('inviteName')), 'Nguyễn Văn Khách Hàng Rất Dài Tên');
        await tester.enterText(find.byKey(const Key('invitePhone')), '0912345678');
        await check(tester, 'InviteSheet $tag');
        await tester.tap(find.byKey(const Key('inviteCreate')));
        await settle(tester, frames: 10);
        expect(find.byKey(const Key('inviteQr')), findsOneWidget);
        await check(tester, 'InviteQr $tag');
      });
    }
  }

  for (final w in _widths) {
    for (final keyboard in [0.0, 300.0]) {
      testWidgets('không tràn ở ${w.toInt()}px${keyboard > 0 ? ' + bàn phím' : ''}: danh bạ khách, tạo khách, chi tiết hộp thư với nút một chạm', (tester) async {
        await setUpConnectEnv();
        await setScreen(tester, width: w, height: 760, keyboard: keyboard);
        final sv = ConnectServices.instance;
        final staff = TestAuth(staff: true, grants: {'connect.inbox.view', 'connect.inbox.manage', 'connect.invite.manage'});
        await tester.pumpWidget(wrapApp(auth: staff, home: ConnectCustomersScreen(directory: sv.directory, inbox: sv.inbox, chat: sv.staffChat, onOpenConversation: (_) async {}, tenantName: 'Công ty Demo Rất Dài Tên')));
        await settle(tester);
        await check(tester, 'Customers');
        await tester.tap(find.byKey(const Key('addCustomer')));
        await settle(tester);
        await tester.enterText(find.byKey(const Key('newName')), 'Nguyễn Văn Khách Hàng Rất Dài Tên');
        await check(tester, 'CreateSheet');
        await tester.tap(find.byKey(const Key('newCreate')));
        await settle(tester);
        expect(find.byKey(const Key('newQr')), findsOneWidget);
        await check(tester, 'CreatedQr');

        for (final conv in ['conv-direct', 'conv-group']) {
          final item = (await sv.inbox.listConversations()).firstWhere((i) => i.conversation.id == conv);
          await tester.pumpWidget(wrapApp(auth: staff, home: Scaffold(body: ConnectInboxDetail(item: item, inbox: sv.inbox, canManage: true, directory: sv.directory))));
          await settle(tester);
          await check(tester, 'Detail $conv');
        }
      });
    }
  }

  for (final scale in [1.3, 1.6]) {
    testWidgets('chữ to ${scale}x vẫn không tràn ở 320px: màn khách, vỏ khách, tab Khách hàng, Mời khách', (tester) async {
      await setUpConnectEnv();
      await setScreen(tester, width: 320, height: 760);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      for (final home in <Widget>[const LoginChoiceScreen(), const CustomerEntryScreen(), const InviteStartScreen(tenantCode: 'demo', inviteCode: 'KH-ANH'), const CustomerLoginScreen()]) {
        await tester.pumpWidget(wrapApp(auth: TestAuth(), home: home));
        await settle(tester);
        await check(tester, '${home.runtimeType} ${scale}x');
      }
      final auth = TestAuth();
      await auth.addWalletSession(kTestSession);
      await auth.addWalletSession(kTestSessionAbc, activate: false);
      await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
      await settle(tester);
      await check(tester, 'Shell ${scale}x');
      for (final tab in ['Cuộc gọi', 'Tôi']) {
        await tester.tap(find.text(tab).last);
        await settle(tester);
        await check(tester, '$tab ${scale}x');
      }
      final staff = TestAuth(staff: true, grants: {'connect.inbox.view', 'connect.inbox.manage', 'connect.invite.manage'});
      await tester.pumpWidget(wrapApp(auth: staff, home: const Scaffold(body: ConnectInboxView())));
      await settle(tester);
      await check(tester, 'StaffInbox ${scale}x');
      await tester.tap(find.byKey(const Key('inboxInvite')));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('inviteName')), 'Chị Lan');
      await tester.tap(find.byKey(const Key('inviteCreate')));
      await settle(tester, frames: 10);
      await check(tester, 'InviteQr ${scale}x');
    });
  }
}
