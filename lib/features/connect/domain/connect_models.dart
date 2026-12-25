/// Mô hình dữ liệu kênh khách hàng ERP Connect (không phụ thuộc ERP/CRM).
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
  const ConnectInvitePreview({
    required this.tenant,
    this.inviteeName,
    this.phone,
    this.phoneMasked,
    this.captchaRequired = false,
    this.inviterName,
    this.inviterTitle,
    this.isGroup = false,
    this.label,
    this.expiresAt,
    this.maxUses,
    this.shortCode,
    this.crmCustomerLabel,
  });
  final ConnectTenant tenant;

  /// Lời mời vào NHÓM (`invitation.kind == 'group'`): màn 1 nói "mời bạn tham gia nhóm <[label]>".
  final bool isGroup;
  final String? label;

  /// Hạn và số lượt tối đa của lời mời (màn 1 "hết hạn sau 7 ngày, dùng 1 lần"); null = không nói.
  final DateTime? expiresAt;
  final int? maxUses;

  /// Mã mời gõ tay của lời mời ("ABC-7K2Q"); null khi lời mời không có mã ngắn.
  final String? shortCode;

  /// Khách hàng CRM gắn sẵn ("KH0123 – Cty Minh Phát").
  final String? crmCustomerLabel;

  /// Nhân viên tạo lời mời và đơn vị/chức danh (máy chủ trả thì hiện "Hồ Thọ · Phòng Kinh doanh"; không có thì ẩn dòng này).
  final String? inviterName;
  final String? inviterTitle;

  /// Máy chủ yêu cầu Turnstile (Super admin bật): app không giải được, nên mở link bằng trình duyệt.
  final bool captchaRequired;
  final String? inviteeName;
  final String? phone;

  /// Lời mời cá nhân gắn sẵn số (dạng che, `invitation.phoneMasked`): bước "Xác nhận số điện thoại" điền sẵn, khách không đổi được.
  final String? phoneMasked;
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
    this.viaAccount = false,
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

  /// Thẻ sinh từ PHIÊN TÀI KHOẢN (`account/companies/:mã/token`, đăng ký, liên kết, nhận tài khoản): là con của phiên tài khoản, hết hạn thì
  /// đổi lại từ tài khoản; đăng xuất tài khoản thì bỏ theo. `false` = khách vào nhanh bằng link (thẻ riêng của doanh nghiệp).
  final bool viaAccount;

  CustomerSession copyWith({String? accessToken, String? refreshToken, DateTime? expiresAt, String? displayName, bool? verified, bool? viaAccount, String? tenantCode, String? joinedConversationId}) => CustomerSession(
    accountId: accountId,
    displayName: displayName ?? this.displayName,
    tenantCode: tenantCode ?? this.tenantCode,
    tenantName: tenantName,
    accessToken: accessToken ?? this.accessToken,
    refreshToken: refreshToken ?? this.refreshToken,
    expiresAt: expiresAt ?? this.expiresAt,
    verified: verified ?? this.verified,
    logoUrl: logoUrl,
    joinedConversationId: joinedConversationId,
    viaAccount: viaAccount ?? this.viaAccount,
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
    if (viaAccount) 'viaAccount': true,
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
      viaAccount: raw['viaAccount'] == true,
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
  const ConnectReplyRef({
    required this.id,
    required this.senderId,
    required this.excerpt,
    this.isDeleted = false,
    this.hasAttachments = false,
    this.text,
    this.attachment,
    this.attachmentIndex,
    this.attachmentCount,
  });
  final String id;
  final String senderId;
  final String excerpt;
  final bool isDeleted;
  final bool hasAttachments;

  /// Chữ thật của tin gốc (rỗng khi chỉ có tệp); null ở máy chủ cũ.
  final String? text;

  /// Ảnh/tệp được trả lời (ảnh đã chọn trong album, không chọn thì ảnh đầu); null ở máy chủ cũ / tin gốc đã thu hồi.
  final ConnectAttachment? attachment;

  /// Vị trí (từ 0) và số tệp cùng loại trong tin gốc: "Ảnh 3/6".
  final int? attachmentIndex;
  final int? attachmentCount;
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
    this.expiresAt,
    this.autoDeleted = false,
    this.moderated = false,
    this.saved = false,
    this.senderName,
    this.systemEvent,
    this.erpCard,
  });

  /// Hạn tự xoá của tin (khách bật "Tự xoá tin nhắn sau…" lúc gửi); null = không tự xoá.
  final DateTime? expiresAt;

  /// Tin đã quá hạn tự xoá: phía nhân viên còn dòng "Tin đã tự xoá" (không nội dung/tệp), phía khách bị ẩn hẳn.
  final bool autoDeleted;

  /// Tin bị quản trị gỡ (kiểm duyệt, `moderated: true` kèm `isDeleted`): mọi phía thấy "Tin nhắn đã bị gỡ".
  final bool moderated;

  /// Người xem đã lưu tin này ("⭐ Lưu tin nhắn", máy chủ trả `saved: true`).
  final bool saved;

  /// Tên người gửi như người xem thấy (tin đã lưu / kết quả tìm); null ở trang tin thường.
  final String? senderName;

  /// `systemEvent` của tin hệ thống (vd. `{type: 'group.event', eventId}` = thẻ sự kiện nhóm, thẻ cuộc họp `connect.meeting`:
  /// mời / nhắc giờ / huỷ / biên bản, `{type: 'group.archived', orderId}`).
  final Map<String, dynamic>? systemEvent;

  /// Thẻ nghiệp vụ ERP (tin `kind: erp_card`, `ConnectMessageView.erpCard`): JSON thô của `ConnectErpCard`, đọc bằng `ConnectErpCardData.tryParse`.
  final Map<String, dynamic>? erpCard;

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
    bool? saved,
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
    expiresAt: expiresAt,
    autoDeleted: autoDeleted,
    moderated: moderated,
    saved: saved ?? this.saved,
    senderName: senderName,
    systemEvent: systemEvent,
    erpCard: erpCard,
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
    this.conversation,
  });

  /// Cũ -> mới.
  final List<ConnectMessage> messages;
  final List<ConnectParticipant> participants;
  final List<ConnectReadMarker> readMarkers;
  final List<ConnectPinned> pins;
  final bool hasMore;

  /// Hội thoại kèm trang (giải tán, thiết lập nhóm, vai trò của mình, tên gợi nhớ); null ở nguồn cũ.
  final ConnectConversation? conversation;

  /// Bỏ tin đã tự xoá (phía khách: tin quá hạn ẩn hẳn, kể cả ở danh sách ghim).
  ConnectMessagePage withoutAutoDeleted() => ConnectMessagePage(
    messages: [for (final m in messages) if (!m.autoDeleted) m],
    participants: participants,
    readMarkers: readMarkers,
    pins: [for (final p in pins) if (!p.message.autoDeleted) p],
    hasMore: hasMore,
    conversation: conversation,
  );
}

class ConnectSearchPage {
  const ConnectSearchPage({required this.messages, this.hasMore = false});
  final List<ConnectMessage> messages;
  final bool hasMore;
}

/// Thiết lập quản lý nhóm (như chat nội bộ `ChatGroupSettings`): mặc định cho phép hết, không duyệt.
class ConnectGroupSettings {
  const ConnectGroupSettings({this.membersEditInfo = true, this.membersPin = true, this.membersPost = true, this.joinApproval = false});

  /// Thành viên đổi tên, ảnh nhóm.
  final bool membersEditInfo;

  /// Thành viên ghim tin, tạo ghi chú, bình chọn.
  final bool membersPin;

  /// Thành viên gửi tin (tắt = chỉ trưởng/phó nhóm gửi).
  final bool membersPost;

  /// Người mới (thêm bởi thành viên thường / vào bằng link) phải được trưởng/phó nhóm duyệt.
  final bool joinApproval;

  factory ConnectGroupSettings.fromJson(Object? raw) {
    if (raw is! Map) return const ConnectGroupSettings();
    bool pick(String k, bool fallback) => raw[k] is bool ? raw[k] as bool : fallback;
    return ConnectGroupSettings(
      membersEditInfo: pick('membersEditInfo', true),
      membersPin: pick('membersPin', true),
      membersPost: pick('membersPost', true),
      joinApproval: pick('joinApproval', false),
    );
  }

  ConnectGroupSettings copyWith({bool? membersEditInfo, bool? membersPin, bool? membersPost, bool? joinApproval}) => ConnectGroupSettings(
    membersEditInfo: membersEditInfo ?? this.membersEditInfo,
    membersPin: membersPin ?? this.membersPin,
    membersPost: membersPost ?? this.membersPost,
    joinApproval: joinApproval ?? this.joinApproval,
  );
}

/// Quyền trong nhóm theo vai trò + thiết lập (như `chat_group_logic.dart` của chat nội bộ).
bool connectIsGroupAdmin(ConnectRole role) => role == ConnectRole.owner || role == ConnectRole.deputy;
bool connectMayEditInfo(ConnectRole role, ConnectGroupSettings s) => connectIsGroupAdmin(role) || s.membersEditInfo;
bool connectMayPin(ConnectRole role, ConnectGroupSettings s) => connectIsGroupAdmin(role) || s.membersPin;
bool connectMayPost(ConnectRole role, ConnectGroupSettings s) => connectIsGroupAdmin(role) || s.membersPost;

/// Hội thoại nhìn từ phía KHÁCH.
class ConnectConversation {
  const ConnectConversation({
    required this.id,
    required this.kind,
    required this.title,
    required this.participants,
    this.lastMessage,
    this.lastMessageAt,
    this.createdAt,
    this.unreadCount = 0,
    this.canLeave = false,
    this.pinned = false,
    this.muted = false,
    this.markedUnread = false,
    this.myRole = ConnectRole.member,
    this.mutedUntil,
    this.pinnedAt,
    this.alias,
    this.dissolvedAt,
    this.avatarVersion,
    this.groupSettings = const ConnectGroupSettings(),
    this.isMainChannel = false,
  });

  final String id;
  final ConnectConversationKind kind;
  final String title;
  final List<ConnectParticipant> participants;
  final ConnectMessage? lastMessage;
  final DateTime? lastMessageAt;

  /// Lúc tạo hội thoại (lúc nhân viên mời khách). Dùng làm mốc xếp "mới nhất" khi chưa có tin, vd khách chưa mở link mời.
  final DateTime? createdAt;
  final int unreadCount;

  /// Nhóm: khách được rời nhóm.
  final bool canLeave;
  final bool pinned;
  final bool muted;
  final bool markedUnread;
  final ConnectRole myRole;

  /// Tắt thông báo tạm thời đến lúc này; null là vô thời hạn (khi [muted]) hoặc không tắt.
  final DateTime? mutedUntil;

  /// Lúc ghim (ghim sau đứng trên); null khi không ghim hoặc máy chủ cũ.
  final DateTime? pinnedAt;

  /// 1-1: tên gợi nhớ CHỈ người xem đặt và thấy; giao diện hiện `alias ?? title`.
  final String? alias;

  /// Nhóm đã giải tán: còn xem lịch sử, không ai gửi tin được nữa.
  final DateTime? dissolvedAt;

  /// Nhóm có ảnh đại diện: phiên bản ảnh (đổi ảnh thì tăng); null là chưa có ảnh.
  final int? avatarVersion;
  final ConnectGroupSettings groupSettings;

  /// Hội thoại 1-1 CHÍNH của khách với doanh nghiệp (`ConnectConversationView.isMainChannel`, mẫu màn 3 "Kênh chính"): mang tên doanh nghiệp.
  final bool isMainChannel;

  bool get isGroup => kind == ConnectConversationKind.group;
  bool get isDissolved => dissolvedAt != null;
  bool get hasAlias => (alias ?? '').trim().isNotEmpty;

  /// Tên hiện ở danh sách, đầu khung chat, màn thông tin: tên gợi nhớ (1-1) rồi mới tới tên thật.
  String get displayTitle => !isGroup && hasAlias ? alias!.trim() : title;

  /// Đang tắt thông báo (tắt vô thời hạn, hoặc còn trong hạn [mutedUntil]).
  bool isMutedAt(DateTime now) => muted && (mutedUntil == null || mutedUntil!.isAfter(now));
  bool get isMutedNow => isMutedAt(DateTime.now());

  ConnectConversation copyWith({
    String? title,
    List<ConnectParticipant>? participants,
    int? unreadCount,
    ConnectMessage? lastMessage,
    DateTime? lastMessageAt,
    bool? pinned,
    bool? muted,
    bool? markedUnread,
    DateTime? mutedUntil,
    bool clearMutedUntil = false,
    DateTime? pinnedAt,
    String? alias,
    bool clearAlias = false,
    DateTime? dissolvedAt,
    int? avatarVersion,
    bool clearAvatar = false,
    ConnectGroupSettings? groupSettings,
    ConnectRole? myRole,
  }) => ConnectConversation(
    id: id,
    kind: kind,
    title: title ?? this.title,
    participants: participants ?? this.participants,
    lastMessage: lastMessage ?? this.lastMessage,
    lastMessageAt: lastMessageAt ?? this.lastMessageAt,
    createdAt: createdAt,
    unreadCount: unreadCount ?? this.unreadCount,
    canLeave: canLeave,
    pinned: pinned ?? this.pinned,
    muted: muted ?? this.muted,
    markedUnread: markedUnread ?? this.markedUnread,
    myRole: myRole ?? this.myRole,
    mutedUntil: clearMutedUntil ? null : (mutedUntil ?? this.mutedUntil),
    pinnedAt: pinned == false ? null : (pinnedAt ?? this.pinnedAt),
    alias: clearAlias ? null : (alias ?? this.alias),
    dissolvedAt: dissolvedAt ?? this.dissolvedAt,
    avatarVersion: clearAvatar ? null : (avatarVersion ?? this.avatarVersion),
    groupSettings: groupSettings ?? this.groupSettings,
    isMainChannel: isMainChannel,
  );
}

/// Xếp hội thoại như chat nội bộ: ghim lên đầu (ghim sau đứng trên), còn lại theo hoạt động mới nhất ([activityOf]); cùng mốc giữ thứ tự cũ.
List<T> connectSortPinnedFirst<T>(List<T> items, ConnectConversation Function(T) conversationOf, DateTime? Function(T) activityOf) {
  final indexed = [for (final (i, item) in items.indexed) (i: i, item: item)];
  int desc(DateTime? a, DateTime? b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    return b.compareTo(a);
  }

  indexed.sort((a, b) {
    final x = conversationOf(a.item);
    final y = conversationOf(b.item);
    if (x.pinned != y.pinned) return x.pinned ? -1 : 1;
    if (x.pinned) {
      final pin = desc(x.pinnedAt?.toUtc(), y.pinnedAt?.toUtc());
      if (pin != 0) return pin;
    }
    final t = desc(activityOf(a.item)?.toUtc(), activityOf(b.item)?.toUtc());
    return t != 0 ? t : a.i.compareTo(b.i);
  });
  return [for (final e in indexed) e.item];
}

/// Loại mục chia sẻ trong hội thoại (như chat nội bộ).
enum ConnectSharedKind { media, file, link }

/// Một mục đã chia sẻ: tệp (ảnh/video/tệp khác) hoặc liên kết trong nội dung tin.
class ConnectSharedItem {
  const ConnectSharedItem({required this.kind, required this.key, required this.messageId, required this.senderId, required this.createdAt, this.attachment, this.url, this.isVideo = false});
  final ConnectSharedKind kind;

  /// Duy nhất trong hội thoại: `<mã tin>:<chỉ số>`.
  final String key;
  final String messageId;
  final String senderId;
  final DateTime createdAt;
  final ConnectAttachment? attachment;
  final String? url;
  final bool isVideo;
}

class ConnectSharedPage {
  const ConnectSharedPage({this.items = const [], this.hasMore = false, this.nextBefore, this.nextAfter});
  final List<ConnectSharedItem> items;
  final bool hasMore;
  final String? nextBefore;
  final String? nextAfter;
}

/// Người xin vào nhóm đang chờ trưởng/phó nhóm duyệt (chỉ trưởng/phó nhóm thấy).
class ConnectJoinRequest {
  const ConnectJoinRequest({required this.participantId, required this.name, this.requestedAt});
  final String participantId;
  final String name;
  final DateTime? requestedAt;
}

/// Link mời vào nhóm còn hiệu lực (`GET invitations` lọc theo nhóm). Mã gốc chỉ trả một lần lúc tạo nên [link] chỉ có khi máy này
/// đã tạo/lưu link đó; tạo ở máy khác thì chỉ biết là có link ([hint] = 4 ký tự cuối) và thu hồi được.
class ConnectGroupInvite {
  const ConnectGroupInvite({required this.id, this.link, this.hint, this.expiresAt});
  final String id;
  final String? link;
  final String? hint;
  final DateTime? expiresAt;
}

/// Thông tin nhóm cho màn quản lý nhóm.
class ConnectGroupInfo {
  const ConnectGroupInfo({
    required this.id,
    required this.title,
    required this.members,
    required this.myRole,
    this.inviteLink,
    this.invite,
    this.settings = const ConnectGroupSettings(),
    this.joinRequests = const [],
    this.avatarVersion,
    this.dissolvedAt,
    this.conversation,
    this.actualOwner,
  });
  final String id;
  final String title;
  final List<ConnectParticipant> members;

  /// Vai trò HIỆU LỰC để vẽ nút: nhân viên có quyền quản lý nhóm (`connect.group.manage`) được máy chủ coi như trưởng nhóm khi
  /// đổi vai trò/nhường quyền/thiết lập (group-info `isOwner`), dù không phải trưởng nhóm thật.
  final ConnectRole myRole;

  /// Mình có đúng là TRƯỞNG NHÓM trong danh sách thành viên không (vai trò thật, không phải quyền quản lý nhóm của nhân viên);
  /// null = nguồn không phân biệt được (dùng [myRole]). Giải tán nhóm và luật "trưởng nhóm phải nhường quyền trước khi rời" theo vai trò thật.
  final bool? actualOwner;
  final String? inviteLink;

  /// Link mời đang hiệu lực (kể cả khi không biết chữ link vì tạo ở máy khác).
  final ConnectGroupInvite? invite;
  final ConnectGroupSettings settings;
  final List<ConnectJoinRequest> joinRequests;
  final int? avatarVersion;
  final DateTime? dissolvedAt;

  /// Hội thoại (tắt thông báo, ghim...) để màn thông tin vẽ nút nhanh; null ở nguồn cũ.
  final ConnectConversation? conversation;

  bool get canManage => myRole == ConnectRole.owner || myRole == ConnectRole.deputy;
  bool get isOwner => myRole == ConnectRole.owner;
  bool get isDissolved => dissolvedAt != null;

  /// Chỉ TRƯỞNG NHÓM THẬT giải tán được (máy chủ trả 403 cho người khác, kể cả nhân viên quản lý nhóm).
  bool get canDissolve => actualOwner ?? (myRole == ConnectRole.owner);

  ConnectGroupInfo copyWith({ConnectGroupSettings? settings}) => ConnectGroupInfo(
    id: id,
    title: title,
    members: members,
    myRole: myRole,
    inviteLink: inviteLink,
    invite: invite,
    settings: settings ?? this.settings,
    joinRequests: joinRequests,
    avatarVersion: avatarVersion,
    dissolvedAt: dissolvedAt,
    conversation: conversation,
    actualOwner: actualOwner,
  );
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
  const ConnectEvent(this.kind, {required this.conversationId, this.messageId, this.participantId, this.typing = false, this.tenantCode, this.actorType, this.actorName});
  final ConnectEventKind kind;
  final String conversationId;
  final String? messageId;

  /// Người gây ra sự kiện (đang nhập: `actorId` của `ConnectTypingSignal`). Null khi nhân viên gõ mà khách chưa được biết nhân viên đó.
  final String? participantId;
  final bool typing;

  /// Đang nhập: `'customer'` | `'staff'` (máy chủ cũ không gửi = khách).
  final String? actorType;

  /// Đang nhập: tên người gõ máy chủ gửi kèm (rỗng/null khi không được lộ).
  final String? actorName;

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

/// Đồng nghiệp đang cùng xem/trả lời khách (thành viên nhân viên của hội thoại 1-1 với khách).
class ConnectColleague {
  const ConnectColleague({required this.userId, required this.name});
  final String userId;
  final String name;
}

/// Một lượt "Giao trao đổi" còn hiệu lực (cho một người hoặc cả đơn vị).
class ConnectCustomerShare {
  const ConnectCustomerShare({required this.id, required this.granteeName, this.unit = false, this.note, this.expiresAt});
  final String id;
  final String granteeName;

  /// Giao cho cả đơn vị (phòng ban) thay vì một người.
  final bool unit;
  final String? note;
  final DateTime? expiresAt;
}

/// Phạm vi xem một khách (`GET customers/:id/access`, CHỈ nhân viên): người phụ trách, ai cùng xem, các lượt giao trao đổi.
class ConnectCustomerAccess {
  const ConnectCustomerAccess({
    this.shareLevel = ConnectShareLevel.private,
    this.ownerUserId,
    this.ownerName,
    this.canShare = false,
    this.colleagues = const [],
    this.shares = const [],
  });
  final ConnectShareLevel shareLevel;
  final String? ownerUserId;
  final String? ownerName;

  /// Người đang xem được đổi phụ trách / giao / bớt người.
  final bool canShare;
  final List<ConnectColleague> colleagues;
  final List<ConnectCustomerShare> shares;
}

/// Link "Cấp lại link vào" (`POST customers/:id/reentry-link`): khách ĐÃ vào mất phiên/đổi máy, link dùng 1 lần, 7 ngày, vào lại đúng tài khoản cũ.
class ConnectReentryLink {
  const ConnectReentryLink({required this.link, this.expiresAt, this.zalo = ConnectZaloSend.off});
  final String link;
  final DateTime? expiresAt;

  /// Kết quả gửi qua Zalo OA (chỉ khi yêu cầu gửi).
  final ConnectZaloSend zalo;
}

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
    this.blocked = false,
  });

  final String id;
  final String displayName;
  final String? phone;

  /// Khách đang bị chặn (`status: blocked`).
  final bool blocked;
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

/// Kết quả "Mời khách nhanh" (`POST customers/quick-invite`): khách mới / SĐT đã có nên cấp link mới / khách đã vào (chỉ mở trò chuyện).
/// `reentry`: SĐT của khách ĐÃ vào: máy chủ cấp link vào lại (dùng 1 lần, 7 ngày) đúng tài khoản cũ.
enum ConnectQuickInviteOutcome { created, relinked, existing, reentry }

/// Zalo OA tự gửi lời mời chưa: `sent` đã gửi, `off` chưa bật (OA chưa cấu hình mẫu, hoặc không có SĐT), `failed` gửi lỗi (vẫn còn link).
enum ConnectZaloSend { sent, off, failed }

class ConnectQuickInvite {
  const ConnectQuickInvite({required this.outcome, required this.conversationId, required this.title, this.item, this.link, this.zalo = ConnectZaloSend.off, this.phone, this.expiresAt, this.shortCode});

  /// Hạn của link (máy chủ theo cài đặt công ty); null = không hết hạn / máy chủ không trả.
  final DateTime? expiresAt;

  /// Mã mời gõ tay (ABC-7K2Q) mở cùng lời mời; null khi máy chủ chưa cấp.
  final String? shortCode;
  final ConnectQuickInviteOutcome outcome;
  final String conversationId;

  /// Tên hiện của khách (mời chỉ bằng SĐT thì là số, tới khi khách tự nhập tên).
  final String title;

  /// Hội thoại (phía nhân viên) để mở ngay.
  final ConnectInboxItem? item;

  /// Link cá nhân dùng 1 lần; null khi khách đã vào ([ConnectQuickInviteOutcome.existing]).
  final String? link;
  final ConnectZaloSend zalo;
  final String? phone;
}

/// QR CÔNG TY cố định (`GET company-link`, cùng link với web — in danh thiếp/website): mọi máy, mọi lần mở đều cùng một link cho tới khi
/// quản trị "Đổi mã" (`POST company-link/rotate`). `enabled=false`: không có quyền / máy chủ cũ chưa có route → ẩn mục QR công ty.
class ConnectOrgInvite {
  const ConnectOrgInvite({required this.enabled, this.link, this.shortCode, this.canRotate = false});
  final bool enabled;
  final String? link;

  /// Mã mời gõ tay (ABC-7K2Q) mở cùng lời mời; null khi máy chủ chưa cấp.
  final String? shortCode;

  /// Được "Đổi mã" (quản trị công ty).
  final bool canRotate;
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
    this.groupBoard = true,
    this.groupAvatar = true,
  });

  /// Bảng tin nhóm: ghi chú, bình chọn.
  final bool groupBoard;

  /// Đổi / gỡ ảnh đại diện nhóm.
  final bool groupAvatar;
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
    this.inviteExpirySupported = false,
    this.inviteExpiryHours,
  });

  /// Tên field "Hạn link mời" của `GET|PUT settings` (máy chủ trả field này thì mới hiện mục chọn hạn).
  static const String inviteExpiryField = 'inviteExpiryHours';

  /// Các lựa chọn "Hạn link mời" (null = Không hết hạn), như web.
  static const List<int?> inviteExpiryOptions = [null, 48, 168, 720];

  /// Máy chủ có field [inviteExpiryField] (bản cũ không có: ẩn mục chọn, không lỗi).
  final bool inviteExpirySupported;

  /// Hạn mặc định (giờ) của link mời riêng / link vào lại của công ty; null = không hết hạn.
  final int? inviteExpiryHours;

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
    inviteExpirySupported: j.containsKey(inviteExpiryField),
    inviteExpiryHours: j[inviteExpiryField] is num && (j[inviteExpiryField] as num) > 0 ? (j[inviteExpiryField] as num).toInt() : null,
  );

  ConnectCompanySettings copyWith({ConnectShareLevel? defaultShareLevel, bool? ownersMayChangeShare, bool? allowGroupDm, bool? notifyOwnerOnDm, bool? customerPushPreview}) => ConnectCompanySettings(
    defaultShareLevel: defaultShareLevel ?? this.defaultShareLevel,
    ownersMayChangeShare: ownersMayChangeShare ?? this.ownersMayChangeShare,
    allowGroupDm: allowGroupDm ?? this.allowGroupDm,
    notifyOwnerOnDm: notifyOwnerOnDm ?? this.notifyOwnerOnDm,
    customerPushPreview: customerPushPreview ?? this.customerPushPreview,
    zaloNoticeDailyMax: zaloNoticeDailyMax,
    inviteExpirySupported: inviteExpirySupported,
    inviteExpiryHours: inviteExpiryHours,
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
