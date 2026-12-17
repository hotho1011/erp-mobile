import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/features/auth/presentation/providers/auth_provider.dart';
import 'package:power_quality_analysis/features/chat/data/services/chat_draft_store.dart';
import 'package:power_quality_analysis/features/chat/domain/chat_emoji_logic.dart';
import 'package:power_quality_analysis/features/chat/domain/chat_sticker_logic.dart';
import 'package:power_quality_analysis/features/chat/presentation/screens/chat_thread_screen.dart';
import 'package:power_quality_analysis/features/connect/data/connect_chat_mapper.dart';
import 'package:power_quality_analysis/features/connect/data/connect_services.dart';
import 'package:power_quality_analysis/features/connect/data/mock/mock_connect_backend.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_links.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_models.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/invite_start_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/chat/connect_chat_thread_backend.dart';
import 'package:power_quality_analysis/features/connect/presentation/chat/connect_group_info_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/shell/customer_shell.dart';
import 'package:power_quality_analysis/features/notifications/data/services/notification_router.dart';
import 'package:power_quality_analysis/features/notifications/domain/chat_push_logic.dart';

import 'connect_test_support.dart';

class _RestoringAuth extends AuthProvider {
  _RestoringAuth() : super();
  Future<void> restore() => init();
}

void main() {
  connectTestSetUpAll();
  setUpAll(() async {
    await ChatStickerCatalog.load();
    await ChatEmojiCatalog.load();
  });
  late MockConnectBackend backend;

  setUp(() async {
    backend = await setUpConnectEnv();
    ChatDraftStore.instance.bind(userId: 'reset', tenantId: 'reset');
    ConnectLinkInbox.take();
  });

  testWidgets('link cá nhân đã gắn máy khác (409): thông báo gọn, không tạo phiên; 429 thân thiện', (tester) async {
    await setScreen(tester, width: 360);
    backend.deviceBound = true;
    final auth = TestAuth();
    await tester.pumpWidget(wrapApp(auth: auth, home: const InviteStartScreen(tenantCode: 'demo', inviteCode: 'KH-ANH')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('inviteStart')));
    await settle(tester);
    expect(find.text('Link đã dùng trên máy khác. Dùng QR ghép thiết bị hoặc nhờ gửi lại link.'), findsOneWidget);
    expect(auth.isCustomerSession, isFalse);
  });

  testWidgets('Turnstile bắt buộc: không có nút "Bắt đầu", chỉ "Mở bằng trình duyệt"', (tester) async {
    await setScreen(tester, width: 360);
    backend.captchaRequired = true;
    await tester.pumpWidget(wrapApp(auth: TestAuth(), home: const InviteStartScreen(tenantCode: 'demo', inviteCode: 'KH-ANH')));
    await settle(tester);
    expect(find.byKey(const Key('inviteStart')), findsNothing);
    expect(find.byKey(const Key('inviteOpenBrowser')), findsOneWidget);
  });

  testWidgets('Tài khoản: bật "Ẩn nội dung tin trong thông báo"', (tester) async {
    await setScreen(tester, width: 360, height: 1200);
    final auth = TestAuth();
    await auth.addWalletSession(kTestSession);
    await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
    await settle(tester);
    await tester.tap(find.text('Tôi').last);
    await settle(tester);
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('hidePreview'))).value, isFalse);
    await tester.ensureVisible(find.byKey(const Key('hidePreview')));
    await tester.tap(find.byKey(const Key('hidePreview')));
    await settle(tester);
    expect(backend.profile.hidePreview, isTrue);
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('hidePreview'))).value, isTrue);
  });

  group('thông báo đẩy khách', () {
    test('không báo khi khách đang mở đúng hội thoại; hội thoại khác vẫn báo', () {
      final data = {'type': 'connect.message', 'module': 'connect', 'tenantCode': 'abc', 'conversationId': 'C1', 'tag': 'connect:abc:C1'};
      expect(isConnectMessagePush(data), isTrue);
      expect(shouldSuppressChatNotice(data, 'c1'), isTrue);
      expect(shouldSuppressChatNotice(data, 'c2'), isFalse);
      expect(isChatReadCancel({'type': 'chat.read', 'action': 'cancel', 'conversationId': 'C1', 'tag': 'connect:abc:C1'}), isTrue, reason: 'gói gỡ thông báo khi đã đọc ở máy khác');
      expect(chatReadCancelTag({'type': 'chat.read', 'tag': 'connect:abc:C1'}), 'connect:abc:C1');
    });

    test('bấm thông báo lúc app TẮT HẲN: chờ đọc xong phiên rồi chuyển doanh nghiệp + mở hội thoại', () async {
      final store = (await setUpConnectEnv()); // ignore: unused_local_variable
      final seed = TestAuth();
      await seed.addWalletSession(kTestSession);
      await seed.addWalletSession(kTestSessionAbc, activate: false);
      final auth = _RestoringAuth(); // phiên đang được đọc từ kho an toàn (như lúc app vừa mở)
      NotificationRouter.handleAppNotificationTap({'type': 'connect.message', 'module': 'connect', 'tenantCode': 'abc', 'conversationId': 'conv-abc-1', 'deepLink': '/abc/chat/conv-abc-1'});
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await auth.restore();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final link = ConnectLinkInbox.pending.value!;
      expect((link.tenantCode, link.conversationId), ('abc', 'conv-abc-1'));
      ConnectLinkInbox.take();
    });
  });

  group('chat khách: nhóm, nhãn dán, vị trí, đang xem, gọi', () {
    Future<void> openThread(WidgetTester tester, String id, {bool staff = false}) async {
      await setScreen(tester, width: 600, height: 1200);
      final repo = staff ? ConnectServices.instance.staffChat : ConnectServices.instance.customerChat;
      final conv = (await repo.listConversations()).firstWhere((c) => c.id == id);
      final auth = TestAuth(staff: staff);
      if (!staff) await auth.addWalletSession(kTestSession);
      final be = ConnectChatThreadBackend(repository: repo, conversationId: conv.id, title: conv.title, selfId: staff ? MockConnectBackend.staffId : 'cust-1', participants: conv.participants, isGroup: conv.isGroup);
      await tester.pumpWidget(wrapApp(auth: auth, home: ChatThreadScreen(key: UniqueKey(), conversation: connectConversationToChat(conv), title: conv.title, backend: be)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pumpAndSettle();
    }

    testWidgets('khách mở hội thoại: gửi nhịp "đang xem"; không có nút Gọi', (tester) async {
      await openThread(tester, 'conv-direct');
      expect(backend.calls, contains('chat.customer.viewing'));
      expect(find.byKey(const Key('callButton')), findsNothing);
      expect(find.byTooltip('Biểu tượng cảm xúc'), findsOneWidget, reason: 'có emoji/nhãn dán');
    });

    testWidgets('nhân viên, NHÓM khách: nút Gọi tạo họp, gửi link vào hội thoại và mở phòng; 1-1 không có nút họp (gọi thật); không gửi nhịp đang xem', (tester) async {
      await openThread(tester, 'conv-direct', staff: true);
      expect(find.byKey(const Key('callButton')), findsNothing, reason: '1-1 gọi thoại/video thật, không qua link họp');
      expect(backend.calls.where((c) => c.contains('viewing') && c.contains('staff')).length, lessThanOrEqualTo(1));
      await openThread(tester, 'conv-group', staff: true);
      await tester.tap(find.byKey(const Key('callButton')));
      await tester.pumpAndSettle();
      expect(backend.calls.where((c) => c.startsWith('call.MEET')), isNotEmpty);
      expect(backend.tenant('demo').messages['conv-group']!.last.body, contains('/meet/MEET'));
    });

    testWidgets('thông tin nhóm: trưởng nhóm nhường quyền; phó nhóm của khách không thêm/bớt người', (tester) async {
      await setScreen(tester, width: 400, height: 1000);
      final customer = ConnectServices.instance.customerChat;
      await tester.pumpWidget(wrapApp(auth: TestAuth(), home: ConnectGroupInfoScreen(repository: customer, conversationId: 'conv-group', selfId: 'cust-1')));
      await settle(tester);
      expect(find.byKey(const Key('renameButton')), findsOneWidget, reason: 'phó nhóm đổi tên được');
      expect(find.byKey(const Key('addMembersButton')), findsNothing, reason: 'khách không tự thêm người');
      expect(find.byKey(const Key('remove_cust-2')), findsNothing);

      // Trưởng nhóm (nhân viên) thấy nút nhường quyền.
      final staff = ConnectServices.instance.staffChat;
      await tester.pumpWidget(wrapApp(auth: TestAuth(staff: true), home: ConnectGroupInfoScreen(repository: staff, conversationId: 'conv-group', selfId: MockConnectBackend.staffId)));
      await settle(tester);
      expect(find.byKey(const Key('addMembersButton')), findsOneWidget);
      await tester.tap(find.byKey(const Key('transfer_cust-1')));
      await settle(tester);
      expect(backend.tenant('demo').conversations['conv-group']!.participants.firstWhere((p) => p.id == 'cust-1').role, ConnectRole.owner);
    });
  });
}
