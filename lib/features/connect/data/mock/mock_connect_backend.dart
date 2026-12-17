import 'dart:async';

import '../../../../core/config/app_environment.dart';
import '../../domain/connect_models.dart';
import '../../domain/connect_repositories.dart';

/// Dữ liệu của MỘT doanh nghiệp trong máy chủ giả: hội thoại, tin, ghi chú, thông báo... Doanh nghiệp này không thấy dữ liệu của doanh nghiệp kia.
class MockTenantData {
  MockTenantData({required this.info, required this.meId, required this.meName});

  final ConnectTenant info;

  /// Mã người tham gia của KHÁCH hiện tại trong doanh nghiệp này.
  final String meId;
  final String meName;
  final Map<String, ConnectConversation> conversations = {};
  final Map<String, List<ConnectMessage>> messages = {};
  final Map<String, ConnectInboxItem> inbox = {};
  final Map<String, List<ConnectInternalNote>> notes = {};
  final Map<String, ConnectAttachment> attachments = {};
  final Map<String, Map<String, DateTime>> reads = {};
  final Map<String, List<ConnectPinned>> pins = {};
  final Map<String, ConnectReminder> reminders = {};
  final Map<String, String> inviteLinks = {};
  final Set<String> hidden = {};
  final List<ConnectNotification> notifications = [];
  final List<ConnectParticipant> directory = [];
  final List<String> labels = ['Báo giá', 'Khiếu nại', 'VIP'];
}

/// Máy chủ giả trong bộ nhớ cho kênh khách (đa doanh nghiệp): dùng khi chạy dev/test, TRƯỚC khi backend chốt hợp đồng API.
/// Một đối tượng giữ dữ liệu chung, các "mặt tiền" (khách, nhân viên, đăng nhập) cùng đọc ghi để thử trọn luồng.
class MockDeviceRequest {
  MockDeviceRequest({required this.id, required this.deviceName, required this.code});
  final String id;
  final String deviceName;
  final String code;
  ConnectDeviceLoginState state = ConnectDeviceLoginState.pending;
  List<CustomerSession> sessions = const [];
}

class MockConnectBackend {
  MockConnectBackend({this.latency = Duration.zero, DateTime Function()? now}) : _now = now ?? DateTime.now {
    _seedDemo();
    _seedAbc();
    _seedInvites();
  }

  final Duration latency;
  final DateTime Function() _now;

  static const String validOtp = '123456';
  static const String identityId = 'ident-1';
  static const String staffId = 'staff-1';
  static const String staffTenant = 'demo';

  // ---- doanh nghiệp + thành viên
  final Map<String, MockTenantData> tenants = {};
  /// Doanh nghiệp mà số điện thoại ĐÃ XÁC MINH (mock) đang là khách; ví trên máy chỉ có doanh nghiệp đã mở lời mời.
  final Set<String> memberships = {'demo', 'abc'};

  /// Doanh nghiệp phía KHÁCH đang mở (gắn với phiên; mặc định `demo`). ConnectServices nối với AuthProvider.
  String Function() activeTenant = () => 'demo';

  // ---- đăng nhập
  final Map<String, String> challenges = {};
  int otpRequests = 0;
  int maxOtpRequests = 5;
  int _seq = 0;
  String nextId(String p) => '$p-${++_seq}';

  final StreamController<ConnectEvent> events = StreamController<ConnectEvent>.broadcast();
  bool featureEnabled = true;
  final registeredDevices = <String>{};

  /// Lời mời đã tạo (mã -> thông tin), doanh nghiệp của lời mời và các mã đã dùng (link cá nhân dùng một lần).
  final Map<String, ConnectInvite> invites = {};
  final Map<String, String> inviteTenant = {};
  final Set<String> usedInvites = {};

  /// OA Zalo đã cấu hình (cho phép xác minh số điện thoại) và yêu cầu đăng nhập QR / thiết bị.
  bool verificationAvailable = true;
  final Map<String, MockDeviceRequest> deviceRequests = {};
  final List<ConnectDevice> devices = [
    const ConnectDevice(id: 'dev-1', name: 'Máy này', current: true),
    const ConnectDevice(id: 'dev-2', name: 'iPhone của Khách'),
  ];
  bool zaloAutoAvailable = true;
  ConnectProfile profile = const ConnectProfile(displayName: 'Phạm Quốc Khách');
  bool orgInviteEnabled = true;
  final List<String> zaloSent = [];

  /// Giả lập máy chủ: link cá nhân đã gắn máy khác (409) và Turnstile bắt buộc.
  bool deviceBound = false;
  bool captchaRequired = false;
  final List<(String, String)> shares = [];

  /// Nhật ký lời gọi (test kiểm tra "khách không gọi API nhân viên", v.v.).
  final List<String> calls = [];

  Future<T> run<T>(String name, T Function() body) async {
    calls.add(name);
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    return body();
  }

  MockTenantData tenant(String code) {
    final t = tenants[code];
    if (t == null) throw StateError('tenant not found');
    return t;
  }

  static const staffAn = ConnectParticipant(id: staffId, displayName: 'Nguyễn Văn An', isStaff: true, role: ConnectRole.owner, online: true);
  static const customerB = ConnectParticipant(id: 'cust-2', displayName: 'Trần Minh', role: ConnectRole.member);
  static const customerC = ConnectParticipant(id: 'cust-3', displayName: 'Lê Hoa', role: ConnectRole.member);

  void _seedDemo() {
    final t = MockTenantData(
      info: const ConnectTenant(code: 'demo', name: 'Công ty Demo'),
      meId: 'cust-1',
      meName: 'Phạm Quốc Khách',
    );
    tenants['demo'] = t;
    final me = ConnectParticipant(id: t.meId, displayName: t.meName, role: ConnectRole.deputy);
    final meDirect = ConnectParticipant(id: t.meId, displayName: t.meName);
    final t0 = _now().subtract(const Duration(hours: 3));
    final d1 = ConnectConversation(id: 'conv-direct', kind: ConnectConversationKind.direct, title: staffAn.displayName, participants: [staffAn, meDirect]);
    final g1 = ConnectConversation(
      id: 'conv-group',
      kind: ConnectConversationKind.group,
      title: 'Nhóm dự án ABC',
      participants: [staffAn, me, customerB, customerC],
      canLeave: true,
      myRole: ConnectRole.deputy,
    );
    t.conversations[d1.id] = d1;
    t.conversations[g1.id] = g1;
    t.messages[d1.id] = [
      ConnectMessage(id: 'm1', conversationId: d1.id, senderId: t.meId, body: 'Chào anh, em cần báo giá lô hàng mới.', createdAt: t0),
      ConnectMessage(id: 'm2', conversationId: d1.id, senderId: staffId, body: 'Chào chị, anh gửi báo giá trong chiều nay nhé.', createdAt: t0.add(const Duration(minutes: 5))),
    ];
    t.messages[g1.id] = [
      ConnectMessage(id: 'm3', conversationId: g1.id, senderId: 'cust-2', body: 'Mai mấy giờ giao hàng vậy anh?', createdAt: t0.add(const Duration(minutes: 30))),
      ConnectMessage(id: 'm4', conversationId: g1.id, senderId: staffId, body: '9 giờ sáng nhé cả nhà.', createdAt: t0.add(const Duration(minutes: 40))),
    ];
    for (final c in [d1, g1]) {
      final last = t.messages[c.id]!.last;
      t.conversations[c.id] = c.copyWith(lastMessage: last, lastMessageAt: last.createdAt, unreadCount: c.id == d1.id ? 1 : 0);
    }
    t.directory.addAll([customerB, customerC, const ConnectParticipant(id: 'cust-4', displayName: 'Ngô Thanh')]);
    t.inbox[d1.id] = ConnectInboxItem(
      conversation: t.conversations[d1.id]!,
      status: ConnectInboxStatus.open,
      assigneeId: staffId,
      assigneeName: staffAn.displayName,
      labels: const ['Báo giá'],
      customer: ConnectCustomerInfo(
        id: t.meId,
        displayName: t.meName,
        phone: '0901234567',
        joinedAt: t0.subtract(const Duration(days: 20)),
        groupTitles: const ['Nhóm dự án ABC'],
        ownerName: staffAn.displayName,
        canShare: true,
      ),
    );
    t.inbox[g1.id] = ConnectInboxItem(conversation: t.conversations[g1.id]!, status: ConnectInboxStatus.pending);
    t.notes[d1.id] = [ConnectInternalNote(id: 'n1', authorName: 'Trần Thị Bích', body: 'Khách quan trọng, ưu tiên trả lời trong 1 giờ.', createdAt: t0)];
    t.notifications.add(ConnectNotification(id: 'nt1', title: staffAn.displayName, body: t.messages[d1.id]!.last.body, createdAt: t0.add(const Duration(minutes: 5)), conversationId: d1.id));
  }

  void _seedInvites() {
    void add(String tenant, String code, String name, String? phone) {
      invites[code] = ConnectInvite(id: code, link: '${AppEnvironment.connectBaseUrl}/$tenant/moi/$code', inviteeName: name, phone: phone);
      inviteTenant[code] = tenant;
    }

    add('demo', 'KH-ANH', 'Anh Khách', '0901234567');
    add('abc', 'ABC-1', 'Chị Kho', null);
  }

  void _seedAbc() {
    final t = MockTenantData(
      info: const ConnectTenant(code: 'abc', name: 'ABC Logistics'),
      meId: 'cust-abc-1',
      meName: 'Phạm Quốc Khách',
    );
    tenants['abc'] = t;
    const staff = ConnectParticipant(id: 'abc-staff-1', displayName: 'Lê Văn Kho', isStaff: true, role: ConnectRole.owner);
    final me = ConnectParticipant(id: t.meId, displayName: t.meName);
    final t0 = _now().subtract(const Duration(hours: 1));
    final c = ConnectConversation(id: 'conv-abc-1', kind: ConnectConversationKind.direct, title: staff.displayName, participants: [staff, me]);
    t.messages[c.id] = [ConnectMessage(id: 'abc-m1', conversationId: c.id, senderId: 'abc-staff-1', body: 'Hàng của chị đã về kho ABC.', createdAt: t0)];
    t.conversations[c.id] = c.copyWith(lastMessage: t.messages[c.id]!.last, lastMessageAt: t0, unreadCount: 2);
    t.notifications.add(ConnectNotification(id: 'abc-nt1', title: staff.displayName, body: 'Hàng của chị đã về kho ABC.', createdAt: t0, conversationId: c.id));
  }

  /// Tổng tin chưa đọc của khách trong một doanh nghiệp (số trên danh sách doanh nghiệp).
  int unreadOf(String code) => tenant(code).conversations.values.fold(0, (s, c) => s + c.unreadCount);

  ConnectMessage append(String code, String conversationId, String senderId, String body,
      {List<ConnectAttachment> files = const [],
      String? clientId,
      ConnectReplyRef? replyTo,
      List<String> mentions = const [],
      String? sticker,
      ConnectLocation? location}) {
    final t = tenant(code);
    final msg = ConnectMessage(
      id: nextId('msg'),
      conversationId: conversationId,
      senderId: senderId,
      body: body,
      createdAt: _now(),
      attachments: files,
      clientId: clientId,
      replyTo: replyTo,
      mentions: mentions,
      sticker: sticker,
      location: location,
    );
    t.messages.putIfAbsent(conversationId, () => []).add(msg);
    final conv = t.conversations[conversationId]!;
    final fromMe = senderId == t.meId;
    t.hidden.remove(conversationId);
    t.conversations[conversationId] = conv.copyWith(
      lastMessage: msg,
      lastMessageAt: msg.createdAt,
      unreadCount: fromMe ? conv.unreadCount : conv.unreadCount + 1,
    );
    final item = t.inbox[conversationId];
    if (item != null) t.inbox[conversationId] = item.copyWith(conversation: t.conversations[conversationId]);
    events.add(ConnectEvent(ConnectEventKind.message, conversationId: conversationId, messageId: msg.id, participantId: senderId, tenantCode: code));
    return msg;
  }

  /// Giả lập nhân viên của doanh nghiệp nhắn cho khách (test push/chuyển doanh nghiệp).
  ConnectMessage staffSays(String code, String conversationId, String text) {
    final t = tenant(code);
    final staff = t.conversations[conversationId]!.participants.firstWhere((p) => p.isStaff);
    return append(code, conversationId, staff.id, text);
  }

  void dispose() => events.close();
}

// ------------------------------------------------------------------ Mặt tiền: đăng nhập

class MockConnectAuthRepository implements ConnectAuthRepository {
  MockConnectAuthRepository(this.backend);
  final MockConnectBackend backend;

  static final _phone = RegExp(r'^\+?\d{9,12}$');

  List<ConnectWorkspace> _verifiedWorkspaces() => [
    for (final code in backend.memberships)
      if (backend.tenants[code] != null)
        ConnectWorkspace(tenantCode: code, tenantName: backend.tenants[code]!.info.name, unreadCount: backend.unreadOf(code)),
  ];

  CustomerSession _session(String code, {String? name, String? joined}) {
    final t = backend.tenant(code);
    return CustomerSession(
      accountId: t.meId,
      displayName: (name ?? '').trim().isEmpty ? t.meName : name!.trim(),
      tenantCode: code,
      tenantName: t.info.name,
      accessToken: 'mock-ws-$code-${backend.nextId('t')}',
      joinedConversationId: joined,
    );
  }

  @override
  Future<ConnectLoginOptions> loginOptions({String? tenantCode}) =>
      backend.run('auth.options', () => ConnectLoginOptions(phoneVerificationAvailable: backend.verificationAvailable));

  @override
  Future<ConnectInvitePreview> resolveInvite(String tenantCode, {String? inviteCode}) => backend.run('auth.resolveInvite', () {
    final t = backend.tenants[tenantCode.trim().toLowerCase()];
    if (t == null) throw const ConnectAuthException(ConnectAuthError.invalidRequest);
    final inv = backend.invites[inviteCode];
    return ConnectInvitePreview(
      tenant: t.info,
      inviteeName: inv?.inviteeName,
      phone: inv?.phone,
      captchaRequired: backend.captchaRequired,
      inviterName: inv == null ? null : 'Nguyễn Văn An',
      inviterTitle: inv == null ? null : 'Phòng Kinh doanh',
    );
  });

  @override
  Future<CustomerSession> startWithInvite({required String tenantCode, String? inviteCode, required String displayName}) =>
      backend.run('auth.startWithInvite', () {
        final code = tenantCode.trim().toLowerCase();
        if (!backend.tenants.containsKey(code) || displayName.trim().isEmpty) throw const ConnectAuthException(ConnectAuthError.invalidRequest);
        if (backend.deviceBound) throw const ConnectAuthException(ConnectAuthError.deviceBound);
        final isOrg = inviteCode == 'ORG1' && backend.orgInviteEnabled;
        final personal = backend.invites.containsKey(inviteCode) && backend.inviteTenant[inviteCode] == code;
        if (!isOrg && !personal) throw const ConnectAuthException(ConnectAuthError.invalidRequest);
        // Link cá nhân dùng MỘT LẦN, gắn thiết bị đầu tiên; link chung dùng lại được.
        if (personal && !backend.usedInvites.add(inviteCode!)) throw const ConnectAuthException(ConnectAuthError.invalidRequest);
        final t = backend.tenant(code);
        final direct = t.conversations.values.where((c) => !c.isGroup).map((c) => c.id).firstOrNull;
        return _session(code, name: displayName, joined: direct);
      });

  @override
  Future<Map<String, int>> unreadCounts(List<CustomerSession> wallet) => backend.run('auth.unreadCounts', () => {
    for (final s in wallet)
      if (backend.tenants.containsKey(s.tenantCode)) s.tenantCode: backend.unreadOf(s.tenantCode),
  });

  @override
  Future<CustomerSession?> refreshSession(CustomerSession session) => backend.run('auth.refresh', () => session);

  @override
  Future<void> leaveWorkspace(CustomerSession session) => backend.run('auth.leave', () {});

  @override
  Future<ConnectOtpChallenge> requestLoginOtp({required String phone}) => backend.run('auth.requestLogin', () {
    if (!backend.verificationAvailable) throw const ConnectAuthException(ConnectAuthError.notAvailable);
    final clean = phone.replaceAll(RegExp(r'[\s.-]'), '');
    if (!_phone.hasMatch(clean)) throw const ConnectAuthException(ConnectAuthError.invalidRequest);
    if (++backend.otpRequests > backend.maxOtpRequests) {
      throw const ConnectAuthException(ConnectAuthError.rateLimited, retryAfter: Duration(minutes: 10));
    }
    final id = backend.nextId('otp');
    backend.challenges[id] = clean;
    return ConnectOtpChallenge(id: id, channel: ConnectOtpChannel.zalo, maskedTarget: _maskPhone(clean));
  });

  @override
  Future<CustomerIdentity> confirmLoginOtp({required String challengeId, required String code}) => backend.run('auth.confirmLogin', () {
    if (!backend.challenges.containsKey(challengeId) || code != MockConnectBackend.validOtp) {
      throw const ConnectAuthException(ConnectAuthError.otpRejected);
    }
    backend.challenges.remove(challengeId);
    return CustomerIdentity(
      identityId: MockConnectBackend.identityId,
      displayName: 'Phạm Quốc Khách',
      accessToken: 'mock-identity-${backend.nextId('t')}',
      workspaces: _verifiedWorkspaces(),
    );
  });

  @override
  Future<ConnectOtpChallenge> requestPhoneVerification(CustomerSession session, String phone) => backend.run('auth.requestVerify', () {
    if (!backend.verificationAvailable) throw const ConnectAuthException(ConnectAuthError.notAvailable);
    final clean = phone.replaceAll(RegExp(r'[\s.-]'), '');
    if (!_phone.hasMatch(clean)) throw const ConnectAuthException(ConnectAuthError.invalidRequest);
    if (++backend.otpRequests > backend.maxOtpRequests) {
      throw const ConnectAuthException(ConnectAuthError.rateLimited, retryAfter: Duration(minutes: 10));
    }
    final id = backend.nextId('otp');
    backend.challenges[id] = clean;
    return ConnectOtpChallenge(id: id, channel: ConnectOtpChannel.zalo, maskedTarget: _maskPhone(clean));
  });

  @override
  Future<ConnectOtpChallenge> resendPhoneVerification(String challengeId) => backend.run('auth.resendVerify', () {
    final phone = backend.challenges[challengeId];
    if (phone == null) throw const ConnectAuthException(ConnectAuthError.invalidRequest);
    if (++backend.otpRequests > backend.maxOtpRequests) {
      throw const ConnectAuthException(ConnectAuthError.rateLimited, retryAfter: Duration(minutes: 10));
    }
    return ConnectOtpChallenge(id: challengeId, channel: ConnectOtpChannel.zalo, maskedTarget: _maskPhone(phone));
  });

  @override
  Future<CustomerIdentity> confirmPhoneVerification(CustomerSession session, {required String challengeId, required String code}) =>
      backend.run('auth.confirmVerify', () {
        final phone = backend.challenges[challengeId];
        if (phone == null || code != MockConnectBackend.validOtp) throw const ConnectAuthException(ConnectAuthError.otpRejected);
        backend.challenges.remove(challengeId);
        final p = backend.profile;
        backend.profile = ConnectProfile(
          displayName: p.displayName,
          verifiedPhones: [...p.verifiedPhones, phone],
          channels: {...p.channels, ConnectNotifyChannel.zalo},
        );
        return CustomerIdentity(
          identityId: MockConnectBackend.identityId,
          displayName: p.displayName,
          accessToken: 'mock-identity-${backend.nextId('t')}',
          workspaces: _verifiedWorkspaces(),
        );
      });

  @override
  Future<CustomerSession> openVerifiedWorkspace(CustomerIdentity identity, String tenantCode) => backend.run('auth.openVerified', () {
    if (!backend.memberships.contains(tenantCode) || backend.tenants[tenantCode] == null) {
      throw const ConnectAuthException(ConnectAuthError.invalidRequest);
    }
    return _session(tenantCode);
  });

  @override
  Future<ConnectProfile> getProfile(CustomerSession session) => backend.run('auth.profile', () => backend.profile);

  @override
  Future<ConnectProfile> setNotificationChannels(CustomerSession session, Set<ConnectNotifyChannel> channels, {bool? hidePreview}) => backend.run('auth.setChannels', () {
    if (channels.isEmpty || (channels.contains(ConnectNotifyChannel.zalo) && !backend.profile.verified)) {
      throw const ConnectAuthException(ConnectAuthError.invalidRequest);
    }
    final p = backend.profile;
    backend.profile = ConnectProfile(displayName: p.displayName, verifiedPhones: p.verifiedPhones, channels: channels, hidePreview: hidePreview ?? p.hidePreview);
    return backend.profile;
  });

  // ---- đăng nhập thiết bị mới bằng QR
  static String _codeOf(String codeOrLink) {
    final t = codeOrLink.trim();
    final uri = Uri.tryParse(t);
    if (uri != null && uri.pathSegments.length >= 2 && uri.pathSegments[uri.pathSegments.length - 2] == 'ghep') return uri.pathSegments.last;
    return t.toUpperCase();
  }

  @override
  Future<ConnectDeviceLoginRequest> startDeviceLogin({required String deviceName}) => backend.run('auth.startDeviceLogin', () {
    final id = backend.nextId('dl');
    final code = 'QR${backend.nextId('C').replaceAll('-', '')}'.toUpperCase();
    backend.deviceRequests[id] = MockDeviceRequest(id: id, deviceName: deviceName, code: code);
    return ConnectDeviceLoginRequest(id: id, link: '${AppEnvironment.connectBaseUrl}/ghep/$code', shortCode: code, expiresAt: DateTime.now().add(const Duration(minutes: 2)));
  });

  MockDeviceRequest? _byCode(String codeOrLink) {
    final c = _codeOf(codeOrLink);
    for (final r in backend.deviceRequests.values) {
      if (r.code == c) return r;
    }
    return null;
  }

  @override
  Future<ConnectDeviceLoginStatus> pollDeviceLogin(String requestId) => backend.run('auth.pollDeviceLogin', () {
    final r = backend.deviceRequests[requestId];
    if (r == null) return const ConnectDeviceLoginStatus(ConnectDeviceLoginState.expired);
    return ConnectDeviceLoginStatus(r.state, sessions: r.sessions);
  });

  @override
  Future<ConnectDeviceLoginPreview> previewDeviceLogin(CustomerSession session, String codeOrLink) => backend.run('auth.previewDeviceLogin', () {
    final r = _byCode(codeOrLink);
    if (r == null || r.state != ConnectDeviceLoginState.pending) throw const ConnectAuthException(ConnectAuthError.invalidRequest);
    return ConnectDeviceLoginPreview(deviceName: r.deviceName, requestedAt: DateTime.now(), maskedAddress: '203.0.113.x');
  });

  @override
  Future<void> answerDeviceLogin(CustomerSession session, String codeOrLink, {required bool approve}) => backend.run('auth.answerDeviceLogin', () {
    final r = _byCode(codeOrLink);
    if (r == null || r.state != ConnectDeviceLoginState.pending) throw const ConnectAuthException(ConnectAuthError.invalidRequest);
    if (!approve) {
      r.state = ConnectDeviceLoginState.denied;
      return;
    }
    r.sessions = [_session(session.tenantCode, name: session.displayName)];
    r.state = ConnectDeviceLoginState.approved;
    backend.devices.add(ConnectDevice(id: backend.nextId('dev'), name: r.deviceName));
  });

  @override
  Future<List<ConnectDevice>> listDevices(CustomerSession session) => backend.run('auth.devices', () => List.of(backend.devices));

  @override
  Future<void> revokeDevice(CustomerSession session, String deviceId) => backend.run('auth.revokeDevice', () {
    if (backend.devices.any((d) => d.id == deviceId && d.current)) throw const ConnectAuthException(ConnectAuthError.invalidRequest);
    backend.devices.removeWhere((d) => d.id == deviceId);
  });

  static String _maskPhone(String p) => p.length <= 4 ? p : '${p.substring(0, 2)}${'*' * (p.length - 4)}${p.substring(p.length - 2)}';
}

// ------------------------------------------------------------------ Mặt tiền: chat

enum MockConnectSide { customer, staff }

class MockConnectChatRepository implements ConnectChatRepository {
  MockConnectChatRepository(this.backend, {this.side = MockConnectSide.customer, this.tenantCode});
  final MockConnectBackend backend;
  final MockConnectSide side;

  /// Phía khách: cố định doanh nghiệp (danh sách gộp nhiều doanh nghiệp); null = doanh nghiệp đang mở.
  final String? tenantCode;

  @override
  ConnectChatCapabilities get capabilities => ConnectChatCapabilities(calls: side == MockConnectSide.staff, groupMembers: side == MockConnectSide.staff);

  String get _code => side == MockConnectSide.customer ? (tenantCode ?? backend.activeTenant()) : MockConnectBackend.staffTenant;
  MockTenantData get _t => backend.tenant(_code);
  String get _me => side == MockConnectSide.customer ? _t.meId : MockConnectBackend.staffId;
  String _n(String op) => 'chat.${side.name}.$op';

  ConnectConversation _conv(String id) {
    final c = _t.conversations[id];
    if (c == null) throw StateError('not found');
    return c;
  }

  ConnectMessage? _findMessage(String id) {
    for (final list in _t.messages.values) {
      for (final m in list) {
        if (m.id == id) return m;
      }
    }
    return null;
  }

  void _replace(ConnectMessage m) {
    final list = _t.messages[m.conversationId]!;
    final i = list.indexWhere((x) => x.id == m.id);
    list[i] = m;
    final c = _t.conversations[m.conversationId]!;
    if (c.lastMessage?.id == m.id) _t.conversations[m.conversationId] = c.copyWith(lastMessage: m);
    backend.events.add(ConnectEvent(ConnectEventKind.message, conversationId: m.conversationId, messageId: m.id, participantId: _me, tenantCode: _code));
  }

  @override
  Future<List<ConnectConversation>> listConversations() => backend.run(_n('list'), () {
    final list = _t.conversations.values.where((c) => !_t.hidden.contains(c.id)).toList()
      ..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        return (b.lastMessageAt ?? DateTime(2000)).compareTo(a.lastMessageAt ?? DateTime(2000));
      });
    return list;
  });

  @override
  Future<List<ConnectConversation>> searchConversations(String query) => backend.run(_n('searchConv'), () {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return _t.conversations.values.toList();
    return [
      for (final c in _t.conversations.values)
        if (c.title.toLowerCase().contains(q) || (_t.messages[c.id] ?? const []).any((m) => !m.isDeleted && m.body.toLowerCase().contains(q))) c,
    ];
  });

  void _pref(String id, ConnectConversation Function(ConnectConversation) f) {
    _t.conversations[id] = f(_conv(id));
  }

  @override
  Future<void> setConversationPinned(String conversationId, bool value) => backend.run(_n('pin'), () => _pref(conversationId, (c) => c.copyWith(pinned: value)));

  @override
  Future<void> setConversationMuted(String conversationId, bool value) => backend.run(_n('mute'), () => _pref(conversationId, (c) => c.copyWith(muted: value)));

  @override
  Future<void> hideConversation(String conversationId) => backend.run(_n('hide'), () => _t.hidden.add(conversationId));

  @override
  Future<void> setConversationMarkedUnread(String conversationId, bool value) =>
      backend.run(_n('markUnread'), () => _pref(conversationId, (c) => c.copyWith(markedUnread: value)));

  @override
  Future<ConnectMessagePage> loadMessages(String conversationId, {String? beforeId}) => backend.run(_n('messages'), () {
    final conv = _conv(conversationId);
    final all = _t.messages[conversationId] ?? const <ConnectMessage>[];
    var end = all.length;
    if (beforeId != null) {
      final i = all.indexWhere((m) => m.id == beforeId);
      if (i >= 0) end = i;
    }
    final start = end > 30 ? end - 30 : 0;
    final reads = _t.reads[conversationId] ?? const <String, DateTime>{};
    return ConnectMessagePage(
      messages: all.sublist(start, end),
      participants: conv.participants,
      readMarkers: [for (final e in reads.entries) ConnectReadMarker(participantId: e.key, lastReadAt: e.value, lastDeliveredAt: e.value)],
      pins: List.of(_t.pins[conversationId] ?? const []),
      hasMore: start > 0,
    );
  });

  @override
  Future<ConnectMessage> sendMessage({
    required String conversationId,
    required String body,
    List<String> attachmentIds = const [],
    required String clientId,
    String? replyToId,
    List<String> mentions = const [],
    String? sticker,
    ConnectLocation? location,
  }) => backend.run(_n('send'), () {
    _conv(conversationId);
    if (body.trim().isEmpty && attachmentIds.isEmpty && sticker == null && location == null) throw StateError('empty');
    final files = [for (final id in attachmentIds) ?_t.attachments[id]];
    ConnectReplyRef? reply;
    if (replyToId != null) {
      final r = _findMessage(replyToId);
      if (r != null) reply = ConnectReplyRef(id: r.id, senderId: r.senderId, excerpt: r.body, isDeleted: r.isDeleted, hasAttachments: r.attachments.isNotEmpty);
    }
    return backend.append(_code, conversationId, _me, body.trim(), files: files, clientId: clientId, replyTo: reply, mentions: mentions, sticker: sticker, location: location);
  });

  @override
  Future<ConnectMessage> editMessage(String messageId, String body, {List<String> mentions = const []}) => backend.run(_n('edit'), () {
    final m = _findMessage(messageId);
    if (m == null || m.senderId != _me || m.isDeleted) throw StateError('forbidden');
    final edited = m.copyWith(body: body.trim(), isEdited: true, updatedAt: DateTime.now());
    _replace(edited);
    return edited;
  });

  @override
  Future<void> recallMessage(String messageId) => backend.run(_n('recall'), () {
    final m = _findMessage(messageId);
    if (m == null || m.senderId != _me) throw StateError('forbidden');
    _replace(m.copyWith(body: '', isDeleted: true, attachments: const [], updatedAt: DateTime.now()));
  });

  @override
  Future<ConnectMessage> reactToMessage(String messageId, String? reaction) => backend.run(_n('react'), () {
    final m = _findMessage(messageId);
    if (m == null) throw StateError('not found');
    final next = <String, List<String>>{
      for (final e in m.reactions.entries) e.key: [...e.value.where((id) => id != _me)],
    };
    if (reaction != null) next[reaction] = [...?next[reaction], _me];
    next.removeWhere((_, v) => v.isEmpty);
    final updated = m.copyWith(reactions: next);
    _replace(updated);
    return updated;
  });

  @override
  Future<List<ConnectPinned>> setMessagePinned(String conversationId, String messageId, bool pinned) => backend.run(_n('pinMessage'), () {
    final m = _findMessage(messageId);
    if (m == null) throw StateError('not found');
    final list = [...(_t.pins[conversationId] ?? const <ConnectPinned>[]).where((p) => p.message.id != messageId)];
    if (pinned) list.add(ConnectPinned(message: m, pinnedBy: _me, pinnedAt: DateTime.now()));
    _t.pins[conversationId] = list;
    return list;
  });

  @override
  Future<void> forwardMessage(String messageId, List<String> conversationIds) => backend.run(_n('forward'), () {
    final m = _findMessage(messageId);
    if (m == null || conversationIds.length > 5) throw StateError('invalid');
    for (final id in conversationIds) {
      // Chỉ trong CÙNG doanh nghiệp, CÙNG kênh khách: không có đường sang chat nội bộ ERP.
      if (!_t.conversations.containsKey(id)) throw StateError('forbidden');
      backend.append(_code, id, _me, m.body, files: m.attachments, sticker: m.sticker, location: m.location);
    }
  });

  @override
  Future<ConnectSearchPage> searchMessages(String conversationId, String query, {String? beforeId}) => backend.run(_n('search'), () {
    final q = query.trim().toLowerCase();
    final all = [for (final m in (_t.messages[conversationId] ?? const <ConnectMessage>[]).reversed) if (!m.isDeleted && q.isNotEmpty && m.body.toLowerCase().contains(q)) m];
    return ConnectSearchPage(messages: all);
  });

  @override
  Future<ConnectAttachment> uploadAttachment({
    required String conversationId,
    required List<int> bytes,
    required String fileName,
    required String contentType,
  }) => backend.run(_n('upload'), () {
    final a = ConnectAttachment(id: backend.nextId('att'), fileName: fileName, contentType: contentType, sizeBytes: bytes.length, isImage: contentType.startsWith('image/'));
    _t.attachments[a.id] = a;
    return a;
  });

  @override
  Future<String?> attachmentUrl(String attachmentId, {bool download = false}) async => null;

  @override
  Future<void> markRead(String conversationId, String lastMessageId) => backend.run(_n('read'), () {
    final c = _t.conversations[conversationId];
    if (c == null) return;
    (_t.reads[conversationId] ??= {})[_me] = DateTime.now();
    if (side == MockConnectSide.customer) _t.conversations[conversationId] = c.copyWith(unreadCount: 0, markedUnread: false);
    backend.events.add(ConnectEvent(ConnectEventKind.read, conversationId: conversationId, participantId: _me, tenantCode: _code));
  });

  @override
  Future<void> sendTyping(String conversationId, bool typing) async {}

  @override
  Future<void> markViewing(String conversationId) => backend.run(_n('viewing'), () {});

  @override
  Future<String> startCall(String conversationId, {required String title}) => backend.run(_n('call'), () {
    if (side != MockConnectSide.staff) throw UnsupportedError('call');
    final code = backend.nextId('MEET');
    backend.append(_code, conversationId, _me, '${AppEnvironment.connectBaseUrl}/meet/$code');
    backend.calls.add('call.$code');
    return code;
  });

  @override
  Future<void> transferGroupOwner(String conversationId, String participantId) => backend.run(_n('transferOwner'), () {
    final c = _conv(conversationId);
    if (_roleOf(c) != ConnectRole.owner) throw StateError('forbidden');
    _setParticipants(conversationId, [
      for (final p in c.participants)
        p.id == participantId ? ConnectParticipant(id: p.id, displayName: p.displayName, isStaff: p.isStaff, role: ConnectRole.owner) : (p.id == _me ? ConnectParticipant(id: p.id, displayName: p.displayName, isStaff: p.isStaff, role: ConnectRole.deputy) : p),
    ]);
  });

  @override
  Stream<ConnectEvent> events() => backend.events.stream.where((e) => e.tenantCode == null || e.tenantCode == _code);

  // ---- nhắc hẹn
  @override
  Future<List<ConnectReminder>> listReminders(String conversationId) =>
      backend.run(_n('reminders'), () => [for (final r in _t.reminders.values) if (r.conversationId == conversationId) r]);

  @override
  Future<ConnectReminder> createReminder(String conversationId, {required String title, required DateTime remindAt, String? messageId}) =>
      backend.run(_n('createReminder'), () {
        final r = ConnectReminder(id: backend.nextId('rem'), conversationId: conversationId, title: title, remindAt: remindAt, messageId: messageId);
        _t.reminders[r.id] = r;
        return r;
      });

  @override
  Future<void> deleteReminder(String reminderId) => backend.run(_n('deleteReminder'), () => _t.reminders.remove(reminderId));

  // ---- nhóm
  ConnectRole _roleOf(ConnectConversation c) => c.participants.firstWhere((p) => p.id == _me, orElse: () => const ConnectParticipant(id: '', displayName: '')).role;

  void _mustManage(ConnectConversation c) {
    final r = _roleOf(c);
    if (r != ConnectRole.owner && r != ConnectRole.deputy) throw StateError('forbidden');
  }

  void _setParticipants(String id, List<ConnectParticipant> list) {
    _t.conversations[id] = _conv(id).copyWith(participants: list);
    final item = _t.inbox[id];
    if (item != null) _t.inbox[id] = item.copyWith(conversation: _t.conversations[id]);
    backend.events.add(ConnectEvent(ConnectEventKind.conversation, conversationId: id, tenantCode: _code));
  }

  @override
  Future<ConnectGroupInfo> getGroup(String conversationId) => backend.run(_n('group'), () {
    final c = _conv(conversationId);
    if (!c.isGroup) throw StateError('not group');
    return ConnectGroupInfo(id: c.id, title: c.title, members: c.participants, myRole: _roleOf(c), inviteLink: _t.inviteLinks[c.id]);
  });

  @override
  Future<void> renameGroup(String conversationId, String title) => backend.run(_n('rename'), () {
    final c = _conv(conversationId);
    _mustManage(c);
    _t.conversations[conversationId] = c.copyWith(title: title.trim());
  });

  @override
  Future<List<ConnectParticipant>> listAddableContacts(String conversationId) => backend.run(_n('addable'), () {
    final c = _conv(conversationId);
    final ids = c.participants.map((p) => p.id).toSet();
    return [for (final p in _t.directory) if (!ids.contains(p.id)) p];
  });

  @override
  Future<void> addGroupMembers(String conversationId, List<String> participantIds) => backend.run(_n('addMembers'), () {
    final c = _conv(conversationId);
    _mustManage(c);
    final add = [for (final p in _t.directory) if (participantIds.contains(p.id) && !c.participants.any((x) => x.id == p.id)) p];
    _setParticipants(conversationId, [...c.participants, ...add]);
  });

  @override
  Future<void> removeGroupMember(String conversationId, String participantId) => backend.run(_n('removeMember'), () {
    final c = _conv(conversationId);
    _mustManage(c);
    final target = c.participants.firstWhere((p) => p.id == participantId);
    if (target.role == ConnectRole.owner) throw StateError('forbidden');
    _setParticipants(conversationId, [...c.participants.where((p) => p.id != participantId)]);
  });

  @override
  Future<void> setGroupMemberRole(String conversationId, String participantId, ConnectRole role) => backend.run(_n('setRole'), () {
    final c = _conv(conversationId);
    if (_roleOf(c) != ConnectRole.owner || role == ConnectRole.owner) throw StateError('forbidden');
    _setParticipants(conversationId, [
      for (final p in c.participants) p.id == participantId ? ConnectParticipant(id: p.id, displayName: p.displayName, isStaff: p.isStaff, role: role) : p,
    ]);
  });

  @override
  Future<void> leaveGroup(String conversationId) => backend.run(_n('leave'), () {
    final c = _conv(conversationId);
    if (_roleOf(c) == ConnectRole.owner) throw StateError('owner must transfer');
    _t.conversations.remove(conversationId);
    _t.inbox.remove(conversationId);
    backend.events.add(ConnectEvent(ConnectEventKind.conversation, conversationId: conversationId, tenantCode: _code));
  });

  @override
  Future<String> createGroupInviteLink(String conversationId) => backend.run(_n('inviteLink'), () {
    _mustManage(_conv(conversationId));
    return _t.inviteLinks[conversationId] = '${AppEnvironment.connectBaseUrl}/$_code/nhom/${backend.nextId('grp')}';
  });

  @override
  Future<void> revokeGroupInviteLink(String conversationId) => backend.run(_n('revokeLink'), () {
    _mustManage(_conv(conversationId));
    _t.inviteLinks.remove(conversationId);
  });

  @override
  Future<List<ConnectNotification>> listNotifications() => backend.run(_n('notifications'), () => List.of(_t.notifications));

  @override
  Future<void> markNotificationsRead() => backend.run(_n('notificationsRead'), () {
    for (var i = 0; i < _t.notifications.length; i++) {
      final n = _t.notifications[i];
      _t.notifications[i] = ConnectNotification(id: n.id, title: n.title, body: n.body, createdAt: n.createdAt, conversationId: n.conversationId, read: true);
    }
  });
}

// ------------------------------------------------------------------ Mặt tiền: Customer Inbox (nhân viên)

class MockConnectInboxRepository implements ConnectInboxRepository {
  MockConnectInboxRepository(this.backend);
  final MockConnectBackend backend;

  MockTenantData get _t => backend.tenant(MockConnectBackend.staffTenant);

  @override
  Future<bool> isFeatureEnabled() => backend.run('inbox.enabled', () => backend.featureEnabled);

  ConnectCompanySettings _settings = const ConnectCompanySettings();

  @override
  Future<int> unreadTotal() => backend.run('inbox.unread', () => _t.inbox.values.where((i) => i.conversation.unreadCount > 0).length);

  @override
  Future<ConnectCompanySettings> companySettings() => backend.run('inbox.settings', () => _settings);

  @override
  Future<ConnectCompanySettings> saveCompanySettings(Map<String, Object?> patch) => backend.run('inbox.settings.save', () {
    _settings = ConnectCompanySettings.fromJson({
      'defaultShareLevel': _settings.defaultShareLevel.name,
      'ownersMayChangeShare': _settings.ownersMayChangeShare,
      'allowGroupDm': _settings.allowGroupDm,
      'notifyOwnerOnDm': _settings.notifyOwnerOnDm,
      'customerPushPreview': _settings.customerPushPreview,
      'zaloNoticeDailyMax': _settings.zaloNoticeDailyMax,
      ...patch,
    });
    return _settings;
  });

  @override
  Future<List<ConnectInboxItem>> listConversations({ConnectInboxFilter filter = const ConnectInboxFilter()}) => backend.run('inbox.list', () {
    final q = filter.query.trim().toLowerCase();
    final list = _t.inbox.values.where((i) {
      if (filter.status != null && i.status != filter.status) return false;
      if (filter.onlyMine && i.assigneeId != MockConnectBackend.staffId) return false;
      if (filter.onlyUnassigned && (i.assigneeId ?? '').isNotEmpty) return false;
      if (filter.label != null && !i.labels.contains(filter.label)) return false;
      if (q.isNotEmpty && !i.conversation.title.toLowerCase().contains(q)) return false;
      return true;
    }).toList()
      ..sort((a, b) => (b.conversation.lastMessageAt ?? DateTime(2000)).compareTo(a.conversation.lastMessageAt ?? DateTime(2000)));
    return list;
  });

  @override
  Future<ConnectCustomerInfo> getCustomer(String customerId) => backend.run('inbox.customer', () {
    for (final i in _t.inbox.values) {
      if (i.customer?.id == customerId) return i.customer!;
    }
    throw StateError('not found');
  });

  @override
  Future<List<ConnectStaffMember>> listAssignableStaff() => backend.run('inbox.staff', () => const [
    ConnectStaffMember(id: MockConnectBackend.staffId, name: 'Nguyễn Văn An'),
    ConnectStaffMember(id: 'staff-2', name: 'Trần Thị Bích'),
  ]);

  @override
  Future<void> assign(String conversationId, String? staffId) => backend.run('inbox.assign', () {
    final i = _t.inbox[conversationId];
    if (i == null) return;
    final name = staffId == null ? null : (staffId == MockConnectBackend.staffId ? 'Nguyễn Văn An' : 'Trần Thị Bích');
    _t.inbox[conversationId] = staffId == null ? i.copyWith(clearAssignee: true) : i.copyWith(assigneeId: staffId, assigneeName: name);
  });

  @override
  Future<void> setStatus(String conversationId, ConnectInboxStatus status) => backend.run('inbox.status', () {
    final i = _t.inbox[conversationId];
    if (i != null) _t.inbox[conversationId] = i.copyWith(status: status);
  });

  @override
  Future<List<String>> listLabels() => backend.run('inbox.labels', () => List.of(_t.labels));

  @override
  Future<void> setLabels(String conversationId, List<String> labels) => backend.run('inbox.setLabels', () {
    final i = _t.inbox[conversationId];
    if (i != null) _t.inbox[conversationId] = i.copyWith(labels: labels);
  });

  @override
  Future<List<ConnectInternalNote>> listNotes(String conversationId) => backend.run('inbox.notes', () => List.of(_t.notes[conversationId] ?? const []));

  @override
  Future<ConnectInternalNote> addNote(String conversationId, String body) => backend.run('inbox.addNote', () {
    final n = ConnectInternalNote(id: backend.nextId('note'), authorName: 'Bạn', body: body.trim(), createdAt: DateTime.now());
    _t.notes.putIfAbsent(conversationId, () => []).add(n);
    return n;
  });
}

class MockConnectPushRepository implements ConnectPushRepository {
  MockConnectPushRepository(this.backend);
  final MockConnectBackend backend;

  @override
  Future<void> registerDevice({required String token, required String platform, required String deviceId}) =>
      backend.run('push.register', () => backend.registeredDevices.add(deviceId));

  @override
  Future<void> unregisterDevice({required String deviceId, String? token}) => backend.run('push.unregister', () => backend.registeredDevices.remove(deviceId));
}

class MockConnectInviteRepository implements ConnectInviteRepository {
  MockConnectInviteRepository(this.backend);
  final MockConnectBackend backend;

  @override
  Future<ConnectInvite> createInvite({required String name, String? phone}) => backend.run('invite.create', () {
    if (name.trim().isEmpty) throw StateError('name required');
    final code = backend.nextId('KH');
    final inv = ConnectInvite(
      id: code,
      link: '${AppEnvironment.connectBaseUrl}/${MockConnectBackend.staffTenant}/moi/$code',
      inviteeName: name.trim(),
      phone: (phone ?? '').trim().isEmpty ? null : phone!.trim(),
      expiresAt: DateTime.now().add(const Duration(days: 7)),
    );
    backend.invites[code] = inv;
    backend.inviteTenant[code] = MockConnectBackend.staffTenant;
    return inv;
  });

  @override
  Future<bool> isZaloAutoAvailable() => backend.run('invite.zaloAvailable', () => backend.zaloAutoAvailable);

  @override
  Future<void> sendInviteViaZalo(String inviteId) => backend.run('invite.sendZalo', () {
    final inv = backend.invites[inviteId];
    if (inv == null || inv.phone == null || !backend.zaloAutoAvailable) throw StateError('unavailable');
    backend.zaloSent.add(inviteId);
  });

  @override
  Future<void> revokeInvite(String inviteId) => backend.run('invite.revoke', () => backend.invites.remove(inviteId));

  @override
  Future<ConnectOrgInvite> orgInvite() => backend.run(
    'invite.org',
    () => ConnectOrgInvite(enabled: backend.orgInviteEnabled, link: backend.orgInviteEnabled ? '${AppEnvironment.connectBaseUrl}/${MockConnectBackend.staffTenant}/chung/ORG1' : null),
  );
}

/// Danh bạ khách giả (phía nhân viên).
class MockConnectDirectoryRepository implements ConnectCustomerDirectoryRepository {
  MockConnectDirectoryRepository(this.backend);
  final MockConnectBackend backend;

  MockTenantData get _t => backend.tenant(MockConnectBackend.staffTenant);

  final List<ConnectDirectoryCustomer> _created = [];

  @override
  ConnectDirectoryCaps get caps => const ConnectDirectoryCaps();

  @override
  Future<void> refreshCaps() async {}

  ConnectDirectoryCustomer _fromInfo(ConnectInboxItem i) {
    final c = i.customer!;
    return ConnectDirectoryCustomer(
      id: c.id,
      displayName: c.displayName,
      phone: c.phone,
      verified: c.verified,
      pending: c.pending,
      reach: c.reach,
      shareLevel: c.shareLevel,
      ownerUserId: i.assigneeId,
      ownerName: i.assigneeName,
      canShare: true,
      conversationId: i.conversation.id,
    );
  }

  @override
  Future<List<ConnectDirectoryCustomer>> listCustomers({String query = ''}) => backend.run('dir.list', () {
    final q = query.trim().toLowerCase();
    return [
      for (final i in _t.inbox.values) if (i.customer != null) _fromInfo(i),
      ..._created,
    ].where((c) => q.isEmpty || c.displayName.toLowerCase().contains(q)).toList();
  });

  @override
  Future<ConnectCreatedCustomer> createCustomer({required String name, String? phone, String? firstMessage, List<String> groupIds = const []}) =>
      backend.run('dir.create', () {
        if (name.trim().isEmpty) throw StateError('name required');
        final id = backend.nextId('cust');
        final convId = backend.nextId('conv');
        final code = backend.nextId('KH');
        final link = '${AppEnvironment.connectBaseUrl}/${MockConnectBackend.staffTenant}/moi/$code';
        backend.invites[code] = ConnectInvite(id: code, link: link, inviteeName: name.trim(), phone: (phone ?? '').trim().isEmpty ? null : phone!.trim());
        backend.inviteTenant[code] = MockConnectBackend.staffTenant;
        final cust = ConnectDirectoryCustomer(
          id: id,
          displayName: name.trim(),
          phone: (phone ?? '').trim().isEmpty ? null : phone!.trim(),
          pending: true,
          ownerUserId: MockConnectBackend.staffId,
          ownerName: MockConnectBackend.staffAn.displayName,
          canShare: true,
          conversationId: convId,
        );
        _created.add(cust);
        final conv = ConnectConversation(
          id: convId,
          kind: ConnectConversationKind.direct,
          title: name.trim(),
          participants: [MockConnectBackend.staffAn, ConnectParticipant(id: id, displayName: name.trim())],
        );
        _t.conversations[convId] = conv;
        _t.messages[convId] = [];
        if ((firstMessage ?? '').trim().isNotEmpty) backend.append(MockConnectBackend.staffTenant, convId, MockConnectBackend.staffId, firstMessage!.trim());
        _t.inbox[convId] = ConnectInboxItem(
          conversation: _t.conversations[convId]!,
          status: ConnectInboxStatus.open,
          assigneeId: MockConnectBackend.staffId,
          assigneeName: MockConnectBackend.staffAn.displayName,
          customer: ConnectCustomerInfo(id: id, displayName: name.trim(), phone: cust.phone, pending: true, ownerName: MockConnectBackend.staffAn.displayName, canShare: true),
        );
        return ConnectCreatedCustomer(customer: cust, conversationId: convId, link: link);
      });

  @override
  Future<String> resendLink(String customerId) => backend.run('dir.resend', () {
    final code = backend.nextId('KH');
    backend.inviteTenant[code] = MockConnectBackend.staffTenant;
    final name = _created.where((c) => c.id == customerId).map((c) => c.displayName).firstOrNull ?? 'Khách';
    backend.invites[code] = ConnectInvite(id: code, link: '${AppEnvironment.connectBaseUrl}/${MockConnectBackend.staffTenant}/moi/$code', inviteeName: name);
    return backend.invites[code]!.link;
  });

  @override
  Future<bool> sendZaloInvite(String customerId) => backend.run('dir.zalo', () {
    if (!backend.zaloAutoAvailable) return false;
    backend.zaloSent.add(customerId);
    return true;
  });

  @override
  Future<String> messageCustomer(String customerId) => backend.run('dir.message', () {
    for (final i in _t.inbox.values) {
      if (i.customer?.id == customerId) return i.conversation.id;
    }
    for (final c in _created) {
      if (c.id == customerId && c.conversationId != null) return c.conversationId!;
    }
    throw StateError('not found');
  });

  @override
  Future<String> createGroup({required String title, List<String> customerIds = const [], List<String> staffIds = const []}) => backend.run('dir.group', () {
    final id = backend.nextId('conv');
    final parts = <ConnectParticipant>[
      MockConnectBackend.staffAn,
      for (final c in customerIds) ConnectParticipant(id: c, displayName: c),
    ];
    _t.conversations[id] = ConnectConversation(id: id, kind: ConnectConversationKind.group, title: title.trim(), participants: parts, myRole: ConnectRole.owner);
    _t.messages[id] = [];
    _t.inbox[id] = ConnectInboxItem(conversation: _t.conversations[id]!, status: ConnectInboxStatus.open);
    return id;
  });

  @override
  Future<void> share(String customerId, {required List<String> userIds, String? note, int? expiresInHours}) =>
      backend.run('dir.share', () => backend.shares.add((customerId, userIds.join(','))));

  @override
  Future<void> inviteColleagues(String conversationId, {required List<String> userIds, String? note}) =>
      backend.run('dir.inviteColleagues', () => backend.shares.add((conversationId, 'invite:${userIds.join(',')}')));

  @override
  Future<void> transferOwner(String customerId, String userId) => backend.run('dir.transfer', () {
    for (final e in _t.inbox.entries.toList()) {
      if (e.value.customer?.id == customerId) {
        _t.inbox[e.key] = e.value.copyWith(assigneeId: userId, assigneeName: userId == MockConnectBackend.staffId ? 'Nguyễn Văn An' : 'Trần Thị Bích');
      }
    }
  });

  @override
  Future<void> setShareLevel(String customerId, ConnectShareLevel level) => backend.run('dir.shareLevel', () => backend.shares.add((customerId, 'level:${level.name}')));

  @override
  Future<String> messagePrivately(String customerId) => messageCustomer(customerId);
}
