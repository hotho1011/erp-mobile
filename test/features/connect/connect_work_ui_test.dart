import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:power_quality_analysis/features/chat/presentation/screens/chat_thread_screen.dart';
import 'package:power_quality_analysis/features/connect/data/connect_services.dart';
import 'package:power_quality_analysis/features/connect/data/connect_work_api.dart';
import 'package:power_quality_analysis/features/connect/data/mock/mock_connect_backend.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_work.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_staff_thread.dart';
import 'package:power_quality_analysis/features/connect/presentation/work/connect_work_flow.dart';
import 'package:power_quality_analysis/features/connect/presentation/work/connect_work_hub.dart';
import 'package:power_quality_analysis/features/connect/presentation/work/connect_work_ticket_section.dart';
import 'package:power_quality_analysis/features/maintenance/domain/maintenance_occurrence.dart';
import 'package:power_quality_analysis/features/maintenance/presentation/widgets/maintenance_incident_customer_panel.dart';

import 'connect_test_support.dart';

/// Nguồn "Biến thành…" giả: ghi lại lời gọi, trả dữ liệu như máy chủ W5.
class FakeWorkRepository implements ConnectWorkRepository {
  FakeWorkRepository({this.enabled = true, List<ConnectWorkKind>? allowed, this.ticketConversationId = 'conv-group'}) : allowed = allowed ?? ConnectWorkKind.values;

  final bool enabled;
  final List<ConnectWorkKind> allowed;
  final String? ticketConversationId;
  final List<String> calls = [];
  final List<ConnectWorkCreateBody> created = [];
  List<ConnectWorkLinkView> conversationLinkItems = [];
  List<ConnectWorkLinkView> hubItems = [];

  @override
  Future<ConnectWorkCapabilities> capabilities() async {
    calls.add('caps');
    return ConnectWorkCapabilities.fromJson({
      'enabled': enabled,
      'kinds': [for (final k in ConnectWorkKind.values) {'kind': k.name, 'allowed': allowed.contains(k)}],
      'readableKinds': [for (final k in ConnectWorkKind.values) k.name],
      'settings': {'suggestEnabled': true, 'ticketChat': true},
      'tenantName': 'SAVINA',
    });
  }

  @override
  Future<List<ConnectWorkLinkView>> conversationLinks(String conversationId) async {
    calls.add('links:$conversationId');
    return conversationLinkItems;
  }

  @override
  Future<ConnectWorkCreated> create(ConnectWorkCreateBody body) async {
    created.add(body);
    final link = ConnectWorkLinkView(
      id: 'l-new',
      kind: body.kind,
      recordId: 'occ-1',
      code: 'MT-2026-0381',
      title: body.title ?? '',
      statusLabel: 'Đã tạo phiếu',
      ownerName: 'KS. Dũng',
      conversationId: body.conversationId,
      messageId: body.messageId,
      ticketConversationId: body.kind == ConnectWorkKind.maintenance ? ticketConversationId : null,
    );
    conversationLinkItems = [...conversationLinkItems, link];
    return ConnectWorkCreated(
      link: link,
      ticketConversationId: link.ticketConversationId,
      cardMessageId: 'card-1',
      warnings: const ['Có 1 tệp không chép được sang phiếu.'],
    );
  }

  @override
  Future<ConnectWorkDraft> draft(String conversationId, ConnectWorkKind kind, {String? messageId}) async {
    calls.add('draft:${kind.name}:${messageId ?? '-'}');
    return ConnectWorkDraft.fromJson({
      'kind': kind.name,
      'conversationId': conversationId,
      'source': {'id': messageId ?? 'latest', 'body': 'Máy ép số 3 dừng đột ngột, báo lỗi E42, cần xử lý gấp!', 'senderName': 'Phạm Quốc Khách', 'attachments': []},
      'customer': {'name': 'Nhà máy Minh Phát'},
      'title': 'Máy ép số 3 dừng đột ngột',
      'description': 'Máy ép số 3 dừng đột ngột, báo lỗi E42',
      if (kind == ConnectWorkKind.maintenance)
        'maintenance': {
          'tenantName': 'SAVINA',
          'assets': [{'code': 'MAC-0103', 'name': 'Máy ép #3 – Line B'}],
          'assetDirectoryAvailable': true,
          'assignees': [
            {'userId': 'u-thanh', 'name': 'KS. Thành', 'open': 2, 'free': false},
            {'userId': 'u-dung', 'name': 'KS. Dũng', 'open': 0, 'free': true},
          ],
          'slaEnabled': true,
          'sla': {
            'Emergency': {'responseMinutes': 30, 'resolveMinutes': 240},
            'High': {'responseMinutes': 60, 'resolveMinutes': 480},
            'Normal': {'responseMinutes': 240, 'resolveMinutes': 1440},
            'Low': {'responseMinutes': 480, 'resolveMinutes': 4320},
          },
          'suggestedPriority': 'High',
        },
      if (kind == ConnectWorkKind.task) 'task': {'projectId': 'p1', 'projectName': 'Dự án nhận việc từ khách'},
      'warnings': [],
    });
  }

  @override
  Future<ConnectWorkLinkPage> links({ConnectWorkKind? kind, String? q, String? before, int? limit}) async {
    calls.add('hub:${kind?.name ?? 'all'}:${q ?? ''}');
    final items = [for (final l in hubItems) if (kind == null || l.kind == kind) l];
    return ConnectWorkLinkPage(items: items, counts: {for (final k in ConnectWorkKind.values) k: hubItems.where((l) => l.kind == k).length}, total: hubItems.length);
  }

  @override
  Future<List<ConnectWorkPaymentTerm>> paymentTerms(String contractId) async => const [];

  @override
  Future<List<ConnectWorkPerson>> people(String q) async => const [ConnectWorkPerson(userId: 'u-lan', name: 'Lan')];

  @override
  Future<List<ConnectWorkProject>> projects(String q) async => const [ConnectWorkProject(id: 'p1', code: 'PRJ-01', name: 'Dự án nhận việc từ khách')];
}

ConnectWorkLinkView link(String id, ConnectWorkKind kind, {String? code, String title = '', String? status, String? owner, bool urgent = false, String? messageId, String conversationId = 'conv-direct', String? ticket}) =>
    ConnectWorkLinkView(id: id, kind: kind, recordId: 'r-$id', code: code, title: title, statusLabel: status, ownerName: owner, urgent: urgent, conversationId: conversationId, messageId: messageId, ticketConversationId: ticket, createdAt: '2026-12-23T0$id:00:00Z');

void main() {
  connectTestSetUpAll();
  late MockConnectBackend backend;
  late FakeWorkRepository work;

  setUp(() async {
    backend = await setUpConnectEnv();
    work = FakeWorkRepository();
    ConnectWork.debugRepository = work;
  });
  tearDown(() => ConnectWork.debugRepository = null);

  Future<void> openThread(WidgetTester tester, {double height = 900}) async {
    await setScreen(tester, width: 390, height: height);
    final auth = TestAuth(staff: true, grants: {'connect.inbox.view', 'connect.work.create'});
    final it = (await ConnectServices.instance.inbox.listConversations()).firstWhere((i) => i.conversation.id == 'conv-direct');
    await tester.pumpWidget(wrapApp(auth: auth, home: Builder(builder: (ctx) => Scaffold(body: TextButton(key: const Key('go'), onPressed: () => openConnectStaffThread(ctx, it), child: const Text('go'))))));
    await tester.tap(find.byKey(const Key('go')));
    await settle(tester, frames: 14);
    expect(find.byType(ChatThreadScreen), findsOneWidget);
  }

  group('Khung chat nhân viên: ⚡ Biến thành… (mẫu màn 15)', () {
    testWidgets('tin khách có từ khoá: viền vàng + chip "⚡ Biến thành 🛠 Maint.?"; tin của nhân viên không có', (tester) async {
      final m = backend.append('demo', 'conv-direct', 'cust-1', 'Máy ép số 3 dừng đột ngột, báo lỗi E42, cần xử lý gấp!');
      await openThread(tester);
      expect(find.byKey(Key('workSuggest-${m.id}')), findsOneWidget);
      expect(find.descendant(of: find.byKey(Key('workSuggest-${m.id}')), matching: find.byIcon(LucideIcons.wrench)), findsOneWidget);
      expect(find.descendant(of: find.byKey(Key('workSuggest-${m.id}')), matching: find.textContaining('Maint.?')), findsOneWidget);
      // m1 của khách có "báo giá" → Task; m2 của nhân viên cũng có "báo giá" nhưng không gợi ý.
      expect(find.byKey(const Key('workSuggest-m1')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('workSuggest-m1')), matching: find.byIcon(LucideIcons.circleCheck)), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('workSuggest-m1')), matching: find.textContaining('Task?')), findsOneWidget);
      expect(find.byKey(const Key('workSuggest-m2')), findsNothing);
    });

    testWidgets('menu nhấn giữ có "Biến thành…" → chỉ loại được phép, loại gợi ý tô vàng → form sự cố (màn 16) → tạo, mở chat phiếu, báo warnings', (tester) async {
      work = FakeWorkRepository(allowed: const [ConnectWorkKind.task, ConnectWorkKind.maintenance, ConnectWorkKind.support]);
      ConnectWork.debugRepository = work;
      final m = backend.append('demo', 'conv-direct', 'cust-1', 'Máy ép số 3 dừng đột ngột, báo lỗi E42, cần xử lý gấp!');
      await openThread(tester, height: 2000);
      await tester.tap(find.byKey(Key('msgMore-${m.id}')));
      await settle(tester);
      expect(find.byKey(const Key('workMenuItem')), findsOneWidget);
      await tester.tap(find.byKey(const Key('workMenuItem')));
      await settle(tester);
      expect(find.byKey(const Key('workChooser')), findsOneWidget);
      expect(find.text('Task – giao việc'), findsOneWidget);
      expect(find.text('Maintenance – sự cố / bảo trì'), findsOneWidget);
      expect(find.text('Customer Support – yêu cầu hỗ trợ'), findsOneWidget);
      expect(find.text('Contract – hợp đồng'), findsNothing, reason: 'không có quyền thì không hiện');
      expect(tester.widget<Text>(find.text('Maintenance – sự cố / bảo trì')).style!.fontWeight, FontWeight.w700, reason: 'loại gợi ý chữ đậm');

      await tester.tap(find.byKey(const Key('workKind-maintenance')));
      await settle(tester, frames: 10);
      expect(find.byKey(const Key('workForm-maintenance')), findsOneWidget);
      expect(find.text('Phiếu sự cố mới'), findsOneWidget);
      expect(work.calls, contains('draft:maintenance:${m.id}'));
      expect(find.textContaining('Nội dung tự đính kèm từ chat'), findsOneWidget);
      expect(find.text('● Khẩn cấp'), findsOneWidget);
      expect(find.text('Cao'), findsOneWidget);
      expect(find.text('Thường'), findsOneWidget);
      expect(find.text('Điều người xử lý (SAVINA)'), findsOneWidget);
      expect(find.text('đang rảnh'), findsOneWidget);
      expect(find.text('2 phiếu đang mở'), findsOneWidget);
      expect(find.text('1 giờ · Hạn xử lý 8 giờ'), findsOneWidget, reason: 'mức gợi ý Cao');

      await tester.tap(find.byKey(const Key('workLevel-Emergency')));
      await settle(tester);
      expect(find.text('30 phút · Hạn xử lý 4 giờ'), findsOneWidget);
      // Thiết bị của khách gõ tự do.
      await tester.enterText(find.byKey(const Key('workAsset')), 'Máy ép #3 của khách');
      await settle(tester);
      expect(find.byKey(const Key('workAssetUnlisted')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('workSubmit')));
      expect(find.text('🚨 Tạo phiếu & điều người ngay'), findsOneWidget);
      await tester.tap(find.byKey(const Key('workSubmit')));
      await settle(tester, frames: 16);

      final body = work.created.single.toJson();
      expect(body['kind'], 'maintenance');
      expect(body['messageId'], m.id);
      final mt = body['maintenance'] as Map;
      expect(mt['priority'], 'Emergency');
      expect(mt['assetCode'], isNull);
      expect(mt['assetLabel'], 'Máy ép #3 của khách');
      expect(mt['assigneeId'], 'u-dung', reason: 'người đang rảnh được chọn sẵn');
      expect(mt['slaResponseMinutes'], 30);
      expect(mt['slaResolveMinutes'], 240);
      // Chat phiếu mở ngay (nhóm conv-group của mock) + báo việc phụ không làm được.
      expect(find.byType(ChatThreadScreen, skipOffstage: false), findsNWidgets(2));
      expect(find.text('Có 1 tệp không chép được sang phiếu.'), findsOneWidget);
    });

    testWidgets('tin đã biến thành nghiệp vụ: chip bản ghi dưới tin, hết chip gợi ý', (tester) async {
      work.conversationLinkItems = [link('1', ConnectWorkKind.maintenance, code: 'MT-0381', title: 'Máy ép #3', status: 'Đang xử lý', owner: 'Dũng', messageId: 'm1', ticket: 'conv-group')];
      await openThread(tester);
      expect(find.byKey(const Key('workLink-1')), findsOneWidget);
      expect(find.textContaining('MT-0381'), findsOneWidget);
      expect(find.byKey(const Key('workSuggest-m1')), findsNothing);
      await tester.tap(find.byKey(const Key('workLink-1')));
      await settle(tester, frames: 14);
      expect(find.byType(ChatThreadScreen, skipOffstage: false), findsNWidgets(2), reason: 'bấm chip mở chat phiếu');
    });

    testWidgets('không có quyền connect.work.create: không mục menu, không viền, không chip', (tester) async {
      ConnectWork.debugRepository = FakeWorkRepository(enabled: false);
      await openThread(tester);
      expect(find.byKey(const Key('workSuggest-m1')), findsNothing);
      await tester.tap(find.byKey(const Key('msgMore-m1')));
      await settle(tester);
      expect(find.byKey(const Key('workMenuItem')), findsNothing);
      expect(find.text('Trả lời'), findsOneWidget);
    });

    testWidgets('kiểm duyệt: tin của KHÁCH có "Gỡ tin" (bắt nhập lý do); tin của nhân viên không có', (tester) async {
      await openThread(tester, height: 1400);
      await tester.tap(find.byKey(const Key('msgMore-m2')));
      await settle(tester);
      expect(find.byKey(const Key('moderateMenuItem')), findsNothing, reason: 'tin của nhân viên');
      await tester.tapAt(const Offset(5, 5));
      await settle(tester);
      await tester.tap(find.byKey(const Key('msgMore-m1')));
      await settle(tester);
      expect(find.byKey(const Key('moderateMenuItem')), findsOneWidget);
      await tester.tap(find.byKey(const Key('moderateMenuItem')));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('moderationReason')), 'Lừa đảo');
      await tester.tap(find.byKey(const Key('moderationConfirm')));
      await settle(tester);
      expect(backend.shares.last, ('m1', 'moderate:Lừa đảo'));
    });
  });

  group('Form khác', () {
    testWidgets('Task: điền sẵn dự án nhận việc, tạo xong hiện trang "Đã tạo" kèm warnings', (tester) async {
      await setScreen(tester, width: 390, height: 900);
      final caps = await work.capabilities();
      ConnectWorkCreated? result;
      await tester.pumpWidget(wrapApp(
        auth: TestAuth(staff: true),
        home: Builder(builder: (ctx) => Scaffold(body: TextButton(key: const Key('go'), onPressed: () async => result = await showConnectWorkFlow(ctx, caps: caps, conversationId: 'conv-direct', messageId: 'm1', initialKind: ConnectWorkKind.task, repository: work), child: const Text('go')))),
      ));
      await tester.tap(find.byKey(const Key('go')));
      await settle(tester, frames: 10);
      expect(find.text('Giao việc từ tin nhắn'), findsOneWidget);
      expect(find.byKey(const Key('workChooser')), findsNothing, reason: 'mở thẳng form của loại đã chọn');
      await tester.ensureVisible(find.byKey(const Key('workSubmit')));
      await tester.tap(find.byKey(const Key('workSubmit')));
      await settle(tester, frames: 10);
      expect(find.byKey(const Key('workDone')), findsOneWidget);
      expect(find.byKey(const Key('workCreatedWarnings')), findsOneWidget);
      final task = work.created.single.toJson()['task'] as Map;
      expect(task['projectId'], 'p1');
      expect(task['priority'], 'normal');
      await tester.tap(find.byKey(const Key('workDoneClose')));
      await settle(tester);
      expect(result?.link.code, 'MT-2026-0381');
    });
  });

  group('Hub "Liên kết từ chat" (mẫu màn 18)', () {
    testWidgets('chip Tất cả / loại n, dòng mã + tên, "trạng thái · người", "!" khẩn cấp lên đầu, bấm dòng mở tin gốc', (tester) async {
      await setScreen(tester, width: 390, height: 900);
      work.hubItems = [
        link('1', ConnectWorkKind.task, code: 'TASK-771', title: 'Gửi báo giá', status: 'Hạn mai', owner: 'Lan', messageId: 'm1'),
        link('2', ConnectWorkKind.maintenance, code: 'MT-0381', title: 'Máy ép #3', status: 'Đang xử lý', owner: 'Dũng', urgent: true, messageId: 'm9'),
        link('3', ConnectWorkKind.support, code: 'CS-0912', title: 'Hỏi bảo hành', status: 'Chờ phản hồi', owner: 'Mai'),
      ];
      final opened = <ConnectWorkLinkView>[];
      await tester.pumpWidget(wrapApp(auth: TestAuth(staff: true), home: ConnectWorkHubScreen(onOpen: (l) async => opened.add(l))));
      await settle(tester, frames: 8);
      expect(find.text('Liên kết từ chat'), findsOneWidget);
      expect(find.text('Tất cả'), findsOneWidget);
      expect(find.text('Task 1'), findsOneWidget);
      expect(find.text('Maint. 1'), findsOneWidget);
      expect(find.text('Support 1'), findsOneWidget);
      expect(find.text('Invoice 0'), findsOneWidget);
      expect(find.text('MT-0381 Máy ép #3'), findsOneWidget);
      expect(find.text('Đang xử lý · Dũng'), findsOneWidget);
      expect(find.byKey(const Key('workHubBang-2')), findsOneWidget);
      expect(find.byKey(const Key('workHubBang-1')), findsNothing);
      expect(tester.getTopLeft(find.byKey(const Key('workHubRow-2'))).dy, lessThan(tester.getTopLeft(find.byKey(const Key('workHubRow-1'))).dy), reason: '"!" lên đầu');

      await tester.tap(find.byKey(const Key('workHubKind-support')));
      await settle(tester);
      expect(work.calls.last, 'hub:support:');
      expect(find.byKey(const Key('workHubRow-2')), findsNothing);
      await tester.tap(find.byKey(const Key('workHubAll')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('workHubRow-2')));
      await settle(tester);
      expect(opened.single.messageId, 'm9');
    });

    testWidgets('mở từ Hub: khung chat nhảy tới đúng tin gốc (tải lùi nếu cần)', (tester) async {
      await setScreen(tester, width: 390, height: 900);
      await tester.pumpWidget(wrapApp(
        auth: TestAuth(staff: true, grants: {'connect.inbox.view', 'connect.work.create'}),
        home: Builder(builder: (ctx) => Scaffold(body: TextButton(key: const Key('go'), onPressed: () => openConnectStaffThreadById(ctx, 'conv-direct', initialMessageId: 'm1'), child: const Text('go')))),
      ));
      await tester.tap(find.byKey(const Key('go')));
      await settle(tester, frames: 20);
      final screen = tester.widget<ChatThreadScreen>(find.byType(ChatThreadScreen));
      expect(screen.initialMessageId, 'm1');
    });
  });

  group('Thông tin khách: Hồ sơ ERP + "Tạo ticket từ chat" (mẫu màn 7)', () {
    testWidgets('đếm theo loại (Ticket), nút viền mở hộp chọn chỉ Maintenance / Support, tin khách gần nhất', (tester) async {
      await setScreen(tester, width: 390, height: 900);
      work.conversationLinkItems = [
        link('1', ConnectWorkKind.maintenance, code: 'MT-0381', title: 'Máy ép #3', messageId: 'm1'),
        link('2', ConnectWorkKind.invoice, code: 'INV-2210', title: 'Đợt 2'),
      ];
      await tester.pumpWidget(wrapApp(auth: TestAuth(staff: true), home: const Scaffold(body: SingleChildScrollView(child: ConnectWorkTicketSection(conversationId: 'conv-direct')))));
      await settle(tester);
      expect(find.text('Hồ sơ ERP'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('workCount-maintenance')), matching: find.byIcon(LucideIcons.wrench)), findsOneWidget);
      expect(find.textContaining('Ticket: 1'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('workCount-invoice')), matching: find.byIcon(LucideIcons.receipt)), findsOneWidget);
      expect(find.textContaining('Invoice: 1'), findsOneWidget);
      expect(find.byKey(const Key('workLink-1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('workTicketButton')));
      await settle(tester);
      expect(find.byKey(const Key('workChooser')), findsOneWidget);
      expect(find.text('Maintenance – sự cố / bảo trì'), findsOneWidget);
      expect(find.text('Customer Support – yêu cầu hỗ trợ'), findsOneWidget);
      expect(find.text('Task – giao việc'), findsNothing);
      await tester.tap(find.byKey(const Key('workKind-support')));
      await settle(tester, frames: 8);
      expect(work.calls, contains('draft:support:-'), reason: 'không có tin gốc: máy chủ lấy tin khách gần nhất');
    });

    testWidgets('không có quyền: ẩn hẳn mục', (tester) async {
      ConnectWork.debugRepository = FakeWorkRepository(enabled: false);
      await tester.pumpWidget(wrapApp(auth: TestAuth(staff: true), home: const Scaffold(body: ConnectWorkTicketSection(conversationId: 'conv-direct'))));
      await settle(tester);
      expect(find.byKey(const Key('workTicketSection')), findsNothing);
    });
  });

  group('Bảo trì: Khách hàng & SLA, check-in', () {
    MaintOccurrence occ(Map<String, dynamic> extra) => MaintOccurrence.fromJson({
      'id': 'o1', 'kind': 'incident', 'title': 'Máy ép #3', 'assetCode': 'MAC-0103', 'dueAt': '', 'priority': 'Emergency', 'status': 'in_progress', 'createdAt': '',
      'connect': {'conversationId': 'conv-group'}, 'slaResolveDueAt': '2026-12-23T12:12:00Z', 'slaResponseDueAt': '2026-12-23T09:30:00Z', ...extra,
    });

    testWidgets('hạn SLA, "SLA còn 3h12", nút Check-in hiện trường gửi nơi check-in', (tester) async {
      final notes = <String?>[];
      var opened = 0;
      await tester.pumpWidget(wrapApp(
        auth: TestAuth(staff: true),
        home: Scaffold(
          body: MaintenanceIncidentCustomerPanel(
            occurrence: occ({}),
            canCheckIn: true,
            now: DateTime.utc(2026, 12, 23, 9, 0),
            onCheckIn: (n) async => notes.add(n),
            onOpenChat: () => opened++,
          ),
        ),
      ));
      await settle(tester);
      expect(find.text('Khách hàng & SLA'), findsOneWidget);
      expect(find.textContaining('SLA còn 3h12'), findsOneWidget);
      expect(find.textContaining('Phản hồi trước'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('maintCheckInNote')), 'Line B');
      await tester.tap(find.byKey(const Key('maintCheckIn')));
      await settle(tester);
      expect(notes, ['Line B']);
      await tester.tap(find.byKey(const Key('maintOpenTicketChat')));
      expect(opened, 1);
    });

    testWidgets('không phải người được giao: không có nút check-in; lỗi máy chủ hiện nguyên câu', (tester) async {
      await tester.pumpWidget(wrapApp(
        auth: TestAuth(staff: true),
        home: Scaffold(body: MaintenanceIncidentCustomerPanel(occurrence: occ({}), canCheckIn: false, onCheckIn: (_) async {})),
      ));
      await settle(tester);
      expect(find.byKey(const Key('maintCheckIn')), findsNothing);

      await tester.pumpWidget(wrapApp(
        auth: TestAuth(staff: true),
        home: Scaffold(body: MaintenanceIncidentCustomerPanel(occurrence: occ({}), canCheckIn: true, onCheckIn: (_) async => throw 'Chỉ người được giao phiếu mới check-in được.')),
      ));
      await settle(tester);
      await tester.tap(find.byKey(const Key('maintCheckIn')));
      await settle(tester);
      expect(find.text('Chỉ người được giao phiếu mới check-in được.'), findsOneWidget);
    });

    testWidgets('nghiệm thu của khách hiện ở phần Khách hàng & SLA', (tester) async {
      await tester.pumpWidget(wrapApp(
        auth: TestAuth(staff: true),
        home: Scaffold(
          body: MaintenanceIncidentCustomerPanel(
            occurrence: occ({'status': 'completed', 'acceptance': {'decision': 'accepted', 'byName': 'Chị Lan', 'at': '2026-12-23T12:00:00Z'}}),
            canCheckIn: true,
            onCheckIn: (_) async {},
          ),
        ),
      ));
      await settle(tester);
      expect(find.textContaining('Khách đã nghiệm thu (Chị Lan)'), findsOneWidget);
      expect(find.byKey(const Key('maintCheckIn')), findsNothing, reason: 'phiếu đã xong');
    });
  });
}
