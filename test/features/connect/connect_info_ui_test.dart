import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/features/chat/presentation/screens/chat_shared_media_screen.dart';
import 'package:power_quality_analysis/features/chat/presentation/widgets/components/chat_image_gallery_screen.dart';
import 'package:power_quality_analysis/features/chat/presentation/widgets/components/chat_info_kit.dart';
import 'package:power_quality_analysis/features/connect/data/connect_services.dart';
import 'package:power_quality_analysis/features/connect/data/mock/mock_connect_backend.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_models.dart';
import 'package:power_quality_analysis/features/connect/presentation/chat/connect_group_info_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_inbox_detail_sheet.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_invite_sheet.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_settings_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:power_quality_analysis/features/connect/domain/connect_repositories.dart';

import 'connect_test_support.dart';

/// Danh bạ không có quyền kiểm duyệt (`capabilities.canModerate` false).
class _NoModerate extends MockConnectDirectoryRepository {
  _NoModerate(super.backend);
  @override
  ConnectDirectoryCaps get caps => const ConnectDirectoryCaps(moderate: false);
}

/// Màn thông tin của chat khách (phía nhân viên) dựng bằng đúng khối giao diện "Thông tin hội thoại" của chat nội bộ (`chat_info_kit`):
/// phần đầu + nút nhanh, mục thu gọn, Ảnh/Video - Tệp - Liên kết (mở màn chung của chat nội bộ, ảnh mở bằng màn xem ảnh chat nội bộ),
/// chặn khách ở vùng cuối.
void main() {
  connectTestSetUpAll();
  late MockConnectBackend backend;
  final copied = <String>[];

  setUp(() async {
    backend = await setUpConnectEnv();
    copied.clear();
  });

  void mockClipboard(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
  }

  Future<void> openDetail(WidgetTester tester, String conv, {bool withChat = true, bool canManage = true, ConnectCustomerDirectoryRepository? directory}) async {
    await setScreen(tester, width: 400, height: 1000);
    mockClipboard(tester);
    final s = ConnectServices.instance;
    final item = (await s.inbox.listConversations()).firstWhere((i) => i.conversation.id == conv);
    await tester.pumpWidget(wrapApp(
      auth: TestAuth(staff: true, grants: {'connect.inbox.view', if (canManage) 'connect.inbox.manage'}),
      home: ConnectInboxDetail(
        item: item,
        inbox: s.inbox,
        canManage: canManage,
        directory: directory ?? s.directory,
        chat: withChat ? s.staffChat : null,
        selfId: MockConnectBackend.staffId,
        onOpenConversation: (_) async {},
      ),
    ));
    await settle(tester);
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pump();
    await tester.tap(find.byKey(Key(key)));
    await settle(tester);
  }

  testWidgets('1-1: bố cục như "Thông tin hội thoại" chat nội bộ: phần đầu + dòng kênh, nút nhanh, mục thu gọn, thẻ chia sẻ, chặn ở cuối', (tester) async {
    await openDetail(tester, 'conv-direct');
    expect(find.byType(ChatInfoScaffold), findsOneWidget);
    expect(find.byType(ChatInfoHero), findsOneWidget);
    expect(find.text('Khách hàng · Chưa bật thông báo'), findsOneWidget, reason: 'khách mẫu chưa có kênh nào');
    expect(find.byType(ChatInfoQuickAction), findsWidgets);
    expect(find.byKey(const Key('reentryLink')), findsOneWidget, reason: 'khách đã vào: Cấp lại link vào (như web)');
    expect(find.byKey(const Key('resendLink')), findsNothing, reason: 'Gửi lại link chỉ cho khách chưa vào');
    expect(find.byKey(const Key('actCreateGroup')), findsOneWidget);
    // Mục thu gọn: Thông tin khách, Ghi chú nội bộ.
    expect(find.byKey(const Key('infoCustomer-toggle')), findsOneWidget);
    expect(find.byKey(const Key('infoNotes-toggle')), findsOneWidget);
    for (final k in ['infoMedia', 'infoFiles', 'infoLinks', 'blockCustomer']) {
      expect(find.byKey(Key(k)), findsOneWidget, reason: k);
    }
    // Thứ tự: thông tin khách trên ghi chú, chia sẻ trên nút chặn (vùng nguy hiểm ở cuối).
    final y = {for (final k in ['infoCustomer-toggle', 'infoNotes-toggle', 'infoMedia', 'blockCustomer']) k: tester.getTopLeft(find.byKey(Key(k))).dy};
    expect(y['infoCustomer-toggle']! < y['infoNotes-toggle']! && y['infoNotes-toggle']! < y['infoMedia']! && y['infoMedia']! < y['blockCustomer']!, isTrue, reason: '$y');
    expect(tester.widget<ChatInfoTile>(find.byKey(const Key('blockCustomer'))).isDanger, isTrue);

    // Thu gọn mục "Thông tin khách" thì ẩn các dòng bên trong.
    await tapKey(tester, 'infoCustomer-toggle');
    expect(find.byKey(const Key('assigneeDropdown')), findsNothing);
    await tapKey(tester, 'infoCustomer-toggle');
    expect(find.byKey(const Key('assigneeDropdown')), findsOneWidget);
  });

  testWidgets('điện thoại che sẵn, Hiện số rồi Sao chép; Cấp lại link vào mở QR + link dùng 1 lần, gửi tới số của khách đổi link', (tester) async {
    await openDetail(tester, 'conv-direct');
    expect(find.text('0901 ••• 567'), findsOneWidget);
    expect(find.text('0901234567'), findsNothing);
    await tapKey(tester, 'phoneReveal');
    expect(find.text('0901234567'), findsOneWidget);
    await tapKey(tester, 'phoneCopy');
    expect(copied.last, '0901234567');

    await tapKey(tester, 'reentryLink');
    expect(backend.calls, contains('dir.reentry'));
    expect(find.byKey(const Key('inviteQr')), findsOneWidget);
    final first = tester.widget<SelectableText>(find.byKey(const Key('inviteLink'))).data!;
    expect(first, contains('/moi/'));
    expect(find.text('Link vào lại · dùng 1 lần'), findsOneWidget, reason: 'mặc định không hết hạn: chỉ còn "dùng 1 lần"');
    expect(find.descendant(of: find.byType(ConnectInviteQrScreen), matching: find.textContaining('Zalo')), findsNothing);
    expect(find.byKey(const Key('inviteQrDownload')), findsOneWidget);
    await tapKey(tester, 'inviteCopy');
    expect(copied.last, first);
    await tapKey(tester, 'inviteSendZaloOa');
    expect(backend.zaloSent, contains('cust-1'));
    expect(tester.widget<SelectableText>(find.byKey(const Key('inviteLink'))).data, isNot(first), reason: 'gửi Zalo OA cấp link mới');
    expect(tester.widget<Text>(find.byKey(const Key('inviteZaloStatus'))).data, 'Đã gửi lời mời tới 0901 234 567');
  });

  testWidgets('Cùng xem: Giao trao đổi thêm người, bớt người bằng dấu x; Tạo nhóm với khách này + đồng nghiệp rồi mở nhóm', (tester) async {
    final opened = <String>[];
    await setScreen(tester, width: 400, height: 1000);
    mockClipboard(tester);
    final s = ConnectServices.instance;
    final item = (await s.inbox.listConversations()).firstWhere((i) => i.conversation.id == 'conv-direct');
    await tester.pumpWidget(wrapApp(
      auth: TestAuth(staff: true, grants: {'connect.inbox.view', 'connect.inbox.manage'}),
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: TextButton(
              key: const Key('openInfo'),
              onPressed: () => showConnectInboxDetailSheet(ctx, item: item, inbox: s.inbox, canManage: true, directory: s.directory, chat: s.staffChat, selfId: MockConnectBackend.staffId, onOpenConversation: (id) async => opened.add(id)),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('openInfo')));
    await settle(tester);
    expect(find.byKey(const Key('watchersNone')), findsOneWidget, reason: 'chưa ai cùng xem');
    await tapKey(tester, 'watcherAdd');
    await tester.tap(find.byKey(const Key('pick_staff-2')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('pickOk')));
    await settle(tester);
    expect(find.byKey(const Key('watcher_staff-2')), findsOneWidget);
    // Màn có thêm nút nhanh (tắt thông báo, ghim): đưa chip vào giữa màn (không nằm dưới thanh tiêu đề) rồi mới bấm dấu x.
    await Scrollable.ensureVisible(tester.element(find.byKey(const Key('watcher_staff-2'))), alignment: 0.5);
    await settle(tester);
    await tester.tap(find.descendant(of: find.byKey(const Key('watcher_staff-2')), matching: find.byIcon(LucideIcons.x)));
    await settle(tester);
    expect(backend.calls, contains('dir.removeColleague'));
    expect(find.byKey(const Key('watcher_staff-2')), findsNothing);

    await tapKey(tester, 'actCreateGroup');
    expect(tester.widget<TextField>(find.byKey(const Key('newGroupTitle'))).controller!.text, 'Nhóm Phạm Quốc Khách');
    await tester.tap(find.byKey(const Key('groupStaff_staff-2')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('newGroupCreate')));
    await settle(tester, frames: 15);
    expect(opened.single, startsWith('conv-'));
    final group = backend.tenant('demo').conversations[opened.single]!;
    expect((group.isGroup, group.title), (true, 'Nhóm Phạm Quốc Khách'));
    expect(group.participants.map((p) => p.id), contains('cust-1'));
    expect(find.byType(ConnectInboxDetail), findsNothing, reason: 'đóng màn thông tin rồi mở nhóm mới');
  });

  testWidgets('Khoá tài khoản (kiểm duyệt): bắt nhập lý do rồi PUT trạng thái kèm lý do; dòng phụ "Đã khoá", nút thành Mở khoá (cũng hỏi lý do)', (tester) async {
    await openDetail(tester, 'conv-direct');
    await tapKey(tester, 'blockCustomer');
    expect(find.byKey(const Key('moderationReason')), findsOneWidget);
    await tester.tap(find.byKey(const Key('moderationConfirm')));
    await settle(tester);
    expect(find.byKey(const Key('moderationReason')), findsOneWidget, reason: 'thiếu lý do thì không gửi');
    await tester.enterText(find.byKey(const Key('moderationReason')), 'Gửi nội dung vi phạm');
    await tester.tap(find.byKey(const Key('moderationConfirm')));
    await settle(tester);
    expect(backend.shares.last, ('cust-1', 'status:blocked:Gửi nội dung vi phạm'));
    expect(find.text('Khách hàng · Đã khoá'), findsOneWidget);
    expect(find.text('Mở khoá'), findsOneWidget);
    await tapKey(tester, 'blockCustomer');
    await tester.enterText(find.byKey(const Key('moderationReason')), 'Đã xác minh');
    await tester.tap(find.byKey(const Key('moderationConfirm')));
    await settle(tester);
    expect(backend.shares.last, ('cust-1', 'status:active:Đã xác minh'));
  });

  testWidgets('Nhật ký truy cập (kiểm duyệt): mở danh sách thời gian, sự kiện, thiết bị, IP của khách', (tester) async {
    await openDetail(tester, 'conv-direct');
    await tapKey(tester, 'accessLog');
    expect(find.byKey(const Key('accessLogList')), findsOneWidget);
    expect(find.text('Đăng nhập'), findsOneWidget);
    expect(find.textContaining('203.0.113.5'), findsOneWidget);
  });

  testWidgets('không có quyền kiểm duyệt: không có nút khoá / nhật ký truy cập', (tester) async {
    await openDetail(tester, 'conv-direct', canManage: false, directory: _NoModerate(backend));
    expect(find.byKey(const Key('blockCustomer')), findsNothing);
    expect(find.byKey(const Key('accessLog')), findsNothing);
    expect(find.byKey(const Key('noteField')), findsNothing);
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('status_pending'))).onSelected, isNull);
  });

  testWidgets('Ảnh/Video, Tệp, Liên kết mở màn chung của chat nội bộ qua API Connect; ảnh mở bằng màn xem ảnh chat nội bộ', (tester) async {
    final chat = ConnectServices.instance.staffChat;
    final img = await chat.uploadAttachment(conversationId: 'conv-direct', bytes: const [1, 2, 3], fileName: 'bao-gia.png', contentType: 'image/png');
    final pdf = await chat.uploadAttachment(conversationId: 'conv-direct', bytes: const [1, 2, 3], fileName: 'hop-dong.pdf', contentType: 'application/pdf');
    await chat.sendMessage(conversationId: 'conv-direct', body: '', attachmentIds: [img.id, pdf.id], clientId: 'c1');
    await chat.sendMessage(conversationId: 'conv-direct', body: 'Xem tại https://svndts.com/bao-gia nhé', clientId: 'c2');
    await openDetail(tester, 'conv-direct');

    await tapKey(tester, 'infoFiles');
    expect(find.byType(ChatSharedMediaScreen), findsOneWidget);
    expect(find.text('hop-dong.pdf'), findsOneWidget);
    expect(find.text('bao-gia.png'), findsNothing, reason: 'ảnh nằm ở Ảnh/Video');
    expect(backend.calls, contains('chat.staff.shared'));
    await tester.tap(find.text('Liên kết').last);
    await settle(tester);
    expect(find.text('https://svndts.com/bao-gia'), findsOneWidget);

    await tester.tap(find.text('File phương tiện').last);
    await settle(tester);
    await tester.tap(find.descendant(of: find.byType(SliverGrid), matching: find.byType(GestureDetector)).first);
    await settle(tester);
    expect(find.byType(ChatImageGalleryScreen), findsOneWidget, reason: 'ảnh mở bằng màn xem ảnh của chat nội bộ');
  });

  testWidgets('không truyền kênh chat: ẩn thẻ chia sẻ (giữ như trước)', (tester) async {
    await openDetail(tester, 'conv-direct', withChat: false);
    expect(find.byKey(const Key('infoMedia')), findsNothing);
  });

  testWidgets('nhóm: dòng phụ "Nhóm khách · n thành viên", Thành viên nhóm mở màn thông tin nhóm, Khách trong nhóm nhắn riêng', (tester) async {
    await openDetail(tester, 'conv-group');
    expect(find.textContaining('Nhóm khách ·'), findsOneWidget);
    expect(find.byKey(const Key('blockCustomer')), findsNothing, reason: 'chặn chỉ ở chat 1-1');
    expect(find.byKey(const Key('dm_cust-2')), findsOneWidget);
    await tapKey(tester, 'infoGroupMembers');
    expect(find.byType(ConnectGroupInfoScreen), findsOneWidget);
  });

  testWidgets('thông tin nhóm khách: cùng khối với chat nội bộ, có Ảnh/Video - Tệp - Liên kết, Rời nhóm là dòng đỏ ở cuối', (tester) async {
    await setScreen(tester, width: 400, height: 1000);
    final staff = ConnectServices.instance.staffChat;
    await tester.pumpWidget(wrapApp(auth: TestAuth(staff: true), home: ConnectGroupInfoScreen(repository: staff, conversationId: 'conv-group', selfId: MockConnectBackend.staffId)));
    await settle(tester);
    expect(find.byType(ChatInfoScaffold), findsOneWidget);
    expect(find.byType(ChatInfoHero), findsOneWidget);
    expect(find.byKey(const Key('groupTitle')), findsOneWidget);
    expect(find.byKey(const Key('groupMembers-toggle')), findsOneWidget);
    expect(find.byKey(const Key('infoMedia')), findsOneWidget);
    final leave = tester.widget<ChatInfoTile>(find.byKey(const Key('leaveGroupButton')));
    expect(leave.isDanger, isTrue);
    expect(tester.getTopLeft(find.byKey(const Key('leaveGroupButton'))).dy, greaterThan(tester.getTopLeft(find.byKey(const Key('infoMedia'))).dy));
    await tapKey(tester, 'leaveGroupButton');
    expect(find.byKey(const Key('confirmLeave')), findsOneWidget);
  });

  test('mock: mục chia sẻ suy từ tin, mới trước, phân trang theo khoá', () async {
    backend = await setUpConnectEnv();
    final chat = ConnectServices.instance.staffChat;
    for (var i = 0; i < 3; i++) {
      final a = await chat.uploadAttachment(conversationId: 'conv-direct', bytes: const [1], fileName: 'a$i.jpg', contentType: 'image/jpeg');
      await chat.sendMessage(conversationId: 'conv-direct', body: '', attachmentIds: [a.id], clientId: 'x$i');
    }
    final first = await chat.listShared('conv-direct', ConnectSharedKind.media, limit: 2);
    expect(first.items.map((i) => i.attachment!.fileName), ['a2.jpg', 'a1.jpg']);
    expect(first.hasMore, isTrue);
    final rest = await chat.listShared('conv-direct', ConnectSharedKind.media, before: first.nextBefore, limit: 2);
    expect(rest.items.map((i) => i.attachment!.fileName), ['a0.jpg']);
    expect(rest.hasMore, isFalse);
    expect((await chat.listShared('conv-direct', ConnectSharedKind.file)).items, isEmpty);
  });

  // Bản gọn 24/12: không tràn ở 320 px và chữ 1.3x; hàng nút nhanh chia đều, nhãn ≤ 2 dòng; tên thành viên một dòng + MỘT nút "⋯".
  for (final scale in [1.0, 1.3]) {
    testWidgets('thông tin khách + thông tin nhóm không tràn ở 320px, chữ ${scale}x; nút nhanh đều nhau; "⋯" mở menu thành viên', (tester) async {
      await setScreen(tester, width: 320, height: 1400);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      mockClipboard(tester);
      final s = ConnectServices.instance;
      final t = backend.tenant('demo');
      const longName = 'ANH THỌ KHÁCH DEMO CÔNG TY TNHH THƯƠNG MẠI DỊCH VỤ';
      final g = t.conversations['conv-group']!;
      t.conversations['conv-group'] = g.copyWith(
        participants: [
          const ConnectParticipant(id: 'cust-1', displayName: longName),
          const ConnectParticipant(id: 'staff-admin', displayName: 'admin', isStaff: true),
          const ConnectParticipant(id: MockConnectBackend.staffId, displayName: 'Nguyễn Văn An', isStaff: true, role: ConnectRole.owner),
        ],
        myRole: ConnectRole.owner,
      );

      final item = (await s.inbox.listConversations()).firstWhere((i) => i.conversation.id == 'conv-direct');
      await tester.pumpWidget(wrapApp(
        auth: TestAuth(staff: true, grants: {'connect.inbox.view', 'connect.inbox.manage'}),
        home: ConnectInboxDetail(item: item, inbox: s.inbox, canManage: true, directory: s.directory, chat: s.staffChat, selfId: MockConnectBackend.staffId, onOpenConversation: (_) async {}),
      ));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Chỉ nhân viên thấy'), findsNothing, reason: 'không câu mô tả ở Ghi chú nội bộ');
      final quick = find.byType(ChatInfoQuickAction);
      expect(quick, findsWidgets);
      final widths = {for (final e in quick.evaluate()) (e.renderObject! as RenderBox).size.width.round()};
      expect(widths, hasLength(1), reason: 'mọi ô nút nhanh rộng bằng nhau');
      for (final e in find.descendant(of: quick, matching: find.byType(Text)).evaluate()) {
        expect((e.widget as Text).maxLines, 2);
      }

      await tester.pumpWidget(wrapApp(
        auth: TestAuth(staff: true),
        home: ConnectGroupInfoScreen(repository: s.staffChat, conversationId: 'conv-group', selfId: MockConnectBackend.staffId),
      ));
      await settle(tester);
      expect(tester.takeException(), isNull);
      final name = find.text(longName);
      expect(name, findsOneWidget);
      expect(tester.widget<Text>(name).maxLines, 1, reason: 'tên một dòng, cắt "…"');
      expect(tester.getSize(name).height, lessThan(30 * scale), reason: 'tên không vỡ thành nhiều dòng');
      expect(find.text('Khách'), findsOneWidget, reason: 'phía nhân viên đánh dấu khách');
      expect(find.byKey(const Key('role_cust-1')), findsNothing, reason: 'không còn nút chữ cạnh tên');
      expect(find.byKey(const Key('memberMenu_${MockConnectBackend.staffId}')), findsNothing, reason: 'chính mình: không có ⋯');
      await tester.ensureVisible(find.byKey(const Key('memberMenu_cust-1')));
      await tester.tap(find.byKey(const Key('memberMenu_cust-1')));
      await settle(tester, frames: 8);
      expect(tester.takeException(), isNull);
      expect(find.text('Làm phó nhóm'), findsOneWidget);
      expect(find.text('Nhường trưởng nhóm'), findsOneWidget);
      expect(find.text('Mời ra khỏi nhóm'), findsOneWidget);
      await tester.tap(find.byKey(const Key('role_cust-1')));
      await settle(tester, frames: 8);
      expect(t.conversations['conv-group']!.participants.firstWhere((p) => p.id == 'cust-1').role, ConnectRole.deputy);
      expect(find.text('Phó nhóm · Khách'), findsOneWidget);
      await tester.tap(find.byKey(const Key('memberMenu_cust-1')));
      await settle(tester, frames: 8);
      expect(find.text('Bỏ phó nhóm'), findsOneWidget);
    });
  }

  testWidgets('Link vào lại không tràn ở 320px chữ 1.3x; có "Tải mã QR", mã mời gõ tay sao chép được, không nhắc Zalo', (tester) async {
    await setScreen(tester, width: 320, height: 900);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    mockClipboard(tester);
    await tester.pumpWidget(wrapApp(
      auth: TestAuth(staff: true),
      home: ConnectInviteQrScreen(link: 'https://connect.svndts.com/demo/moi/ABC-7K2Q', inviteeName: 'ANH THỌ KHÁCH DEMO', reentry: true, expiresAt: DateTime.now().add(const Duration(days: 7)), saveQr: (_, _) async => true),
    ));
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('inviteQrDownload')), findsOneWidget);
    expect(find.textContaining('Zalo'), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('inviteCodeCopy')));
    await tester.tap(find.byKey(const Key('inviteCodeCopy')));
    await settle(tester);
    expect(copied.last, 'ABC-7K2Q');
    expect(connectInviteCodeOf('https://connect.svndts.com/demo/moi/VL-12'), isNull, reason: 'mã trong link không phải mã gõ tay: không hiện');
  });

  testWidgets('hạn trên màn link: có hạn thì "Hết hạn sau …", không hạn / ≥ 10 năm thì bỏ dòng hạn; link vào lại giữ "dùng 1 lần"', (tester) async {
    await setScreen(tester, width: 360, height: 900);
    Future<String?> sub({DateTime? expiresAt, bool reentry = false, bool shared = false}) async {
      await tester.pumpWidget(wrapApp(
        auth: TestAuth(staff: true),
        home: ConnectInviteQrScreen(key: UniqueKey(), link: 'https://connect.svndts.com/demo/moi/X1', expiresAt: expiresAt, reentry: reentry, shared: shared, saveQr: (_, _) async => true),
      ));
      await settle(tester);
      final f = find.byKey(const Key('inviteQrSub'));
      return f.evaluate().isEmpty ? null : tester.widget<Text>(f).data;
    }

    expect(await sub(), isNull);
    expect(await sub(expiresAt: DateTime.now().add(const Duration(days: 7, minutes: 1))), 'Hết hạn sau 7 ngày');
    expect(await sub(expiresAt: DateTime.now().add(const Duration(hours: 5))), 'Hết hạn sau 5 giờ');
    expect(await sub(expiresAt: DateTime.now().add(const Duration(days: 365 * 100))), isNull, reason: 'hạn ≥ 10 năm = không hết hạn');
    expect(await sub(reentry: true), 'Link vào lại · dùng 1 lần');
    expect(await sub(reentry: true, expiresAt: DateTime.now().add(const Duration(days: 30, minutes: 1))), 'Link vào lại · dùng 1 lần · hết hạn sau 30 ngày');
    expect(await sub(shared: true, expiresAt: DateTime.now().add(const Duration(days: 7))), isNull, reason: 'QR công ty không nói hạn');
  });

  testWidgets('Cài đặt Khách hàng: "Hạn link mời" đọc / ghi cùng field máy chủ; máy chủ cũ không có field thì ẩn', (tester) async {
    await setScreen(tester, width: 360, height: 1400);
    final s = ConnectServices.instance;
    await tester.pumpWidget(wrapApp(auth: TestAuth(staff: true, grants: {'connect.inbox.view'}), home: ConnectSettingsScreen(inbox: s.inbox)));
    await settle(tester);
    expect(find.byKey(const Key('settingsInviteExpiry')), findsOneWidget);
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('settingsInviteExpiry_never'))).selected, isTrue, reason: 'mặc định không hết hạn');
    await tester.ensureVisible(find.byKey(const Key('settingsInviteExpiry_168')));
    await tester.tap(find.byKey(const Key('settingsInviteExpiry_168')));
    await settle(tester);
    expect((await s.inbox.companySettings()).inviteExpiryHours, 168);
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('settingsInviteExpiry_168'))).selected, isTrue);
    expect(find.text('7 ngày'), findsOneWidget);
    expect(find.text('30 ngày'), findsOneWidget);
    expect(find.text('48 giờ'), findsOneWidget);
    expect(tester.takeException(), isNull);

    expect(ConnectCompanySettings.fromJson(const {'defaultShareLevel': 'private'}).inviteExpirySupported, isFalse);
    expect(ConnectCompanySettings.fromJson(const {'inviteExpiryHours': null}).inviteExpirySupported, isTrue);
    expect(ConnectCompanySettings.fromJson(const {'inviteExpiryHours': 720}).inviteExpiryHours, 720);
  });
}
