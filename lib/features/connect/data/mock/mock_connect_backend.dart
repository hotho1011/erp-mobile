import 'dart:async';

import '../../../../core/config/app_environment.dart';
import '../../../chat/data/models/chat_group_models.dart';
import '../../../chat/data/services/group_board_api.dart';
import '../../domain/connect_crm_models.dart';
import '../../domain/connect_message_actions.dart';
import '../../domain/connect_models.dart';
import '../../domain/connect_phone.dart';
import '../../domain/connect_repositories.dart';
import '../api/connect_http.dart' show ConnectApiException;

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

  /// Bảng tin nhóm (ghi chú, bình chọn) và người xin vào nhóm chờ duyệt, theo mã hội thoại.
  final Map<String, List<ChatNote>> groupNotes = {};
  final Map<String, List<ChatPoll>> polls = {};
  final Map<String, List<ConnectJoinRequest>> joinRequests = {};
  final List<ConnectNotification> notifications = [];
  final List<ConnectParticipant> directory = [];
  final List<String> labels = ['Báo giá', 'Khiếu nại', 'VIP'];

  /// Tin đã lưu và tin "Xoá với tôi" theo người xem (`customer:<id>` / `staff:<id>`).
  final Map<String, Map<String, DateTime>> savedMessages = {};
  final Map<String, Set<String>> hiddenMessages = {};

  /// Mẫu trả lời nhanh (chỉ nhân viên): mẫu chung + mẫu riêng của từng người.
  final List<({ConnectQuickReply reply, String? owner})> quickReplies = [];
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

  /// `theme.vars` của portal theo doanh nghiệp (màu ERP công ty đã chỉnh); vắng = mặc định ERP.
  final Map<String, Map<String, String>> brandThemes = {};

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

  /// Mã mời gõ tay và khách hàng CRM gắn sẵn của lời mời (màn 1 của mẫu).
  final Map<String, String> inviteShortCodes = {'KH-ANH': 'ABC-7K2Q'};

  /// Lời mời cá nhân GẮN SẴN số (mã mời → +84…): trang mời điền sẵn số dạng che, không đổi được (máy chủ thật: `invitation.phoneMasked`).
  final Map<String, String> invitePhones = {};
  final Map<String, String> inviteCrmLabels = {'KH-ANH': 'KH0123 – Cty Minh Phát'};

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

  /// "Hạn link mời" của công ty (giờ; null = không hết hạn) cho link vào lại giả.
  int? inviteExpiryHours;

  /// QR công ty cố định: mã trong link, mã gõ tay, người đang dùng có được "Đổi mã" không.
  String orgInviteCode = 'ORG1';
  String? orgInviteShortCode = 'QRC-7K2Q';
  bool orgInviteCanRotate = false;
  final List<String> zaloSent = [];

  /// Giả lập máy chủ: link cá nhân đã gắn máy khác (409) và Turnstile bắt buộc.
  bool deviceBound = false;
  bool captchaRequired = false;
  final List<(String, String)> shares = [];

  /// Đồng nghiệp cùng xem theo hội thoại (mời đồng nghiệp) và lượt giao trao đổi theo khách (mục "Cùng xem").
  final Map<String, Map<String, String>> colleagues = {};
  final Map<String, List<ConnectCustomerShare>> customerShares = {};

  /// Lời nhắn của lần "Giao trao đổi" (mời đồng nghiệp) gần nhất.
  String? lastColleagueNote;

  /// Cấu hình tin nhắn của công ty (giả): thời hạn thu hồi (phút, 0 = không giới hạn), quyền quản lý mẫu dùng chung của nhân viên.
  int recallWindowMinutes = 15;
  bool staffManagesSharedQuickReplies = true;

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
      ConnectLocation? location,
      Map<String, dynamic>? erpCard}) {
    final t = tenant(code);
    final msg = ConnectMessage(
      erpCard: erpCard,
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
  Future<Map<String, Object?>?> portalTheme(String tenantCode) async => <String, Object?>{...?backend.brandThemes[tenantCode.trim().toLowerCase()]};

  @override
  Future<ConnectInvitePreview> resolveInvite(String tenantCode, {String? inviteCode}) => backend.run('auth.resolveInvite', () {
    final t = backend.tenants[tenantCode.trim().toLowerCase()];
    if (t == null) throw const ConnectAuthException(ConnectAuthError.invalidRequest);
    final inv = backend.invites[inviteCode];
    return ConnectInvitePreview(
      tenant: t.info,
      inviteeName: inv?.inviteeName,
      phone: inv?.phone,
      phoneMasked: backend.invitePhones[inviteCode] == null ? null : connectMaskPhone(backend.invitePhones[inviteCode]!),
      captchaRequired: backend.captchaRequired,
      inviterName: inv == null ? null : 'Nguyễn Văn An',
      inviterTitle: inv == null ? null : 'Phòng Kinh doanh',
      expiresAt: inv == null ? null : (inv.expiresAt ?? DateTime.now().add(const Duration(days: 7, minutes: 1))),
      maxUses: inv == null ? null : 1,
      shortCode: backend.inviteShortCodes[inviteCode],
      crmCustomerLabel: backend.inviteCrmLabels[inviteCode],
    );
  });

  @override
  Future<CustomerSession> startWithInvite({required String tenantCode, String? inviteCode, required String displayName, String? via}) =>
      backend.run('auth.startWithInvite', () {
        final code = tenantCode.trim().toLowerCase();
        if (!backend.tenants.containsKey(code) || displayName.trim().isEmpty) throw const ConnectAuthException(ConnectAuthError.invalidRequest);
        if (backend.deviceBound) throw const ConnectAuthException(ConnectAuthError.deviceBound);
        final isOrg = inviteCode == backend.orgInviteCode && backend.orgInviteEnabled;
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

class MockConnectChatRepository implements ConnectChatRepository, ConnectMessageActions {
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
    // Danh sách của nhân viên (`chat-list`) giữ bản sao hội thoại riêng: đổi cùng lúc.
    final item = _t.inbox[id];
    if (item != null) _t.inbox[id] = item.copyWith(conversation: f(item.conversation));
  }

  @override
  Future<void> setConversationPinned(String conversationId, bool value) =>
      backend.run(_n('pin'), () => _pref(conversationId, (c) => c.copyWith(pinned: value, pinnedAt: value ? DateTime.now() : null)));

  @override
  Future<void> setConversationMuted(String conversationId, bool value, {DateTime? until}) => backend.run(
    _n('mute'),
    () => _pref(conversationId, (c) => c.copyWith(muted: value, mutedUntil: value ? until : null, clearMutedUntil: !value || until == null)),
  );

  @override
  Future<void> setConversationAlias(String conversationId, String? alias) => backend.run(_n('alias'), () {
    final v = (alias ?? '').trim();
    if (_conv(conversationId).isGroup) throw StateError('direct only');
    _pref(conversationId, (c) => v.isEmpty ? c.copyWith(clearAlias: true) : c.copyWith(alias: v.length > 60 ? v.substring(0, 60) : v));
  });

  @override
  Future<void> clearConversationHistory(String conversationId) => backend.run(_n('clear'), () {
    _conv(conversationId);
    _t.messages[conversationId] = [];
    _t.pins.remove(conversationId);
  });

  @override
  Future<void> deleteConversation(String conversationId) => backend.run(_n('delete'), () {
    _conv(conversationId);
    _t.messages[conversationId] = [];
    _t.pins.remove(conversationId);
    _t.hidden.add(conversationId);
  });

  @override
  Future<void> markAllRead() => backend.run(_n('readAll'), () {
    for (final id in _t.conversations.keys.toList()) {
      _pref(id, (c) => c.copyWith(unreadCount: 0, markedUnread: false));
    }
  });

  @override
  Future<void> hideConversation(String conversationId) => backend.run(_n('hide'), () => _t.hidden.add(conversationId));

  @override
  Future<void> setConversationMarkedUnread(String conversationId, bool value) =>
      backend.run(_n('markUnread'), () => _pref(conversationId, (c) => c.copyWith(markedUnread: value)));

  @override
  Future<ConnectMessagePage> loadMessages(String conversationId, {String? beforeId}) => backend.run(_n('messages'), () {
    final conv = _conv(conversationId);
    final hidden = _t.hiddenMessages[_pk] ?? const <String>{};
    final saved = _t.savedMessages[_pk] ?? const <String, DateTime>{};
    final all = [
      for (final m in _t.messages[conversationId] ?? const <ConnectMessage>[])
        if (!hidden.contains(m.id)) saved.containsKey(m.id) ? m.copyWith(saved: true) : m,
    ];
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
    String? replyToAttachmentId,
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
      if (r != null) reply = mockConnectReplyRef(r, replyToAttachmentId);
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
    if (!connectWithinRecallWindow(m.createdAt, backend.recallWindowMinutes)) {
      throw ConnectApiException(status: 409, message: 'Đã quá thời hạn thu hồi. ${connectRecallWindowText(backend.recallWindowMinutes)}.');
    }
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

  static final RegExp _link = RegExp(r'https?://[^\s]+');

  /// Mục chia sẻ suy từ tin đã có (mới trước); mốc `before` là khoá của mục cuối trang trước.
  @override
  Future<ConnectSharedPage> listShared(String conversationId, ConnectSharedKind kind, {String? before, String? after, int limit = 30}) => backend.run(_n('shared'), () {
    _conv(conversationId);
    final all = <ConnectSharedItem>[];
    for (final m in (_t.messages[conversationId] ?? const <ConnectMessage>[]).reversed) {
      if (m.isDeleted) continue;
      if (kind == ConnectSharedKind.link) {
        var i = 0;
        for (final match in _link.allMatches(m.body)) {
          all.add(ConnectSharedItem(kind: kind, key: '${m.id}:${i++}', messageId: m.id, senderId: m.senderId, createdAt: m.createdAt, url: match.group(0)));
        }
        continue;
      }
      for (var i = 0; i < m.attachments.length; i++) {
        final a = m.attachments[i];
        final video = a.contentType.startsWith('video/');
        if ((kind == ConnectSharedKind.media) != (a.isImage || video)) continue;
        all.add(ConnectSharedItem(kind: kind, key: '${m.id}:$i', messageId: m.id, senderId: m.senderId, createdAt: m.createdAt, attachment: a, isVideo: video));
      }
    }
    final start = before == null ? 0 : all.indexWhere((x) => x.key == before) + 1;
    final page = all.skip(start).take(limit).toList();
    final more = start + page.length < all.length;
    return ConnectSharedPage(items: page, hasMore: more, nextBefore: more && page.isNotEmpty ? page.last.key : null);
  });

  @override
  Future<void> markRead(String conversationId, String lastMessageId) => backend.run(_n('read'), () {
    final c = _t.conversations[conversationId];
    if (c == null) return;
    (_t.reads[conversationId] ??= {})[_me] = DateTime.now();
    if (side == MockConnectSide.customer) _t.conversations[conversationId] = c.copyWith(unreadCount: 0, markedUnread: false);
    // Nhân viên đọc: hết chưa đọc ở hộp thư (`GET unread`, `chat-list`).
    final i = _t.inbox[conversationId];
    if (side == MockConnectSide.staff && i != null) _t.inbox[conversationId] = i.copyWith(conversation: i.conversation.copyWith(unreadCount: 0, markedUnread: false));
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
    final role = _roleOf(c);
    final link = _t.inviteLinks[c.id];
    return ConnectGroupInfo(
      id: c.id,
      title: c.title,
      members: c.participants,
      myRole: role,
      inviteLink: link,
      invite: link == null ? null : ConnectGroupInvite(id: 'inv-${c.id}', link: link),
      settings: c.groupSettings,
      joinRequests: connectIsGroupAdmin(role) ? List.of(_t.joinRequests[c.id] ?? const []) : const [],
      avatarVersion: c.avatarVersion,
      dissolvedAt: c.dissolvedAt,
      conversation: c.copyWith(myRole: role),
    );
  });

  @override
  Future<void> dissolveGroup(String conversationId) => backend.run(_n('dissolve'), () {
    final c = _conv(conversationId);
    if (!c.isGroup || _roleOf(c) != ConnectRole.owner) throw StateError('forbidden');
    _pref(conversationId, (x) => x.copyWith(dissolvedAt: DateTime.now()));
    backend.events.add(ConnectEvent(ConnectEventKind.conversation, conversationId: conversationId, tenantCode: _code));
  });

  @override
  Future<ConnectGroupSettings> updateGroupSettings(String conversationId, Map<String, bool> patch) => backend.run(_n('groupSettings'), () {
    final c = _conv(conversationId);
    _mustManage(c);
    final s = c.groupSettings.copyWith(
      membersEditInfo: patch['membersEditInfo'],
      membersPin: patch['membersPin'],
      membersPost: patch['membersPost'],
      joinApproval: patch['joinApproval'],
    );
    _pref(conversationId, (x) => x.copyWith(groupSettings: s));
    return s;
  });

  @override
  Future<void> decideJoinRequest(String conversationId, String participantId, {required bool approve}) => backend.run(_n('decideJoin'), () {
    final c = _conv(conversationId);
    _mustManage(c);
    final list = _t.joinRequests[conversationId] ?? <ConnectJoinRequest>[];
    final r = list.where((x) => x.participantId == participantId).firstOrNull;
    if (r == null) throw StateError('not found');
    list.remove(r);
    if (approve) _setParticipants(conversationId, [...c.participants, ConnectParticipant(id: r.participantId, displayName: r.name)]);
  });

  @override
  Future<int?> setGroupAvatar(String conversationId, String attachmentId) => backend.run(_n('setAvatar'), () {
    final c = _conv(conversationId);
    if (!connectMayEditInfo(_roleOf(c), c.groupSettings) || _t.attachments[attachmentId]?.isImage != true) throw StateError('forbidden');
    final v = (c.avatarVersion ?? 0) + 1;
    _pref(conversationId, (x) => x.copyWith(avatarVersion: v));
    return v;
  });

  @override
  Future<void> removeGroupAvatar(String conversationId) => backend.run(_n('removeAvatar'), () {
    final c = _conv(conversationId);
    if (!connectMayEditInfo(_roleOf(c), c.groupSettings)) throw StateError('forbidden');
    _pref(conversationId, (x) => x.copyWith(clearAvatar: true));
  });

  @override
  Future<String?> groupAvatarUrl(String conversationId) async => null;

  @override
  GroupBoardApi groupBoard(String conversationId) => _MockGroupBoard(this, conversationId);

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
  Future<void> removeGroupMember(String conversationId, String participantId, {bool isStaff = false}) => backend.run(_n('removeMember'), () {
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

  // ---------------------------------------------------------------- Thao tác tin nhắn (mẫu màn 12)

  String get _pk => '${side.name}:$_me';

  ConnectMessageConversationRef _ref(String conversationId) {
    final c = _t.conversations[conversationId];
    return ConnectMessageConversationRef(id: conversationId, title: c?.title ?? '', isGroup: c?.isGroup ?? false);
  }

  @override
  bool get messageActionsStaffSide => side == MockConnectSide.staff;

  @override
  Future<ConnectMessageSettingsView> messageSettings() => backend.run(_n('messageSettings'), () => ConnectMessageSettingsView(
    recallWindowMinutes: backend.recallWindowMinutes,
    canManageSharedQuickReplies: side == MockConnectSide.staff && backend.staffManagesSharedQuickReplies,
  ));

  @override
  Future<bool> setMessageSaved(String messageId, bool saved) => backend.run(_n(saved ? 'save' : 'unsave'), () {
    final m = _findMessage(messageId);
    if (m == null || m.isDeleted || m.isSystem) throw const ConnectApiException(status: 409, message: 'Không lưu được tin này.');
    final map = _t.savedMessages[_pk] ??= {};
    if (saved) {
      map[messageId] = DateTime.now();
    } else {
      map.remove(messageId);
    }
    return saved;
  });

  @override
  Future<ConnectSavedMessagePage> savedMessages({String? conversationId, String? before, int? limit}) => backend.run(_n('savedList'), () {
    final hidden = _t.hiddenMessages[_pk] ?? const <String>{};
    final entries = (_t.savedMessages[_pk] ?? const <String, DateTime>{}).entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final items = <ConnectSavedMessage>[];
    for (final e in entries) {
      final m = _findMessage(e.key);
      if (m == null || m.isDeleted || hidden.contains(m.id)) continue;
      if (conversationId != null && m.conversationId != conversationId) continue;
      items.add(ConnectSavedMessage(message: m.copyWith(saved: true), conversation: _ref(m.conversationId), savedAt: e.value));
    }
    final start = before == null ? 0 : items.indexWhere((x) => x.message.id == before) + 1;
    final size = limit ?? 30;
    final page = items.skip(start).take(size).toList();
    final more = start + page.length < items.length;
    return ConnectSavedMessagePage(items: page, hasMore: more, nextBefore: more && page.isNotEmpty ? page.last.message.id : null);
  });

  @override
  Future<void> hideMessage(String messageId) => backend.run(_n('hideMessage'), () {
    final m = _findMessage(messageId);
    if (m == null || m.isSystem) throw const ConnectApiException(status: 409, message: 'Không xoá được tin này.');
    (_t.hiddenMessages[_pk] ??= {}).add(messageId);
    _t.savedMessages[_pk]?.remove(messageId);
  });

  @override
  Future<int> markUnreadFrom(String messageId) => backend.run(_n('unreadFrom'), () {
    final m = _findMessage(messageId);
    if (m == null || m.isSystem) throw const ConnectApiException(status: 409, message: 'Không đánh dấu được tin này.');
    (_t.reads[m.conversationId] ??= {})[_me] = m.createdAt.subtract(const Duration(milliseconds: 1));
    final unread = (_t.messages[m.conversationId] ?? const <ConnectMessage>[]).where((x) => x.senderId != _me && !x.isSystem && !x.createdAt.isBefore(m.createdAt)).length;
    _pref(m.conversationId, (c) => c.copyWith(markedUnread: true, unreadCount: unread));
    return unread;
  });

  @override
  Future<ConnectMessageSearchPage> searchAllMessages(String query, {String? before, int? limit}) => backend.run(_n('searchAll'), () {
    final q = foldVietnamese(query.trim());
    if (q.length < kConnectSearchMinLength) return const ConnectMessageSearchPage();
    final hidden = _t.hiddenMessages[_pk] ?? const <String>{};
    final hits = <ConnectMessageSearchHit>[];
    for (final e in _t.messages.entries) {
      if (!_t.conversations.containsKey(e.key)) continue;
      for (final m in e.value) {
        if (m.isDeleted || m.isSystem || hidden.contains(m.id) || !foldVietnamese(m.body).contains(q)) continue;
        hits.add(ConnectMessageSearchHit(message: m, conversation: _ref(e.key)));
      }
    }
    hits.sort((a, b) => b.message.createdAt.compareTo(a.message.createdAt));
    final page = hits.take(limit ?? 20).toList();
    return ConnectMessageSearchPage(hits: page, hasMore: hits.length > page.length);
  });

  void _staffOnly() {
    if (side != MockConnectSide.staff) throw UnsupportedError('quick replies: staff only');
  }

  @override
  Future<ConnectQuickReplyList> quickReplies({String? query}) => backend.run(_n('quickReplies'), () {
    _staffOnly();
    final mine = [for (final r in _t.quickReplies) if (r.owner == _me) r.reply];
    final shared = [for (final r in _t.quickReplies) if (r.owner == null) r.reply];
    return ConnectQuickReplyList(items: [...mine, ...shared], canManageShared: backend.staffManagesSharedQuickReplies);
  });

  @override
  Future<ConnectQuickReply> createQuickReply({required String title, required String body, String? shortcut, bool shared = false}) => backend.run(_n('quickReplyCreate'), () {
    _staffOnly();
    if (shared && !backend.staffManagesSharedQuickReplies) throw const ConnectApiException(status: 403, message: 'Bạn không có quyền quản lý mẫu dùng chung.');
    final key = normalizeQuickReplyShortcut(shortcut);
    if (key != null && _t.quickReplies.any((r) => r.reply.shortcut == key && r.owner == (shared ? null : _me))) {
      throw ConnectApiException(status: 409, message: 'Từ gõ tắt "/$key" đã có.');
    }
    final r = ConnectQuickReply(id: backend.nextId('qr'), scope: shared ? QuickReplyScope.shared : QuickReplyScope.personal, title: title.trim(), body: body.trim(), shortcut: key, updatedAt: DateTime.now(), canEdit: true);
    _t.quickReplies.add((reply: r, owner: shared ? null : _me));
    return r;
  });

  @override
  Future<ConnectQuickReply> updateQuickReply(String id, {String? title, String? body, String? shortcut}) => backend.run(_n('quickReplyUpdate'), () {
    _staffOnly();
    final i = _t.quickReplies.indexWhere((r) => r.reply.id == id && (r.owner == _me || (r.owner == null && backend.staffManagesSharedQuickReplies)));
    if (i < 0) throw const ConnectApiException(status: 404, message: 'Không tìm thấy mẫu.');
    final old = _t.quickReplies[i];
    final r = ConnectQuickReply(
      id: id,
      scope: old.reply.scope,
      title: (title ?? old.reply.title).trim(),
      body: (body ?? old.reply.body).trim(),
      shortcut: normalizeQuickReplyShortcut(shortcut),
      updatedAt: DateTime.now(),
      canEdit: true,
    );
    _t.quickReplies[i] = (reply: r, owner: old.owner);
    return r;
  });

  @override
  Future<void> deleteQuickReply(String id) => backend.run(_n('quickReplyDelete'), () {
    _staffOnly();
    _t.quickReplies.removeWhere((r) => r.reply.id == id && (r.owner == _me || (r.owner == null && backend.staffManagesSharedQuickReplies)));
  });

  @override
  Future<String> companyName() async => side == MockConnectSide.staff ? _t.info.name : '';
}

/// Bảng tin nhóm giả trong bộ nhớ (ghi chú, bình chọn) cho dev/test.
class _MockGroupBoard extends GroupBoardApi {
  _MockGroupBoard(this.repo, this.conversationId);
  final MockConnectChatRepository repo;
  final String conversationId;

  MockConnectBackend get _b => repo.backend;
  MockTenantData get _t => repo._t;
  String get _me => repo._me;
  String get _now => DateTime.now().toUtc().toIso8601String();
  List<ChatNote> get _notes => _t.groupNotes[conversationId] ??= [];
  List<ChatPoll> get _polls => _t.polls[conversationId] ??= [];

  @override
  bool get canDeletePoll => false;

  Future<GroupResult<T>> _run<T>(String op, T Function() body) async {
    try {
      return GroupResult.ok(await _b.run(repo._n(op), body));
    } catch (_) {
      return const GroupResult.fail('Không thực hiện được. Vui lòng thử lại.');
    }
  }

  @override
  Future<GroupResult<List<ChatNote>>> notes() => _run('notes', () => List.of(_notes));

  @override
  Future<GroupResult<ChatNote>> createNote({String title = '', required String body, bool pinned = false}) => _run('createNote', () {
    final n = ChatNote(id: _b.nextId('note'), title: title, body: body, pinned: pinned, createdBy: _me, createdAt: _now, updatedBy: _me, updatedAt: _now);
    _notes.insert(0, n);
    return n;
  });

  @override
  Future<GroupResult<ChatNote>> updateNote(String noteId, {String? title, String? body, bool? pinned}) => _run('updateNote', () {
    final i = _notes.indexWhere((n) => n.id == noteId);
    if (i < 0) throw StateError('not found');
    final n = _notes[i];
    return _notes[i] = ChatNote(id: n.id, title: title ?? n.title, body: body ?? n.body, pinned: pinned ?? n.pinned, createdBy: n.createdBy, createdAt: n.createdAt, updatedBy: _me, updatedAt: _now);
  });

  @override
  Future<GroupResult<void>> deleteNote(String noteId) => _run('deleteNote', () => _notes.removeWhere((n) => n.id == noteId));

  @override
  Future<GroupResult<List<ChatPoll>>> polls() => _run('polls', () => List.of(_polls));

  @override
  Future<GroupResult<ChatPoll>> createPoll({
    required String question,
    required List<String> options,
    bool multiple = false,
    bool allowAddOptions = false,
    bool anonymous = false,
    DateTime? endsAt,
  }) => _run('createPoll', () {
    final p = ChatPoll(
      id: _b.nextId('poll'),
      question: question,
      multiple: multiple,
      allowAddOptions: allowAddOptions,
      anonymous: anonymous,
      endsAt: endsAt?.toUtc().toIso8601String(),
      createdBy: _me,
      createdAt: _now,
      options: [for (final o in options) ChatPollOption(id: _b.nextId('opt'), label: o)],
    );
    _polls.insert(0, p);
    return p;
  });

  ChatPoll _replace(String pollId, ChatPoll Function(ChatPoll) f) {
    final i = _polls.indexWhere((p) => p.id == pollId);
    if (i < 0) throw StateError('not found');
    return _polls[i] = f(_polls[i]);
  }

  ChatPoll _copy(ChatPoll p, {List<ChatPollOption>? options, bool? closed, int? voterCount}) => ChatPoll(
    id: p.id,
    question: p.question,
    multiple: p.multiple,
    allowAddOptions: p.allowAddOptions,
    anonymous: p.anonymous,
    endsAt: p.endsAt,
    closed: closed ?? p.closed,
    createdBy: p.createdBy,
    createdAt: p.createdAt,
    voterCount: voterCount ?? p.voterCount,
    options: options ?? p.options,
  );

  @override
  Future<GroupResult<ChatPoll>> vote(String pollId, List<String> optionIds) => _run('vote', () => _replace(pollId, (p) {
    if (p.closed) throw StateError('closed');
    final options = [
      for (final o in p.options)
        () {
          final voters = [...o.voterIds.where((v) => v != _me), if (optionIds.contains(o.id)) _me];
          return ChatPollOption(id: o.id, label: o.label, voteCount: voters.length, voterIds: voters, voted: optionIds.contains(o.id));
        }(),
    ];
    return _copy(p, options: options, voterCount: {for (final o in options) ...o.voterIds}.length);
  }));

  @override
  Future<GroupResult<ChatPoll>> addOption(String pollId, String label) =>
      _run('addOption', () => _replace(pollId, (p) => _copy(p, options: [...p.options, ChatPollOption(id: _b.nextId('opt'), label: label)])));

  @override
  Future<GroupResult<ChatPoll>> closePoll(String pollId) => _run('closePoll', () => _replace(pollId, (p) => _copy(p, closed: true)));

  @override
  Future<GroupResult<void>> deletePoll(String pollId) async => const GroupResult.fail('Kênh khách chưa hỗ trợ xoá bình chọn.');
}

// ------------------------------------------------------------------ Mặt tiền: Customer Inbox (nhân viên)

class MockConnectInboxRepository implements ConnectInboxRepository {
  MockConnectInboxRepository(this.backend);
  final MockConnectBackend backend;

  MockTenantData get _t => backend.tenant(MockConnectBackend.staffTenant);

  @override
  Future<bool> isFeatureEnabled() => backend.run('inbox.enabled', () => backend.featureEnabled);

  @override
  Future<bool> isChatEnabled() => backend.run('inbox.chatEnabled', () => backend.featureEnabled);

  /// Khách CỦA MÌNH (mình phụ trách hoặc là thành viên hội thoại riêng), mới nhất trước.
  @override
  Future<List<ConnectInboxItem>> chatList() => backend.run('inbox.chatList', () {
    final list = _t.inbox.values
        .where((i) => !i.conversation.isGroup && (i.assigneeId == MockConnectBackend.staffId || i.conversation.participants.any((p) => p.id == MockConnectBackend.staffId)))
        .toList()
      ..sort((a, b) => (b.conversation.lastMessageAt ?? DateTime(2000)).compareTo(a.conversation.lastMessageAt ?? DateTime(2000)));
    return list;
  });

  @override
  Future<ConnectInboxItem> conversation(String conversationId) => backend.run('inbox.conversation', () {
    final i = _t.inbox[conversationId];
    if (i == null) throw StateError('not found');
    return i;
  });

  ConnectCompanySettings _settings = const ConnectCompanySettings(inviteExpirySupported: true);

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
      ConnectCompanySettings.inviteExpiryField: _settings.inviteExpiryHours,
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
      if (filter.onlyUnassigned && ((i.assigneeId ?? '').isNotEmpty || i.conversation.isGroup)) return false;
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

  MockTenantData get _t => backend.tenant(MockConnectBackend.staffTenant);

  /// Giống máy chủ: SĐT đã là khách thì không tạo trùng (chưa vào -> link mới; đã vào -> chỉ mở trò chuyện); khách mới do mình phụ trách.
  @override
  Future<ConnectQuickInvite> quickInvite({String? phone, String? name, ConnectCrmLinkInput? crm}) => backend.run(crm == null ? 'invite.quick' : 'invite.quick.crm:${crm.crmCustomerId}', () {
    final p = (phone ?? '').replaceAll(RegExp(r'[\s.\-()]'), '');
    final n = (name ?? '').trim();
    if (p.isEmpty && n.isEmpty) throw StateError('phone or name required');
    if (p.isNotEmpty && !RegExp(r'^(0|\+?84)[35789]\d{8}$').hasMatch(p)) throw StateError('invalid phone');
    final local = p.isEmpty ? '' : '0${p.replaceFirst(RegExp(r'^(\+?84|0)'), '')}';
    String newLink(String label) {
      final code = backend.nextId('KH');
      final link = '${AppEnvironment.connectBaseUrl}/${MockConnectBackend.staffTenant}/moi/$code';
      backend.invites[code] = ConnectInvite(id: code, link: link, inviteeName: label, phone: local.isEmpty ? null : local);
      backend.inviteTenant[code] = MockConnectBackend.staffTenant;
      return link;
    }

    if (local.isNotEmpty) {
      for (final i in _t.inbox.values) {
        if (i.customer?.phone == local) {
          final pending = i.customer!.pending;
          return ConnectQuickInvite(
            outcome: pending ? ConnectQuickInviteOutcome.relinked : ConnectQuickInviteOutcome.existing,
            conversationId: i.conversation.id,
            title: i.conversation.title,
            item: i,
            link: pending ? newLink(i.conversation.title) : null,
            zalo: pending && backend.zaloAutoAvailable ? ConnectZaloSend.sent : ConnectZaloSend.off,
            phone: local,
          );
        }
      }
    }
    final title = n.isNotEmpty ? n : '${local.substring(0, 4)} ${local.substring(4, 7)} ${local.substring(7)}';
    final id = backend.nextId('cust');
    final convId = backend.nextId('conv');
    final link = newLink(title);
    _t.conversations[convId] = ConnectConversation(
      id: convId,
      kind: ConnectConversationKind.direct,
      title: title,
      participants: [MockConnectBackend.staffAn, ConnectParticipant(id: id, displayName: title)],
    );
    _t.messages[convId] = [];
    final item = ConnectInboxItem(
      conversation: _t.conversations[convId]!,
      status: ConnectInboxStatus.open,
      assigneeId: MockConnectBackend.staffId,
      assigneeName: MockConnectBackend.staffAn.displayName,
      customer: ConnectCustomerInfo(id: id, displayName: title, phone: local.isEmpty ? null : local, pending: true, ownerName: MockConnectBackend.staffAn.displayName, canShare: true),
    );
    _t.inbox[convId] = item;
    return ConnectQuickInvite(
      outcome: ConnectQuickInviteOutcome.created,
      conversationId: convId,
      title: title,
      item: item,
      link: link,
      zalo: local.isNotEmpty && backend.zaloAutoAvailable ? ConnectZaloSend.sent : ConnectZaloSend.off,
      phone: local.isEmpty ? null : local,
    );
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

  /// QR công ty cố định (`GET company-link` giả): cùng mã cho tới khi "Đổi mã".
  @override
  Future<ConnectOrgInvite> orgInvite() => backend.run('invite.org', () => _org());

  @override
  Future<ConnectOrgInvite> rotateOrgInvite() => backend.run('invite.orgRotate', () {
    if (!backend.orgInviteCanRotate) throw const ConnectApiException(status: 403, message: 'Chỉ quản trị công ty đổi được mã.');
    backend.orgInviteCode = 'CTY${backend.nextId('R').split('-').last}';
    backend.orgInviteShortCode = 'QRC-9M3P';
    return _org();
  });

  ConnectOrgInvite _org() => ConnectOrgInvite(
    enabled: backend.orgInviteEnabled,
    link: backend.orgInviteEnabled ? '${AppEnvironment.connectBaseUrl}/${MockConnectBackend.staffTenant}/chung/${backend.orgInviteCode}' : null,
    shortCode: backend.orgInviteEnabled ? backend.orgInviteShortCode : null,
    canRotate: backend.orgInviteCanRotate,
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

  static String _staffName(String id) => id == MockConnectBackend.staffId ? 'Nguyễn Văn An' : id == 'staff-2' ? 'Trần Thị Bích' : id;

  @override
  Future<void> share(String customerId, {required List<String> userIds, String? note, int? expiresInHours}) => backend.run('dir.share', () {
    backend.shares.add((customerId, userIds.join(',')));
    final list = backend.customerShares.putIfAbsent(customerId, () => []);
    for (final u in userIds) {
      list.add(ConnectCustomerShare(id: backend.nextId('share'), granteeName: _staffName(u), note: note));
    }
  });

  @override
  Future<void> inviteColleagues(String conversationId, {required List<String> userIds, String? note}) => backend.run('dir.inviteColleagues', () {
    backend.shares.add((conversationId, 'invite:${userIds.join(',')}'));
    backend.lastColleagueNote = note;
    final map = backend.colleagues.putIfAbsent(conversationId, () => {});
    for (final u in userIds) {
      map[u] = _staffName(u);
    }
  });

  @override
  Future<ConnectCustomerAccess> access(String customerId) => backend.run('dir.access', () {
    final item = _t.inbox.values.where((i) => i.customer?.id == customerId && !i.conversation.isGroup).firstOrNull;
    final conv = item?.conversation.id;
    return ConnectCustomerAccess(
      shareLevel: item?.customer?.shareLevel ?? ConnectShareLevel.private,
      ownerUserId: item?.assigneeId,
      ownerName: item?.assigneeName,
      canShare: item?.customer?.canShare ?? true,
      colleagues: [
        if (item?.assigneeId != null) ConnectColleague(userId: item!.assigneeId!, name: item.assigneeName ?? ''),
        for (final e in (backend.colleagues[conv] ?? const <String, String>{}).entries) ConnectColleague(userId: e.key, name: e.value),
      ],
      shares: List.of(backend.customerShares[customerId] ?? const []),
    );
  });

  @override
  Future<void> removeColleague(String conversationId, String userId) => backend.run('dir.removeColleague', () {
    backend.colleagues[conversationId]?.remove(userId);
  });

  @override
  Future<void> unshare(String customerId, String shareId) => backend.run('dir.unshare', () {
    backend.customerShares[customerId]?.removeWhere((s) => s.id == shareId);
  });

  @override
  Future<ConnectReentryLink> reentryLink(String customerId, {bool sendZalo = false}) => backend.run('dir.reentry', () {
    final code = backend.nextId('VL');
    backend.inviteTenant[code] = MockConnectBackend.staffTenant;
    if (sendZalo && backend.zaloAutoAvailable) backend.zaloSent.add(customerId);
    return ConnectReentryLink(
      link: '${AppEnvironment.connectBaseUrl}/${MockConnectBackend.staffTenant}/moi/$code',
      // Mặc định công ty: không hết hạn (vẫn dùng 1 lần); công ty chọn hạn thì máy chủ trả expiresAt.
      expiresAt: backend.inviteExpiryHours == null ? null : DateTime.now().add(Duration(hours: backend.inviteExpiryHours!)),
      zalo: !sendZalo ? ConnectZaloSend.off : (backend.zaloAutoAvailable ? ConnectZaloSend.sent : ConnectZaloSend.failed),
    );
  });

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
  Future<void> setCustomerBlocked(String customerId, bool blocked, {String reason = ''}) =>
      backend.run('dir.block', () => backend.shares.add((customerId, blocked ? 'status:blocked:$reason' : 'status:active:$reason')));

  @override
  Future<void> removeCustomerMessage(String messageId, {required String reason}) => backend.run('dir.moderate', () => backend.shares.add((messageId, 'moderate:$reason')));

  @override
  Future<List<ConnectAccessLogEntry>> accessLog(String customerId, {int limit = 100}) => backend.run('dir.accessLog', () => [
    ConnectAccessLogEntry(id: 'al1', at: DateTime(2026, 12, 25, 9, 30), event: 'login', device: 'Android · ứng dụng', platform: 'android', ip: '203.0.113.5'),
    ConnectAccessLogEntry(id: 'al2', at: DateTime(2026, 12, 24, 18, 5), event: 'logout', device: 'Windows · Chrome', platform: 'web', ip: '198.51.100.7'),
  ]);

  @override
  Future<String> messagePrivately(String customerId) => messageCustomer(customerId);
}

/// Trích dẫn tin gốc như máy chủ Connect thật: ảnh đã chọn (không chọn thì ảnh đầu, không có ảnh thì tệp đầu), vị trí trong các tệp
/// cùng loại, chữ thật + chữ thay thế "[Ảnh 2/3]" cho app cũ khi tin gốc không có chữ.
ConnectReplyRef mockConnectReplyRef(ConnectMessage r, String? attachmentId) {
  if (r.isDeleted) return ConnectReplyRef(id: r.id, senderId: r.senderId, excerpt: '', isDeleted: true, text: '');
  final files = r.attachments;
  final picked = attachmentId != null
      ? files.where((f) => f.id == attachmentId).firstOrNull
      : (files.where((f) => f.isImage).firstOrNull ?? files.firstOrNull);
  if (picked == null) {
    return ConnectReplyRef(id: r.id, senderId: r.senderId, excerpt: r.body.isNotEmpty || files.isEmpty ? r.body : '[Tệp đính kèm]', hasAttachments: files.isNotEmpty, text: r.body);
  }
  final same = files.where((f) => f.isImage == picked.isImage).toList();
  final index = same.indexOf(picked);
  final fallback = picked.isImage ? (same.length > 1 ? '[Ảnh ${index + 1}/${same.length}]' : '[Ảnh]') : '[Tệp] ${picked.fileName}';
  return ConnectReplyRef(
    id: r.id,
    senderId: r.senderId,
    excerpt: r.body.isNotEmpty ? r.body : fallback,
    hasAttachments: true,
    text: r.body,
    attachment: picked,
    attachmentIndex: index,
    attachmentCount: same.length,
  );
}
