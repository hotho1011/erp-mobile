import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/features/connect/data/api/connect_http.dart';
import 'package:power_quality_analysis/features/connect/data/connect_services.dart';
import 'package:power_quality_analysis/features/connect/data/mock/mock_connect_backend.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_models.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_repositories.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_case_banner.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_customers_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_inbox_detail_sheet.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_inbox_view.dart';
import 'package:power_quality_analysis/features/connect/presentation/shell/connect_notify_prompt.dart';
import 'package:power_quality_analysis/features/connect/presentation/shell/customer_shell.dart';

import 'connect_test_support.dart';

/// Danh bạ giả với khả năng giới hạn (như bản API thật khi backend chưa có route).
class _LimitedDirectory extends MockConnectDirectoryRepository {
  _LimitedDirectory(super.backend, this._caps);
  final ConnectDirectoryCaps _caps;
  @override
  ConnectDirectoryCaps get caps => _caps;
}

class _FakePermission implements ConnectNotifyPermission {
  bool granted = false;
  int requests = 0;
  @override
  Future<bool> isGranted() async => granted;
  @override
  Future<bool> request() async {
    requests++;
    granted = true;
    return true;
  }
}

void main() {
  connectTestSetUpAll();
  late MockConnectBackend backend;

  setUp(() async => backend = await setUpConnectEnv());

  Future<void> pumpCustomers(WidgetTester tester, {ConnectCustomerDirectoryRepository? directory, List<String>? opened, List<String>? shared}) async {
    await setScreen(tester, width: 400, height: 900);
    final s = ConnectServices.instance;
    await tester.pumpWidget(wrapApp(
      auth: TestAuth(staff: true, grants: {'connect.inbox.view', 'connect.inbox.manage', 'connect.invite.manage'}),
      home: ConnectCustomersScreen(
        directory: directory ?? s.directory,
        inbox: s.inbox,
        chat: s.staffChat,
        onOpenConversation: (id) async => opened?.add(id),
        share: (text, subject) async => shared?.add(text),
        tenantName: 'Công ty Demo',
      ),
    ));
    await settle(tester);
  }

  testWidgets('danh bạ khách: tên, "Phụ trách", mức chia sẻ, khả năng liên lạc + cảnh báo "khách có thể không thấy tin ngay"', (tester) async {
    await pumpCustomers(tester);
    expect(find.text('Phạm Quốc Khách'), findsOneWidget);
    expect(find.text('Phụ trách: Nguyễn Văn An'), findsOneWidget);
    expect(find.byKey(const Key('shareIcon_private')), findsOneWidget, reason: 'biểu tượng Riêng tư (chỉ nhân viên)');
    // Khách mẫu không có kênh nào: cảnh báo + gửi lại link.
    expect(find.byKey(const Key('reachWarn')), findsOneWidget);
    expect(find.text('Khách có thể không thấy tin ngay'), findsOneWidget);
    expect(find.byKey(const Key('resendLink')), findsOneWidget);
  });

  testWidgets('"Nhắn nhắn tin" một chạm mở đúng hội thoại; gửi lại link soạn sẵn tin có tên app + link + cửa hàng', (tester) async {
    final opened = <String>[];
    final shared = <String>[];
    await pumpCustomers(tester, opened: opened, shared: shared);
    await tester.tap(find.byKey(const Key('message_cust-1')));
    await settle(tester);
    expect(opened, ['conv-direct']);

    await tester.tap(find.byKey(const Key('resendLink')));
    await settle(tester);
    expect(shared.single, allOf(contains('Công ty Demo mời bạn trò chuyện'), contains('https://connect.svndts.com/demo/moi/'), contains('App Store'), contains('CH Play')));
  });

  testWidgets('tạo khách TRƯỚC: tên + số + tin đầu -> khách "chờ tham gia", QR + link cá nhân; hai chạm tới chia sẻ', (tester) async {
    final shared = <String>[];
    await pumpCustomers(tester, shared: shared);
    await tester.tap(find.byKey(const Key('addCustomer')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('newCreate')));
    await settle(tester);
    expect(find.byKey(const Key('newError')), findsOneWidget, reason: 'thiếu tên');
    await tester.enterText(find.byKey(const Key('newName')), 'Anh Hùng');
    await tester.enterText(find.byKey(const Key('newPhone')), '0911222333');
    await tester.enterText(find.byKey(const Key('newFirst')), 'Chào anh, em gửi báo giá ạ');
    await tester.tap(find.byKey(const Key('newCreate')));
    await settle(tester);
    expect(find.byKey(const Key('newQr')), findsOneWidget);
    expect(tester.widget<SelectableText>(find.byKey(const Key('newLink'))).data, startsWith('https://connect.svndts.com/demo/moi/'));
    final conv = backend.tenant('demo').inbox.values.firstWhere((i) => i.customer?.displayName == 'Anh Hùng');
    expect(conv.customer!.pending, isTrue);
    expect(backend.tenant('demo').messages[conv.conversation.id]!.single.body, 'Chào anh, em gửi báo giá ạ', reason: 'tin đã soạn sẵn');
    await tester.tap(find.byKey(const Key('newShare')));
    await settle(tester);
    expect(shared.single, contains('SVN ERP'));
  });

  testWidgets('tạo khách có số: "Gửi qua Zalo" gửi link mới; ẩn khi OA chưa cấu hình', (tester) async {
    await pumpCustomers(tester);
    await tester.tap(find.byKey(const Key('addCustomer')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('newName')), 'Chị Mai');
    await tester.enterText(find.byKey(const Key('newPhone')), '0988777666');
    await tester.tap(find.byKey(const Key('newCreate')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('newZalo')));
    await settle(tester);
    expect(backend.zaloSent, isNotEmpty);
    expect(find.byKey(const Key('newZaloResult')), findsOneWidget);
  });

  testWidgets('tạo nhóm từ danh bạ: chọn khách -> đặt tên -> mở nhóm', (tester) async {
    final opened = <String>[];
    await pumpCustomers(tester, opened: opened);
    await tester.tap(find.byKey(const Key('selectGroupMode')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('pickCustomer_cust-1')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('createGroupButton')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('groupTitleField')), 'Nhóm báo giá');
    await tester.tap(find.byKey(const Key('groupCreateOk')));
    await settle(tester);
    expect(opened.single, startsWith('conv-'));
    expect(backend.tenant('demo').conversations.values.any((c) => c.title == 'Nhóm báo giá' && c.isGroup), isTrue);
  });

  testWidgets('nút nào backend/quyền chưa có thì ẨN: không "Nhắn tin", không "Thêm khách", không menu giao/chuyển', (tester) async {
    await pumpCustomers(tester, directory: _LimitedDirectory(backend, const ConnectDirectoryCaps(create: false, message: false, share: false, group: false, transfer: false)));
    expect(find.byKey(const Key('message_cust-1')), findsNothing);
    expect(find.byKey(const Key('addCustomer')), findsNothing);
    expect(find.byKey(const Key('selectGroupMode')), findsNothing);
    expect(find.byKey(const Key('more_cust-1')), findsNothing);
    expect(find.byKey(const Key('resendLink')), findsNothing);
    expect(find.text('Phạm Quốc Khách'), findsOneWidget, reason: 'vẫn xem được danh bạ');
  });

  testWidgets('thêm khách vào nhóm sẵn có: một menu + chọn nhóm', (tester) async {
    await pumpCustomers(tester);
    await tester.tap(find.byKey(const Key('more_cust-1')));
    await settle(tester);
    await tester.tap(find.text('Thêm vào nhóm'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('group_conv-group')));
    await settle(tester);
    expect(backend.calls, contains('chat.staff.addMembers'));
  });

  group('hộp thư nhân viên: phân quyền một chạm', () {
    Future<void> openDetail(WidgetTester tester, String conv, {ConnectCustomerDirectoryRepository? directory}) async {
      await setScreen(tester, width: 400, height: 1000);
      final s = ConnectServices.instance;
      final item = (await s.inbox.listConversations()).firstWhere((i) => i.conversation.id == conv);
      await tester.pumpWidget(wrapApp(
        auth: TestAuth(staff: true, grants: {'connect.inbox.view', 'connect.inbox.manage'}),
        home: Scaffold(body: ConnectInboxDetail(item: item, inbox: s.inbox, canManage: true, directory: directory ?? s.directory, onOpenConversation: (_) async {})),
      ));
      await settle(tester);
    }

    testWidgets('1-1: Phụ trách + biểu tượng + khả năng liên lạc; Giao / Mời / Chuyển phụ trách chạy', (tester) async {
      await openDetail(tester, 'conv-direct');
      expect(find.text('Phụ trách: Nguyễn Văn An'), findsOneWidget);
      expect(find.byKey(const Key('actShare')), findsOneWidget);
      await tester.tap(find.byKey(const Key('actShare')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('pick_staff-2')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('pickOk')));
      await settle(tester);
      expect(backend.calls, contains('dir.share'), reason: backend.calls.join(','));
      expect(backend.shares.last.$2, 'staff-2');

      await tester.tap(find.byKey(const Key('actInvite')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('pick_staff-2')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('pickOk')));
      await settle(tester);
      expect(backend.shares.last.$2, startsWith('invite:'));

      await tester.tap(find.byKey(const Key('actTransfer')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('pick_staff-2')));
      await settle(tester);
      expect(backend.tenant('demo').inbox['conv-direct']!.assigneeId, 'staff-2');
    });

    testWidgets('nhóm: "Nhắn riêng" từng khách trong nhóm', (tester) async {
      await openDetail(tester, 'conv-group');
      expect(find.byKey(const Key('dm_cust-2')), findsOneWidget);
      expect(find.byKey(const Key('dm_staff-1')), findsNothing, reason: 'chỉ khách');
    });

    testWidgets('thiếu quyền/khả năng: các nút một chạm ẨN', (tester) async {
      await openDetail(tester, 'conv-group', directory: _LimitedDirectory(backend, const ConnectDirectoryCaps(create: false, message: false, share: false, group: false, transfer: false)));
      expect(find.byKey(const Key('actShare')), findsNothing);
      expect(find.byKey(const Key('actInvite')), findsNothing);
      expect(find.byKey(const Key('actTransfer')), findsNothing);
      expect(find.byKey(const Key('dm_cust-2')), findsNothing);
    });
  });

  testWidgets('CÔ LẬP: màn khách không có "Phụ trách", mức chia sẻ, khả năng liên lạc hay thông tin phân công', (tester) async {
    await setScreen(tester, width: 400, height: 900);
    final auth = TestAuth();
    await auth.addWalletSession(kTestSession);
    await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
    await settle(tester);
    for (final tab in ['Tin nhắn', 'Cuộc gọi', 'Tôi']) {
      await tester.tap(find.text(tab).last);
      await settle(tester);
      expect(find.textContaining('Phụ trách'), findsNothing, reason: tab);
      expect(find.textContaining('Riêng tư'), findsNothing, reason: tab);
      expect(find.textContaining('Phòng ban'), findsNothing, reason: tab);
      expect(find.textContaining('Toàn công ty'), findsNothing, reason: tab);
      expect(find.byKey(const Key('shareIcon_private')), findsNothing, reason: tab);
      expect(find.byKey(const Key('reachWarn')), findsNothing, reason: tab);
    }
  });

  group('mời bật thông báo (khách)', () {
    testWidgets('hiện banner nhưng KHÔNG hỏi quyền hệ điều hành cho tới khi bấm "Bật"; bấm xong ẩn', (tester) async {
      final perm = _FakePermission();
      ConnectNotifyPrompt.permission = perm;
      addTearDown(() => ConnectNotifyPrompt.permission = const FirebaseConnectNotifyPermission());
      await setScreen(tester, width: 360, height: 800);
      final auth = TestAuth();
      await auth.addWalletSession(kTestSession);
      await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
      await settle(tester);
      expect(find.byKey(const Key('notifyBanner')), findsOneWidget);
      expect(perm.requests, 0, reason: 'chưa bấm thì không xin quyền');
      await tester.tap(find.byKey(const Key('notifyEnable')));
      await settle(tester);
      expect(perm.requests, 1);
      expect(find.byKey(const Key('notifyBanner')), findsNothing);
    });

    testWidgets('tắt banner thì nhớ; đã cấp quyền thì không hiện', (tester) async {
      final perm = _FakePermission();
      ConnectNotifyPrompt.permission = perm;
      addTearDown(() => ConnectNotifyPrompt.permission = const FirebaseConnectNotifyPermission());
      await setScreen(tester, width: 360, height: 800);
      final auth = TestAuth();
      await auth.addWalletSession(kTestSession);
      await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
      await settle(tester);
      await tester.tap(find.byKey(const Key('notifyDismiss')));
      await settle(tester);
      expect(perm.requests, 0);
      await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
      await settle(tester);
      expect(find.byKey(const Key('notifyBanner')), findsNothing, reason: 'đã tắt thì không hỏi lại');
    });
  });

  testWidgets('Customer Inbox: chip Của tôi / Chờ nhận (số) / Tất cả; nút nổi Mời khách; menu mở danh bạ', (tester) async {
    await setScreen(tester, width: 400, height: 1000);
    final auth = TestAuth(staff: true, grants: {'connect.inbox.view', 'connect.inbox.manage', 'connect.invite.manage'});
    await tester.pumpWidget(wrapApp(auth: auth, home: const Scaffold(body: ConnectInboxView())));
    await settle(tester);
    // Mặc định "Của tôi": hội thoại mình phụ trách.
    expect(find.byKey(const Key('inbox_conv-direct')), findsOneWidget);
    expect(find.byKey(const Key('inbox_conv-group')), findsNothing, reason: 'nhóm chưa ai phụ trách không nằm trong Của tôi');
    expect(find.descendant(of: find.byKey(const Key('scopeWaiting')), matching: find.text('1')), findsOneWidget, reason: 'số Chờ nhận');
    expect(find.byKey(const Key('inboxInvite')), findsOneWidget, reason: 'nút nổi Mời khách');

    await tester.tap(find.byKey(const Key('scopeWaiting')));
    await settle(tester);
    expect(find.byKey(const Key('inbox_conv-group')), findsOneWidget);
    expect(find.byKey(const Key('inbox_conv-direct')), findsNothing);
    expect(find.descendant(of: find.byKey(const Key('inbox_conv-group')), matching: find.text('Chờ nhận')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('scopeAll')));
    await tester.tap(find.byKey(const Key('scopeAll')));
    await settle(tester);
    expect(find.byKey(const Key('inbox_conv-group')), findsOneWidget);
    expect(find.byKey(const Key('inbox_conv-direct')), findsOneWidget);

    await tester.tap(find.byKey(const Key('inboxMore')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('inboxCustomers')));
    await settle(tester);
    expect(find.byType(ConnectCustomersScreen), findsOneWidget);
  });

  testWidgets('chat khách (nhân viên): dải trạng thái Chờ nhận -> Nhận -> Đang xử lý -> Xong -> Đã xong -> Mở lại', (tester) async {
    await setScreen(tester, width: 400, height: 1000);
    final auth = TestAuth(staff: true, grants: {'connect.inbox.view', 'connect.inbox.manage'});
    await tester.pumpWidget(wrapApp(auth: auth, home: const Scaffold(body: ConnectInboxView())));
    await settle(tester);
    await tester.tap(find.byKey(const Key('scopeWaiting')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('inbox_conv-group')));
    await settle(tester, frames: 10);
    expect(find.byKey(const Key('caseBanner')), findsOneWidget);
    expect(find.text('Chờ nhận'), findsWidgets);
    await tester.tap(find.byKey(const Key('caseTake')));
    await settle(tester);
    final item = backend.tenant('demo').inbox['conv-group']!;
    expect(item.assigneeId, MockConnectBackend.staffId, reason: 'Nhận = mình phụ trách');
    expect(item.status, ConnectInboxStatus.open);
    expect(find.byKey(const Key('caseFinish')), findsOneWidget);
    await tester.tap(find.byKey(const Key('caseFinish')));
    await settle(tester);
    expect(backend.tenant('demo').inbox['conv-group']!.status, ConnectInboxStatus.resolved);
    expect(find.byKey(const Key('caseReopen')), findsOneWidget);
  });

  testWidgets('máy chủ chưa có route trạng thái (404): ẩn nút Nhận/Xong một cách an toàn, vẫn hiện trạng thái', (tester) async {
    await setScreen(tester, width: 400, height: 900);
    const item = ConnectInboxItem(
      conversation: ConnectConversation(id: 'x', kind: ConnectConversationKind.direct, title: 'Khách X', participants: []),
      status: ConnectInboxStatus.open,
    );
    await tester.pumpWidget(wrapApp(
      auth: TestAuth(staff: true),
      home: Scaffold(body: ConnectCaseBanner(item: item, inbox: _MissingRoutesInbox(ConnectServices.instance.inbox), selfId: 'staff-1')),
    ));
    await settle(tester);
    await tester.tap(find.byKey(const Key('caseTake')));
    await settle(tester);
    expect(find.byKey(const Key('caseTake')), findsNothing);
    expect(find.byKey(const Key('caseFinish')), findsNothing);
    expect(find.text('Chờ nhận'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing, reason: '404 không báo lỗi đỏ');
  });
}

class _MissingRoutesInbox implements ConnectInboxRepository {
  _MissingRoutesInbox(this.inner);
  final ConnectInboxRepository inner;

  @override
  Future<void> assign(String conversationId, String? staffId) async => throw const ConnectApiException(status: 404, code: 'NOT_FOUND', message: 'Cannot PUT');

  @override
  Future<void> setStatus(String conversationId, ConnectInboxStatus status) async => throw const ConnectApiException(status: 404);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
