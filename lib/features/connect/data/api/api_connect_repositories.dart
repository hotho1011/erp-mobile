import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

import '../../../../core/config/app_environment.dart';
import '../../../../core/realtime/realtime_service.dart';
import '../../../call/presentation/call_voip_ios.dart';
import '../../../chat/data/models/chat_group_models.dart';
import '../../../chat/data/services/group_board_api.dart';
import '../../domain/connect_crm_models.dart';
import '../../domain/connect_models.dart';
import '../../domain/connect_repositories.dart';
import 'connect_api_client.dart';
import 'connect_http.dart';
import 'connect_message_actions_api.dart';
import 'connect_parsers.dart';
import 'connect_realtime.dart';
import 'staff_connect_api.dart';
import 'connect_client_id.dart';
import '../connect_group_link_store.dart';

// BẢN THẬT: nối API backend `docs/svn-connect.md` mục 4 ở `/api/connect/v1` (khách, Bearer thẻ doanh nghiệp/danh tính) và
// `/api/platform/v1/connect` (nhân viên, cookie ERP). Chức năng backend CHƯA có thì ném [ConnectApiNotReady] và giao diện ẩn qua `capabilities`.

String _platformName() {
  try {
    return Platform.isIOS ? 'ios' : 'android';
  } catch (_) {
    return 'android';
  }
}

/// Lấy mã ghép (8 ký tự) từ QR `/ghep/<mã>` hoặc mã gõ tay.
String pairingCodeOf(String codeOrLink) {
  final t = codeOrLink.trim();
  final uri = Uri.tryParse(t);
  if (uri != null && uri.pathSegments.length >= 2 && uri.pathSegments[uri.pathSegments.length - 2] == 'ghep') return uri.pathSegments.last.toUpperCase();
  return t.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
}

String _maskPhone(String p) => p.length <= 4 ? p : '${p.substring(0, 2)}${'*' * (p.length - 4)}${p.substring(p.length - 2)}';

// ------------------------------------------------------------------ Đăng nhập / ví phiên

class ApiConnectAuthRepository implements ConnectAuthRepository {
  ApiConnectAuthRepository(this.client);
  final ConnectApiClient client;

  /// requestId -> số điện thoại / phiên (để "gửi lại" đúng luồng: đăng nhập hay nâng cấp).
  final Map<String, ({String phone, CustomerSession? session})> _otp = {};
  final Map<String, String> _pollSecrets = {};

  Future<T> _auth<T>(Future<T> Function() body, {bool otp = false}) async {
    try {
      return await body();
    } on ConnectApiException catch (e) {
      throw e.toAuth(otp: otp);
    }
  }

  @override
  Future<ConnectLoginOptions> loginOptions({String? tenantCode}) async {
    try {
      // Chưa biết doanh nghiệp (màn "Kết nối doanh nghiệp" trước khi quét link): hỏi tuỳ chọn CHUNG; có mã doanh nghiệp thì hỏi của doanh nghiệp đó.
      final path = tenantCode == null || tenantCode.isEmpty ? '/api/connect/v1/auth/options' : '/api/connect/v1/portal/${Uri.encodeComponent(tenantCode)}';
      final j = asMap(await client.publicCall('GET', path));
      // Máy chủ bật captcha (khoá site) vẫn cho app xin mã: app không giải được captcha nên máy chủ áp hạn mức chặt hơn cho yêu cầu của app.
      return ConnectLoginOptions(phoneVerificationAvailable: asMap(j['channels'])['zalo'] == true);
    } on ConnectApiException {
      return const ConnectLoginOptions();
    }
  }

  @override
  Future<Map<String, Object?>?> portalTheme(String tenantCode) async {
    try {
      final j = asMap(await client.publicCall('GET', '/api/connect/v1/portal/${Uri.encodeComponent(tenantCode)}'));
      final vars = asMap(asMap(j['theme'])['vars']);
      return Map<String, Object?>.from(vars);
    } catch (e) {
      debugPrint('[Connect] portal theme $tenantCode failed: $e');
      return null;
    }
  }

  @override
  Future<ConnectInvitePreview> resolveInvite(String tenantCode, {String? inviteCode}) => _auth(() async {
    final j = asMap(await client.publicCall('GET', '/api/connect/v1/portal/${Uri.encodeComponent(tenantCode)}', query: {if (inviteCode != null) 'invitation': inviteCode}));
    final inv = j['invitation'] is Map ? asMap(j['invitation']) : null;
    if (inviteCode != null && inv == null) throw const ConnectAuthException(ConnectAuthError.invalidRequest);
    return ConnectInvitePreview(
      tenant: ConnectTenant(code: (str(j['tenantCode']) ?? tenantCode).toLowerCase(), name: str(j['tenantName']) ?? tenantCode, logoUrl: str(j['logoUrl']) ?? str(j['tenantLogoUrl'])),
      inviteeName: str(inv?['inviteeName']),
      phoneMasked: str(inv?['phoneMasked']),
      inviterName: str(inv?['inviterName']) ?? str(asMap(inv?['inviter'])['name']) ?? str(asMap(inv?['inviter'])['displayName']),
      inviterTitle: str(inv?['inviterTitle']) ?? str(inv?['inviterUnit']) ?? str(asMap(inv?['inviter'])['title']) ?? str(asMap(inv?['inviter'])['unit']),
      captchaRequired: str(j['captchaSiteKey']) != null,
      isGroup: inv?['kind'] == 'group',
      label: str(inv?['label']),
      expiresAt: date(inv?['expiresAt']),
      maxUses: inv?['maxUses'] is num ? (inv!['maxUses'] as num).toInt() : null,
      shortCode: str(inv?['shortCode']),
      crmCustomerLabel: str(inv?['crmCustomerLabel']),
    );
  });

  /// `guest/start` ĐÃ BỎ ở máy chủ (24/12: luôn 403 `account_required`); app không còn gọi — trang mời dùng `ConnectAccountService` (số + mật khẩu).
  /// Giữ hàm cho hợp đồng [ConnectAuthRepository] (bản giả dùng để dựng khách trong kiểm thử).
  @override
  Future<CustomerSession> startWithInvite({required String tenantCode, String? inviteCode, required String displayName, String? via}) => _auth(() async {
    final j = await client.publicCall('POST', '/api/connect/v1/guest/start', data: {
      'tenantCode': tenantCode,
      'invitationCode': inviteCode,
      'displayName': displayName.trim(),
      'platform': _platformName(),
      if (via != null) 'via': via == 'qr' || via == 'code' ? via : 'link',
    });
    final s = parseSessionResponse(j);
    if (s.accessToken.isEmpty) throw const ConnectAuthException(ConnectAuthError.notAvailable);
    return s;
  });

  @override
  Future<Map<String, int>> unreadCounts(List<CustomerSession> wallet) async {
    final out = <String, int>{};
    for (final s in wallet) {
      try {
        final j = asMap(await client.call('GET', '/api/connect/v1/chat/unread', session: s));
        out[s.tenantCode] = j['unreadTotal'] is num ? (j['unreadTotal'] as num).toInt() : 0;
      } catch (e) {
        debugPrint('[Connect] unread ${s.tenantCode} failed: $e');
      }
    }
    return out;
  }

  @override
  Future<CustomerSession?> refreshSession(CustomerSession session) async {
    final rt = session.refreshToken;
    if (rt == null || rt.isEmpty) return null;
    try {
      final j = await client.publicCall('POST', '/api/connect/v1/auth/refresh', data: {'refreshToken': rt});
      final fresh = parseSessionResponse(j);
      if (fresh.accessToken.isEmpty) return null;
      return fresh;
    } on ConnectApiException catch (e) {
      if (e.network) rethrow;
      return null;
    }
  }

  @override
  Future<void> leaveWorkspace(CustomerSession session) async {
    try {
      await client.withToken('POST', '/api/connect/v1/auth/logout', session.accessToken);
    } catch (e) {
      debugPrint('[Connect] logout failed: $e');
    }
  }

  ConnectOtpChallenge _challenge(Object? j, String phone) {
    final m = asMap(j);
    return ConnectOtpChallenge(
      id: str(m['requestId']) ?? '',
      channel: ConnectOtpChannel.zalo,
      maskedTarget: _maskPhone(phone),
      resendAfter: Duration(seconds: m['resendAfterSeconds'] is num ? (m['resendAfterSeconds'] as num).toInt() : 45),
      expiresIn: Duration(seconds: m['expiresInSeconds'] is num ? (m['expiresInSeconds'] as num).toInt() : 300),
    );
  }

  @override
  Future<ConnectOtpChallenge> requestLoginOtp({required String phone}) => _auth(() async {
    final c = _challenge(await client.publicCall('POST', '/api/connect/v1/auth/otp/request', data: {'phone': phone}), phone);
    _otp[c.id] = (phone: phone, session: null);
    return c;
  });

  @override
  Future<CustomerIdentity> confirmLoginOtp({required String challengeId, required String code}) => _auth(
    () async => parseIdentityResponse(await client.publicCall('POST', '/api/connect/v1/auth/otp/verify', data: {'requestId': challengeId, 'code': code, 'platform': _platformName()})),
    otp: true,
  );

  @override
  Future<ConnectOtpChallenge> requestPhoneVerification(CustomerSession session, String phone) => _auth(() async {
    final c = _challenge(await client.call('POST', '/api/connect/v1/upgrade/request', data: {'phone': phone}, session: session), phone);
    _otp[c.id] = (phone: phone, session: session);
    return c;
  });

  @override
  Future<ConnectOtpChallenge> resendPhoneVerification(String challengeId) => _auth(() async {
    final prev = _otp[challengeId];
    if (prev == null) throw const ConnectAuthException(ConnectAuthError.invalidRequest);
    final j = prev.session == null
        ? await client.publicCall('POST', '/api/connect/v1/auth/otp/request', data: {'phone': prev.phone})
        : await client.call('POST', '/api/connect/v1/upgrade/request', data: {'phone': prev.phone}, session: prev.session);
    final c = _challenge(j, prev.phone);
    _otp[c.id] = prev;
    return c;
  });

  @override
  Future<CustomerIdentity> confirmPhoneVerification(CustomerSession session, {required String challengeId, required String code}) => _auth(
    () async => parseIdentityResponse(await client.call('POST', '/api/connect/v1/upgrade/verify', data: {'requestId': challengeId, 'code': code}, session: session)),
    otp: true,
  );

  @override
  Future<CustomerSession> openVerifiedWorkspace(CustomerIdentity identity, String tenantCode) => _auth(
    () async => parseSessionResponse(await client.withToken('POST', '/api/connect/v1/identity/tenants/${Uri.encodeComponent(tenantCode)}/token', identity.accessToken)),
  );

  @override
  Future<ConnectProfile> getProfile(CustomerSession session) async {
    final me = asMap(await client.call('GET', '/api/connect/v1/me', session: session));
    var channels = <ConnectNotifyChannel>{ConnectNotifyChannel.app};
    var hide = false;
    try {
      final prefs = await client.call('GET', '/api/connect/v1/me/notifications', session: session);
      channels = _channelsOf(prefs, session.verified);
      hide = asMap(prefs)['preview'] == false;
    } on ConnectApiException {
      // Máy chủ cũ chưa có route: giữ mặc định.
    }
    return ConnectProfile(
      displayName: str(me['displayName']) ?? session.displayName,
      // Số đã che do backend giữ; app chỉ biết đã xác minh hay chưa.
      verifiedPhones: session.verified ? const ['✓'] : const [],
      channels: channels,
      hidePreview: hide,
    );
  }

  /// `CustomerNotifyPrefs {browser, app, zalo}`; thiếu khoá = bật. Zalo chỉ tính khi đã xác minh số.
  static Set<ConnectNotifyChannel> _channelsOf(Object? raw, bool verified) {
    final j = asMap(raw);
    return {
      if (j['app'] != false) ConnectNotifyChannel.app,
      if (verified && j['zalo'] != false) ConnectNotifyChannel.zalo,
    };
  }

  @override
  Future<ConnectProfile> setNotificationChannels(CustomerSession session, Set<ConnectNotifyChannel> channels, {bool? hidePreview}) async {
    final j = await client.call('PUT', '/api/connect/v1/me/notifications', data: {
      'app': channels.contains(ConnectNotifyChannel.app),
      'zalo': channels.contains(ConnectNotifyChannel.zalo),
      if (hidePreview != null) 'preview': !hidePreview,
    }, session: session);
    return ConnectProfile(displayName: session.displayName, verifiedPhones: session.verified ? const ['✓'] : const [], channels: _channelsOf(j, session.verified), hidePreview: asMap(j)['preview'] == false);
  }

  @override
  Future<ConnectDeviceLoginRequest> startDeviceLogin({required String deviceName}) => _auth(() async {
    final j = asMap(await client.publicCall('POST', '/api/connect/v1/pairing/start', data: {'deviceName': deviceName}));
    final id = str(j['pairingId']) ?? '';
    final code = str(j['code']) ?? '';
    final secret = str(j['pollSecret']) ?? '';
    _pollSecrets[id] = secret;
    return ConnectDeviceLoginRequest(
      id: id,
      pollSecret: secret,
      link: '${AppEnvironment.connectBaseUrl}/ghep/$code',
      shortCode: code,
      expiresAt: DateTime.now().add(Duration(seconds: j['expiresInSeconds'] is num ? (j['expiresInSeconds'] as num).toInt() : 120)),
    );
  });

  @override
  Future<ConnectDeviceLoginStatus> pollDeviceLogin(String requestId) async {
    final secret = _pollSecrets[requestId];
    if (secret == null) return const ConnectDeviceLoginStatus(ConnectDeviceLoginState.expired);
    try {
      final j = asMap(await client.publicCall('POST', '/api/connect/v1/pairing/claim', data: {'pairingId': requestId, 'pollSecret': secret}));
      switch (j['status']?.toString()) {
        case 'approved':
          _pollSecrets.remove(requestId);
          return ConnectDeviceLoginStatus(ConnectDeviceLoginState.approved, sessions: [parseSessionResponse(j['session'])]);
        case 'denied':
          return const ConnectDeviceLoginStatus(ConnectDeviceLoginState.denied);
        case 'expired':
          return const ConnectDeviceLoginStatus(ConnectDeviceLoginState.expired);
        default:
          return const ConnectDeviceLoginStatus(ConnectDeviceLoginState.pending);
      }
    } on ConnectApiException catch (e) {
      if (e.network) rethrow;
      return const ConnectDeviceLoginStatus(ConnectDeviceLoginState.expired);
    }
  }

  @override
  Future<ConnectDeviceLoginPreview> previewDeviceLogin(CustomerSession session, String codeOrLink) => _auth(() async {
    final j = asMap(await client.call('GET', '/api/connect/v1/pairing/${Uri.encodeComponent(pairingCodeOf(codeOrLink))}', session: session));
    return ConnectDeviceLoginPreview(
      deviceName: str(j['deviceName']) ?? 'Thiết bị mới',
      requestedAt: date(j['requestedAt']) ?? date(j['createdAt']) ?? DateTime.now(),
      maskedAddress: str(j['ipMasked']) ?? str(j['maskedIp']) ?? str(j['address']) ?? '',
    );
  });

  @override
  Future<void> answerDeviceLogin(CustomerSession session, String codeOrLink, {required bool approve}) => _auth(() async {
    await client.call('POST', '/api/connect/v1/pairing/${Uri.encodeComponent(pairingCodeOf(codeOrLink))}/${approve ? 'approve' : 'deny'}', session: session);
  });

  @override
  Future<List<ConnectDevice>> listDevices(CustomerSession session) async {
    final j = await client.call('GET', '/api/connect/v1/sessions', session: session);
    final rows = j is Map ? asList(j['items'] ?? j['sessions']) : asList(j);
    return [
      for (final r in rows)
        ConnectDevice(
          id: str(asMap(r)['id']) ?? '',
          name: _deviceName(asMap(r)),
          lastActiveAt: date(asMap(r)['lastUsedAt']),
          current: asMap(r)['current'] == true,
        ),
    ];
  }

  static String _deviceName(Map<String, dynamic> r) {
    final platform = switch (r['platform']?.toString()) {
      'ios' => 'iPhone/iPad',
      'android' => 'Android',
      _ => 'Trình duyệt',
    };
    return platform;
  }

  @override
  Future<void> revokeDevice(CustomerSession session, String deviceId) =>
      client.call('DELETE', '/api/connect/v1/sessions/${Uri.encodeComponent(deviceId)}', session: session);
}

// ------------------------------------------------------------------ Chat (khách và nhân viên dùng chung)

/// Cách gửi lời gọi chat: khách (`/api/connect/v1/chat/...`, Bearer) hoặc nhân viên (`/api/platform/v1/connect/chat/...`, cookie ERP).
abstract class ConnectChatTransport {
  Future<dynamic> call(String method, String path, {Object? data, Map<String, dynamic>? query});
  Future<void> putSigned(String url, List<int> bytes, Map<String, String> headers);
  String get selfId;
  bool get staffSide;
  Stream<ConnectEvent> events();

  /// Gửi tín hiệu tạm lên socket (vd. `connect.typing`); không có socket thì bỏ qua.
  void emit(String event, Object data);
}

class CustomerChatTransport implements ConnectChatTransport {
  CustomerChatTransport(this.client, {this.realtime});
  final ConnectApiClient client;
  final ConnectRealtime? realtime;

  @override
  Future<dynamic> call(String method, String path, {Object? data, Map<String, dynamic>? query}) =>
      client.call(method, '/api/connect/v1/$path', data: data, query: query);

  @override
  Future<void> putSigned(String url, List<int> bytes, Map<String, String> headers) => client.putSigned(url, bytes, headers);

  @override
  String get selfId => client.access.active?.accountId ?? '';

  @override
  bool get staffSide => false;

  @override
  Stream<ConnectEvent> events() => realtime?.stream() ?? const Stream.empty();

  @override
  void emit(String event, Object data) => realtime?.emit(event, data);
}

class StaffChatTransport implements ConnectChatTransport {
  StaffChatTransport(
    this.api, {
    required this.selfIdProvider,
    this.uploader,
    ConnectStaffSignalSource? signals,
    ConnectStaffSignalSource? typingSignals,
    void Function(String event, Object data)? emitter,
  }) : signals = signals ?? _erpSignals,
       // Nguồn tín hiệu riêng (test) mà không có nguồn "đang nhập" thì không nghe socket ERP thật.
       typingSignals = typingSignals ?? (signals == null ? _erpTyping : null),
       _emitter = emitter ?? RealtimeService.instance.emit;
  final StaffConnectApi api;
  final String Function() selfIdProvider;
  final Future<void> Function(String url, List<int> bytes, Map<String, String> headers)? uploader;

  /// Tín hiệu realtime `connect.staff.changed` (mặc định socket ERP chung, cùng socket với chat nội bộ).
  final ConnectStaffSignalSource signals;

  /// "Đang nhập" (`connect.typing`) của khách/đồng nghiệp tới đúng nhân viên trong hội thoại (socket ERP chung).
  final ConnectStaffSignalSource? typingSignals;
  final void Function(String event, Object data) _emitter;

  static VoidCallback _erpSignals(void Function(Map<String, dynamic> data) onData) => RealtimeService.instance.listen(connectStaffSignalEvent, onData);
  static VoidCallback _erpTyping(void Function(Map<String, dynamic> data) onData) => RealtimeService.instance.listen(connectTypingEvent, onData);

  @override
  void emit(String event, Object data) => _emitter(event, data);

  @override
  Future<dynamic> call(String method, String path, {Object? data, Map<String, dynamic>? query}) => api.call(method, path, data: data, query: query);

  @override
  Future<void> putSigned(String url, List<int> bytes, Map<String, String> headers) => (uploader ?? _upload)(url, bytes, headers);

  static Future<void> _upload(String url, List<int> bytes, Map<String, String> headers) =>
      ConnectApiClient(access: _NoSession()).putSigned(url, bytes, headers);

  /// Gọi API ERP khác của nhân viên (họp bằng link cho nút "Gọi").
  Future<dynamic> postErp(String path, Object data) => connectGuard(() async => (await api.dio.post<dynamic>(path, data: data)).data);

  @override
  String get selfId => selfIdProvider();

  @override
  bool get staffSide => true;

  /// Máy chủ báo nhân viên "có thay đổi" (không kèm mã hội thoại): danh sách và khung chat đang mở tải lại qua API đã áp phạm vi.
  @override
  Stream<ConnectEvent> events() => connectStaffEvents(signals, typing: typingSignals);
}

class _NoSession implements ConnectSessionAccess {
  @override
  CustomerSession? get active => null;
  @override
  Future<CustomerSession?> refresh(CustomerSession expired) async => null;
}

class ApiConnectChatRepository with ApiConnectMessageActions implements ConnectChatRepository {
  ApiConnectChatRepository(this.t, {ConnectGroupLinkStore? linkStore}) : _links = linkStore ?? ConnectGroupLinkStore();
  @override
  final ConnectChatTransport t;

  /// Chữ link mời nhóm đã tạo trên máy (mã gốc chỉ trả một lần).
  final ConnectGroupLinkStore _links;

  /// Nhắc hẹn vẫn "Làm sau" ở backend. Nhãn dán, vị trí tĩnh, vai trò nhóm, đổi tên nhóm đã có route (4.3.5-4.3.6); thêm/bớt thành viên và link nhóm chỉ nhân viên;
  /// "Gọi" chỉ nhân viên (họp bằng link, 4.3.7).
  @override
  ConnectChatCapabilities get capabilities => ConnectChatCapabilities(
    reminders: false,
    stickers: true,
    location: true,
    groupManage: true,
    groupInviteLink: t.staffSide,
    groupMembers: t.staffSide,
    searchConversations: false,
    calls: t.staffSide,
  );

  Never _na(String op) => throw ConnectApiNotReady(op);

  String _conv(String id) => 'chat/conversations/${Uri.encodeComponent(id)}';

  @override
  Future<List<ConnectConversation>> listConversations() async {
    final j = await t.call('GET', 'chat/conversations');
    final items = j is Map ? asList(j['items'] ?? j['conversations']) : asList(j);
    return [for (final c in items) parseConversation(c, selfId: t.selfId)];
  }

  @override
  Future<List<ConnectConversation>> searchConversations(String query) async {
    final q = query.trim().toLowerCase();
    final all = await listConversations();
    if (q.isEmpty) return all;
    return [
      for (final c in all)
        if (c.title.toLowerCase().contains(q) || (c.alias?.toLowerCase().contains(q) ?? false) || (c.lastMessage?.body.toLowerCase().contains(q) ?? false)) c,
    ];
  }

  Future<void> _patch(String id, Map<String, Object?> body) => t.call('PATCH', _conv(id), data: body);

  @override
  Future<void> setConversationPinned(String conversationId, bool value) => _patch(conversationId, {'pinned': value});
  @override
  Future<void> setConversationMuted(String conversationId, bool value, {DateTime? until}) =>
      _patch(conversationId, {'muted': value, if (value && until != null) 'mutedUntil': until.toUtc().toIso8601String()});
  @override
  Future<void> hideConversation(String conversationId) => _patch(conversationId, {'hidden': true});
  @override
  Future<void> setConversationMarkedUnread(String conversationId, bool value) => _patch(conversationId, {'markedUnread': value});

  /// Rỗng là xoá (máy chủ nhận null hoặc chuỗi rỗng); cắt 60 ký tự như máy chủ.
  @override
  Future<void> setConversationAlias(String conversationId, String? alias) {
    final v = (alias ?? '').trim();
    return _patch(conversationId, {'alias': v.isEmpty ? null : (v.length > 60 ? v.substring(0, 60) : v)});
  }

  @override
  Future<void> clearConversationHistory(String conversationId) => t.call('POST', '${_conv(conversationId)}/clear');
  @override
  Future<void> deleteConversation(String conversationId) => t.call('POST', '${_conv(conversationId)}/delete');
  @override
  Future<void> markAllRead() => t.call('POST', 'chat/conversations/read-all');

  @override
  Future<ConnectMessagePage> loadMessages(String conversationId, {String? beforeId}) async {
    final page = parsePage(await t.call('GET', '${_conv(conversationId)}/messages', query: {'limit': 30, if (beforeId != null) 'before': beforeId}), selfId: t.selfId);
    // Tin đã tự xoá: máy chủ đã ẩn với khách; phòng máy chủ cũ/bộ nhớ đệm vẫn trả dòng đó thì phía khách cũng không hiện.
    return t.staffSide ? page : page.withoutAutoDeleted();
  }

  @override
  Future<ConnectMessage> sendMessage({
    required String conversationId,
    required String body,
    List<String> attachmentIds = const [],
    required String clientId,
    String? replyToId,
    String? replyToAttachmentId,
    List<String> mentions = const [],
    String? sticker,
    ConnectLocation? location,
  }) async {
    final j = asMap(await t.call('POST', '${_conv(conversationId)}/messages', data: {
      'body': body,
      if (attachmentIds.isNotEmpty) 'attachmentIds': attachmentIds,
      'clientId': connectWireClientId(clientId),
      if (replyToId != null) 'replyToId': replyToId,
      if (replyToId != null && replyToAttachmentId != null) 'replyToAttachmentId': replyToAttachmentId,
      if (mentions.isNotEmpty) 'mentions': mentions,
      if (sticker != null) 'sticker': sticker,
      if (location != null) 'location': {'lat': location.lat, 'lng': location.lng, if (location.label != null) 'label': location.label},
    }));
    return parseMessage(j['message']);
  }

  @override
  Future<ConnectMessage> editMessage(String messageId, String body, {List<String> mentions = const []}) async =>
      parseMessage(await t.call('PATCH', 'chat/messages/${Uri.encodeComponent(messageId)}', data: {'body': body, if (mentions.isNotEmpty) 'mentions': mentions}));

  @override
  Future<void> recallMessage(String messageId) => t.call('DELETE', 'chat/messages/${Uri.encodeComponent(messageId)}');

  @override
  Future<ConnectMessage> reactToMessage(String messageId, String? reaction) async =>
      parseMessage(await t.call('PUT', 'chat/messages/${Uri.encodeComponent(messageId)}/reaction', data: {'reaction': reaction}));

  @override
  Future<List<ConnectPinned>> setMessagePinned(String conversationId, String messageId, bool pinned) async {
    final j = asMap(await t.call(pinned ? 'PUT' : 'DELETE', 'chat/messages/${Uri.encodeComponent(messageId)}/pin'));
    return [for (final p in asList(j['pins'])) parsePinned(p)];
  }

  @override
  Future<void> forwardMessage(String messageId, List<String> conversationIds) =>
      t.call('POST', 'chat/messages/${Uri.encodeComponent(messageId)}/forward', data: {'conversationIds': conversationIds});

  @override
  Future<ConnectSearchPage> searchMessages(String conversationId, String query, {String? beforeId}) async {
    final j = asMap(await t.call('GET', '${_conv(conversationId)}/messages/search', query: {'q': query, if (beforeId != null) 'before': beforeId}));
    return ConnectSearchPage(messages: [for (final m in asList(j['messages'])) parseMessage(m)].where((m) => t.staffSide || !m.autoDeleted).toList(), hasMore: j['hasMore'] == true);
  }

  @override
  Future<ConnectAttachment> uploadAttachment({required String conversationId, required List<int> bytes, required String fileName, required String contentType}) async {
    final init = asMap(await t.call('POST', 'chat/attachments/uploads', data: {'conversationId': conversationId, 'fileName': fileName, 'contentType': contentType, 'sizeBytes': bytes.length}));
    final att = parseAttachment(init['attachment']);
    final headers = {for (final e in asMap(init['uploadHeaders']).entries) e.key: e.value.toString()};
    await t.putSigned(str(init['uploadUrl']) ?? '', bytes, {'content-type': contentType, ...headers});
    await t.call('POST', 'chat/attachments/${Uri.encodeComponent(att.id)}/complete');
    return att;
  }

  @override
  Future<String?> attachmentUrl(String attachmentId, {bool download = false}) async {
    final j = asMap(await t.call('GET', 'chat/attachments/${Uri.encodeComponent(attachmentId)}/url', query: {if (download) 'download': 'true'}));
    return str(j['url']);
  }

  @override
  Future<ConnectSharedPage> listShared(String conversationId, ConnectSharedKind kind, {String? before, String? after, int limit = 30}) async =>
      parseSharedPage(await t.call('GET', '${_conv(conversationId)}/shared', query: {
        'kind': kind.name,
        'limit': '$limit',
        if ((before ?? '').isNotEmpty) 'before': before!,
        if ((after ?? '').isNotEmpty) 'after': after!,
      }));

  @override
  Future<void> markRead(String conversationId, String lastMessageId) => t.call('POST', '${_conv(conversationId)}/read');

  /// "Đang nhập" đi qua socket (`connect.typing {conversationId}`), cả khách lẫn nhân viên; máy chủ tự hết hạn nên không gửi "thôi nhập".
  /// Màn chat đã giãn nhịp (≥ 2 giây một lần) như chat nội bộ.
  @override
  Future<void> sendTyping(String conversationId, bool typing) async {
    if (!typing || conversationId.isEmpty) return;
    t.emit(connectTypingEvent, {'conversationId': conversationId});
  }

  @override
  Stream<ConnectEvent> events() => t.events();

  @override
  Future<List<ConnectReminder>> listReminders(String conversationId) async => const [];
  @override
  Future<ConnectReminder> createReminder(String conversationId, {required String title, required DateTime remindAt, String? messageId}) async => _na('chat.createReminder');
  @override
  Future<void> deleteReminder(String reminderId) async => _na('chat.deleteReminder');

  @override
  Future<ConnectGroupInfo> getGroup(String conversationId) async {
    final c = parseConversation(await t.call('GET', _conv(conversationId)), selfId: t.selfId);
    var role = c.myRole;
    final invite = await _activeInvite(conversationId);
    try {
      final g = parseGroupInfo(await t.call('GET', '${_conv(conversationId)}/group-info'));
      // Vai trò THẬT (danh sách thành viên) khác vai trò hiệu lực: nhân viên có quyền quản lý nhóm được group-info báo `isOwner`/`canManage`
      // (đổi vai trò, nhường quyền, thiết lập) nhưng chỉ trưởng nhóm thật giải tán được, và chỉ trưởng nhóm thật phải nhường quyền trước khi rời.
      final self = t.selfId;
      final realRole = g.roles.containsKey(self) ? g.roles[self] : (c.participants.any((p) => p.id == self) ? c.myRole : null);
      final actualOwner = realRole == ConnectRole.owner;
      if (g.owner) {
        role = ConnectRole.owner;
      } else if (g.admin && role == ConnectRole.member) {
        role = ConnectRole.deputy;
      }
      // Vai trò của từng thành viên lấy từ group-info; tên lấy từ `people` của hội thoại.
      return ConnectGroupInfo(
        id: c.id,
        title: c.title,
        members: [for (final p in c.participants) ConnectParticipant(id: p.id, displayName: p.displayName, isStaff: p.isStaff, role: g.roles[p.id] ?? p.role, online: p.online)],
        myRole: role,
        inviteLink: invite?.link,
        invite: invite,
        settings: g.settings,
        joinRequests: g.requests,
        avatarVersion: c.avatarVersion,
        dissolvedAt: c.dissolvedAt,
        conversation: c.copyWith(myRole: role, groupSettings: g.settings),
        actualOwner: actualOwner,
      );
    } on ConnectApiException {
      return ConnectGroupInfo(
        id: c.id,
        title: c.title,
        members: c.participants,
        myRole: role,
        inviteLink: invite?.link,
        invite: invite,
        settings: c.groupSettings,
        avatarVersion: c.avatarVersion,
        dissolvedAt: c.dissolvedAt,
        conversation: c,
      );
    }
  }

  /// Link mời nhóm còn hiệu lực (CHỈ nhân viên: `GET invitations` lọc theo nhóm). Chữ link lấy từ bộ nhớ máy (mã gốc chỉ trả lúc tạo).
  /// Không đọc được danh sách (thiếu quyền mời, máy chủ cũ) thì dùng link máy này đã tạo.
  Future<ConnectGroupInvite?> _activeInvite(String conversationId) async {
    if (!t.staffSide) return null;
    try {
      final found = parseActiveGroupInvite(await t.call('GET', 'invitations'), conversationId, pathToLink: ApiConnectInviteRepository.linkOf);
      if (found == null) return null;
      return ConnectGroupInvite(id: found.id, link: found.link ?? await _links.linkOf(found.id), hint: found.hint, expiresAt: found.expiresAt);
    } on ConnectApiException {
      final saved = await _links.latestFor(conversationId);
      return saved == null ? null : ConnectGroupInvite(id: saved.id, link: saved.link);
    }
  }

  @override
  Future<void> renameGroup(String conversationId, String title) => t.call('PATCH', '${_conv(conversationId)}/title', data: {'title': title});

  @override
  Future<List<ConnectParticipant>> listAddableContacts(String conversationId) async {
    if (!t.staffSide) _na('group.addable');
    final j = await t.call('GET', 'customers');
    final items = j is Map ? asList(j['items'] ?? j['customers']) : asList(j);
    return [for (final c in items) ConnectParticipant(id: str(asMap(c)['id']) ?? '', displayName: str(asMap(c)['displayName']) ?? '')];
  }

  @override
  Future<void> addGroupMembers(String conversationId, List<String> participantIds) async =>
      t.staffSide ? t.call('PATCH', 'groups/${Uri.encodeComponent(conversationId)}', data: {'addCustomerIds': participantIds}) : _na('group.addMembers');

  /// `PATCH groups/:id {removeMembers: [{type, id}]}`: loại phải đúng (`staff` | `customer`), sai loại máy chủ bỏ qua mà không báo lỗi.
  @override
  Future<void> removeGroupMember(String conversationId, String participantId, {bool isStaff = false}) async => t.staffSide
      ? t.call('PATCH', 'groups/${Uri.encodeComponent(conversationId)}', data: {'removeMembers': [{'type': isStaff ? 'staff' : 'customer', 'id': participantId}]})
      : _na('group.removeMember');

  @override
  Future<void> setGroupMemberRole(String conversationId, String participantId, ConnectRole role) =>
      t.call('PUT', '${_conv(conversationId)}/members/${Uri.encodeComponent(participantId)}/role', data: {'role': role == ConnectRole.deputy ? 'deputy' : 'member'});

  @override
  Future<void> transferGroupOwner(String conversationId, String participantId) =>
      t.call('POST', '${_conv(conversationId)}/transfer-owner', data: {'userId': participantId});

  /// Rời nhóm: khách và nhân viên cùng route `POST chat/conversations/:id/leave` (trưởng nhóm phải nhường quyền trước: máy chủ trả 409).
  @override
  Future<void> leaveGroup(String conversationId) => t.call('POST', '${_conv(conversationId)}/leave');

  @override
  Future<void> dissolveGroup(String conversationId) => t.call('POST', '${_conv(conversationId)}/dissolve');

  /// Link nhóm do trưởng/phó hoặc nhân viên quản lý nhóm tạo (`POST invitations kind=group`); khách vào chỉ thấy tin từ lúc tham gia.
  /// Chữ link được nhớ trên máy theo mã lời mời để mở lại vẫn thấy.
  @override
  Future<String> createGroupInviteLink(String conversationId) async {
    if (!t.staffSide) _na('group.inviteLink');
    final j = asMap(await t.call('POST', 'invitations', data: {'kind': 'group', 'groupConversationId': conversationId, 'expiresInHours': 168}));
    final link = ApiConnectInviteRepository.linkOf(str(j['path']) ?? '');
    await _links.put(str(asMap(j['invitation'])['id']) ?? '', conversationId, link);
    return link;
  }

  /// Thu hồi MỌI link nhóm còn hiệu lực của nhóm (kể cả link tạo ở máy khác) rồi quên link đã lưu.
  @override
  Future<void> revokeGroupInviteLink(String conversationId) async {
    if (!t.staffSide) return;
    final ids = <String>{};
    try {
      final rows = await t.call('GET', 'invitations');
      for (final r in rows is Map ? asList(rows['items'] ?? rows['invitations']) : asList(rows)) {
        final m = asMap(r);
        if (m['kind'] == 'group' && str(m['groupConversationId']) == conversationId && (str(m['state']) ?? 'active') == 'active' && str(m['id']) != null) ids.add(str(m['id'])!);
      }
    } on ConnectApiException {
      final saved = await _links.latestFor(conversationId);
      if (saved != null) ids.add(saved.id);
    }
    for (final id in ids) {
      await t.call('DELETE', 'invitations/${Uri.encodeComponent(id)}');
    }
    await _links.removeConversation(conversationId);
  }

  @override
  Future<ConnectGroupSettings> updateGroupSettings(String conversationId, Map<String, bool> patch) async {
    final j = await t.call('PATCH', '${_conv(conversationId)}/group-settings', data: patch);
    final m = asMap(j);
    return ConnectGroupSettings.fromJson(m['settings'] is Map ? m['settings'] : m);
  }

  @override
  Future<void> decideJoinRequest(String conversationId, String participantId, {required bool approve}) =>
      t.call('POST', '${_conv(conversationId)}/join-requests/${Uri.encodeComponent(participantId)}/${approve ? 'approve' : 'reject'}');

  @override
  Future<int?> setGroupAvatar(String conversationId, String attachmentId) async {
    final j = asMap(await t.call('PUT', '${_conv(conversationId)}/group-avatar', data: {'attachmentId': attachmentId}));
    _avatarUrls.remove(conversationId);
    return j['avatarVersion'] is num ? (j['avatarVersion'] as num).toInt() : null;
  }

  @override
  Future<void> removeGroupAvatar(String conversationId) async {
    await t.call('DELETE', '${_conv(conversationId)}/group-avatar');
    _avatarUrls.remove(conversationId);
  }

  /// URL ký (hạn ~2 phút) của ảnh nhóm; nhớ ~90 giây để danh sách không gọi lại liên tục. 404 (chưa có ảnh) là null.
  final Map<String, ({String url, DateTime at})> _avatarUrls = {};

  @override
  Future<String?> groupAvatarUrl(String conversationId) async {
    final cached = _avatarUrls[conversationId];
    if (cached != null && DateTime.now().difference(cached.at) < const Duration(seconds: 90)) return cached.url;
    try {
      final url = str(asMap(await t.call('GET', '${_conv(conversationId)}/group-avatar'))['url']);
      if (url == null) return null;
      _avatarUrls[conversationId] = (url: url, at: DateTime.now());
      return url;
    } on ConnectApiException catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  @override
  GroupBoardApi groupBoard(String conversationId) => _ConnectGroupBoard(t, _conv(conversationId));

  @override
  Future<void> markViewing(String conversationId) async {
    if (t.staffSide) return;
    await t.call('POST', '${_conv(conversationId)}/viewing');
  }

  /// "Gọi" với khách = họp bằng link (LiveKit): tạo họp cho phép khách, gửi `guestUrl` vào hội thoại, trả mã họp để nhân viên vào phòng.
  @override
  Future<String> startCall(String conversationId, {required String title}) async {
    if (!t.staffSide) _na('chat.call');
    final j = asMap(await (t as StaffChatTransport).postErp('/api/platform/v1/meetings', {'title': title, 'allowGuests': true}));
    final m = asMap(j['meeting'] ?? j);
    final url = str(m['guestUrl']) ?? '';
    if (url.isEmpty) throw const ConnectApiException(status: 400, message: 'Không tạo được link họp cho khách.');
    await sendMessage(conversationId: conversationId, body: url, clientId: 'call-${DateTime.now().microsecondsSinceEpoch}');
    return str(m['code']) ?? '';
  }

  /// Backend chưa có bảng thông báo trong app: dựng từ hội thoại còn tin chưa đọc.
  @override
  Future<List<ConnectNotification>> listNotifications() async {
    final list = await listConversations();
    return [
      for (final c in list)
        if (c.unreadCount > 0 && c.lastMessage != null)
          ConnectNotification(
            id: 'n-${c.id}',
            title: c.title,
            body: c.lastMessage!.body.isEmpty ? '…' : c.lastMessage!.body,
            createdAt: c.lastMessageAt ?? c.lastMessage!.createdAt,
            conversationId: c.id,
          ),
    ];
  }

  @override
  Future<void> markNotificationsRead() => t.call('POST', 'chat/conversations/read-all');
}

/// Bảng tin nhóm của kênh khách (`chat/conversations/:id/group-notes|polls`, khách và nhân viên): cùng dạng `ChatNoteView`/`ChatPollView`
/// của chat nội bộ nên dùng chung mô hình và màn hình. Kênh khách chưa có xoá bình chọn.
class _ConnectGroupBoard extends GroupBoardApi {
  _ConnectGroupBoard(this.t, this.base);
  final ConnectChatTransport t;
  final String base;

  @override
  bool get canDeletePoll => false;

  Future<GroupResult<T>> _run<T>(Future<T> Function() body) async {
    try {
      return GroupResult.ok(await body());
    } on ConnectApiException catch (e) {
      return GroupResult.fail(!e.network && (e.message ?? '').isNotEmpty ? e.message : 'Không thực hiện được. Vui lòng thử lại.');
    } catch (_) {
      return const GroupResult.fail('Không thực hiện được. Vui lòng thử lại.');
    }
  }

  static List<Object?> _rows(Object? j, String key) => j is Map ? asList(j[key] ?? j['items']) : asList(j);
  static ChatNote _note(Object? j) => ChatNote.fromJson(asMap(j));
  static ChatPoll _poll(Object? j) => ChatPoll.fromJson(asMap(j));

  @override
  Future<GroupResult<List<ChatNote>>> notes() => _run(() async => [for (final n in _rows(await t.call('GET', '$base/group-notes'), 'notes')) _note(n)]);

  @override
  Future<GroupResult<ChatNote>> createNote({String title = '', required String body, bool pinned = false}) =>
      _run(() async => _note(await t.call('POST', '$base/group-notes', data: {'title': title, 'body': body, 'pinned': pinned})));

  @override
  Future<GroupResult<ChatNote>> updateNote(String noteId, {String? title, String? body, bool? pinned}) => _run(
    () async => _note(await t.call('PATCH', '$base/group-notes/${Uri.encodeComponent(noteId)}', data: {'title': ?title, 'body': ?body, 'pinned': ?pinned})),
  );

  @override
  Future<GroupResult<void>> deleteNote(String noteId) => _run(() async {
    await t.call('DELETE', '$base/group-notes/${Uri.encodeComponent(noteId)}');
  });

  @override
  Future<GroupResult<List<ChatPoll>>> polls() => _run(() async => [for (final p in _rows(await t.call('GET', '$base/polls'), 'polls')) _poll(p)]);

  @override
  Future<GroupResult<ChatPoll>> createPoll({
    required String question,
    required List<String> options,
    bool multiple = false,
    bool allowAddOptions = false,
    bool anonymous = false,
    DateTime? endsAt,
  }) => _run(
    () async => _poll(await t.call('POST', '$base/polls', data: {
      'question': question,
      'options': options,
      'multiple': multiple,
      'allowAddOptions': allowAddOptions,
      'anonymous': anonymous,
      if (endsAt != null) 'endsAt': endsAt.toUtc().toIso8601String(),
    })),
  );

  @override
  Future<GroupResult<ChatPoll>> vote(String pollId, List<String> optionIds) =>
      _run(() async => _poll(await t.call('PUT', '$base/polls/${Uri.encodeComponent(pollId)}/votes', data: {'optionIds': optionIds})));

  @override
  Future<GroupResult<ChatPoll>> addOption(String pollId, String label) =>
      _run(() async => _poll(await t.call('POST', '$base/polls/${Uri.encodeComponent(pollId)}/options', data: {'label': label})));

  @override
  Future<GroupResult<ChatPoll>> closePoll(String pollId) => _run(() async => _poll(await t.call('POST', '$base/polls/${Uri.encodeComponent(pollId)}/close')));

  @override
  Future<GroupResult<void>> deletePoll(String pollId) async => const GroupResult.fail('Kênh khách chưa hỗ trợ xoá bình chọn.');
}

// ------------------------------------------------------------------ Hộp thư nhân viên

class ApiConnectInboxRepository implements ConnectInboxRepository {
  ApiConnectInboxRepository(this.api, {required this.selfIdProvider});
  final StaffConnectApi api;
  final String Function() selfIdProvider;
  final Map<String, String> _labelIds = {};

  @override
  Future<bool> isFeatureEnabled() async {
    try {
      final j = asMap(await api.call('GET', 'capabilities'));
      return j['enabled'] == true && j['canView'] == true;
    } on ConnectApiException {
      return false;
    }
  }

  @override
  Future<bool> isChatEnabled() async {
    try {
      final j = asMap(await api.call('GET', 'capabilities'));
      return j['enabled'] == true && j['canChat'] == true;
    } on ConnectApiException {
      return false;
    }
  }

  @override
  Future<List<ConnectInboxItem>> chatList() async {
    final j = asMap(await api.call('GET', 'chat-list'));
    return [for (final c in asList(j['items'])) parseStaffConversation(c, selfId: selfIdProvider())];
  }

  @override
  Future<ConnectInboxItem> conversation(String conversationId) async =>
      parseStaffConversation(await api.call('GET', 'chat/conversations/${Uri.encodeComponent(conversationId)}'), selfId: selfIdProvider());

  @override
  Future<int> unreadTotal() async {
    final j = asMap(await api.call('GET', 'unread'));
    return j['unread'] is num ? (j['unread'] as num).toInt() : 0;
  }

  @override
  Future<ConnectCompanySettings> companySettings() async => ConnectCompanySettings.fromJson(asMap(await api.call('GET', 'settings')));

  @override
  Future<ConnectCompanySettings> saveCompanySettings(Map<String, Object?> patch) async =>
      ConnectCompanySettings.fromJson(asMap(await api.call('PUT', 'settings', data: patch)));

  @override
  Future<List<ConnectInboxItem>> listConversations({ConnectInboxFilter filter = const ConnectInboxFilter()}) async {
    if (filter.label != null && _labelIds.isEmpty) await listLabels();
    final j = asMap(await api.call('GET', 'chat/conversations', query: {
      if (filter.status != null) 'status': filter.status!.name,
      if (filter.onlyMine) 'assignee': 'me' else if (filter.onlyUnassigned) 'assignee': 'unassigned',
      // "Chờ nhận" như web: chỉ hội thoại riêng với khách chưa ai nhận, chưa xong (nhóm không bao giờ "chờ nhận").
      if (!filter.onlyMine && filter.onlyUnassigned) 'tab': 'waiting',
      if (filter.label != null && _labelIds[filter.label] != null) 'label': _labelIds[filter.label],
      if (filter.query.trim().isNotEmpty) 'q': filter.query.trim(),
    }));
    return [for (final c in asList(j['items'])) parseStaffConversation(c, selfId: selfIdProvider())];
  }

  @override
  Future<ConnectCustomerInfo> getCustomer(String customerId) async {
    final j = await api.call('GET', 'customers');
    final items = j is Map ? asList(j['items'] ?? j['customers']) : asList(j);
    for (final c in items) {
      if (str(asMap(c)['id']) == customerId) return parseCustomerInfo(c);
    }
    throw const ConnectApiException(status: 404, message: 'Không tìm thấy khách.');
  }

  /// Danh sách nhân viên để phân công: danh bạ ERP (`/api/platform/v1/people`) của chính nhân viên.
  @override
  Future<List<ConnectStaffMember>> listAssignableStaff() async {
    final r = await connectGuard(() async => (await api.dio.get<dynamic>('/api/platform/v1/people')).data);
    return [
      for (final p in asList(asMap(r)['people']))
        if (str(asMap(p)['id']) != null) ConnectStaffMember(id: str(asMap(p)['id'])!, name: str(asMap(p)['fullName']) ?? str(asMap(p)['displayName']) ?? ''),
    ];
  }

  @override
  Future<void> assign(String conversationId, String? staffId) => api.call('PUT', 'conversations/${Uri.encodeComponent(conversationId)}/assignee', data: {'userId': staffId});

  @override
  Future<void> setStatus(String conversationId, ConnectInboxStatus status) =>
      api.call('PUT', 'conversations/${Uri.encodeComponent(conversationId)}/status', data: {'status': status.name});

  @override
  Future<List<String>> listLabels() async {
    final j = await api.call('GET', 'labels');
    final items = j is Map ? asList(j['items'] ?? j['labels']) : asList(j);
    _labelIds
      ..clear()
      ..addEntries([for (final l in items) if (str(asMap(l)['id']) != null) MapEntry(str(asMap(l)['name']) ?? '', str(asMap(l)['id'])!)]);
    return _labelIds.keys.toList();
  }

  @override
  Future<void> setLabels(String conversationId, List<String> labels) async {
    if (_labelIds.isEmpty) await listLabels();
    await api.call('PUT', 'conversations/${Uri.encodeComponent(conversationId)}/labels', data: {'labelIds': [for (final n in labels) ?_labelIds[n]]});
  }

  @override
  Future<List<ConnectInternalNote>> listNotes(String conversationId) async {
    final j = await api.call('GET', 'conversations/${Uri.encodeComponent(conversationId)}/notes');
    final items = j is Map ? asList(j['items'] ?? j['notes']) : asList(j);
    return [for (final n in items) _note(n)];
  }

  ConnectInternalNote _note(Object? n) {
    final m = asMap(n);
    return ConnectInternalNote(id: str(m['id']) ?? '', authorName: str(m['authorName']) ?? '', body: str(m['body']) ?? '', createdAt: date(m['createdAt']) ?? DateTime.now());
  }

  @override
  Future<ConnectInternalNote> addNote(String conversationId, String body) async =>
      _note(await api.call('POST', 'conversations/${Uri.encodeComponent(conversationId)}/notes', data: {'body': body}));
}

class ApiConnectInviteRepository implements ConnectInviteRepository {
  ApiConnectInviteRepository(this.api, {String Function()? selfIdProvider}) : selfIdProvider = selfIdProvider ?? (() => '');
  final StaffConnectApi api;
  final String Function() selfIdProvider;

  @override
  Future<ConnectQuickInvite> quickInvite({String? phone, String? name, ConnectCrmLinkInput? crm}) async {
    final p = (phone ?? '').trim();
    final n = (name ?? '').trim();
    final j = asMap(await api.call('POST', 'customers/quick-invite', data: {if (p.isNotEmpty) 'phone': p, if (n.isNotEmpty) 'displayName': n, 'crm': ?crm?.toJson()}));
    return parseQuickInvite(j, selfId: selfIdProvider(), linkOf: linkOf);
  }

  static String linkOf(String path) {
    if (path.startsWith('http')) return path;
    return '${AppEnvironment.connectBaseUrl}${path.startsWith('/') ? path : '/$path'}';
  }

  @override
  Future<ConnectInvite> createInvite({required String name, String? phone}) async {
    final j = asMap(await api.call('POST', 'invitations', data: {
      'kind': 'tenant',
      'inviteeName': name.trim(),
      if ((phone ?? '').trim().isNotEmpty) 'inviteePhone': phone!.trim(),
      // Không gửi hạn cố định: máy chủ dùng "Hạn link mời" của công ty (mặc định không hết hạn).
    }));
    final inv = asMap(j['invitation']);
    return ConnectInvite(
      id: str(inv['id']) ?? '',
      link: linkOf(str(j['path']) ?? ''),
      inviteeName: str(inv['inviteeName']) ?? name.trim(),
      phone: str(inv['inviteePhone']),
      expiresAt: date(inv['expiresAt']),
    );
  }

  /// Backend chưa có gửi tin Zalo mời tự động (cần mẫu giao dịch được duyệt): khoá nút.
  @override
  Future<bool> isZaloAutoAvailable() async => false;

  @override
  Future<void> sendInviteViaZalo(String inviteId) async => throw const ConnectApiNotReady('invite.sendZalo');

  @override
  Future<void> revokeInvite(String inviteId) => api.call('DELETE', 'invitations/${Uri.encodeComponent(inviteId)}');

  /// QR CÔNG TY cố định: đọc `GET company-link` (cùng endpoint, cùng link với web; lần đầu máy chủ tự tạo, sau đó luôn trả cùng link).
  /// Không tạo lời mời `shared` mới (trước đây mỗi phiên chạy một mã, sinh lời mời thừa). Không có quyền mời / máy chủ cũ trả 403/404
  /// → ẩn mục QR công ty, không báo lỗi. "Đổi mã" khi máy chủ cho (`canRotateCompanyLink`, hoặc quản trị `canConfigure`).
  @override
  Future<ConnectOrgInvite> orgInvite() async {
    try {
      final caps = asMap(await api.call('GET', 'capabilities'));
      if (caps['enabled'] == false || (caps['canInvite'] != true && caps['canConfigure'] != true)) return const ConnectOrgInvite(enabled: false);
      final canRotate = caps['canRotateCompanyLink'] == true || caps['canConfigure'] == true;
      return _companyLink(asMap(await api.call('GET', 'company-link')), canRotate: canRotate);
    } on ConnectApiException {
      return const ConnectOrgInvite(enabled: false);
    }
  }

  @override
  Future<ConnectOrgInvite> rotateOrgInvite() async => _companyLink(asMap(await api.call('POST', 'company-link/rotate')), canRotate: true);

  static ConnectOrgInvite _companyLink(Map<String, dynamic> j, {required bool canRotate}) {
    final path = str(j['path']) ?? '';
    if (path.isEmpty) return const ConnectOrgInvite(enabled: false);
    final code = str(j['shortCode']);
    return ConnectOrgInvite(
      enabled: true,
      link: linkOf(path),
      shortCode: (code ?? '').isEmpty ? null : code,
      canRotate: j['canRotate'] is bool ? j['canRotate'] as bool : canRotate,
    );
  }
}

/// Danh bạ khách (nhân viên), nối đủ route backend 4.3.1-4.3.2 (mỗi thao tác MỘT lời gọi). Nút nào hiện do [caps] suy từ `GET capabilities`
/// (quyền thật của người dùng), không đoán.
class ApiConnectDirectoryRepository implements ConnectCustomerDirectoryRepository {
  ApiConnectDirectoryRepository(this.api);
  final StaffConnectApi api;
  ConnectDirectoryCaps _caps = const ConnectDirectoryCaps(create: false, message: false, share: false, group: false, transfer: false, zalo: false, moderate: false);

  @override
  ConnectDirectoryCaps get caps => _caps;

  @override
  Future<void> refreshCaps() async {
    try {
      final c = asMap(await api.call('GET', 'capabilities'));
      final on = c['enabled'] == true;
      final manage = on && c['canManage'] == true;
      _caps = ConnectDirectoryCaps(
        create: on && c['canInvite'] == true,
        message: manage || (on && c['canMessageAnyCustomer'] == true),
        share: manage,
        group: on && c['canManageGroups'] == true,
        transfer: manage,
        zalo: on && c['canSendZalo'] == true,
        configure: on && c['canConfigure'] == true,
        moderate: on && c['canModerate'] == true,
      );
    } on ConnectApiException {
      _caps = const ConnectDirectoryCaps(create: false, message: false, share: false, group: false, transfer: false, zalo: false, moderate: false);
    }
  }

  String _id(Object? v) => Uri.encodeComponent('$v');

  @override
  Future<List<ConnectDirectoryCustomer>> listCustomers({String query = ''}) async {
    final j = await api.call('GET', 'customers', query: {if (query.trim().isNotEmpty) 'q': query.trim()});
    final items = j is Map ? asList(j['items'] ?? j['customers']) : asList(j);
    return [for (final c in items) parseDirectoryCustomer(c)];
  }

  @override
  Future<ConnectCreatedCustomer> createCustomer({required String name, String? phone, String? firstMessage, List<String> groupIds = const []}) async {
    final j = asMap(await api.call('POST', 'customers', data: {
      'displayName': name.trim(),
      if ((phone ?? '').trim().isNotEmpty) 'phone': phone!.trim(),
      if ((firstMessage ?? '').trim().isNotEmpty) 'firstMessage': firstMessage!.trim(),
      if (groupIds.isNotEmpty) 'groupIds': groupIds,
    }));
    final conv = str(j['conversationId']) ?? '';
    final customer = parseDirectoryCustomer({...asMap(j['customer']), 'conversationId': conv});
    return ConnectCreatedCustomer(customer: customer, conversationId: conv, link: ApiConnectInviteRepository.linkOf(str(j['path']) ?? ''));
  }

  @override
  Future<String> resendLink(String customerId) async {
    final j = asMap(await api.call('POST', 'customers/${_id(customerId)}/link'));
    return ApiConnectInviteRepository.linkOf(str(j['path']) ?? '');
  }

  /// "Nhắn tin" / "Nhắn riêng": mở hoặc tạo hội thoại 1-1; máy chủ tự xét quyền (cùng nhóm, `connect.customer.message`, được giao).
  /// `POST customers/:id/zalo-invite` cấp link mới và gửi tới số của khách; Zalo lỗi vẫn trả `{sent:false, path}` để gửi cách khác.
  @override
  Future<bool> sendZaloInvite(String customerId) async => asMap(await api.call('POST', 'customers/${_id(customerId)}/zalo-invite'))['sent'] == true;

  @override
  Future<String> messageCustomer(String customerId) async => str(asMap(await api.call('POST', 'customers/${_id(customerId)}/conversation'))['id']) ?? '';

  @override
  Future<String> messagePrivately(String customerId) => messageCustomer(customerId);

  @override
  Future<String> createGroup({required String title, List<String> customerIds = const [], List<String> staffIds = const []}) async {
    final j = asMap(await api.call('POST', 'groups', data: {'title': title, 'staffUserIds': staffIds, 'customerIds': customerIds}));
    return str(j['id']) ?? str(asMap(j['conversation'])['id']) ?? '';
  }

  @override
  Future<void> share(String customerId, {required List<String> userIds, String? note, int? expiresInHours}) =>
      api.call('POST', 'customers/${_id(customerId)}/shares', data: {
        'userIds': userIds,
        if ((note ?? '').isNotEmpty) 'note': note,
        if (expiresInHours != null) 'expiresInHours': expiresInHours,
      });

  @override
  Future<void> inviteColleagues(String conversationId, {required List<String> userIds, String? note}) =>
      api.call('POST', 'conversations/${_id(conversationId)}/colleagues', data: {'userIds': userIds, if ((note ?? '').isNotEmpty) 'note': note});

  /// Chuyển phụ trách = gán lại hội thoại 1-1 của khách (`PUT conversations/:id/assignee`); lấy mã hội thoại bằng `customers/:id/conversation`.
  @override
  Future<void> transferOwner(String customerId, String userId) async {
    final conv = await messageCustomer(customerId);
    await api.call('PUT', 'conversations/${_id(conv)}/assignee', data: {'userId': userId});
  }

  @override
  Future<void> setShareLevel(String customerId, ConnectShareLevel level) =>
      api.call('PUT', 'customers/${_id(customerId)}/share-level', data: {'level': level.name});

  @override
  Future<void> setCustomerBlocked(String customerId, bool blocked, {String reason = ''}) =>
      api.call('PUT', 'customers/${_id(customerId)}/status', data: {'status': blocked ? 'blocked' : 'active', 'reason': reason});

  @override
  Future<void> removeCustomerMessage(String messageId, {required String reason}) => api.call('POST', 'moderation/messages/${_id(messageId)}', data: {'reason': reason});

  @override
  Future<List<ConnectAccessLogEntry>> accessLog(String customerId, {int limit = 100}) async {
    final j = asMap(await api.call('GET', 'moderation/access-log', query: {'customerId': customerId, 'limit': '$limit'}));
    return [for (final e in asList(j['entries'])) ConnectAccessLogEntry.fromJson(asMap(e))];
  }

  @override
  Future<ConnectCustomerAccess> access(String customerId) async => parseCustomerAccess(await api.call('GET', 'customers/${_id(customerId)}/access'));

  @override
  Future<void> removeColleague(String conversationId, String userId) => api.call('DELETE', 'conversations/${_id(conversationId)}/colleagues/${_id(userId)}');

  @override
  Future<void> unshare(String customerId, String shareId) => api.call('DELETE', 'customers/${_id(customerId)}/shares/${_id(shareId)}');

  @override
  Future<ConnectReentryLink> reentryLink(String customerId, {bool sendZalo = false}) async {
    final j = asMap(await api.call('POST', 'customers/${_id(customerId)}/reentry-link', data: {'sendZalo': sendZalo}));
    return ConnectReentryLink(link: ApiConnectInviteRepository.linkOf(str(j['path']) ?? ''), expiresAt: date(j['expiresAt']), zalo: zaloSendOf(j['zalo']));
  }
}

class ApiConnectPushRepository implements ConnectPushRepository {
  ApiConnectPushRepository(this.client, {this.wallet});
  final ConnectApiClient client;

  /// Mọi thẻ doanh nghiệp trong ví: thiết bị đăng ký với TỪNG doanh nghiệp (danh sách tin nhắn gộp nhiều doanh nghiệp, push của doanh
  /// nghiệp nào cũng phải tới). Null = chỉ thẻ đang mở.
  final List<CustomerSession> Function()? wallet;

  List<CustomerSession?> get _targets {
    final all = wallet?.call() ?? const <CustomerSession>[];
    return all.isEmpty ? [null] : all;
  }

  @override
  Future<void> registerDevice({required String token, required String platform, required String deviceId}) async {
    Object? firstError;
    var ok = 0;
    for (final s in _targets) {
      try {
        await client.call('POST', '/api/connect/v1/devices', data: {
          'kind': 'fcm',
          'platform': platform,
          'token': token,
          // iPhone: token PushKit để đổ chuông cuộc gọi bằng CallKit cả khi app đã tắt (hợp đồng gọi mục 6.2).
          'voipToken': ?CallVoipIos.token,
          if (CallVoipIos.token != null) 'apnsSandbox': CallVoipIos.apnsSandbox,
        }, session: s);
        ok++;
      } catch (e) {
        firstError ??= e;
      }
    }
    if (ok == 0 && firstError != null) throw firstError;
  }

  @override
  Future<void> unregisterDevice({required String deviceId, String? token}) async {
    if (token == null || token.isEmpty) return;
    for (final s in _targets) {
      try {
        await client.call('POST', '/api/connect/v1/devices/remove', data: {'kind': 'fcm', 'token': token}, session: s);
      } catch (e) {
        debugPrint('[Connect] unregister device failed: $e');
      }
    }
  }
}
