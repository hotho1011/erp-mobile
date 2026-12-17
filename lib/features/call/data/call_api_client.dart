import 'dart:io' as io;

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';

import '../../../core/network/api_client_helper.dart';
import '../../../core/realtime/realtime_service.dart';
import '../../../core/security/tls_policy.dart';
import '../../auth/presentation/providers/auth_provider.dart';
import '../domain/call_accept_logic.dart';
import '../domain/call_api.dart';
import '../domain/call_ringing_logic.dart';
import '../domain/call_models.dart';

/// Cài đặt thật của [CallApi] (giống `call-api.ts` của web): tín hiệu đi qua socket realtime dùng chung (emit có ack),
/// cấu hình và thẻ vào phòng qua HTTP `/api/realtime/v1/calls/...` bằng cookie phiên như mọi API khác của app.
class CallApiClient implements CallApi {
  CallApiClient({RealtimeService? realtime, Dio? dio})
      : _realtime = realtime ?? RealtimeService.instance,
        _dio = dio ?? _createDio();

  static const String root = '/api/realtime/v1/calls';

  final RealtimeService _realtime;
  final Dio _dio;

  static Dio _createDio() {
    final dio = Dio(BaseOptions(
      baseUrl: AuthProvider.authBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
    ));
    ApiClientHelper.configureDio(dio);
    return dio;
  }

  Future<CallAck> _send(String event, Map<String, dynamic> payload) async {
    try {
      return CallAck.parse(await _realtime.request(event, payload));
    } catch (e) {
      debugPrint('[Call] $event failed: $e');
      return CallAck.offline;
    }
  }

  @override
  Future<CallAck> invite(String conversationId, CallMedia media) {
    if (conversationId.startsWith(kConnectCallPrefix)) return _inviteConnect(conversationId.substring(kConnectCallPrefix.length), media);
    return _send(kCallInviteEvent, {'conversationId': conversationId, 'media': media.wire});
  }

  /// Thẻ vào phòng trả kèm khi gọi khách (`{ok, call, token}`): dùng ngay ở [token] thay vì xin lại.
  static final Map<String, CallTokenResponse> _inviteTokens = {};

  /// NHÂN VIÊN gọi KHÁCH (SVN Connect): REST `POST /calls/connect {conversationId, media}` -> `{ok, call, token}` | lỗi nghiệp vụ.
  Future<CallAck> _inviteConnect(String conversationId, CallMedia media) async {
    try {
      final res = await _dio.post(
        '$root/connect',
        data: {'conversationId': conversationId, 'media': media.wire},
        options: Options(sendTimeout: const Duration(seconds: 10), receiveTimeout: const Duration(seconds: 10)),
      );
      return connectInviteAckOf(res.data, _inviteTokens);
    } on DioException catch (e) {
      final body = e.response?.data;
      if (e.response?.statusCode == 404 && (body is! Map || body['ok'] == null)) {
        return const CallAck.fail('not_supported', 'Máy chủ chưa hỗ trợ gọi khách hàng.');
      }
      return connectInviteAckOf(body, _inviteTokens);
    } catch (e) {
      debugPrint('[Call] connect invite failed: $e');
      return CallAck.offline;
    }
  }

  @override
  Future<CallAck> accept(String callId) => _send(kCallAcceptEvent, {'callId': callId});

  /// Máy chủ đã trả 404 cho route REST mới: khỏi thử lại trong phiên chạy này.
  static bool _restAcceptMissing = false;
  static bool _restDeclineMissing = false;

  @override
  Future<CallAcceptResult> acceptWithToken(String callId) async {
    if (_restAcceptMissing) return const CallAcceptResult.unsupported();
    final clock = Stopwatch()..start();
    CallAcceptResult result;
    try {
      // Phiên hết hạn: interceptor làm mới MỘT lần (dùng chung với mọi request 401 khác) rồi gửi lại.
      final res = await _dio.post(
        '$root/${Uri.encodeComponent(callId)}/accept',
        data: const <String, dynamic>{},
        options: Options(sendTimeout: const Duration(seconds: 8), receiveTimeout: const Duration(seconds: 8)),
      );
      result = parseCallAcceptResponse(status: res.statusCode, body: res.data);
    } on DioException catch (e) {
      result = parseCallAcceptResponse(status: e.response?.statusCode, body: e.response?.data);
      if (!result.unsupported) debugPrint('[Call] REST accept failed: ${e.type} ${e.response?.statusCode}');
    } catch (e) {
      debugPrint('[Call] REST accept failed: $e');
      result = CallAcceptResult.offline;
    }
    if (result.unsupported) _restAcceptMissing = true;
    debugPrint('[Call] REST accept $callId: ${result.ack.ok ? 'ok' : result.ack.error} in ${clock.elapsedMilliseconds} ms');
    return result;
  }

  /// Từ chối: REST trước (không phụ thuộc socket), máy chủ cũ / chưa gửi được thì lùi về socket `call.decline`.
  @override
  Future<CallAck> decline(String callId) async {
    if (!_restDeclineMissing) {
      bool? done;
      Object? body;
      try {
        final res = await _dio.post(
          '$root/${Uri.encodeComponent(callId)}/decline',
          data: const <String, dynamic>{},
          options: Options(sendTimeout: const Duration(seconds: 8), receiveTimeout: const Duration(seconds: 8)),
        );
        body = res.data;
        done = parseCallDeclineResponse(status: res.statusCode, body: body);
      } on DioException catch (e) {
        body = e.response?.data;
        done = parseCallDeclineResponse(status: e.response?.statusCode, body: body);
      } catch (e) {
        done = false;
      }
      if (done == null) _restDeclineMissing = true;
      if (done == true) return declineAckOf(body);
    }
    return _send(kCallDeclineEvent, {'callId': callId});
  }

  /// Ack của REST decline: `{ok:true}` không kèm trạng thái cuộc gọi nên trả `fail('done')` (người gọi chỉ cần biết "đã gửi").
  @visibleForTesting
  static CallAck declineAckOf(Object? body) => callSimpleAckOf(body);

  static bool _restEndMissing = false;
  static bool _restHeartbeatMissing = false;

  /// POST REST `/calls/:id/<action>` (không cần socket). Trả (mã HTTP, thân); `null` mã = không tới được máy chủ.
  Future<({int? status, Object? body})> _postRest(String callId, String action) async {
    try {
      final res = await _dio.post(
        '$root/${Uri.encodeComponent(callId)}/$action',
        data: const <String, dynamic>{},
        options: Options(sendTimeout: const Duration(seconds: 8), receiveTimeout: const Duration(seconds: 8)),
      );
      return (status: res.statusCode, body: res.data);
    } on DioException catch (e) {
      return (status: e.response?.statusCode, body: e.response?.data);
    } catch (e) {
      debugPrint('[Call] REST $action failed: $e');
      return (status: null, body: null);
    }
  }

  /// Từ chối từ **isolate nền** (bấm "Từ chối" trên thông báo khi app tắt): REST bằng cookie đã lưu, KHÔNG qua interceptor làm
  /// mới phiên (isolate nền làm mới sẽ xoay mã làm mới, tranh chấp với isolate chính). `true` = máy chủ đã nhận; `false` = chưa
  /// gửi được; `null` = máy chủ cũ chưa có route.
  static Future<bool?> declineWithCookies(String callId, String cookies) async {
    final dio = Dio(BaseOptions(
      baseUrl: AuthProvider.authBaseUrl,
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 8),
      validateStatus: (_) => true,
    ));
    (dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () => TlsPolicy.apply(io.HttpClient());
    try {
      final csrf = AuthProvider.extractCsrf(cookies);
      final res = await dio.post(
        '$root/${Uri.encodeComponent(callId)}/decline',
        data: const <String, dynamic>{},
        options: Options(headers: {
          'cookie': cookies,
          if (csrf.isNotEmpty) 'x-csrf-token': csrf,
          'Origin': AuthProvider.authBaseUrl,
          'Referer': '${AuthProvider.authBaseUrl}/applications',
        }),
      );
      return parseCallDeclineResponse(status: res.statusCode, body: res.data);
    } catch (e) {
      debugPrint('[Call] background REST decline failed: $e');
      return false;
    } finally {
      dio.close(force: true);
    }
  }

  /// Rời cuộc gọi: REST trước (không phụ thuộc socket), máy chủ cũ (404) / chưa gửi được thì socket `call.end`. "Kết thúc cho
  /// tất cả" (chủ phòng) chỉ có trên socket.
  @override
  Future<CallAck> end(String callId, {bool all = false}) async {
    if (!all && !_restEndMissing) {
      final res = await _postRest(callId, 'end');
      final done = parseCallDeclineResponse(status: res.status, body: res.body);
      if (done == null) _restEndMissing = true;
      if (done == true) return callSimpleAckOf(res.body);
    }
    return _send(kCallEndEvent, {'callId': callId, if (all) 'all': true});
  }

  @override
  Future<CallAck> add(String callId, List<String> userIds) => _send(kCallAddEvent, {'callId': callId, 'userIds': userIds});

  @override
  Future<CallAck> moderate(String callId, String userId, String action) =>
      _send(kCallModerateEvent, {'callId': callId, 'userId': userId, 'action': action});

  /// Nhịp tim: qua socket khi đang nối; socket chưa nối (vừa thức dậy, đổi mạng, máy chủ ngắt) thì qua REST để máy chủ không
  /// cho rời cuộc (im lặng ~75 giây / socket mất 30 giây là bị rời). Máy chủ cũ (404) thì như trước (trả "chưa kết nối").
  @override
  Future<CallAck> heartbeat(String callId) async {
    if (_realtime.isConnected) {
      final ack = await _send(kCallHeartbeatEvent, {'callId': callId});
      if (ack.ok || ack.error != 'unavailable' || _restHeartbeatMissing) return ack;
    } else if (_restHeartbeatMissing) {
      return _send(kCallHeartbeatEvent, {'callId': callId});
    }
    final res = await _postRest(callId, 'heartbeat');
    final ack = parseCallHeartbeatResponse(status: res.status, body: res.body);
    if (ack != null) return ack;
    _restHeartbeatMissing = true;
    return _send(kCallHeartbeatEvent, {'callId': callId});
  }

  @override
  Future<CallAck> joinMeeting(String code) => _send(kMeetingJoinEvent, {'code': code.trim()});

  @override
  Future<CallTokenResponse> token(String callId) async {
    final ready = _inviteTokens.remove(callId);
    if (ready != null) return ready;
    try {
      final res = await _dio.post('$root/${Uri.encodeComponent(callId)}/token');
      final data = res.data;
      if (res.statusCode == 200 && data is Map) {
        final token = CallTokenResponse.fromJson(Map<String, dynamic>.from(data));
        if (token.url.isNotEmpty && token.token.isNotEmpty) return token;
      }
    } on DioException catch (e) {
      final body = e.response?.data;
      final message = body is Map ? body['message'] : null;
      if (message is String && message.trim().isNotEmpty) throw CallApiException(message);
    } catch (e) {
      debugPrint('[Call] token failed: $e');
    }
    throw const CallApiException('Không vào được cuộc gọi, vui lòng thử lại.');
  }

  @override
  Future<CallConfig?> config() async {
    try {
      final res = await _dio.get('$root/config');
      final data = res.data;
      if (res.statusCode == 200 && data is Map) return CallConfig.fromJson(Map<String, dynamic>.from(data));
    } catch (e) {
      debugPrint('[Call] config failed: $e');
    }
    return null;
  }

  @override
  Future<List<CallIncoming>> ringing() async {
    try {
      final res = await _dio.get('$root/ringing');
      if (res.statusCode == 200) return parseRingingResponse(res.data);
    } on DioException catch (e) {
      // 404: máy chủ chưa triển khai endpoint này, lặng lẽ bỏ qua.
      if (e.response?.statusCode != 404) debugPrint('[Call] ringing failed: $e');
    } catch (e) {
      debugPrint('[Call] ringing failed: $e');
    }
    return const [];
  }
}

/// Đọc phản hồi "gọi" có kèm thẻ (`{ok:true, call, token}` | `{ok:false, error, message}`), cất thẻ vào [tokens] theo `callId`.
/// Dùng chung cho nhân viên gọi khách và khách gọi doanh nghiệp.
CallAck connectInviteAckOf(Object? body, Map<String, CallTokenResponse> tokens) {
  final ack = CallAck.parse(body);
  if (ack.ok && body is Map && body['token'] is Map) {
    final t = CallTokenResponse.fromJson(Map<String, dynamic>.from(body['token'] as Map));
    if (t.url.isNotEmpty && t.token.isNotEmpty) tokens[ack.call!.callId] = t;
  }
  return ack;
}
