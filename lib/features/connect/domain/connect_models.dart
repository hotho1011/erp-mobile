/// Mô hình dữ liệu kênh khách hàng SVN Connect (không phụ thuộc ERP/CRM).
///
/// Quy ước an toàn: DTO phía KHÁCH ([ConnectConversation], [ConnectMessage], [ConnectParticipant]) KHÔNG có
/// số điện thoại của người khác, không có ghi chú nội bộ, không có thông tin phân công. Các trường đó chỉ nằm ở
/// DTO phía nhân viên ([ConnectInboxItem], [ConnectInternalNote]).
///
/// Mô hình phiên (một người có thể là khách của NHIỀU doanh nghiệp):
/// - [CustomerIdentity] = thẻ DANH TÍNH (đăng nhập một lần bằng SĐT + OTP): chỉ để liệt kê doanh nghiệp và đổi thẻ.
/// - [CustomerSession] = thẻ THEO DOANH NGHIỆP (workspace): dùng cho mọi API chat của doanh nghiệp đó.
library;

// ---------------------------------------------------------------- Đăng nhập khách

/// Kênh xác minh số điện thoại: chỉ Zalo (OA chung của SVN). KHÔNG có kênh email.
enum ConnectOtpChannel { zalo }

class ConnectTenant {
  const ConnectTenant({required this.code, required this.name, this.logoUrl});

  final String code;
  final String name;
  final String? logoUrl;
}

/// Xem trước lời mời (mở link mời): doanh nghiệp + tên nhân viên đã nhập sẵn (điền sẵn cho khách).
class ConnectInvitePreview {
  const ConnectInvitePreview({required this.tenant, this.inviteeName, this.phone, this.captchaRequired = false, this.inviterName, this.inviterTitle});
  final ConnectTenant tenant;

  /// Nhân viên tạo lời mời và đơn vị/chức danh (máy chủ trả thì hiện "Hồ Thọ · Phòng Kinh doanh"; không có thì ẩn dòng này).
  final String? inviterName;
  final String? inviterTitle;

  /// Máy chủ yêu cầu Turnstile (Super admin bật): app không giải được, nên mở link bằng trình duyệt.
  final bool captchaRequired;
  final String? inviteeName;
  final String? phone;
}

/// Kênh nhận thông báo của khách: app (push) hoặc Zalo (cần đã xác minh số). Không có email.
enum ConnectNotifyChannel { app, zalo }

/// Hồ sơ khách (cấp danh tính): số điện thoại đã xác minh qua Zalo (tuỳ chọn) và kênh nhận thông báo.
class ConnectProfile {
  const ConnectProfile({required this.displayName, this.verifiedPhones = const [], this.channels = const {ConnectNotifyChannel.app}, this.hidePreview = false});
  final String displayName;

  /// Ẩn nội dung tin trong thông báo (chỉ còn "Bạn có tin nhắn mới từ ...").
  final bool hidePreview;
  final List<String> verifiedPhones;
  final Set<ConnectNotifyChannel> channels;
  bool get verified => verifiedPhones.isNotEmpty;
}

/// Một thiết bị đang đăng nhập tài khoản khách (để xem và đăng xuất từ xa).
class ConnectDevice {
  const ConnectDevice({required this.id, required this.name, this.lastActiveAt, this.current = false});
  final String id;
  final String name;
  final DateTime? lastActiveAt;
  final bool current;
}

/// Yêu cầu "Đăng nhập bằng QR" của thiết bị MỚI: hiện [link] dạng QR + [shortCode] để thiết bị cũ quét/nhập.
class ConnectDeviceLoginRequest {
  const ConnectDeviceLoginRequest({required this.id, required this.link, required this.shortCode, required this.expiresAt, this.pollSecret = ''});
  final String id;

  /// Bí mật hỏi kết quả (chỉ thiết bị mới giữ).
  final String pollSecret;
  final String link;
  final String shortCode;
  final DateTime expiresAt;
}

enum ConnectDeviceLoginState { pending, approved, denied, expired }

class ConnectDeviceLoginStatus {
  const ConnectDeviceLoginStatus(this.state, {this.sessions = const []});
  final ConnectDeviceLoginState state;

  /// Khi được duyệt: các thẻ theo doanh nghiệp cấp cho thiết bị mới.
  final List<CustomerSession> sessions;
}

/// Thiết bị cũ xem trước yêu cầu của thiết bị mới trước khi duyệt.
class ConnectDeviceLoginPreview {
  const ConnectDeviceLoginPreview({required this.deviceName, required this.requestedAt, this.maskedAddress = ''});
  final String deviceName;

  /// Địa chỉ mạng đã che (ví dụ 203.0.113.x).
  final String maskedAddress;
  final DateTime requestedAt;
}

/// Tuỳ chọn đăng nhập (cấu hình nền tảng).
class ConnectLoginOptions {
  const ConnectLoginOptions({this.phoneVerificationAvailable = false});

  /// OA Zalo của SVN đã cấu hình: cho phép xác minh số điện thoại bằng OTP Zalo (tuỳ chọn). Chưa cấu hình thì ẩn mục này.
  final bool phoneVerificationAvailable;
}

class ConnectOtpChallenge {
  const ConnectOtpChallenge({
    required this.id,
    required this.channel,
    required this.maskedTarget,
    this.resendAfter = const Duration(seconds: 45),
    this.expiresIn = const Duration(minutes: 5),
  });

  final String id;
  final ConnectOtpChannel channel;

  /// Đích đã che (ví dụ `09******21`), hiển thị cho khách xác nhận.
  final String maskedTarget;
  final Duration resendAfter;
  final Duration expiresIn;
}

/// Một doanh nghiệp mà khách đang làm việc cùng (hiện trong danh sách chuyển doanh nghiệp).
class ConnectWorkspace {
  const ConnectWorkspace({required this.tenantCode, required this.tenantName, this.logoUrl, this.unreadCount = 0});

  final String tenantCode;
  final String tenantName;
  final String? logoUrl;
  final int unreadCount;

  ConnectWorkspace copyWith({int? unreadCount}) =>
      ConnectWorkspace(tenantCode: tenantCode, tenantName: tenantName, logoUrl: logoUrl, unreadCount: unreadCount ?? this.unreadCount);

  Map<String, dynamic> toJson() => {'tenantCode': tenantCode, 'tenantName': tenantName, if (logoUrl != null) 'logoUrl': logoUrl, 'unreadCount': unreadCount};

  static ConnectWorkspace? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final code = raw['tenantCode']?.toString() ?? '';
    if (code.isEmpty) return null;
    return ConnectWorkspace(
      tenantCode: code,
      tenantName: raw['tenantName']?.toString() ?? code,
      logoUrl: raw['logoUrl']?.toString(),
      unreadCount: raw['unreadCount'] is num ? (raw['unreadCount'] as num).toInt() : 0,
    );
  }
}

/// Thẻ DANH TÍNH (CHỈ khi khách đã xác minh số điện thoại bằng OTP Zalo — tuỳ chọn). Không dùng được cho API chat; chỉ liệt kê/tham gia/mở doanh nghiệp.
class CustomerIdentity {
  const CustomerIdentity({
    required this.identityId,
    required this.displayName,
    required this.accessToken,
    this.refreshToken,
    this.expiresAt,
    this.workspaces = const [],
  });

  final String identityId;
  final String displayName;
  final String accessToken;
  final String? refreshToken;
  final DateTime? expiresAt;
  final List<ConnectWorkspace> workspaces;

  CustomerIdentity copyWith({String? accessToken, String? refreshToken, DateTime? expiresAt, List<ConnectWorkspace>? workspaces}) =>
      CustomerIdentity(
        identityId: identityId,
        displayName: displayName,
        accessToken: accessToken ?? this.accessToken,
        refreshToken: refreshToken ?? this.refreshToken,
        expiresAt: expiresAt ?? this.expiresAt,
        workspaces: workspaces ?? this.workspaces,
      );

  Map<String, dynamic> toJson() => {
    'identityId': identityId,
    'displayName': displayName,
    'accessToken': accessToken,
    if (refreshToken != null) 'refreshToken': refreshToken,
    if (expiresAt != null) 'expiresAt': expiresAt!.toIso8601String(),
    'workspaces': [for (final w in workspaces) w.toJson()],
  };

  static CustomerIdentity? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['identityId']?.toString() ?? '';
    final token = raw['accessToken']?.toString() ?? '';
    if (id.isEmpty || token.isEmpty) return null;
    final ws = raw['workspaces'];
    return CustomerIdentity(
      identityId: id,
      displayName: raw['displayName']?.toString() ?? '',
      accessToken: token,
      refreshToken: raw['refreshToken']?.toString(),
      expiresAt: DateTime.tryParse(raw['expiresAt']?.toString() ?? ''),
      workspaces: ws is List ? [for (final w in ws) ?ConnectWorkspace.tryParse(w)] : const [],
    );
  }
}

/// Thẻ THEO DOANH NGHIỆP (workspace): dùng cho mọi API chat của doanh nghiệp [tenantCode].
class CustomerSession {
  const CustomerSession({
    required this.accountId,
    required this.displayName,
    required this.tenantCode,
    required this.tenantName,
    required this.accessToken,
    this.refreshToken,
    this.expiresAt,
    this.verified = false,
    this.logoUrl,
    this.joinedConversationId,
  });

  /// Mã người tham gia của khách TRONG doanh nghiệp này.
  final String accountId;
  final String displayName;
  final String tenantCode;
  final String tenantName;
  final String accessToken;
  final String? refreshToken;
  final DateTime? expiresAt;

  /// Đã xác minh số điện thoại (OTP Zalo). `false` = khách vãng lai (vào bằng link/QR, không OTP); app KHÔNG hiện nhãn "chưa xác minh".
  final bool verified;
  final String? logoUrl;

  /// Hội thoại vừa được mở sẵn khi bắt đầu bằng lời mời (không lưu): app mở thẳng hội thoại này.
  final String? joinedConversationId;

  CustomerSession copyWith({String? accessToken, String? refreshToken, DateTime? expiresAt, String? displayName, bool? verified}) => CustomerSession(
    accountId: accountId,
    displayName: displayName ?? this.displayName,
    tenantCode: tenantCode,
    tenantName: tenantName,
    accessToken: accessToken ?? this.accessToken,
    refreshToken: refreshToken ?? this.refreshToken,
    expiresAt: expiresAt ?? this.expiresAt,
    verified: verified ?? this.verified,
    logoUrl: logoUrl,
  );

  bool get isExpired => expiresAt != null && DateTime.now().isAfter(expiresAt!);

  Map<String, dynamic> toJson() => {
    'accountId': accountId,
    'displayName': displayName,
    'tenantCode': tenantCode,
    'tenantName': tenantName,
    'accessToken': accessToken,
    if (refreshToken != null) 'refreshToken': refreshToken,
    if (expiresAt != null) 'expiresAt': expiresAt!.toIso8601String(),
    'verified': verified,
    if (logoUrl != null) 'logoUrl': logoUrl,
  };

  static CustomerSession? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['accountId']?.toString() ?? '';
    final token = raw['accessToken']?.toString() ?? '';
    if (id.isEmpty || token.isEmpty) return null;
    return CustomerSession(
      accountId: id,
      displayName: raw['displayName']?.toString() ?? '',
      tenantCode: raw['tenantCode']?.toString() ?? '',
      tenantName: raw['tenantName']?.toString() ?? '',
      accessToken: token,
      refreshToken: raw['refreshToken']?.toString(),
      expiresAt: DateTime.tryParse(raw['expiresAt']?.toString() ?? ''),
      verified: raw['verified'] == true,
      logoUrl: raw['logoUrl']?.toString(),
    );
  }
}

/// Mã lỗi đăng nhập khách. Cố ý CHUNG để chống dò (không phân biệt "số chưa đăng ký" với "mã sai").
enum ConnectAuthError { network, invalidRequest, rateLimited, otpRejected, notAvailable, deviceBound }

class ConnectAuthException implements Exception {
  const ConnectAuthException(this.error, {this.retryAfter});
  final ConnectAuthError error;
  final Duration? retryAfter;

  @override
  String toString() => 'ConnectAuthException($error)';
}

// ---------------------------------------------------------------- Chat

enum ConnectConversationKind { direct, group }

/// Vai trò trong nhóm (như chat nội bộ): trưởng nhóm / phó nhóm / thành viên.
enum ConnectRole { owner, deputy, member }

class ConnectParticipant {
  const ConnectParticipant({required this.id, required this.displayName, this.isStaff = false, this.role = ConnectRole.member, this.online = false});

  /// Đang hoạt động (máy chủ gửi `online`; chỉ dùng hiện chấm xanh / "đang hoạt động" của nhân viên ở phía khách).
  final bool online;

  final String id;

  /// Chỉ TÊN HIỂN THỊ. Khách không bao giờ nhận số điện thoại/email của người khác.
  final String displayName;
  final bool isStaff;
  final ConnectRole role;
}

class ConnectAttachment {
  const ConnectAttachment({
    required this.id,
    required this.fileName,
    required this.contentType,
    this.sizeBytes = 0,
    this.isImage = false,
  });

  final String id;
  final String fileName;
  final String contentType;
  final int sizeBytes;
  final bool isImage;
}

class ConnectReplyRef {
  const ConnectReplyRef({required this.id, required this.senderId, required this.excerpt, this.isDeleted = false, this.hasAttachments = false});
  final String id;
  final String senderId;
  final String excerpt;
  final bool isDeleted;
  final bool hasAttachments;
}

class ConnectLocation {
  const ConnectLocation({required this.lat, required this.lng, this.label, this.accuracy});
  final double lat;
  final double lng;
  final String? label;
  final double? accuracy;
}

class ConnectMessage {
  const ConnectMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.body,
    required this.createdAt,
    this.updatedAt,
    this.attachments = const [],
    this.isSystem = false,
    this.clientId,
    this.replyTo,
    this.mentions = const [],
    this.reactions = const {},
    this.sticker,
    this.location,
    this.isEdited = false,
    this.isDeleted = false,
    this.call,
  });

  /// Thẻ cuộc gọi (tin `kind: call` máy chủ ghi khi cuộc gọi khách ↔ nhân viên kết thúc): `callId`, `media`, `durationSeconds`...
  final Map<String, dynamic>? call;

  final String id;
  final String conversationId;
  final String senderId;
  final String body;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final List<ConnectAttachment> attachments;
  final bool isSystem;
  final String? clientId;
  final ConnectReplyRef? replyTo;
  final List<String> mentions;

  /// reaction -> danh sách mã người tham gia đã chọn.
  final Map<String, List<String>> reactions;
  final String? sticker;
  final ConnectLocation? location;
  final bool isEdited;
  final bool isDeleted;

  ConnectMessage copyWith({
    String? body,
    DateTime? updatedAt,
    Map<String, List<String>>? reactions,
    bool? isEdited,
    bool? isDeleted,
    List<ConnectAttachment>? attachments,
  }) => ConnectMessage(
    id: id,
    conversationId: conversationId,
    senderId: senderId,
    body: body ?? this.body,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    attachments: attachments ?? this.attachments,
    isSystem: isSystem,
    clientId: clientId,
    replyTo: replyTo,
    mentions: mentions,
    reactions: reactions ?? this.reactions,
    sticker: sticker,
    location: location,
    isEdited: isEdited ?? this.isEdited,
    isDeleted: isDeleted ?? this.isDeleted,
    call: call,
  );
}

/// Mốc đã đọc / đã nhận của một thành viên (để vẽ "Đã nhận / Đã xem").
class ConnectReadMarker {
  const ConnectReadMarker({required this.participantId, this.lastReadAt, this.lastDeliveredAt});
  final String participantId;
  final DateTime? lastReadAt;
  final DateTime? lastDeliveredAt;
}

class ConnectPinned {
  const ConnectPinned({required this.message, required this.pinnedBy, required this.pinnedAt});
  final ConnectMessage message;
  final String pinnedBy;
  final DateTime pinnedAt;
}

class ConnectMessagePage {
  const ConnectMessagePage({
    required this.messages,
    required this.participants,
    this.readMarkers = const [],
    this.pins = const [],
    this.hasMore = false,
  });

  /// Cũ -> mới.
  final List<ConnectMessage> messages;
  final List<ConnectParticipant> participants;
  final List<ConnectReadMarker> readMarkers;
  final List<ConnectPinned> pins;
  final bool hasMore;
}

class ConnectSearchPage {
  const ConnectSearchPage({required this.messages, this.hasMore = false});
  final List<ConnectMessage> messages;
  final bool hasMore;
}

/// Hội thoại nhìn từ phía KHÁCH.
class ConnectConversation {
  const ConnectConversation({
    required this.id,
    required this.kind,
    required this.title,
    required this.participants,
    this.lastMessage,
    this.lastMessageAt,
    this.unreadCount = 0,
    this.canLeave = false,
    this.pinned = false,
    this.muted = false,
    this.markedUnread = false,
    this.myRole = ConnectRole.member,
  });

  final String id;
  final ConnectConversationKind kind;
  final String title;
  final List<ConnectParticipant> participants;
  final ConnectMessage? lastMessage;
  final DateTime? lastMessageAt;
  final int unreadCount;

  /// Nhóm: khách được rời nhóm.
  final bool canLeave;
  final bool pinned;
  final bool muted;
  final bool markedUnread;
  final ConnectRole myRole;

  bool get isGroup => kind == ConnectConversationKind.group;

  ConnectConversation copyWith({
    String? title,
    List<ConnectParticipant>? participants,
    int? unreadCount,
    ConnectMessage? lastMessage,
    DateTime? lastMessageAt,
    bool? pinned,
    bool? muted,
    bool? markedUnread,
  }) => ConnectConversation(
    id: id,
    kind: kind,
    title: title ?? this.title,
    participants: participants ?? this.participants,
    lastMessage: lastMessage ?? this.lastMessage,
    lastMessageAt: lastMessageAt ?? this.lastMessageAt,
    unreadCount: unreadCount ?? this.unreadCount,
    canLeave: canLeave,
    pinned: pinned ?? this.pinned,
    muted: muted ?? this.muted,
    markedUnread: markedUnread ?? this.markedUnread,
    myRole: myRole,
  );
}

/// Thông tin nhóm cho màn quản lý nhóm.
class ConnectGroupInfo {
  const ConnectGroupInfo({required this.id, required this.title, required this.members, required this.myRole, this.inviteLink});
  final String id;
  final String title;
  final List<ConnectParticipant> members;
  final ConnectRole myRole;
  final String? inviteLink;

  bool get canManage => myRole == ConnectRole.owner || myRole == ConnectRole.deputy;
}

class ConnectReminder {
  const ConnectReminder({required this.id, required this.conversationId, required this.title, required this.remindAt, this.messageId});
  final String id;
  final String conversationId;
  final String title;
  final DateTime remindAt;
  final String? messageId;
}

enum ConnectEventKind { message, read, typing, conversation }

class ConnectEvent {
  const ConnectEvent(this.kind, {required this.conversationId, this.messageId, this.participantId, this.typing = false, this.tenantCode});
  final ConnectEventKind kind;
  final String conversationId;
  final String? messageId;
  final String? participantId;
  final bool typing;

  /// Doanh nghiệp phát sinh sự kiện (lọc theo doanh nghiệp đang mở, không lẫn).
  final String? tenantCode;
}

class ConnectNotification {
  const ConnectNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.createdAt,
    this.conversationId,
    this.read = false,
  });

  final String id;
  final String title;
  final String body;
  final DateTime createdAt;
  final String? conversationId;
  final bool read;
}

// ---------------------------------------------------------------- Customer Inbox (nhân viên)

enum ConnectInboxStatus { open, pending, resolved }

class ConnectCustomerInfo {
  const ConnectCustomerInfo({
    required this.id,
    required this.displayName,
    this.phone,
    this.joinedAt,
    this.groupTitles = const [],
    this.verified = false,
    this.pending = false,
    this.reach = const ConnectReach(),
    this.shareLevel = ConnectShareLevel.private,
    this.ownerName,
    this.canShare = false,
  });

  final String id;
  final String displayName;
  final String? phone;
  final DateTime? joinedAt;
  final List<String> groupTitles;
  final bool verified;
  final bool pending;
  final ConnectReach reach;
  final ConnectShareLevel shareLevel;
  final String? ownerName;
  final bool canShare;
}

/// Hội thoại nhìn từ phía NHÂN VIÊN (có trạng thái, người phụ trách, nhãn).
class ConnectInboxItem {
  const ConnectInboxItem({
    required this.conversation,
    required this.status,
    this.assigneeId,
    this.assigneeName,
    this.labels = const [],
    this.customer,
  });

  final ConnectConversation conversation;
  final ConnectInboxStatus status;
  final String? assigneeId;
  final String? assigneeName;
  final List<String> labels;

  /// Chat 1-1: khách đối diện; nhóm: null.
  final ConnectCustomerInfo? customer;

  ConnectInboxItem copyWith({
    ConnectConversation? conversation,
    ConnectInboxStatus? status,
    String? assigneeId,
    String? assigneeName,
    bool clearAssignee = false,
    List<String>? labels,
  }) => ConnectInboxItem(
    conversation: conversation ?? this.conversation,
    status: status ?? this.status,
    assigneeId: clearAssignee ? null : (assigneeId ?? this.assigneeId),
    assigneeName: clearAssignee ? null : (assigneeName ?? this.assigneeName),
    labels: labels ?? this.labels,
    customer: customer,
  );
}

class ConnectInternalNote {
  const ConnectInternalNote({required this.id, required this.authorName, required this.body, required this.createdAt});
  final String id;
  final String authorName;
  final String body;
  final DateTime createdAt;
}

class ConnectStaffMember {
  const ConnectStaffMember({required this.id, required this.name});
  final String id;
  final String name;
}

/// Bộ lọc danh sách Customer Inbox.
class ConnectInboxFilter {
  const ConnectInboxFilter({this.status, this.onlyMine = false, this.onlyUnassigned = false, this.label, this.query = ''});
  final ConnectInboxStatus? status;
  final bool onlyMine;

  /// "Chờ nhận": hội thoại chưa có người phụ trách (máy chủ `assignee=unassigned`).
  final bool onlyUnassigned;
  final String? label;
  final String query;
}

// ---------------------------------------------------------------- Mời khách (nhân viên)

/// Lời mời khách do nhân viên tạo: link cá nhân (dùng một lần, gắn thiết bị đầu tiên) + dữ liệu để vẽ QR.
class ConnectInvite {
  const ConnectInvite({required this.id, required this.link, required this.inviteeName, this.phone, this.expiresAt});
  final String id;
  final String link;
  final String inviteeName;
  final String? phone;
  final DateTime? expiresAt;
}

/// Link/QR chung của doanh nghiệp (tenant bật): mỗi người quét tạo một hội thoại mới vào hộp thư chung.
class ConnectOrgInvite {
  const ConnectOrgInvite({required this.enabled, this.link});
  final bool enabled;
  final String? link;
}

// ---------------------------------------------------------------- Khả năng của nguồn chat

/// Chức năng nguồn chat hỗ trợ (bản API thật bật theo hợp đồng backend; mock bật hết). Giao diện ẩn chức năng backend chưa có thay vì để lỗi.
class ConnectChatCapabilities {
  const ConnectChatCapabilities({
    this.reminders = true,
    this.stickers = true,
    this.location = true,
    this.groupManage = true,
    this.groupInviteLink = true,
    this.groupMembers = true,
    this.searchConversations = true,
    this.calls = false,
  });
  final bool reminders;
  final bool stickers;
  final bool location;

  /// Đổi tên / thêm / bớt / vai trò nhóm.
  final bool groupManage;
  final bool groupInviteLink;

  /// Thêm/bớt thành viên nhóm (chỉ nhân viên: khách không tự thêm người).
  final bool groupMembers;
  final bool searchConversations;

  /// Gọi thoại/video với khách (LiveKit).
  final bool calls;
}

// ---------------------------------------------------------------- Khách (phía nhân viên): liên lạc, phạm vi

/// Mức chia sẻ NỘI BỘ của khách. CHỈ phía nhân viên; tuyệt đối không có trong màn/DTO khách.
enum ConnectShareLevel { private, unit, company }

/// Cấu hình Connect của công ty (`GET|PUT settings`, chỉ quản trị đổi): mặc định đã chạy được, đây là tuỳ chọn nâng cao.
class ConnectCompanySettings {
  const ConnectCompanySettings({
    this.defaultShareLevel = ConnectShareLevel.private,
    this.ownersMayChangeShare = true,
    this.allowGroupDm = false,
    this.notifyOwnerOnDm = true,
    this.customerPushPreview = true,
    this.zaloNoticeDailyMax = 0,
  });

  final ConnectShareLevel defaultShareLevel;
  final bool ownersMayChangeShare;
  final bool allowGroupDm;
  final bool notifyOwnerOnDm;
  final bool customerPushPreview;

  /// Hạn mức tin Zalo "có tin mới" mỗi ngày (chỉ đọc ở mobile; chỉnh ở web/Super admin).
  final int zaloNoticeDailyMax;

  factory ConnectCompanySettings.fromJson(Map<String, dynamic> j) => ConnectCompanySettings(
    defaultShareLevel: switch (j['defaultShareLevel']) {
      'unit' => ConnectShareLevel.unit,
      'company' => ConnectShareLevel.company,
      _ => ConnectShareLevel.private,
    },
    ownersMayChangeShare: j['ownersMayChangeShare'] != false,
    allowGroupDm: j['allowGroupDm'] == true,
    notifyOwnerOnDm: j['notifyOwnerOnDm'] != false,
    customerPushPreview: j['customerPushPreview'] != false,
    zaloNoticeDailyMax: j['zaloNoticeDailyMax'] is num ? (j['zaloNoticeDailyMax'] as num).toInt() : 0,
  );

  ConnectCompanySettings copyWith({ConnectShareLevel? defaultShareLevel, bool? ownersMayChangeShare, bool? allowGroupDm, bool? notifyOwnerOnDm, bool? customerPushPreview}) => ConnectCompanySettings(
    defaultShareLevel: defaultShareLevel ?? this.defaultShareLevel,
    ownersMayChangeShare: ownersMayChangeShare ?? this.ownersMayChangeShare,
    allowGroupDm: allowGroupDm ?? this.allowGroupDm,
    notifyOwnerOnDm: notifyOwnerOnDm ?? this.notifyOwnerOnDm,
    customerPushPreview: customerPushPreview ?? this.customerPushPreview,
    zaloNoticeDailyMax: zaloNoticeDailyMax,
  );
}

/// Khả năng liên lạc: tin có tới được khách khi khách không mở app/trang hay không.
class ConnectReach {
  const ConnectReach({this.app = false, this.browser = false, this.zalo = false, this.joined = false, this.lastSeenAt});
  final bool app;
  final bool browser;
  final bool zalo;

  /// Khách đã mở link ít nhất một lần.
  final bool joined;
  final DateTime? lastSeenAt;

  /// Có ít nhất một kênh báo tin mới.
  bool get canNotify => app || browser || zalo;
}

/// Khách trong danh bạ của nhân viên.
class ConnectDirectoryCustomer {
  const ConnectDirectoryCustomer({
    required this.id,
    required this.displayName,
    this.phone,
    this.verified = false,
    this.pending = false,
    this.blocked = false,
    this.reach = const ConnectReach(),
    this.shareLevel = ConnectShareLevel.private,
    this.ownerUserId,
    this.ownerName,
    this.canShare = false,
    this.conversationId,
  });
  final String id;
  final String displayName;
  final String? phone;
  final bool verified;

  /// Nhân viên tạo trước, khách chưa mở link ("chờ tham gia").
  final bool pending;
  final bool blocked;
  final ConnectReach reach;
  final ConnectShareLevel shareLevel;
  final String? ownerUserId;
  final String? ownerName;

  /// Người xem có quyền chỉnh/giao khách này.
  final bool canShare;
  final String? conversationId;
}

/// Kết quả "Tạo khách trước": hội thoại + link/QR cá nhân (mã chỉ trả một lần).
class ConnectCreatedCustomer {
  const ConnectCreatedCustomer({required this.customer, required this.conversationId, required this.link});
  final ConnectDirectoryCustomer customer;
  final String conversationId;
  final String link;
}
