import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/features/call/data/call_api_client.dart';
import 'package:power_quality_analysis/features/call/domain/call_models.dart';
import 'package:power_quality_analysis/features/call/domain/call_push_logic.dart';
import 'package:power_quality_analysis/features/connect/call/connect_call_api.dart';
import 'package:power_quality_analysis/features/connect/call/connect_call_binding.dart';
import 'package:power_quality_analysis/features/connect/call/connect_call_log.dart';
import 'package:power_quality_analysis/features/connect/data/api/connect_http.dart';
import 'package:power_quality_analysis/features/connect/data/api/connect_parsers.dart';
import 'package:power_quality_analysis/features/connect/data/connect_chat_mapper.dart';
import 'package:power_quality_analysis/features/connect/data/connect_link_router.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_links.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_models.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/customer_entry_screen.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/invite_start_screen.dart';
import 'package:power_quality_analysis/features/call/presentation/call_service.dart';
import 'package:power_quality_analysis/features/connect/presentation/connect_list_tile.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_inbox_view.dart';
import 'package:power_quality_analysis/features/connect/presentation/shell/customer_calls_tab.dart';
import 'package:power_quality_analysis/features/connect/presentation/shell/customer_shell.dart';
import 'package:power_quality_analysis/services/deep_link_service.dart';

import 'connect_test_support.dart';

Map<String, dynamic> _call({String id = 'call-1', String status = 'ringing', String tenant = 'demo', String customer = 'cust-1', String? answeredAt, String? endedAt, String caller = 'staff'}) => {
  'callId': id,
  'connect': {
    'conversationId': 'conv-direct',
    'customerId': customer,
    'customerName': 'Phạm Quốc Khách',
    'staffName': 'Nguyễn Văn An',
    'callerType': caller,
    'tenantCode': tenant,
    'businessName': 'Công ty Demo',
  },
  'media': 'audio',
  'initiatorId': 'staff-1',
  'hostId': 'staff-1',
  'mode': 'pair',
  'status': status,
  'participants': [
    {'userId': 'staff-1', 'status': 'joined'},
    {'userId': customer, 'status': status == 'ringing' ? 'invited' : 'left'},
  ],
  'maxParticipants': 2,
  'startedAt': '2026-12-18T02:00:00Z',
  'answeredAt': ?answeredAt,
  'endedAt': ?endedAt,
  if (status == 'ended') 'endReason': 'hangup',
};

const _token = {'url': 'wss://lk.example', 'token': 'tkn', 'roomName': 'r', 'identity': 'cust-1', 'isHost': false};

class _FakeSocket implements ConnectCallSocket {
  final Map<String, void Function(Map<String, dynamic>)> handlers = {};
  VoidCallback? connected;
  bool disposed = false;

  @override
  void on(String event, void Function(Map<String, dynamic> data) handler) => handlers[event] = handler;
  @override
  void onConnect(VoidCallback handler) => connected = handler;
  @override
  void onDisconnect(VoidCallback handler) {}
  @override
  void connect() {}
  @override
  void reconnect() {}
  @override
  void dispose() => disposed = true;
}

void main() {
  connectTestSetUpAll();
  setUp(() async {
    await setUpConnectEnv();
    ConnectCustomerCallApi.callTenants.clear();
    ConnectLinkInbox.take();
  });

  group('hợp đồng gọi khách: mô hình + push', () {
    test('CallState đọc khối connect; không có conversationId cấp ngoài thì lấy hội thoại Connect', () {
      final s = CallState.tryParse(_call())!;
      expect(s.isConnect, isTrue);
      expect(s.conversationId, 'conv-direct');
      expect(s.connect!.customerName, 'Phạm Quốc Khách');
      expect(s.connect!.tenantCode, 'demo');
      expect(s.connect!.customerCalled, isFalse);
      expect(CallState.tryParse({..._call(), 'connect': null})!.isConnect, isFalse, reason: 'cuộc gọi nội bộ không đổi');
    });

    test('push connect.call.incoming/cancelled là gói cuộc gọi (không phải tin), dòng phụ là tên doanh nghiệp, không có chữ "nhóm"', () {
      final data = {
        'type': 'connect.call.incoming',
        'module': 'connect',
        'callId': 'c1',
        'conversationId': 'conv-direct',
        'tenantCode': 'SAVINA',
        'businessName': 'SAVINA',
        'media': 'video',
        'fromName': 'Hồ Thọ',
        'ringTimeoutMs': '40000',
        'expiresAt': DateTime.now().toUtc().add(const Duration(seconds: 40)).toIso8601String(),
        'deepLink': '/savina/chat/conv-direct',
      };
      expect(classifyCallPush(data), CallPushKind.incoming);
      final p = CallPushIncoming.tryParse(data)!;
      expect(p.tenantCode, 'savina');
      expect(p.isGroup, isFalse);
      expect(p.body, 'Cuộc gọi video đến · SAVINA');
      expect(classifyCallPush({'type': 'connect.call.cancelled', 'callId': 'c1'}), CallPushKind.cancelled);
      expect(ConnectLink.fromPushData(data), isNull, reason: 'chuông không được định tuyến như thông báo tin');
      // Phía nhân viên: call.incoming kind=connect, groupName "Khách hàng".
      final staff = CallPushIncoming.tryParse({...data, 'type': 'call.incoming', 'kind': 'connect', 'groupName': 'Khách hàng', 'businessName': null})!;
      expect(staff.body, 'Cuộc gọi video đến · Khách hàng');
    });

    test('tin kind=call của hội thoại Connect thành thẻ cuộc gọi trong khung chat', () {
      final m = parseMessage({'id': 'm1', 'conversationId': 'conv-direct', 'senderId': 'staff-1', 'kind': 'call', 'body': 'Cuộc gọi thoại · 05:12', 'createdAt': '2026-12-18T02:05:00Z', 'call': {'callId': 'c1', 'media': 'audio', 'durationSeconds': 312}});
      final chat = connectMessageToChat(m);
      expect(chat.kind, 'call');
      expect(chat.call!['durationSeconds'], 312);
    });

    test('nhân viên gọi khách: thẻ vào phòng trả kèm được cất để vào phòng ngay', () {
      final tokens = <String, CallTokenResponse>{};
      final ack = connectInviteAckOf({'ok': true, 'call': _call(), 'token': _token}, tokens);
      expect(ack.ok, isTrue);
      expect(tokens['call-1']!.token, 'tkn');
      final fail = connectInviteAckOf({'ok': false, 'error': 'unavailable', 'message': 'Chưa có nhân viên nhận cuộc gọi, bạn hãy nhắn tin.'}, tokens);
      expect((fail.ok, fail.error), (false, 'unavailable'));
      expect(kConnectCallPrefix, 'connect:');
    });
  });

  group('ConnectCustomerCallApi (khách, /api/connect/v1/calls)', () {
    late List<String> sent;
    late Map<String, Object? Function(String tenant, Object? data)> routes;

    ConnectCustomerCallApi api({String tenant = 'demo'}) => ConnectCustomerCallApi(
      tenantCode: tenant,
      tenants: () => ['demo', 'abc'],
      send: (t, method, path, {data}) async {
        sent.add('$t $method $path');
        final r = routes['$method $path'];
        if (r == null) throw const ConnectApiException(status: 404);
        return r(t, data);
      },
    );

    setUp(() {
      sent = [];
      routes = {};
    });

    test('khách gọi: POST calls -> vào phòng bằng thẻ trả kèm (không xin lại thẻ)', () async {
      routes['POST /api/connect/v1/calls'] = (t, data) => {'ok': true, 'call': _call(caller: 'customer'), 'token': _token};
      final a = api();
      final ack = await a.invite('conv-direct', CallMedia.audio);
      expect(ack.ok, isTrue);
      expect((await a.token('call-1')).token, 'tkn');
      expect(sent, ['demo POST /api/connect/v1/calls']);
      expect(ConnectCustomerCallApi.tenantOf('call-1'), 'demo');
    });

    test('lỗi nghiệp vụ (HTTP 200 ok:false) trả câu của máy chủ', () async {
      routes['POST /api/connect/v1/calls'] = (t, data) => {'ok': false, 'error': 'unavailable', 'message': 'Chưa có nhân viên nhận cuộc gọi, bạn hãy nhắn tin.'};
      final ack = await api().invite('conv-direct', CallMedia.video);
      expect(ack.ok, isFalse);
      expect(ack.message, 'Chưa có nhân viên nhận cuộc gọi, bạn hãy nhắn tin.');
    });

    test('Nghe trên CallKit (không biết doanh nghiệp): thử doanh nghiệp đang gắn, not_found thì thử doanh nghiệp khác', () async {
      routes['POST /api/connect/v1/calls/call-9/accept'] = (t, data) => t == 'abc' ? {'ok': true, 'call': _call(id: 'call-9', status: 'active', tenant: 'abc'), 'token': _token} : {'ok': false, 'error': 'not_found', 'message': 'Không thấy'};
      final r = await api().acceptWithToken('call-9');
      expect(r.ack.ok, isTrue);
      expect(r.token!.token, 'tkn');
      expect(sent, ['demo POST /api/connect/v1/calls/call-9/accept', 'abc POST /api/connect/v1/calls/call-9/accept']);
      expect(ConnectCustomerCallApi.tenantOf('call-9'), 'abc');
      // Lần sau đi thẳng doanh nghiệp đã biết.
      routes['POST /api/connect/v1/calls/call-9/end'] = (t, data) => {'ok': true};
      sent.clear();
      await api().end('call-9');
      expect(sent, ['abc POST /api/connect/v1/calls/call-9/end']);
    });

    test('nhịp tim, từ chối, cấu hình, chuông đang đổ', () async {
      routes['POST /api/connect/v1/calls/call-1/heartbeat'] = (t, data) => {'ok': true, 'call': _call(status: 'active')};
      routes['POST /api/connect/v1/calls/call-1/decline'] = (t, data) => {'ok': true};
      routes['GET /api/connect/v1/calls/config'] = (t, data) => {'enabled': true, 'maxParticipants': 2};
      routes['GET /api/connect/v1/calls/ringing'] = (t, data) => {'items': [{'call': _call(), 'ringTimeoutMs': 30000, 'ringOn': 'all'}]};
      final a = api();
      expect((await a.heartbeat('call-1')).call!.status, 'active');
      expect((await a.decline('call-1')).error, 'done');
      expect((await a.config())!.enabled, isTrue);
      expect((await a.ringing()).single.call.callId, 'call-1');
      expect((await a.add('call-1', ['x'])).error, 'not_supported', reason: 'cuộc gọi khách không mời thêm người');
    });

    test('mất mạng: báo "chưa kết nối" để bộ điều khiển thử lại', () async {
      final a = ConnectCustomerCallApi(tenantCode: 'demo', tenants: () => ['demo'], send: (t, m, p, {data}) async => throw const ConnectApiException(network: true));
      final ack = await a.heartbeat('call-1');
      expect(ack.error, 'unavailable');
    });
  });

  group('ConnectCallBinding (phiên cuộc gọi của khách)', () {
    test('nghe socket mọi doanh nghiệp: chuông của doanh nghiệp đang mở giao cho CallService; doanh nghiệp khác thì chuyển doanh nghiệp', () async {
      final sockets = <String, _FakeSocket>{};
      final switched = <String>[];
      final b = ConnectCallBinding(
        session: kTestSession,
        wallet: const [kTestSession, kTestSessionAbc],
        connectApi: ConnectCustomerCallApi(tenantCode: 'demo', tenants: () => ['demo', 'abc'], send: (t, m, p, {data}) async => {'items': []}),
        switchTenant: (t) async => switched.add(t),
        socketFactory: (token) => sockets[token] = _FakeSocket(),
      );
      expect(b.me, 'cust-1');
      expect(b.isCustomer, isTrue);
      final got = <Map<String, dynamic>>[];
      final off = b.listen(kCallIncomingEvent, got.add);
      expect(sockets.keys.toSet(), {'tok', 'tok-abc'}, reason: 'một socket mỗi doanh nghiệp, bằng thẻ của doanh nghiệp đó');

      sockets['tok']!.handlers[kCallIncomingEvent]!({'call': _call(), 'ringTimeoutMs': 40000});
      expect(got, hasLength(1));
      expect(switched, isEmpty);

      sockets['tok-abc']!.handlers[kCallIncomingEvent]!({'call': _call(id: 'call-abc', tenant: 'abc', customer: 'cust-abc-1'), 'ringTimeoutMs': 40000});
      expect(got, hasLength(1), reason: 'không giao chuông của doanh nghiệp khác cho phiên này');
      await Future<void>.delayed(Duration.zero);
      expect(switched, ['abc']);
      expect(ConnectCustomerCallApi.tenantOf('call-abc'), 'abc');

      expect(await b.redirectIfForeign(tenantCode: 'demo'), isFalse);
      expect(await b.redirectIfForeign(tenantCode: 'abc'), isTrue);
      expect(await b.redirectIfForeign(tenantCode: 'khac'), isFalse, reason: 'không có trong ví');
      off();
      b.dispose();
      expect(sockets.values.every((s) => s.disposed), isTrue);
    });

    test('cuộc gọi kết thúc thì ghi nhật ký tab Cuộc gọi', () async {
      final sockets = <String, _FakeSocket>{};
      final b = ConnectCallBinding(
        session: kTestSession,
        wallet: const [kTestSession],
        connectApi: ConnectCustomerCallApi(tenantCode: 'demo', tenants: () => ['demo'], send: (t, m, p, {data}) async => null),
        switchTenant: (_) async {},
        socketFactory: (token) => sockets[token] = _FakeSocket(),
      );
      b.listen(kCallStateEvent, (_) {});
      sockets['tok']!.handlers[kCallStateEvent]!(_call(status: 'ended', answeredAt: '2026-12-18T02:00:10Z', endedAt: '2026-12-18T02:05:22Z'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final e = ConnectCallLog.instance.entries.value.single;
      expect((e.name, e.businessName, e.outgoing, e.answered, e.durationSeconds), ('Nguyễn Văn An', 'Công ty Demo', false, true, 312));
      b.dispose();
    });
  });

  testWidgets('tab Cuộc gọi: nhật ký (nhỡ / thời lượng); bấm một dòng mở lại hội thoại', (tester) async {
    await setScreen(tester, width: 360, height: 800);
    final auth = TestAuth();
    await auth.addWalletSession(kTestSession);
    await ConnectCallLog.instance.add(ConnectCallLogEntry(callId: 'c1', tenantCode: 'demo', conversationId: 'conv-direct', name: 'Nguyễn Văn An', businessName: 'Công ty Demo', video: false, outgoing: false, answered: false, at: DateTime.now()));
    await ConnectCallLog.instance.add(ConnectCallLogEntry(callId: 'c2', tenantCode: 'demo', conversationId: 'conv-direct', name: 'Nguyễn Văn An', businessName: 'Công ty Demo', video: true, outgoing: true, answered: true, at: DateTime.now(), durationSeconds: 75));
    await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
    await settle(tester);
    await tester.tap(find.text('Cuộc gọi').last);
    await settle(tester);
    expect(find.text('Thoại · Nhỡ'), findsOneWidget);
    expect(find.text('Video · 01:15'), findsOneWidget);
    await tester.tap(find.byKey(const Key('call_c1')));
    await settle(tester, frames: 10);
    expect(find.text('Chào chị, anh gửi báo giá trong chiều nay nhé.'), findsWidgets, reason: 'mở đúng hội thoại');
    expect(connectCallDuration(3725), '1:02:05');
  });

  group('link mời mở app', () {
    test('mở NGUỘI bằng App Links: Flutter chỉ đưa đường dẫn -> vẫn nhận link mời/QR thiết bị, không lẫn đường dẫn ERP', () {
      expect(ConnectLink.tryParsePath('/savina/moi/AB12')!.inviteCode, 'AB12');
      expect(ConnectLink.tryParsePath('/savina/chung/ORG1?utm=zalo')!.isShared, isTrue);
      expect(ConnectLink.tryParsePath('/savina/nhom/G1')!.isGroupLink, isTrue);
      expect(ConnectLink.tryParsePath('/ghep/XYZ')!.deviceCode, 'XYZ');
      expect(ConnectLink.tryParsePath('/chat/conv-1'), isNull);
      expect(ConnectLink.tryParsePath('/modules/hrm/approvals'), isNull);
      expect(ConnectLink.tryParsePath('/savina/chat/c1'), isNull, reason: 'link hội thoại dạng đường dẫn có thể trùng ERP');
      expect(DeepLinkService.normalizeToWebPath('/savina/moi/AB12'), isNull, reason: 'không coi là đường dẫn ERP');
      expect(DeepLinkService.normalizeToWebPath('/chat/conv-1'), '/chat/conv-1');
      expect(ConnectLinkRouter.handleIncomingLink('/savina/moi/AB12', auth: TestAuth()), isTrue);
      expect(ConnectLinkInbox.take()!.inviteCode, 'AB12');
    });

    testWidgets('đã kết nối doanh nghiệp đó: mở lại link mời là vào thẳng chat (không hỏi tên)', (tester) async {
      await setScreen(tester, width: 360, height: 800);
      final auth = TestAuth();
      await auth.addWalletSession(kTestSession);
      await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
      await settle(tester);
      ConnectLinkInbox.pending.value = ConnectLink.tryParse('https://connect.svndts.com/demo/moi/KH-ANH');
      await settle(tester, frames: 10);
      expect(find.byType(InviteStartScreen), findsNothing);
      expect(find.text('Chào chị, anh gửi báo giá trong chiều nay nhé.'), findsWidgets);
    });

    testWidgets('khách đã có doanh nghiệp: nút quét QR thêm doanh nghiệp mới -> màn "Trò chuyện với ..." -> Bắt đầu -> chat', (tester) async {
      await setScreen(tester, width: 360, height: 800);
      final auth = TestAuth();
      await auth.addWalletSession(kTestSession);
      await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
      await settle(tester);
      await tester.tap(find.byKey(const Key('customerAddWorkspace')));
      await settle(tester);
      expect(find.byKey(const Key('fakeCamera')), findsOneWidget);
      fakeCameraScan!('https://connect.svndts.com/abc/moi/ABC-1');
      await settle(tester, frames: 10);
      expect(find.text('Trò chuyện với ABC Logistics'), findsOneWidget);
      await tester.tap(find.byKey(const Key('inviteStart')));
      await settle(tester, frames: 14);
      expect(auth.customerWallet.map((s) => s.tenantCode).toSet(), {'demo', 'abc'});
      expect(find.text('Hàng của chị đã về kho ABC.'), findsWidgets, reason: 'vào thẳng chat doanh nghiệp mới');
      expect(find.byType(CustomerShell, skipOffstage: false), findsOneWidget, reason: 'không dựng vỏ thứ hai');
    });
  });

  testWidgets('màn kết nối: có chữ trong bộ nhớ tạm thì HỎI trước ("Dùng link đã sao chép?"), chỉ đọc khi bấm', (tester) async {
    await setScreen(tester, width: 360, height: 800);
    var reads = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.hasStrings') return {'value': true};
      if (call.method == 'Clipboard.getData') {
        reads++;
        return {'text': 'https://connect.svndts.com/abc/moi/ABC-1'};
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(wrapApp(auth: TestAuth(), home: const CustomerEntryScreen()));
    await settle(tester);
    expect(find.byKey(const Key('entryClipboard')), findsOneWidget);
    expect(reads, 0, reason: 'chưa bấm thì không đọc bộ nhớ tạm');
    await tester.tap(find.byKey(const Key('entryClipboard')));
    await settle(tester, frames: 10);
    expect(reads, 1);
    expect(find.text('Trò chuyện với ABC Logistics'), findsOneWidget);
  });

  test('giờ trong danh sách và xem trước tin', () {
    final now = DateTime(2026, 12, 18, 10);
    expect(connectListTime(DateTime(2026, 12, 18, 9, 5), now: now), '09:05');
    expect(connectListTime(DateTime(2026, 12, 17, 9), now: now), 'Hôm qua');
    expect(connectListTime(DateTime(2026, 12, 14, 9), now: now), 'T2');
    expect(connectListTime(DateTime(2026, 12, 1), now: now), '01/12');
    final c = ConnectConversation(
      id: 'x',
      kind: ConnectConversationKind.direct,
      title: 'A',
      participants: const [ConnectParticipant(id: 's', displayName: 'Hồ Thọ', isStaff: true)],
      lastMessage: ConnectMessage(id: 'm', conversationId: 'x', senderId: 's', body: 'Em gửi anh báo giá ạ', createdAt: now),
    );
    expect(connectPreviewText(c, selfId: 'me', alwaysSender: true), 'Hồ Thọ: Em gửi anh báo giá ạ');
    expect(connectPreviewText(c, selfId: 's'), 'Bạn: Em gửi anh báo giá ạ');
  });

  group('nút gọi ở đầu khung chat Connect', () {
    testWidgets('khách, chat 1-1: máy chủ bật gọi -> luôn có Gọi thoại + Gọi video trên đầu; Tìm / Nhắc hẹn nằm trong menu ⋯', (tester) async {
      await setScreen(tester, width: 320, height: 760);
      attachFakeCalls(me: 'cust-1');
      final auth = TestAuth();
      await auth.addWalletSession(kTestSession);
      await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
      await settle(tester);
      await tester.tap(find.text('Công ty Demo'));
      await settle(tester, frames: 10);
      expect(find.byKey(const Key('connectCallAudio')), findsOneWidget);
      expect(find.byKey(const Key('connectCallVideo')), findsOneWidget);
      expect(find.byIcon(Icons.search_rounded), findsNothing, reason: 'Tìm đã vào menu');
      expect(find.byIcon(Icons.alarm_rounded), findsNothing, reason: 'Nhắc hẹn đã vào menu');
      expect(find.text('Nguyễn Văn An'), findsWidgets, reason: 'tên nhân viên vẫn đủ chỗ ở 320px');
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('chatToolsMenu')));
      await settle(tester);
      expect(find.byKey(const Key('chatToolsSearch')), findsOneWidget);
    });

    testWidgets('máy chủ tắt gọi (calls/config.enabled = false) thì ẩn nút gọi; nhóm khách không có gọi thật', (tester) async {
      await setScreen(tester, width: 390, height: 760);
      attachFakeCalls(me: 'cust-1', enabled: false);
      final auth = TestAuth();
      await auth.addWalletSession(kTestSession);
      await tester.pumpWidget(wrapApp(auth: auth, home: const CustomerShell()));
      await settle(tester);
      await tester.tap(find.text('Công ty Demo'));
      await settle(tester, frames: 10);
      expect(find.byKey(const Key('connectCallAudio')), findsNothing);
      Navigator.of(tester.element(find.byKey(const Key('chatToolsMenu')))).pop();
      await settle(tester);
      CallService.instance.controller.value!.setConfig(const CallConfig(enabled: true, maxParticipants: 2));
      await tester.tap(find.text('Nhóm dự án ABC'));
      await settle(tester, frames: 10);
      expect(find.byKey(const Key('connectCallAudio')), findsNothing, reason: 'nhóm: hợp đồng chưa gọi được');
    });

    testWidgets('nhân viên, chat khách 1-1: có Gọi thoại + Gọi video; phiên khách không thấy nút của nhân viên', (tester) async {
      await setScreen(tester, width: 320, height: 760);
      attachFakeCalls(me: 'staff-1', customer: false);
      final auth = TestAuth(staff: true, grants: {'connect.inbox.view', 'connect.inbox.manage'});
      await tester.pumpWidget(wrapApp(auth: auth, home: const Scaffold(body: ConnectInboxView())));
      await settle(tester);
      await tester.tap(find.byKey(const Key('inbox_conv-direct')));
      await settle(tester, frames: 10);
      expect(find.byKey(const Key('connectCallAudio')), findsOneWidget);
      expect(find.byKey(const Key('connectCallVideo')), findsOneWidget);
      expect(find.byKey(const Key('caseBanner')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
