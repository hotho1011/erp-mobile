import 'package:flutter/foundation.dart';

import '../../call/data/call_api_client.dart' show connectInviteAckOf;
import '../../call/domain/call_accept_logic.dart';
import '../../call/domain/call_api.dart';
import '../../call/domain/call_models.dart';
import '../../call/domain/call_ringing_logic.dart';
import '../data/api/connect_api_client.dart';
import '../data/api/connect_http.dart';

/// Cách gửi một lời gọi REST cuộc gọi của KHÁCH bằng thẻ của doanh nghiệp [tenant] (thay được khi test).
typedef ConnectCallSend = Future<dynamic> Function(String tenant, String method, String path, {Object? data});

/// [CallApi] của KHÁCH (hợp đồng `connect-goi-hop-dong.md` mục 3): `/api/connect/v1/calls`, Bearer thẻ doanh nghiệp, lỗi nghiệp vụ trả
/// HTTP 200 `{ok:false, error, message}`. Khách có nhiều doanh nghiệp: thao tác theo `callId` thử doanh nghiệp đang gắn trước, gặp
/// `not_found` thì thử các doanh nghiệp còn lại (bấm Nghe trên CallKit không mang mã doanh nghiệp) và nhớ cuộc gọi thuộc đâu.
class ConnectCustomerCallApi extends CallApi {
  ConnectCustomerCallApi({required this.tenantCode, required this.send, required this.tenants});

  final String tenantCode;
  final ConnectCallSend send;

  /// Mọi doanh nghiệp trong ví (gồm [tenantCode]).
  final List<String> Function() tenants;

  static const String _root = '/api/connect/v1/calls';

  /// Cuộc gọi -> doanh nghiệp (dùng chung mọi phiên trong lần chạy app).
  static final Map<String, String> callTenants = {};
  final Map<String, CallTokenResponse> _tokens = {};

  /// Doanh nghiệp của [callId] nếu đã biết.
  static String? tenantOf(String callId) => callTenants[callId];

  void _remember(CallAck ack, String tenant) {
    final id = ack.call?.callId;
    if (id != null) callTenants[id] = tenant;
  }

  List<String> _order(String callId) {
    final known = callTenants[callId];
    final all = tenants();
    return [
      ?known,
      if (known != tenantCode) tenantCode,
      for (final t in all)
        if (t != tenantCode && t != known) t,
    ];
  }

  /// Gửi và trả (mã HTTP, thân): lỗi HTTP của máy khách Connect được đổi lại thành mã để dùng chung bộ đọc của cuộc gọi nội bộ.
  Future<({int? status, Object? body})> _post(String tenant, String path, {Object? data}) async {
    try {
      final body = await send(tenant, 'POST', path, data: data ?? const <String, dynamic>{});
      return (status: 200, body: body);
    } on ConnectApiException catch (e) {
      return (status: e.network ? null : e.status, body: {'ok': false, 'error': e.code ?? 'invalid', 'message': e.message ?? ''});
    } catch (e) {
      debugPrint('[ConnectCall] $path failed: $e');
      return (status: null, body: null);
    }
  }

  @override
  Future<CallAck> invite(String conversationId, CallMedia media) async {
    final r = await _post(tenantCode, _root, data: {'conversationId': conversationId, 'media': media.wire});
    if (r.status == null) return CallAck.offline;
    final ack = connectInviteAckOf(r.body, _tokens);
    _remember(ack, tenantCode);
    return ack;
  }

  @override
  Future<CallAcceptResult> acceptWithToken(String callId) async {
    CallAcceptResult? last;
    for (final t in _order(callId)) {
      final r = await _post(t, '$_root/${Uri.encodeComponent(callId)}/accept');
      final result = parseCallAcceptResponse(status: r.status, body: r.body);
      last = result;
      if (result.ack.ok) {
        _remember(result.ack, t);
        return result;
      }
      if (result.ack.error != 'not_found') return result;
    }
    return last ?? CallAcceptResult.offline;
  }

  @override
  Future<CallAck> accept(String callId) async => (await acceptWithToken(callId)).ack;

  Future<CallAck> _op(String callId, String action) async {
    CallAck? last;
    for (final t in _order(callId)) {
      final r = await _post(t, '$_root/${Uri.encodeComponent(callId)}/$action');
      if (r.status == null) return CallAck.offline;
      final ack = action == 'heartbeat' ? (parseCallHeartbeatResponse(status: r.status, body: r.body) ?? CallAck.offline) : callSimpleAckOf(r.body);
      last = ack;
      if (ack.ok || ack.error != 'not_found') {
        callTenants[callId] = t;
        return ack;
      }
    }
    return last ?? CallAck.offline;
  }

  @override
  Future<CallAck> decline(String callId) => _op(callId, 'decline');

  @override
  Future<CallAck> end(String callId, {bool all = false}) => _op(callId, 'end');

  @override
  Future<CallAck> heartbeat(String callId) => _op(callId, 'heartbeat');

  @override
  Future<CallAck> add(String callId, List<String> userIds) async => const CallAck.fail('not_supported', 'Cuộc gọi với doanh nghiệp không mời thêm người được.');

  @override
  Future<CallAck> moderate(String callId, String userId, String action) async => const CallAck.fail('forbidden', 'Không thực hiện được.');

  @override
  Future<CallTokenResponse> token(String callId) async {
    final ready = _tokens.remove(callId);
    if (ready != null) return ready;
    final tenant = callTenants[callId] ?? tenantCode;
    try {
      final body = await send(tenant, 'POST', '$_root/${Uri.encodeComponent(callId)}/token', data: const <String, dynamic>{});
      final t = CallTokenResponse.fromJson(asMap(body));
      if (t.url.isNotEmpty && t.token.isNotEmpty) return t;
    } on ConnectApiException catch (e) {
      final m = e.message?.trim() ?? '';
      if (m.isNotEmpty) throw CallApiException(m);
    } catch (e) {
      debugPrint('[ConnectCall] token failed: $e');
    }
    throw const CallApiException('Không vào được cuộc gọi, vui lòng thử lại.');
  }

  @override
  Future<CallConfig?> config() async {
    try {
      return CallConfig.fromJson(asMap(await send(tenantCode, 'GET', '$_root/config')));
    } catch (e) {
      debugPrint('[ConnectCall] config failed: $e');
      return null;
    }
  }

  @override
  Future<List<CallIncoming>> ringing() => ringingOf(tenantCode);

  /// Cuộc đang đổ chuông cho khách ở doanh nghiệp [tenant] (tối đa 1).
  Future<List<CallIncoming>> ringingOf(String tenant) async {
    try {
      final items = parseRingingResponse(await send(tenant, 'GET', '$_root/ringing'));
      for (final i in items) {
        callTenants[i.call.callId] = tenant;
      }
      return items;
    } catch (e) {
      debugPrint('[ConnectCall] ringing failed: $e');
      return const [];
    }
  }
}

/// Gửi bằng [ConnectApiClient] gắn thẻ doanh nghiệp (tự làm mới thẻ một lần khi 401).
ConnectCallSend connectCallSender(ConnectApiClient Function(String tenant) clientFor) =>
    (tenant, method, path, {data}) => clientFor(tenant).call(method, path, data: data);
