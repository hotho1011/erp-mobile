import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/features/connect/data/api/api_connect_repositories.dart';
import 'package:power_quality_analysis/features/connect/data/api/connect_parsers.dart';
import 'package:power_quality_analysis/features/connect/data/api/connect_api_client.dart';
import 'package:power_quality_analysis/features/connect/data/api/connect_http.dart';
import 'package:power_quality_analysis/features/connect/data/api/connect_realtime.dart';
import 'package:power_quality_analysis/features/connect/data/api/staff_connect_api.dart';
import 'package:power_quality_analysis/features/connect/data/connect_chat_mapper.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_models.dart';

import 'connect_test_support.dart';
import 'fake_connect_server.dart';

const _base = 'https://connect.test';

class _Access implements ConnectSessionAccess {
  _Access(this.current);
  CustomerSession? current;
  int refreshCalls = 0;
  Future<CustomerSession?> Function(CustomerSession)? onRefresh;

  @override
  CustomerSession? get active => current;

  @override
  Future<CustomerSession?> refresh(CustomerSession expired) async {
    refreshCalls++;
    final next = onRefresh == null ? null : await onRefresh!(expired);
    current = next;
    return next;
  }
}

Map<String, dynamic> _sessionJson({String tenant = 'ABC', String access = 'cx1.new', String refresh = 'r.new', bool verified = false, String? joined}) => {
  'profile': {'id': 'acc-1', 'verification': verified ? 'verified' : 'guest', 'displayName': 'Chị Lan', 'tenantCode': tenant, 'tenantName': 'Công ty ABC', 'logoUrl': null, 'phoneMasked': ''},
  'csrfToken': 'csrf',
  'accessToken': access,
  'refreshToken': refresh,
  'accessExpiresAt': '2026-12-17T10:00:00Z',
  'joinedConversationId': joined,
};

Map<String, dynamic> _msg(String id, String sender, String body, {Map<String, dynamic>? reply, List<Map<String, dynamic>> reactions = const []}) => {
  'id': id, 'conversationId': 'c1', 'senderId': sender, 'kind': 'text', 'body': body, 'mentions': [], 'replyTo': reply, 'attachments': [], 'reactions': reactions,
  'systemEvent': null, 'clientId': null, 'isEdited': false, 'isDeleted': false, 'createdAt': '2026-12-16T09:00:00Z', 'updatedAt': '2026-12-16T09:00:00Z',
  'senderType': sender == 'acc-1' ? 'customer' : 'staff', 'senderName': 'x', 'seq': 1,
};

void main() {
  connectTestSetUpAll();
  late FakeConnectServer server;
  late _Access access;
  late ConnectApiClient client;
  const session = CustomerSession(accountId: 'acc-1', displayName: 'Chị Lan', tenantCode: 'abc', tenantName: 'Công ty ABC', accessToken: 'cx1.old', refreshToken: 'r.old');

  setUp(() {
    server = FakeConnectServer();
    access = _Access(session);
    client = ConnectApiClient(access: access, dio: server.dio(_base), uploadDio: server.dio('https://files.test'));
  });

  group('đăng nhập / ví phiên', () {
    test('guest/start: đường dẫn, header mobile, KHÔNG Bearer/cookie; đọc thẻ doanh nghiệp', () async {
      server.reply('POST /api/connect/v1/guest/start', _sessionJson(joined: 'c9'));
      final s = await ApiConnectAuthRepository(client).startWithInvite(tenantCode: 'abc', inviteCode: 'KH1', displayName: ' Chị Lan ');
      final r = server.requests.single;
      expect(r.uri.host, 'connect.test');
      expect(r.header('x-connect-client'), 'mobile');
      expect(r.header('authorization'), isNull);
      expect(r.header('cookie'), isNull);
      expect(r.body, {'tenantCode': 'abc', 'invitationCode': 'KH1', 'displayName': 'Chị Lan', 'platform': r.body['platform']});
      expect(s.tenantCode, 'abc');
      expect(s.accessToken, 'cx1.new');
      expect(s.refreshToken, 'r.new');
      expect(s.joinedConversationId, 'c9');
      expect(s.verified, isFalse);
    });

    test('portal + lời mời: tên khách điền sẵn; mã sai -> lỗi CHUNG', () async {
      server.reply('GET /api/connect/v1/portal/abc', {'tenantCode': 'ABC', 'tenantName': 'Công ty ABC', 'logoUrl': null, 'channels': {'zalo': true}, 'invitation': {'kind': 'tenant', 'label': 'x', 'inviteeName': 'Anh Bình'}});
      final repo = ApiConnectAuthRepository(client);
      final p = await repo.resolveInvite('abc', inviteCode: 'KH1');
      expect(server.requests.single.uri.queryParameters['invitation'], 'KH1');
      expect(p.inviteeName, 'Anh Bình');
      expect(p.tenant.name, 'Công ty ABC');
      expect((await repo.loginOptions(tenantCode: 'abc')).phoneVerificationAvailable, isTrue);
      server.reply('GET /api/connect/v1/portal/abc', {'tenantCode': 'ABC', 'tenantName': 'Công ty ABC', 'channels': {'zalo': false}, 'invitation': null});
      await expectLater(repo.resolveInvite('abc', inviteCode: 'het-han'), throwsA(isA<ConnectAuthException>().having((e) => e.error, 'error', ConnectAuthError.invalidRequest)));
      expect((await repo.loginOptions(tenantCode: 'abc')).phoneVerificationAvailable, isFalse, reason: 'OA chưa cấu hình thì ẩn xác minh số');
      // Chưa có mã doanh nghiệp (màn "Kết nối doanh nghiệp"): hỏi tuỳ chọn chung.
      server.reply('GET /api/connect/v1/auth/options', {'channels': {'zalo': false}, 'captchaSiteKey': null});
      expect((await repo.loginOptions()).phoneVerificationAvailable, isFalse);
      expect(server.requests.last.uri.path, '/api/connect/v1/auth/options');
      server.reply('GET /api/connect/v1/auth/options', {'channels': {'zalo': true}, 'captchaSiteKey': null});
      expect((await repo.loginOptions()).phoneVerificationAvailable, isTrue);
    });

    test('Bearer thẻ doanh nghiệp + 401 -> làm mới MỘT lần rồi gọi lại với thẻ mới', () async {
      server.on('GET /api/connect/v1/chat/unread', (r) => r.header('authorization') == 'Bearer cx1.old' ? const FakeReply(401, {'statusCode': 401, 'code': 'unauthorized', 'message': 'Hết hạn'}) : const FakeReply(200, {'unreadTotal': 3, 'conversations': []}));
      access.onRefresh = (s) async => s.copyWith(accessToken: 'cx1.fresh', refreshToken: 'r.fresh');
      final counts = await ApiConnectAuthRepository(client).unreadCounts([session]);
      expect(counts, {'abc': 3});
      expect(access.refreshCalls, 1);
      final gets = server.requests.where((r) => r.path.endsWith('/unread')).toList();
      expect(gets.map((r) => r.header('authorization')), ['Bearer cx1.old', 'Bearer cx1.fresh']);
      expect(gets.every((r) => r.header('x-connect-client') == 'mobile'), isTrue);
      expect(gets.every((r) => r.header('x-connect-csrf') == null && r.header('cookie') == null), isTrue, reason: 'Bearer miễn CSRF, không gửi cookie');
    });

    test('làm mới thất bại -> ném 401 cho tầng trên (không lặp vô hạn); nhiều lời gọi 401 cùng lúc chỉ làm mới một lần', () async {
      server.reply('GET /api/connect/v1/me', {'statusCode': 401, 'code': 'unauthorized', 'message': 'x'}, status: 401);
      access.onRefresh = (s) async => null;
      final futures = [for (var i = 0; i < 3; i++) client.call('GET', '/api/connect/v1/me').then<Object?>((v) => v, onError: (e) => e)];
      final results = await Future.wait(futures);
      expect(results.every((e) => e is ConnectApiException && e.unauthorized), isTrue);
      expect(access.refreshCalls, 1, reason: 'single-flight');
    });

    test('refreshSession: gửi refreshToken, không Bearer; thẻ hết hạn/bị thu hồi -> null', () async {
      server.reply('POST /api/connect/v1/auth/refresh', _sessionJson(access: 'cx1.2', refresh: 'r.2'));
      final repo = ApiConnectAuthRepository(client);
      final fresh = await repo.refreshSession(session);
      expect(fresh!.accessToken, 'cx1.2');
      expect(server.requests.single.body, {'refreshToken': 'r.old'});
      expect(server.requests.single.header('authorization'), isNull);
      server.reply('POST /api/connect/v1/auth/refresh', {'statusCode': 401}, status: 401);
      expect(await repo.refreshSession(session), isNull);
    });

    test('lỗi mạng và 429 được đổi sang lỗi đăng nhập chung', () async {
      final repo = ApiConnectAuthRepository(client);
      server.offline = true;
      await expectLater(repo.startWithInvite(tenantCode: 'abc', inviteCode: 'x', displayName: 'A'), throwsA(isA<ConnectAuthException>().having((e) => e.error, 'e', ConnectAuthError.network)));
      server.offline = false;
      server.reply('POST /api/connect/v1/auth/otp/request', {'statusCode': 429, 'message': 'Quá nhiều'}, status: 429);
      await expectLater(repo.requestLoginOtp(phone: '0901234567'), throwsA(isA<ConnectAuthException>().having((e) => e.error, 'e', ConnectAuthError.rateLimited)));
      server.reply('POST /api/connect/v1/auth/otp/request', {'requestId': 'rq1', 'expiresInSeconds': 300, 'resendAfterSeconds': 30});
      final c = await repo.requestLoginOtp(phone: '0901234567');
      expect((c.id, c.maskedTarget, c.resendAfter.inSeconds), ('rq1', '09******67', 30));
      server.reply('POST /api/connect/v1/auth/otp/verify', {'statusCode': 400, 'message': 'sai'}, status: 400);
      await expectLater(repo.confirmLoginOtp(challengeId: 'rq1', code: '000000'), throwsA(isA<ConnectAuthException>().having((e) => e.error, 'e', ConnectAuthError.otpRejected)));
    });

    test('OTP đăng nhập thành công: thẻ danh tính + doanh nghiệp; đổi thẻ theo doanh nghiệp bằng Bearer danh tính', () async {
      server.reply('POST /api/connect/v1/auth/otp/verify', {
        'identity': {'id': 'id-1', 'displayName': 'Lan', 'phoneMasked': '09***67'}, 'csrfToken': 'c', 'accessToken': 'cid1.a', 'refreshToken': 'r.id', 'accessExpiresAt': '2026-12-17T10:00:00Z',
        'tenants': [{'tenantCode': 'ABC', 'tenantName': 'Công ty ABC', 'logoUrl': null, 'unread': 2}, {'tenantCode': 'xyz', 'tenantName': 'XYZ', 'logoUrl': null, 'unread': 0}],
        'pendingInvitation': null, 'session': null,
      });
      final repo = ApiConnectAuthRepository(client);
      await repo.requestLoginOtp(phone: '0901234567').catchError((_) => throw 'x').then((_) {}, onError: (_) {});
      final id = await repo.confirmLoginOtp(challengeId: 'rq1', code: '123456');
      expect(id.accessToken, 'cid1.a');
      expect(id.workspaces.map((w) => (w.tenantCode, w.unreadCount)), [('abc', 2), ('xyz', 0)]);
      server.reply('POST /api/connect/v1/identity/tenants/abc/token', _sessionJson(verified: true));
      final s = await repo.openVerifiedWorkspace(id, 'abc');
      final req = server.requests.last;
      expect(req.header('authorization'), 'Bearer cid1.a');
      expect(s.verified, isTrue);
    });

    test('ghép thiết bị: start -> QR /ghep/<mã>; poll claim; máy cũ xem + duyệt bằng Bearer', () async {
      server.reply('POST /api/connect/v1/pairing/start', {'pairingId': 'p1', 'code': 'ABCD2345', 'pollSecret': 'sec', 'expiresInSeconds': 120});
      final repo = ApiConnectAuthRepository(client);
      final req = await repo.startDeviceLogin(deviceName: 'Máy mới');
      expect(req.link, 'https://connect.svndts.com/ghep/ABCD2345');
      expect(server.requests.last.header('authorization'), isNull);

      server.reply('POST /api/connect/v1/pairing/claim', {'status': 'pending'});
      expect((await repo.pollDeviceLogin('p1')).state, ConnectDeviceLoginState.pending);
      expect(server.requests.last.body, {'pairingId': 'p1', 'pollSecret': 'sec'});
      server.reply('POST /api/connect/v1/pairing/claim', {'status': 'approved', 'session': _sessionJson()});
      final st = await repo.pollDeviceLogin('p1');
      expect(st.state, ConnectDeviceLoginState.approved);
      expect(st.sessions.single.accessToken, 'cx1.new');
      server.reply('POST /api/connect/v1/pairing/claim', {'status': 'denied'});
      expect((await repo.pollDeviceLogin('p1')).state, ConnectDeviceLoginState.expired, reason: 'đã nhận thì bí mật bị bỏ');

      server.reply('GET /api/connect/v1/pairing/ABCD2345', {'deviceName': 'Máy mới', 'userAgent': 'x', 'expiresAt': '2026-12-17T10:00:00Z'});
      server.reply('POST /api/connect/v1/pairing/ABCD2345/approve', null, status: 204);
      final prev = await repo.previewDeviceLogin(session, 'https://connect.svndts.com/ghep/ABCD2345');
      expect(prev.deviceName, 'Máy mới');
      await repo.answerDeviceLogin(session, 'abcd-2345', approve: true);
      expect(server.requests.last.path, '/api/connect/v1/pairing/ABCD2345/approve');
      expect(server.requests.last.header('authorization'), 'Bearer cx1.old');
    });

    test('thiết bị: danh sách phiên + thu hồi từ xa; đăng ký push dùng token FCM', () async {
      server.reply('GET /api/connect/v1/sessions', [{'id': 's1', 'platform': 'android', 'userAgent': 'x', 'createdAt': '2026-12-01T00:00:00Z', 'lastUsedAt': '2026-12-16T00:00:00Z', 'current': true}, {'id': 's2', 'platform': 'web', 'userAgent': 'x', 'createdAt': '2026-12-01T00:00:00Z', 'lastUsedAt': '2026-12-15T00:00:00Z', 'current': false}]);
      server.reply('DELETE /api/connect/v1/sessions/s2', null, status: 204);
      final repo = ApiConnectAuthRepository(client);
      final devices = await repo.listDevices(session);
      expect(devices.map((d) => (d.id, d.current)), [('s1', true), ('s2', false)]);
      await repo.revokeDevice(session, 's2');
      expect(server.requests.last.method, 'DELETE');

      server.reply('POST /api/connect/v1/devices', null, status: 204);
      server.reply('POST /api/connect/v1/devices/remove', null, status: 204);
      final push = ApiConnectPushRepository(client);
      await push.registerDevice(token: 'fcm-1', platform: 'android', deviceId: 'd');
      expect(server.requests.last.body, {'kind': 'fcm', 'platform': 'android', 'token': 'fcm-1'});
      await push.unregisterDevice(deviceId: 'd', token: 'fcm-1');
      expect(server.requests.last.path, '/api/connect/v1/devices/remove');
    });

    test('đăng xuất thẻ doanh nghiệp: POST auth/logout kèm Bearer; lỗi mạng bị bỏ qua', () async {
      server.reply('POST /api/connect/v1/auth/logout', null, status: 204);
      final repo = ApiConnectAuthRepository(client);
      await repo.leaveWorkspace(session);
      expect(server.requests.last.header('authorization'), 'Bearer cx1.old');
      server.offline = true;
      await repo.leaveWorkspace(session);
    });
  });

  group('chat khách', () {
    ApiConnectChatRepository repoOf() => ApiConnectChatRepository(CustomerChatTransport(client));

    test('danh sách hội thoại: 1-1 lấy tên người kia, nhóm lấy tiêu đề; chưa đọc; ghim/tắt tiếng', () async {
      server.reply('GET /api/connect/v1/chat/conversations', {
        'unreadTotal': 2,
        'items': [
          {'id': 'c1', 'kind': 'direct', 'title': null, 'peerUserId': 's1', 'memberIds': ['acc-1', 's1'], 'memberCount': 2, 'myRole': 'member', 'muted': true, 'pinnedAt': '2026-12-16T00:00:00Z', 'markedUnread': false, 'unreadCount': 2, 'unreadMentionCount': 0,
            'lastMessage': {'id': 'm1', 'senderId': 's1', 'kind': 'text', 'excerpt': 'Chào chị', 'attachmentCount': 0, 'hasImage': false, 'isDeleted': false, 'createdAt': '2026-12-16T09:00:00Z'}, 'lastMessageAt': '2026-12-16T09:00:00Z', 'createdAt': '2026-12-01T00:00:00Z',
            'people': [{'id': 'acc-1', 'type': 'customer', 'displayName': 'Chị Lan'}, {'id': 's1', 'type': 'staff', 'displayName': 'Nguyễn An'}]},
          {'id': 'g1', 'kind': 'group', 'title': 'Nhóm dự án', 'memberIds': [], 'memberCount': 3, 'myRole': 'deputy', 'muted': false, 'unreadCount': 0, 'unreadMentionCount': 0, 'lastMessage': null, 'lastMessageAt': null, 'createdAt': '2026-12-01T00:00:00Z', 'people': []},
        ],
      });
      final list = await repoOf().listConversations();
      expect(server.requests.single.path, '/api/connect/v1/chat/conversations');
      expect(list.map((c) => c.title), ['Nguyễn An', 'Nhóm dự án']);
      expect((list[0].unreadCount, list[0].pinned, list[0].muted, list[0].lastMessage!.body), (2, true, true, 'Chào chị'));
      expect(list[1].isGroup, isTrue);
      expect(list[1].myRole, ConnectRole.deputy);
    });

    test('trả lời một ảnh trong album: gửi replyToAttachmentId (chỉ khi có replyToId); đọc ảnh được trả lời', () async {
      final repo = repoOf();
      final reply = {
        'id': 'm1', 'senderId': 's1', 'excerpt': '[Ảnh 2/3]', 'isDeleted': false, 'hasAttachments': true, 'text': '',
        'attachment': {'id': 'a2', 'isImage': true, 'fileName': 'a2.jpg', 'contentType': 'image/jpeg'}, 'attachmentIndex': 1, 'attachmentCount': 3,
      };
      server.reply('POST /api/connect/v1/chat/conversations/c1/messages', {'message': _msg('m9', 'acc-1', 'cái này', reply: reply), 'droppedMentions': []});
      final m = await repo.sendMessage(conversationId: 'c1', body: 'cái này', clientId: 'cid-2', replyToId: 'm1', replyToAttachmentId: 'a2');
      final sent = Map<String, dynamic>.from(server.requests.last.body as Map)..remove('clientId');
      expect(sent, {'body': 'cái này', 'replyToId': 'm1', 'replyToAttachmentId': 'a2'});
      expect((m.replyTo!.attachment!.id, m.replyTo!.attachmentIndex, m.replyTo!.attachmentCount, m.replyTo!.text), ('a2', 1, 3, ''));
      await repo.sendMessage(conversationId: 'c1', body: 'x', clientId: 'cid-3', replyToAttachmentId: 'a2');
      expect((server.requests.last.body as Map).containsKey('replyToAttachmentId'), isFalse);
    });

    test('trang tin: trả lời, cảm xúc, ghim, mốc đã đọc, người; tải thêm gửi before + limit', () async {
      server.reply('GET /api/connect/v1/chat/conversations/c1/messages', {
        'conversation': {'id': 'c1', 'kind': 'direct', 'people': []}, 'hasMore': true,
        'messages': [_msg('m1', 's1', 'Chào chị'), _msg('m2', 'acc-1', 'Dạ', reply: {'id': 'm1', 'senderId': 's1', 'excerpt': 'Chào chị', 'isDeleted': false, 'hasAttachments': false}, reactions: [{'reaction': 'love', 'userIds': ['s1']}])],
        'members': [{'userId': 's1', 'role': 'owner', 'lastReadAt': '2026-12-16T09:30:00Z', 'lastDeliveredAt': null}],
        'people': [{'id': 's1', 'type': 'staff', 'displayName': 'Nguyễn An'}, {'id': 'acc-1', 'type': 'customer', 'displayName': 'Chị Lan'}],
        'pins': [{'message': _msg('m1', 's1', 'Chào chị'), 'pinnedBy': 's1', 'pinnedAt': '2026-12-16T09:10:00Z'}],
      });
      final page = await repoOf().loadMessages('c1', beforeId: 'm0');
      expect(server.requests.single.uri.queryParameters, {'limit': '30', 'before': 'm0'});
      expect(page.hasMore, isTrue);
      expect(page.messages[1].replyTo!.excerpt, 'Chào chị');
      expect(page.messages[1].reactions['love'], ['s1']);
      expect(page.pins.single.message.id, 'm1');
      expect(page.participants.firstWhere((p) => p.id == 's1').isStaff, isTrue);
      expect(page.participants.firstWhere((p) => p.id == 's1').role, ConnectRole.owner);
      expect(page.readMarkers.single.lastReadAt, isNotNull);
    });

    test('gửi, sửa, thu hồi, cảm xúc, ghim, chuyển tiếp, đã đọc, tìm: đúng đường dẫn + thân + Bearer', () async {
      final repo = repoOf();
      server.reply('POST /api/connect/v1/chat/conversations/c1/messages', {'message': _msg('m9', 'acc-1', 'Xin chào'), 'droppedMentions': []});
      final m = await repo.sendMessage(conversationId: 'c1', body: 'Xin chào', clientId: 'cid-1', replyToId: 'm1', mentions: const ['s1']);
      expect(m.id, 'm9');
      // Máy chủ chỉ nhận clientId dạng UUID: mã `mob-...` / `cid-1` của màn chat được đổi sang UUID, gửi lại cùng mã thì cùng UUID.
      final sent = Map<String, dynamic>.from(server.requests.last.body as Map);
      final wire = sent.remove('clientId') as String;
      expect(wire, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      expect(sent, {'body': 'Xin chào', 'replyToId': 'm1', 'mentions': ['s1']});
      await repo.sendMessage(conversationId: 'c1', body: 'Xin chào', clientId: 'cid-1', replyToId: 'm1', mentions: const ['s1']);
      expect((server.requests.last.body as Map)['clientId'], wire);
      const uuid = '0b1e2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d';
      await repo.sendMessage(conversationId: 'c1', body: 'Xin chào', clientId: uuid);
      expect((server.requests.last.body as Map)['clientId'], uuid);

      server.reply('PATCH /api/connect/v1/chat/messages/m9', _msg('m9', 'acc-1', 'Sửa'));
      await repo.editMessage('m9', 'Sửa');
      expect(server.requests.last.body, {'body': 'Sửa'});
      server.reply('DELETE /api/connect/v1/chat/messages/m9', null, status: 204);
      await repo.recallMessage('m9');
      server.reply('PUT /api/connect/v1/chat/messages/m9/reaction', _msg('m9', 'acc-1', 'x'));
      await repo.reactToMessage('m9', 'like');
      expect(server.requests.last.body, {'reaction': 'like'});
      server.reply('PUT /api/connect/v1/chat/messages/m9/pin', {'pins': [{'message': _msg('m9', 'acc-1', 'x'), 'pinnedBy': 'acc-1', 'pinnedAt': '2026-12-16T09:10:00Z'}]});
      expect((await repo.setMessagePinned('c1', 'm9', true)).single.message.id, 'm9');
      server.reply('DELETE /api/connect/v1/chat/messages/m9/pin', {'pins': []});
      expect(await repo.setMessagePinned('c1', 'm9', false), isEmpty);
      server.reply('POST /api/connect/v1/chat/messages/m9/forward', {'messages': []});
      await repo.forwardMessage('m9', ['c2']);
      expect(server.requests.last.body, {'conversationIds': ['c2']});
      server.reply('POST /api/connect/v1/chat/conversations/c1/read', {'lastReadSeq': 5});
      await repo.markRead('c1', 'm9');
      server.reply('GET /api/connect/v1/chat/conversations/c1/messages/search', {'messages': [_msg('m1', 's1', 'Chào chị')], 'hasMore': false});
      expect((await repo.searchMessages('c1', 'chào')).messages.single.body, 'Chào chị');
      expect(server.requests.last.uri.queryParameters['q'], 'chào');
      server.reply('PATCH /api/connect/v1/chat/conversations/c1', _msg('x', 'x', 'x'));
      await repo.setConversationPinned('c1', true);
      expect(server.requests.last.body, {'pinned': true});
      await repo.hideConversation('c1');
      expect(server.requests.last.body, {'hidden': true});
      expect(server.requests.where((r) => r.uri.host == 'connect.test').every((r) => r.header('authorization') == 'Bearer cx1.old'), isTrue);
    });

    test('Ảnh/Video, Tệp, Liên kết: GET conversations/:id/shared?kind=&before= (cùng dạng chat nội bộ), đổi sang trang chat nội bộ', () async {
      server.reply('GET /api/connect/v1/chat/conversations/c1/shared', {
        'items': [
          {'kind': 'media', 'key': 'm2:0', 'messageId': 'm2', 'senderId': 's1', 'createdAt': '2026-12-16T09:00:00Z', 'attachment': {'id': 'a2', 'fileName': 'anh.jpg', 'contentType': 'image/jpeg', 'sizeBytes': 9, 'isImage': true}, 'url': null, 'isVideo': false},
          {'kind': 'media', 'key': 'm1:0', 'messageId': 'm1', 'senderId': 'acc-1', 'createdAt': '2026-12-16T08:00:00Z', 'attachment': {'id': 'a1', 'fileName': 'clip.mp4', 'contentType': 'video/mp4', 'sizeBytes': 99, 'isImage': false}, 'isVideo': true},
        ],
        'hasMore': true,
        'nextBefore': 'm1:0',
      });
      final page = await repoOf().listShared('c1', ConnectSharedKind.media, before: 'm3:-1', limit: 20);
      final q = server.requests.last.uri.queryParameters;
      expect((q['kind'], q['before'], q['limit']), ('media', 'm3:-1', '20'));
      expect((page.items.length, page.hasMore, page.nextBefore), (2, true, 'm1:0'));
      expect((page.items.first.attachment!.isImage, page.items.last.isVideo, page.items.first.createdAt), (true, true, DateTime.utc(2026, 12, 16, 9)));
      final chat = connectSharedPageToChat(page);
      expect((chat.items.first.kind, chat.items.first.key, chat.items.first.attachment!.id, chat.nextBefore), ('media', 'm2:0', 'a2', 'm1:0'));

      server.reply('GET /api/connect/v1/chat/conversations/c1/shared', {'items': [{'kind': 'link', 'key': 'm5:0', 'messageId': 'm5', 'senderId': 's1', 'createdAt': '2026-12-16T09:00:00Z', 'url': 'https://svndts.com'}]});
      final links = await repoOf().listShared('c1', ConnectSharedKind.link);
      expect((links.items.single.url, links.hasMore, server.requests.last.uri.queryParameters.containsKey('before')), ('https://svndts.com', false, false));
    });

    test('tệp: xin URL ký -> PUT lên kho KHÔNG kèm thẻ khách -> complete -> lấy URL tải', () async {
      server.reply('POST /api/connect/v1/chat/attachments/uploads', {'attachment': {'id': 'a1', 'fileName': 'anh.png', 'contentType': 'image/png', 'sizeBytes': 3, 'isImage': true}, 'uploadUrl': 'https://files.test/bucket/key?sig=1', 'uploadHeaders': {'x-amz-meta': 'v'}});
      server.reply('PUT /bucket/key', null, status: 200);
      server.reply('POST /api/connect/v1/chat/attachments/a1/complete', {'id': 'a1'});
      final att = await repoOf().uploadAttachment(conversationId: 'c1', bytes: const [1, 2, 3], fileName: 'anh.png', contentType: 'image/png');
      expect(att.isImage, isTrue);
      final put = server.requests.firstWhere((r) => r.method == 'PUT');
      expect(put.uri.host, 'files.test');
      expect(put.header('authorization'), isNull, reason: 'URL ký của kho tệp không nhận thẻ khách');
      expect(put.header('x-amz-meta'), 'v');
      expect(put.header('content-type'), 'image/png');
      expect(server.requests.map((r) => r.path), containsAllInOrder(['/api/connect/v1/chat/attachments/uploads', '/bucket/key', '/api/connect/v1/chat/attachments/a1/complete']));
      server.reply('GET /api/connect/v1/chat/attachments/a1/url', {'url': 'https://files.test/d?x', 'expiresAt': '2026-12-16T10:00:00Z'});
      expect(await repoOf().attachmentUrl('a1', download: true), 'https://files.test/d?x');
      expect(server.requests.last.uri.queryParameters['download'], 'true');
    });

    test('chức năng backend còn "Làm sau" (nhắc hẹn, thêm người, link nhóm từ phía khách): ẩn qua capabilities, gọi thì ném ConnectApiNotReady, không gọi mạng', () async {
      final repo = repoOf();
      expect(repo.capabilities.reminders, isFalse);
      expect(repo.capabilities.groupMembers, isFalse);
      await expectLater(repo.createReminder('c1', title: 't', remindAt: DateTime.now()), throwsA(isA<ConnectApiNotReady>()));
      await expectLater(repo.addGroupMembers('g1', ['x']), throwsA(isA<ConnectApiNotReady>()));
      await expectLater(repo.createGroupInviteLink('g1'), throwsA(isA<ConnectApiNotReady>()));
      expect(server.requests, isEmpty);
    });

    test('thông báo trong app dựng từ hội thoại còn chưa đọc; đánh dấu đã đọc = read-all', () async {
      server.reply('GET /api/connect/v1/chat/conversations', {'unreadTotal': 1, 'items': [
        {'id': 'c1', 'kind': 'group', 'title': 'Nhóm', 'unreadCount': 1, 'lastMessage': {'id': 'm', 'senderId': 's', 'kind': 'text', 'excerpt': 'Họp lúc 9h', 'attachmentCount': 0, 'hasImage': false, 'isDeleted': false, 'createdAt': '2026-12-16T09:00:00Z'}, 'lastMessageAt': '2026-12-16T09:00:00Z', 'people': []},
        {'id': 'c2', 'kind': 'group', 'title': 'Đã đọc', 'unreadCount': 0, 'lastMessage': null, 'people': []},
      ]});
      final repo = repoOf();
      final n = await repo.listNotifications();
      expect(n.single.body, 'Họp lúc 9h');
      expect(n.single.conversationId, 'c1');
      server.reply('POST /api/connect/v1/chat/conversations/read-all', {});
      await repo.markNotificationsRead();
      expect(server.requests.last.path, '/api/connect/v1/chat/conversations/read-all');
    });
  });

  group('nhân viên', () {
    late FakeConnectServer erp;
    late StaffConnectApi api;

    setUp(() {
      erp = FakeConnectServer();
      api = StaffConnectApi(dio: erp.dio('https://erp.test'));
    });

    test('hộp thư: capabilities + lọc + phân công + trạng thái + nhãn (tên -> id) + ghi chú nội bộ', () async {
      final inbox = ApiConnectInboxRepository(api, selfIdProvider: () => 'staff-9');
      erp.reply('GET /api/platform/v1/connect/capabilities', {'enabled': true, 'canView': true, 'canInvite': true});
      expect(await inbox.isFeatureEnabled(), isTrue);
      erp.reply('GET /api/platform/v1/connect/capabilities', {'enabled': false, 'canView': true});
      expect(await inbox.isFeatureEnabled(), isFalse, reason: 'server chưa bật tính năng');

      erp.reply('GET /api/platform/v1/connect/labels', [{'id': 'l1', 'name': 'VIP', 'color': '#f00'}, {'id': 'l2', 'name': 'Khiếu nại', 'color': '#00f'}]);
      expect(await inbox.listLabels(), ['VIP', 'Khiếu nại']);
      erp.reply('GET /api/platform/v1/connect/chat/conversations', {'unreadTotal': 1, 'items': [
        {'id': 'c1', 'kind': 'direct', 'title': null, 'memberIds': [], 'unreadCount': 1, 'lastMessageAt': null, 'lastMessage': null, 'people': [{'id': 'cu1', 'type': 'customer', 'displayName': 'Chị Lan'}, {'id': 'staff-9', 'type': 'staff', 'displayName': 'Tôi'}],
          'status': 'pending', 'assignedUserId': 'staff-9', 'assignedName': 'Tôi', 'labels': [{'id': 'l1', 'name': 'VIP', 'color': '#f00'}],
          'customer': {'id': 'cu1', 'displayName': 'Chị Lan', 'phone': '0901234567', 'status': 'active', 'phoneVerified': false, 'verification': 'guest', 'pending': true, 'reach': {'app': false, 'browser': true, 'zalo': false, 'joined': true, 'lastSeenAt': '2026-12-16T08:00:00Z'}, 'shareLevel': 'unit', 'ownerUserId': 'staff-9', 'ownerName': 'Tôi', 'canShare': true, 'createdAt': '2026-12-01T00:00:00Z', 'lastSeenAt': null}},
      ]});
      final list = await inbox.listConversations(filter: const ConnectInboxFilter(status: ConnectInboxStatus.pending, onlyMine: true, label: 'VIP', query: 'lan'));
      final q = erp.requests.last.uri.queryParameters;
      expect(q, {'status': 'pending', 'assignee': 'me', 'label': 'l1', 'q': 'lan'});
      final item = list.single;
      expect(item.status, ConnectInboxStatus.pending);
      expect(item.assigneeName, 'Tôi');
      expect(item.labels, ['VIP']);
      expect(item.conversation.title, 'Chị Lan', reason: 'tên người kia (khách)');
      expect(item.customer!.reach.browser, isTrue);
      expect(item.customer!.reach.canNotify, isTrue);
      expect(item.customer!.shareLevel, ConnectShareLevel.unit);
      expect(item.customer!.canShare, isTrue);

      erp.reply('PUT /api/platform/v1/connect/conversations/c1/assignee', {});
      await inbox.assign('c1', null);
      expect(erp.requests.last.body, {'userId': null});
      erp.reply('PUT /api/platform/v1/connect/conversations/c1/status', {});
      await inbox.setStatus('c1', ConnectInboxStatus.resolved);
      expect(erp.requests.last.body, {'status': 'resolved'});
      erp.reply('PUT /api/platform/v1/connect/conversations/c1/labels', {});
      await inbox.setLabels('c1', ['Khiếu nại', 'VIP']);
      expect(erp.requests.last.body, {'labelIds': ['l2', 'l1']});
      erp.reply('POST /api/platform/v1/connect/conversations/c1/notes', {'id': 'n1', 'authorUserId': 'u', 'authorName': 'Tôi', 'body': 'Gọi lại', 'createdAt': '2026-12-16T09:00:00Z'});
      expect((await inbox.addNote('c1', 'Gọi lại')).body, 'Gọi lại');
      expect(erp.requests.every((r) => r.uri.host == 'erp.test'), isTrue);
    });

    test('mời khách: tạo lời mời cá nhân + link; Zalo tự động khoá', () async {
      final invite = ApiConnectInviteRepository(api);
      erp.reply('POST /api/platform/v1/connect/invitations', {'invitation': {'id': 'i1', 'inviteeName': 'Anh Bình', 'inviteePhone': '0987654321', 'expiresAt': '2026-12-23T00:00:00Z'}, 'code': 'KH123', 'path': '/abc/moi/KH123'});
      final inv = await invite.createInvite(name: ' Anh Bình ', phone: '0987654321');
      expect(erp.requests.last.body, {'kind': 'tenant', 'inviteeName': 'Anh Bình', 'inviteePhone': '0987654321'}, reason: 'không gửi hạn cố định: máy chủ dùng Hạn link mời của công ty');
      final q = parseQuickInvite({'outcome': 'created', 'conversationId': 'k9', 'path': '/abc/moi/K9', 'expiresAt': '2026-12-31T00:00:00Z', 'shortCode': 'ABC-7K2Q'}, selfId: 's', linkOf: ApiConnectInviteRepository.linkOf);
      expect((q.expiresAt, q.shortCode), (DateTime.utc(2026, 12, 31), 'ABC-7K2Q'));
      expect(parseQuickInvite({'outcome': 'created', 'path': '/abc/moi/K9'}, selfId: 's', linkOf: ApiConnectInviteRepository.linkOf).expiresAt, isNull, reason: 'không hết hạn');
      expect(inv.link, 'https://connect.svndts.com/abc/moi/KH123');
      expect(await invite.isZaloAutoAvailable(), isFalse);
      await expectLater(invite.sendInviteViaZalo('i1'), throwsA(isA<ConnectApiNotReady>()));
    });

    test('QR công ty: GET company-link (cùng link với web, không tạo lời mời shared mới); Đổi mã khi quản trị; 403 / không quyền → ẩn', () async {
      bool postedShared() => erp.requests.any((r) => r.method == 'POST' && r.uri.path.endsWith('/invitations'));
      int companyGets() => erp.requests.where((r) => r.method == 'GET' && r.uri.path.endsWith('/company-link')).length;
      erp.reply('GET /api/platform/v1/connect/capabilities', {'enabled': true, 'canView': true, 'canInvite': false});
      expect((await ApiConnectInviteRepository(api).orgInvite()).enabled, isFalse);
      expect(companyGets(), 0, reason: 'không có quyền mời: không hỏi QR công ty');

      erp.reply('GET /api/platform/v1/connect/capabilities', {'enabled': true, 'canView': true, 'canInvite': true});
      erp.reply('GET /api/platform/v1/connect/company-link', {'path': '/abc/chung/CTY24', 'createdAt': '2026-12-01T00:00:00Z', 'shortCode': 'ABC-7K2Q'});
      final repo = ApiConnectInviteRepository(api);
      final org = await repo.orgInvite();
      expect(org.enabled, isTrue);
      expect(org.link, 'https://connect.svndts.com/abc/chung/CTY24');
      expect(org.shortCode, 'ABC-7K2Q');
      expect(org.canRotate, isFalse, reason: 'nhân viên có quyền mời xem được, không đổi được mã');
      // Mở lại (máy khác / phiên khác): vẫn cùng link, vẫn chỉ GET — không còn POST invitations shared.
      expect((await repo.orgInvite()).link, org.link);
      expect(companyGets(), 2);
      expect(postedShared(), isFalse);

      erp.reply('GET /api/platform/v1/connect/capabilities', {'enabled': true, 'canView': true, 'canInvite': true, 'canConfigure': true});
      expect((await repo.orgInvite()).canRotate, isTrue, reason: 'quản trị công ty: có "Đổi mã"');
      erp.reply('POST /api/platform/v1/connect/company-link/rotate', {'path': '/abc/chung/CTY25', 'createdAt': '2026-12-24T00:00:00Z', 'shortCode': 'ABC-9M3P'});
      final rotated = await repo.rotateOrgInvite();
      expect(rotated.link, 'https://connect.svndts.com/abc/chung/CTY25');
      expect(rotated.shortCode, 'ABC-9M3P');
      expect(postedShared(), isFalse);

      // Máy chủ cũ / chưa cho nhân viên xem: 403 → ẩn mục QR công ty, không lỗi.
      erp.reply('GET /api/platform/v1/connect/company-link', {'statusCode': 403, 'message': 'Chỉ quản trị công ty xem được QR công ty.'}, status: 403);
      expect((await repo.orgInvite()).enabled, isFalse);
    });

    test('mời khách nhanh (khung chat): POST customers/quick-invite, đọc kết quả/Zalo; khách của tôi: GET chat-list; quyền chat theo canChat', () async {
      final invite = ApiConnectInviteRepository(api, selfIdProvider: () => 'staff-1');
      final conv = {
        'id': 'k1', 'kind': 'direct', 'title': '0912 345 678', 'status': 'open', 'assignedUserId': 'staff-1', 'assignedName': 'Tôi', 'labels': [], 'people': [], 'memberIds': [], 'memberCount': 1,
        'unreadCount': 0, 'unreadMentionCount': 0, 'lastMessage': null, 'lastMessageAt': null, 'createdAt': '2026-12-20T01:00:00Z', 'muted': false,
        'customer': {'id': 'c1', 'displayName': '0912 345 678', 'phone': '+84912345678', 'status': 'active', 'phoneVerified': false, 'verification': 'guest', 'pending': true, 'createdAt': '2026-12-20T01:00:00Z'},
      };
      erp.reply('POST /api/platform/v1/connect/customers/quick-invite', {'outcome': 'created', 'conversationId': 'k1', 'conversation': conv, 'path': '/abc/moi/KH9', 'zalo': 'sent'});
      final q = await invite.quickInvite(phone: ' 0912 345 678 ', name: ' ');
      expect(erp.requests.last.body, {'phone': '0912 345 678'});
      expect(q.outcome, ConnectQuickInviteOutcome.created);
      expect(q.link, 'https://connect.svndts.com/abc/moi/KH9');
      expect(q.zalo, ConnectZaloSend.sent);
      expect(q.title, '0912 345 678');
      expect(q.phone, '+84912345678');
      expect(q.item!.customer!.pending, isTrue);
      erp.reply('POST /api/platform/v1/connect/customers/quick-invite', {'outcome': 'existing', 'conversationId': 'k1', 'conversation': conv, 'path': null, 'zalo': 'off'});
      final again = await invite.quickInvite(name: 'Chị Mai');
      expect(erp.requests.last.body, {'displayName': 'Chị Mai'});
      expect(again.outcome, ConnectQuickInviteOutcome.existing);
      expect(again.link, isNull);

      final inbox = ApiConnectInboxRepository(api, selfIdProvider: () => 'staff-1');
      erp.reply('GET /api/platform/v1/connect/chat-list', {'items': [conv], 'unreadTotal': 0});
      expect((await inbox.chatList()).single.conversation.id, 'k1');
      erp.reply('GET /api/platform/v1/connect/chat/conversations/k1', conv);
      expect((await inbox.conversation('k1')).assigneeId, 'staff-1');
      erp.reply('GET /api/platform/v1/connect/capabilities', {'enabled': true, 'canView': false, 'canChat': true});
      expect(await inbox.isChatEnabled(), isTrue);
      expect(await inbox.isFeatureEnabled(), isFalse, reason: 'không có tab Khách hàng khi thiếu connect.inbox.view');
    });

    test('danh bạ khách: tìm + nút hiện theo capabilities THẬT của máy chủ', () async {
      final dir = ApiConnectDirectoryRepository(api);
      expect(dir.caps.create, isFalse, reason: 'chưa tải capabilities thì khoá hết');
      erp.reply('GET /api/platform/v1/connect/customers', [{'id': 'cu1', 'displayName': 'Chị Lan', 'phone': '0901', 'status': 'active', 'phoneVerified': true, 'verification': 'verified', 'pending': false, 'reach': {'app': true, 'browser': false, 'zalo': true, 'joined': true, 'lastSeenAt': null}, 'shareLevel': 'private', 'ownerUserId': 'u1', 'ownerName': 'An', 'canShare': false, 'createdAt': 'x', 'lastSeenAt': null}]);
      final list = await dir.listCustomers(query: 'lan');
      expect(erp.requests.last.uri.queryParameters, {'q': 'lan'});
      expect(list.single.verified, isTrue);
      expect(list.single.ownerName, 'An');

      erp.reply('GET /api/platform/v1/connect/capabilities', {'enabled': true, 'canView': true, 'canManage': true, 'canInvite': true, 'canManageGroups': false, 'canMessageAnyCustomer': false});
      await dir.refreshCaps();
      expect((dir.caps.create, dir.caps.message, dir.caps.share, dir.caps.transfer, dir.caps.group), (true, true, true, true, false));
      erp.reply('GET /api/platform/v1/connect/capabilities', {'enabled': true, 'canView': true, 'canManage': false, 'canInvite': false, 'canMessageAnyCustomer': true});
      await dir.refreshCaps();
      expect((dir.caps.create, dir.caps.message, dir.caps.share), (false, true, false), reason: 'chỉ có quyền nhắn riêng ngoài phạm vi');
      erp.reply('GET /api/platform/v1/connect/capabilities', {'enabled': false, 'canView': true, 'canManage': true, 'canInvite': true});
      await dir.refreshCaps();
      expect(dir.caps.create, isFalse, reason: 'tính năng chưa bật cho công ty');
    });

    test('tạo khách trước, nhắn tin, gửi lại link: đúng đường dẫn + thân, link cá nhân', () async {
      final dir = ApiConnectDirectoryRepository(api);
      erp.reply('POST /api/platform/v1/connect/customers', {
        'customer': {'id': 'cu9', 'displayName': 'Anh Hùng', 'phone': '0911', 'status': 'active', 'phoneVerified': false, 'verification': 'guest', 'pending': true, 'reach': {'app': false, 'browser': false, 'zalo': false, 'joined': false, 'lastSeenAt': null}, 'shareLevel': 'private', 'ownerUserId': 'u1', 'ownerName': 'An', 'canShare': true},
        'conversationId': 'c9', 'code': 'KH9', 'path': '/abc/moi/KH9', 'messageSent': true,
      });
      final created = await dir.createCustomer(name: ' Anh Hùng ', phone: '0911', firstMessage: 'Chào anh');
      expect(erp.requests.last.body, {'displayName': 'Anh Hùng', 'phone': '0911', 'firstMessage': 'Chào anh'});
      expect(created.link, 'https://connect.svndts.com/abc/moi/KH9');
      expect((created.conversationId, created.customer.pending, created.customer.canShare), ('c9', true, true));

      erp.reply('POST /api/platform/v1/connect/customers/cu9/conversation', {'id': 'c9', 'kind': 'direct', 'people': []});
      expect(await dir.messageCustomer('cu9'), 'c9');
      expect(await dir.messagePrivately('cu9'), 'c9');
      erp.reply('POST /api/platform/v1/connect/customers/cu9/link', {'code': 'NEW', 'path': '/abc/moi/NEW'});
      expect(await dir.resendLink('cu9'), 'https://connect.svndts.com/abc/moi/NEW');

      // Khoá / mở khoá khách (kiểm duyệt): PUT customers/:id/status kèm lý do.
      erp.reply('PUT /api/platform/v1/connect/customers/cu9/status', null, status: 204);
      await dir.setCustomerBlocked('cu9', true, reason: 'Vi phạm quy định');
      expect(erp.requests.last.method, 'PUT');
      expect(erp.requests.last.body, {'status': 'blocked', 'reason': 'Vi phạm quy định'});
      await dir.setCustomerBlocked('cu9', false, reason: 'Đã xác minh');
      expect(erp.requests.last.body, {'status': 'active', 'reason': 'Đã xác minh'});

      // Gỡ tin của khách + nhật ký truy cập.
      erp.reply('POST /api/platform/v1/connect/moderation/messages/m9', null, status: 204);
      await dir.removeCustomerMessage('m9', reason: 'Lừa đảo');
      expect(erp.requests.last.method, 'POST');
      expect(erp.requests.last.body, {'reason': 'Lừa đảo'});
      erp.reply('GET /api/platform/v1/connect/moderation/access-log', {
        'entries': [
          {'id': 'a1', 'at': '2026-12-25T02:30:00Z', 'event': 'login', 'device': 'Android · ứng dụng', 'platform': 'android', 'ip': '203.0.113.5'},
        ],
        'truncated': false,
        'retentionMonths': 24,
      });
      final log = await dir.accessLog('cu9');
      expect((log.single.event, log.single.ip), ('login', '203.0.113.5'));
      expect(erp.requests.last.uri.queryParameters, {'customerId': 'cu9', 'limit': '100'});
    });

    test('Zalo mời tự động: bật theo canSendZalo; POST customers/:id/zalo-invite trả sent', () async {
      final dir = ApiConnectDirectoryRepository(api);
      erp.reply('GET /api/platform/v1/connect/capabilities', {'enabled': true, 'canView': true, 'canManage': true, 'canInvite': true, 'canSendZalo': true});
      await dir.refreshCaps();
      expect(dir.caps.zalo, isTrue);
      erp.reply('POST /api/platform/v1/connect/customers/cu1/zalo-invite', {'sent': true, 'path': '/abc/moi/N'});
      expect(await dir.sendZaloInvite('cu1'), isTrue);
      erp.reply('POST /api/platform/v1/connect/customers/cu1/zalo-invite', {'sent': false, 'path': '/abc/moi/N'});
      expect(await dir.sendZaloInvite('cu1'), isFalse, reason: 'Zalo lỗi: chia sẻ link cách khác');
      erp.reply('GET /api/platform/v1/connect/capabilities', {'enabled': true, 'canView': true, 'canManage': true, 'canInvite': true, 'canSendZalo': false});
      await dir.refreshCaps();
      expect(dir.caps.zalo, isFalse);
    });

    test('giao trao đổi, mời đồng nghiệp, chuyển phụ trách, mức chia sẻ: mỗi thao tác MỘT lời gọi đúng route', () async {
      final dir = ApiConnectDirectoryRepository(api);
      erp.reply('POST /api/platform/v1/connect/customers/cu1/shares', {});
      await dir.share('cu1', userIds: ['u2', 'u3'], note: 'Nhờ anh xem', expiresInHours: 48);
      expect(erp.requests.last.body, {'userIds': ['u2', 'u3'], 'note': 'Nhờ anh xem', 'expiresInHours': 48});
      erp.reply('POST /api/platform/v1/connect/conversations/c1/colleagues', {});
      await dir.inviteColleagues('c1', userIds: ['u2']);
      expect(erp.requests.last.body, {'userIds': ['u2']});
      erp.reply('PUT /api/platform/v1/connect/customers/cu1/share-level', null, status: 204);
      await dir.setShareLevel('cu1', ConnectShareLevel.unit);
      expect(erp.requests.last.body, {'level': 'unit'});
      erp.reply('POST /api/platform/v1/connect/customers/cu1/conversation', {'id': 'c1'});
      erp.reply('PUT /api/platform/v1/connect/conversations/c1/assignee', {});
      await dir.transferOwner('cu1', 'u5');
      expect(erp.requests.map((r) => r.toString()).toList().sublist(erp.requests.length - 2), ['POST /api/platform/v1/connect/customers/cu1/conversation', 'PUT /api/platform/v1/connect/conversations/c1/assignee']);
      expect(erp.requests.last.body, {'userId': 'u5'});
      // Chưa đủ quyền: máy chủ từ chối thì lỗi nổi lên cho giao diện báo.
      erp.reply('POST /api/platform/v1/connect/customers/cu2/shares', {'statusCode': 403, 'message': 'Không đủ quyền'}, status: 403);
      await expectLater(dir.share('cu2', userIds: ['u2']), throwsA(isA<ConnectApiException>().having((e) => e.status, 'status', 403)));
      expect(erp.requests.every((r) => r.uri.host == 'erp.test'), isTrue);
    });

    test('cùng xem, bớt người, thu hồi giao, cấp lại link vào: đúng route web', () async {
      final dir = ApiConnectDirectoryRepository(api);
      erp.reply('GET /api/platform/v1/connect/customers/cu1/access', {
        'shareLevel': 'unit', 'ownerUserId': 'u1', 'ownerName': 'An', 'canShare': true,
        'colleagues': [{'userId': 'u1', 'name': 'An'}, {'userId': 'u2', 'name': 'Bích'}],
        'shares': [{'id': 's1', 'granteeType': 'unit', 'granteeId': 'd1', 'granteeName': 'Kinh doanh', 'note': null, 'expiresAt': null, 'createdBy': null, 'createdByName': null, 'createdAt': 'x'}],
        'activity': [],
      });
      final a = await dir.access('cu1');
      expect((a.shareLevel, a.ownerUserId, a.canShare), (ConnectShareLevel.unit, 'u1', true));
      expect(a.colleagues.map((c) => c.name), ['An', 'Bích']);
      expect((a.shares.single.id, a.shares.single.unit, a.shares.single.granteeName), ('s1', true, 'Kinh doanh'));

      erp.reply('DELETE /api/platform/v1/connect/conversations/c1/colleagues/u2', null, status: 204);
      await dir.removeColleague('c1', 'u2');
      expect(erp.requests.last.method, 'DELETE');
      erp.reply('DELETE /api/platform/v1/connect/customers/cu1/shares/s1', null, status: 204);
      await dir.unshare('cu1', 's1');
      expect(erp.requests.last.toString(), 'DELETE /api/platform/v1/connect/customers/cu1/shares/s1');

      erp.reply('POST /api/platform/v1/connect/customers/cu1/reentry-link', {'code': 'R1', 'path': '/abc/moi/R1', 'expiresAt': '2026-12-29T00:00:00.000Z', 'zalo': 'off'});
      final r = await dir.reentryLink('cu1');
      expect(erp.requests.last.body, {'sendZalo': false});
      expect((r.link, r.zalo, r.expiresAt?.toUtc().day), ('https://connect.svndts.com/abc/moi/R1', ConnectZaloSend.off, 29));
      erp.reply('POST /api/platform/v1/connect/customers/cu1/reentry-link', {'code': 'R2', 'path': '/abc/moi/R2', 'expiresAt': '', 'zalo': 'sent'});
      final sent = await dir.reentryLink('cu1', sendZalo: true);
      expect(erp.requests.last.body, {'sendZalo': true});
      expect(sent.zalo, ConnectZaloSend.sent);
    });

    test('realtime nhân viên: connect.staff.changed (không mã hội thoại) thành sự kiện "tải lại"; nối lười, huỷ khi hết người nghe', () async {
      void Function(Map<String, dynamic>)? handler;
      var offs = 0;
      final chat = ApiConnectChatRepository(StaffChatTransport(api, selfIdProvider: () => 'u1', signals: (onData) {
        handler = onData;
        return () => offs++;
      }));
      final stream = chat.events();
      expect(handler, isNull, reason: 'chưa ai nghe thì chưa đăng ký');
      final got = <ConnectEvent>[];
      final sub = stream.listen(got.add);
      handler!({'conversationId': '', 'messageId': null, 'change': 'message', 'actorType': 'customer', 'actorId': null});
      handler!({'conversationId': '', 'change': 'read', 'actorType': 'staff'});
      handler!({'conversationId': '', 'change': 'assignment', 'actorType': 'staff'});
      await Future<void>.delayed(Duration.zero);
      expect(got.map((e) => (e.kind, e.conversationId)), [(ConnectEventKind.message, ''), (ConnectEventKind.read, ''), (ConnectEventKind.conversation, '')]);
      await sub.cancel();
      expect(offs, 1);
    });

    test('tạo nhóm từ danh bạ: POST groups với khách + nhân viên; thêm vào nhóm bằng PATCH groups', () async {
      final dir = ApiConnectDirectoryRepository(api);
      erp.reply('POST /api/platform/v1/connect/groups', {'id': 'g1'});
      expect(await dir.createGroup(title: 'Nhóm A', customerIds: ['cu1'], staffIds: ['u1']), 'g1');
      expect(erp.requests.last.body, {'title': 'Nhóm A', 'staffUserIds': ['u1'], 'customerIds': ['cu1']});
      final chat = ApiConnectChatRepository(StaffChatTransport(api, selfIdProvider: () => 'u1'));
      erp.reply('PATCH /api/platform/v1/connect/groups/g1', {});
      await chat.addGroupMembers('g1', ['cu2']);
      expect(erp.requests.last.body, {'addCustomerIds': ['cu2']});
    });

    test('chat nhân viên đi đường /api/platform/v1/connect/chat (không phải /api/connect/v1)', () async {
      final repo = ApiConnectChatRepository(StaffChatTransport(api, selfIdProvider: () => 'staff-9'));
      erp.reply('POST /api/platform/v1/connect/chat/conversations/c1/messages', {'message': _msg('m1', 'staff-9', 'Chào chị')});
      await repo.sendMessage(conversationId: 'c1', body: 'Chào chị', clientId: 'x');
      expect(erp.requests.last.path, '/api/platform/v1/connect/chat/conversations/c1/messages');
      erp.reply('PATCH /api/platform/v1/connect/chat/conversations/g1/title', null, status: 204);
      await repo.renameGroup('g1', 'Tên mới');
      expect(erp.requests.last.body, {'title': 'Tên mới'});
      expect(repo.capabilities.groupManage, isTrue, reason: 'nhân viên quản lý nhóm qua groups');
    });
  });

  group('đồng bộ backend lượt chốt', syncTests);

  test('realtime: tín hiệu chỉ mang id được đổi thành sự kiện; tin/đã đọc/đang nhập', () {
    var e = connectEventFromSignal('connect.customer.changed', {'conversationId': 'c1', 'messageId': 'm1', 'change': 'message', 'actorType': 'staff', 'actorId': 's1'}, tenantCode: 'abc')!;
    expect((e.kind, e.conversationId, e.messageId, e.tenantCode), (ConnectEventKind.message, 'c1', 'm1', 'abc'));
    e = connectEventFromSignal('connect.customer.changed', {'conversationId': 'c1', 'change': 'read', 'actorId': 's1'})!;
    expect(e.kind, ConnectEventKind.read);
    e = connectEventFromSignal('connect.customer.changed', {'conversationId': 'c1', 'change': 'members'})!;
    expect(e.kind, ConnectEventKind.conversation);
    e = connectEventFromSignal('connect.typing', {'conversationId': 'c1', 'actorId': 's1', 'typing': true})!;
    expect((e.kind, e.participantId, e.typing), (ConnectEventKind.typing, 's1', true));
    expect(connectEventFromSignal('connect.customer.changed', {'change': 'message'}), isNull);
    expect(connectEventFromSignal('khac', {'conversationId': 'c1'}), isNull);
  });
}

// ---- Đồng bộ backend lượt chốt: bảo mật, nhóm nâng cao, gọi, thông báo ----
void syncTests() {
  late FakeConnectServer server;
  late _Access access;
  late ConnectApiClient client;
  const session = CustomerSession(accountId: 'acc-1', displayName: 'Chị Lan', tenantCode: 'abc', tenantName: 'Công ty ABC', accessToken: 'cx1.old', refreshToken: 'r.old');

  setUp(() {
    server = FakeConnectServer();
    access = _Access(session);
    client = ConnectApiClient(access: access, dio: server.dio(_base), uploadDio: server.dio('https://files.test'));
  });

  test('link cá nhân gắn thiết bị đầu tiên: 409 -> deviceBound; 429 -> rateLimited', () async {
    final repo = ApiConnectAuthRepository(client);
    server.reply('POST /api/connect/v1/guest/start', {'statusCode': 409, 'message': 'Link đã dùng trên máy khác'}, status: 409);
    await expectLater(repo.startWithInvite(tenantCode: 'abc', inviteCode: 'KH1', displayName: 'A'), throwsA(isA<ConnectAuthException>().having((e) => e.error, 'e', ConnectAuthError.deviceBound)));
    server.reply('POST /api/connect/v1/guest/start', {'statusCode': 429}, status: 429);
    await expectLater(repo.startWithInvite(tenantCode: 'abc', inviteCode: 'KH1', displayName: 'A'), throwsA(isA<ConnectAuthException>().having((e) => e.error, 'e', ConnectAuthError.rateLimited)));
  });

  test('Turnstile bật: "Bắt đầu" bằng link báo captchaRequired (mở trình duyệt), nhưng xác minh số vẫn hiện (máy chủ cho app xin mã với hạn mức chặt hơn)', () async {
    final repo = ApiConnectAuthRepository(client);
    server.reply('GET /api/connect/v1/portal/abc', {'tenantCode': 'ABC', 'tenantName': 'ABC', 'channels': {'zalo': true}, 'captchaSiteKey': '0x4AAA', 'invitation': {'kind': 'tenant', 'label': 'x'}});
    expect((await repo.resolveInvite('abc', inviteCode: 'KH1')).captchaRequired, isTrue);
    expect((await repo.loginOptions(tenantCode: 'abc')).phoneVerificationAvailable, isTrue);
    server.reply('GET /api/connect/v1/auth/options', {'channels': {'zalo': true}, 'captchaSiteKey': '0x4AAA'});
    expect((await repo.loginOptions()).phoneVerificationAvailable, isTrue);
  });

  test('ghép QR: xem trước có tên máy + địa chỉ đã che', () async {
    server.reply('GET /api/connect/v1/pairing/ABCD2345', {'deviceName': 'iPhone Lan', 'userAgent': 'x', 'ipMasked': '203.0.113.x', 'expiresAt': '2026-12-17T10:00:00Z', 'requestedAt': '2026-12-17T09:58:00Z'});
    final p = await ApiConnectAuthRepository(client).previewDeviceLogin(session, 'https://connect.svndts.com/ghep/ABCD2345');
    expect((p.deviceName, p.maskedAddress), ('iPhone Lan', '203.0.113.x'));
  });

  test('thông báo khách: tuỳ chọn "ẩn xem trước" đọc/ghi qua me/notifications.preview', () async {
    server.reply('GET /api/connect/v1/me', {'id': 'acc-1', 'displayName': 'Lan'});
    server.reply('GET /api/connect/v1/me/notifications', {'browser': true, 'app': true, 'zalo': false, 'preview': false});
    final repo = ApiConnectAuthRepository(client);
    expect((await repo.getProfile(session)).hidePreview, isTrue);
    server.reply('PUT /api/connect/v1/me/notifications', {'app': true, 'zalo': false, 'preview': true});
    final p = await repo.setNotificationChannels(session, {ConnectNotifyChannel.app}, hidePreview: false);
    expect(server.requests.last.body, {'app': true, 'zalo': false, 'preview': true});
    expect(p.hidePreview, isFalse);
  });

  group('chat khách: nhóm nâng cao, nhãn dán, vị trí, đang xem', () {
    ApiConnectChatRepository repoOf() => ApiConnectChatRepository(CustomerChatTransport(client));

    test('capabilities: nhãn dán + vị trí + vai trò nhóm đã có; nhắc hẹn còn ẩn; khách không thêm người/không gọi', () {
      final c = repoOf().capabilities;
      expect((c.stickers, c.location, c.groupManage), (true, true, true));
      expect((c.reminders, c.groupMembers, c.groupInviteLink, c.calls), (false, false, false, false));
    });

    test('group-info: vai trò + quyền; đổi tên, đặt phó nhóm, nhường quyền đúng route', () async {
      server.reply('GET /api/connect/v1/chat/conversations/g1', {'id': 'g1', 'kind': 'group', 'title': 'Nhóm A', 'myRole': 'member', 'people': [{'id': 'acc-1', 'type': 'customer', 'displayName': 'Lan'}, {'id': 's1', 'type': 'staff', 'displayName': 'An'}]});
      server.reply('GET /api/connect/v1/chat/conversations/g1/group-info', {'settings': {}, 'members': [{'userId': 'acc-1', 'type': 'customer', 'role': 'deputy'}, {'userId': 's1', 'type': 'staff', 'role': 'owner'}], 'canManage': true, 'isOwner': false});
      final repo = repoOf();
      final g = await repo.getGroup('g1');
      expect(g.myRole, ConnectRole.deputy);
      expect(g.members.firstWhere((m) => m.id == 's1').role, ConnectRole.owner);
      server.reply('PATCH /api/connect/v1/chat/conversations/g1/title', null, status: 204);
      await repo.renameGroup('g1', 'Mới');
      expect(server.requests.last.body, {'title': 'Mới'});
      server.reply('PUT /api/connect/v1/chat/conversations/g1/members/s2/role', {});
      await repo.setGroupMemberRole('g1', 's2', ConnectRole.deputy);
      expect(server.requests.last.body, {'role': 'deputy'});
      server.reply('POST /api/connect/v1/chat/conversations/g1/transfer-owner', {});
      await repo.transferGroupOwner('g1', 's2');
      expect(server.requests.last.body, {'userId': 's2'});
    });

    test('nhịp "đang xem" gọi chat/conversations/:id/viewing', () async {
      server.reply('POST /api/connect/v1/chat/conversations/c1/viewing', null, status: 204);
      await repoOf().markViewing('c1');
      expect(server.requests.single.path, '/api/connect/v1/chat/conversations/c1/viewing');
    });

    test('nhãn dán và vị trí tĩnh gửi trong thân tin nhắn', () async {
      server.reply('POST /api/connect/v1/chat/conversations/c1/messages', {'message': _msg('m1', 'acc-1', '[Nhãn dán]')});
      final repo = repoOf();
      await repo.sendMessage(conversationId: 'c1', body: '', clientId: 'x', sticker: 'noto-1f600');
      expect(server.requests.last.body['sticker'], 'noto-1f600');
      await repo.sendMessage(conversationId: 'c1', body: 'Kho', clientId: 'y', location: const ConnectLocation(lat: 10.8, lng: 106.7, label: 'Kho'));
      expect(server.requests.last.body['location'], {'lat': 10.8, 'lng': 106.7, 'label': 'Kho'});
    });
  });

  group('nhân viên: gọi, link nhóm', () {
    late FakeConnectServer erp;
    late StaffConnectApi api;
    setUp(() {
      erp = FakeConnectServer();
      api = StaffConnectApi(dio: erp.dio('https://erp.test'));
    });

    test('"Gọi" = họp bằng link có khách: POST meetings -> gửi guestUrl vào hội thoại -> trả mã họp', () async {
      final repo = ApiConnectChatRepository(StaffChatTransport(api, selfIdProvider: () => 'u1'));
      expect(repo.capabilities.calls, isTrue);
      erp.reply('POST /api/platform/v1/meetings', {'meeting': {'id': 'm1', 'code': 'abc-defg', 'guestUrl': 'https://erp.test/meet/abc-defg?org=x'}});
      erp.reply('POST /api/platform/v1/connect/chat/conversations/c1/messages', {'message': _msg('m9', 'u1', 'https://erp.test/meet/abc-defg?org=x')});
      final code = await repo.startCall('c1', title: 'Gọi Chị Lan');
      expect(code, 'abc-defg');
      expect(erp.requests.first.body, {'title': 'Gọi Chị Lan', 'allowGuests': true});
      expect(erp.requests.last.body['body'], 'https://erp.test/meet/abc-defg?org=x');
    });

    test('link nhóm do nhân viên tạo: POST invitations kind=group; thu hồi bằng DELETE; khách không có', () async {
      final repo = ApiConnectChatRepository(StaffChatTransport(api, selfIdProvider: () => 'u1'));
      erp.reply('POST /api/platform/v1/connect/invitations', {'invitation': {'id': 'inv1'}, 'code': 'G1', 'path': '/abc/nhom/G1'});
      expect(await repo.createGroupInviteLink('g1'), 'https://connect.svndts.com/abc/nhom/G1');
      expect(erp.requests.last.body, {'kind': 'group', 'groupConversationId': 'g1', 'expiresInHours': 168});
      erp.reply('DELETE /api/platform/v1/connect/invitations/inv1', null, status: 204);
      await repo.revokeGroupInviteLink('g1');
      expect(erp.requests.last.method, 'DELETE');
      server = FakeConnectServer();
    });
  });
}
