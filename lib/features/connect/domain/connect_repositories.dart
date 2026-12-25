import '../../chat/data/services/group_board_api.dart';
import 'connect_crm_models.dart';
import 'connect_models.dart';

export '../../chat/data/services/group_board_api.dart' show GroupBoardApi;

/// Vào kênh khách. CÁCH CHÍNH: mở link / quét QR mời -> tên điền sẵn -> "Bắt đầu" -> chat ngay, KHÔNG OTP. Mỗi lời mời của một doanh nghiệp
/// cho một thẻ THEO DOANH NGHIỆP ([CustomerSession]) cất trong "ví phiên" trên máy. Tuỳ chọn: xác minh số điện thoại bằng OTP Zalo (khi OA đã
/// cấu hình) để giữ lịch sử, đổi máy và gom doanh nghiệp. Đăng nhập thiết bị mới bằng QR (kiểu Zalo Web). KHÔNG có kênh email.
/// Bản thật gọi API cổng khách (`/api/connect/v1/auth/...`); bản mock dùng cho phát triển/test.
abstract class ConnectAuthRepository {
  /// Tuỳ chọn (OA Zalo đã cấu hình chưa -> hiện/ẩn "Xác minh số điện thoại").
  Future<ConnectLoginOptions> loginOptions({String? tenantCode});

  /// Cấu hình giao diện (màu ERP) của doanh nghiệp cho màn khách: `theme.vars` của `GET portal/:mã` (`{"--ept-accent": "#8eceff", ...}`).
  /// `{}` = công ty chưa chỉnh / máy chủ cũ chưa có `theme` (dùng mặc định ERP); `null` = không hỏi được (giữ bản đã lưu).
  Future<Map<String, Object?>?> portalTheme(String tenantCode);

  /// Xem trước lời mời theo mã doanh nghiệp + mã mời (tên doanh nghiệp, tên khách điền sẵn). KHÔNG tạo gì.
  Future<ConnectInvitePreview> resolveInvite(String tenantCode, {String? inviteCode});

  /// Bắt đầu bằng lời mời: tạo/nhận tài khoản khách trong doanh nghiệp và trả thẻ THEO DOANH NGHIỆP. Link cá nhân dùng một lần, gắn thiết bị
  /// đầu tiên; link chung của doanh nghiệp tạo hội thoại mới vào hộp thư chung. Lỗi luôn là [ConnectAuthError.invalidRequest] (chống dò).
  /// [via]: lối vào để máy chủ lưu vết người mời (`qr` khi link có `?v=qr`, `code` khi gõ mã tay; null = link).
  Future<CustomerSession> startWithInvite({required String tenantCode, String? inviteCode, required String displayName, String? via});

  /// Số tin chưa đọc của từng doanh nghiệp trong ví (hiện trên danh sách doanh nghiệp). Thẻ hết hạn bị bỏ khỏi kết quả.
  Future<Map<String, int>> unreadCounts(List<CustomerSession> wallet);

  /// Làm mới một thẻ doanh nghiệp; null nếu hết hạn/bị thu hồi (xoá thẻ khỏi ví).
  Future<CustomerSession?> refreshSession(CustomerSession session);

  /// Rời một doanh nghiệp: thu hồi thẻ phía máy chủ (lỗi mạng được bỏ qua).
  Future<void> leaveWorkspace(CustomerSession session);

  // ---- Đăng nhập bằng số điện thoại đã xác minh trước đó (TUỲ CHỌN, chỉ khi OA Zalo đã cấu hình): lấy lại các doanh nghiệp trên máy mới
  Future<ConnectOtpChallenge> requestLoginOtp({required String phone});

  /// Xác nhận mã đăng nhập: trả thẻ DANH TÍNH (kèm các doanh nghiệp của số này). Lỗi luôn là [ConnectAuthError.otpRejected].
  Future<CustomerIdentity> confirmLoginOtp({required String challengeId, required String code});

  // ---- Xác minh số điện thoại bằng OTP Zalo (TUỲ CHỌN)
  Future<ConnectOtpChallenge> requestPhoneVerification(CustomerSession session, String phone);

  Future<ConnectOtpChallenge> resendPhoneVerification(String challengeId);

  /// Xác nhận mã: trả thẻ DANH TÍNH đã xác minh kèm các doanh nghiệp khác của số này (gom vào ví).
  Future<CustomerIdentity> confirmPhoneVerification(CustomerSession session, {required String challengeId, required String code});

  /// Đổi thẻ danh tính (đã xác minh) lấy thẻ doanh nghiệp [tenantCode] chưa có trong ví.
  Future<CustomerSession> openVerifiedWorkspace(CustomerIdentity identity, String tenantCode);

  Future<ConnectProfile> getProfile(CustomerSession session);
  Future<ConnectProfile> setNotificationChannels(CustomerSession session, Set<ConnectNotifyChannel> channels, {bool? hidePreview});

  // ---- Đăng nhập thiết bị mới bằng QR (kiểu Zalo Web)
  /// THIẾT BỊ MỚI: tạo yêu cầu, hiện QR + mã ngắn; rồi hỏi [pollDeviceLogin] tới khi được duyệt.
  Future<ConnectDeviceLoginRequest> startDeviceLogin({required String deviceName});
  Future<ConnectDeviceLoginStatus> pollDeviceLogin(String requestId);

  /// THIẾT BỊ CŨ: quét QR / nhập mã ngắn, xem tên thiết bị mới rồi duyệt hoặc từ chối.
  Future<ConnectDeviceLoginPreview> previewDeviceLogin(CustomerSession session, String codeOrLink);

  /// Máy cũ duyệt/từ chối: máy mới nhận thẻ của ĐÚNG doanh nghiệp của [session] (một lần, hạn 2 phút).
  Future<void> answerDeviceLogin(CustomerSession session, String codeOrLink, {required bool approve});

  // ---- Thiết bị đang đăng nhập
  Future<List<ConnectDevice>> listDevices(CustomerSession session);
  Future<void> revokeDevice(CustomerSession session, String deviceId);
}

/// Chat qua kênh khách, NGANG BẰNG chat nội bộ ERP (trả lời, sửa/thu hồi, reaction, ghim, chuyển tiếp trong kênh khách, @nhắc,
/// tệp/ảnh, nhãn dán, vị trí, nhắc hẹn, tìm kiếm, đã nhận/đã xem, đang gõ, quản lý nhóm theo vai trò...). Cùng giao diện cho phía khách
/// (`/api/connect/v1`, thẻ doanh nghiệp) và phía nhân viên (`/api/platform/v1/connect`). Mọi dữ liệu thuộc DOANH NGHIỆP đang mở.
abstract class ConnectChatRepository {
  /// Chức năng nguồn này hỗ trợ (giao diện ẩn chức năng chưa có thay vì lỗi).
  ConnectChatCapabilities get capabilities;

  // ---- danh sách hội thoại
  Future<List<ConnectConversation>> listConversations();

  /// Tìm hội thoại theo tên hoặc nội dung tin.
  Future<List<ConnectConversation>> searchConversations(String query);

  Future<void> setConversationPinned(String conversationId, bool value);

  /// Tắt/bật thông báo; [until] (tương lai) là tắt tạm thời tới lúc đó, null là vô thời hạn (như chat nội bộ).
  Future<void> setConversationMuted(String conversationId, bool value, {DateTime? until});

  /// Ẩn hội thoại khỏi danh sách (hiện lại khi có tin mới).
  Future<void> hideConversation(String conversationId);
  Future<void> setConversationMarkedUnread(String conversationId, bool value);

  /// Tên gợi nhớ (chỉ 1-1, ≤ 60 ký tự, chỉ mình thấy); null/rỗng là xoá.
  Future<void> setConversationAlias(String conversationId, String? alias);

  /// Xoá lịch sử phía mình (người khác vẫn thấy đủ).
  Future<void> clearConversationHistory(String conversationId);

  /// Xoá hội thoại phía mình: xoá lịch sử rồi ẩn khỏi danh sách (tin mới thì hiện lại). Không rời nhóm.
  Future<void> deleteConversation(String conversationId);

  /// Đánh dấu đã đọc mọi hội thoại (`POST chat/conversations/read-all`).
  Future<void> markAllRead();

  // ---- tin nhắn
  Future<ConnectMessagePage> loadMessages(String conversationId, {String? beforeId});

  /// [replyToAttachmentId]: trả lời đúng một ảnh/tệp của tin [replyToId] (một ảnh trong album).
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
  });

  Future<ConnectMessage> editMessage(String messageId, String body, {List<String> mentions = const []});

  /// Thu hồi tin của mình (tin hiện "Tin nhắn đã được thu hồi").
  Future<void> recallMessage(String messageId);

  /// Chọn / bỏ cảm xúc ([reaction] null là bỏ).
  Future<ConnectMessage> reactToMessage(String messageId, String? reaction);

  Future<List<ConnectPinned>> setMessagePinned(String conversationId, String messageId, bool pinned);

  /// Chuyển tiếp tin sang hội thoại KHÁC CỦA KÊNH KHÁCH trong cùng doanh nghiệp (không bao giờ sang chat nội bộ ERP).
  Future<void> forwardMessage(String messageId, List<String> conversationIds);

  Future<ConnectSearchPage> searchMessages(String conversationId, String query, {String? beforeId});

  // ---- tệp
  Future<ConnectAttachment> uploadAttachment({
    required String conversationId,
    required List<int> bytes,
    required String fileName,
    required String contentType,
  });

  /// URL xem / tải (ký, có hạn) của tệp đính kèm.
  Future<String?> attachmentUrl(String attachmentId, {bool download = false});

  /// Ảnh/Video (`media`), Tệp (`file`), Liên kết (`link`) đã gửi trong hội thoại, mới trước (`GET chat/conversations/:id/shared`),
  /// cùng dạng mục "Ảnh/Video, File, Link" của chat nội bộ. `before`/`after` là mốc phân trang máy chủ trả.
  Future<ConnectSharedPage> listShared(String conversationId, ConnectSharedKind kind, {String? before, String? after, int limit = 30});

  // ---- đã đọc, đang gõ, sự kiện
  Future<void> markRead(String conversationId, String lastMessageId);
  Future<void> sendTyping(String conversationId, bool typing);

  /// Nhịp "đang xem hội thoại" (khách, mỗi 15 giây khi mở): máy chủ không đẩy thông báo cho hội thoại đang xem. Phía nhân viên: không làm gì.
  Future<void> markViewing(String conversationId);

  /// Nhân viên bấm "Gọi": tạo họp bằng link có khách, gửi link vào hội thoại, trả mã họp để mở phòng. Ném [UnsupportedError] khi không hỗ trợ.
  Future<String> startCall(String conversationId, {required String title});

  /// Sự kiện realtime (tin mới, đã đọc, đang nhập) của doanh nghiệp đang mở. Bản thật nối socket loại "customer",
  /// KHÔNG vào phòng tenant.
  Stream<ConnectEvent> events();

  // ---- nhắc hẹn
  Future<List<ConnectReminder>> listReminders(String conversationId);
  Future<ConnectReminder> createReminder(String conversationId, {required String title, required DateTime remindAt, String? messageId});
  Future<void> deleteReminder(String reminderId);

  // ---- nhóm (vai trò owner / phó / thành viên)
  Future<ConnectGroupInfo> getGroup(String conversationId);
  Future<void> renameGroup(String conversationId, String title);

  /// Danh bạ khách có thể thêm vào nhóm (CHỈ tên hiển thị).
  Future<List<ConnectParticipant>> listAddableContacts(String conversationId);
  Future<void> addGroupMembers(String conversationId, List<String> participantIds);
  /// [isStaff]: người bị bớt là nhân viên (máy chủ cần đúng loại thành viên).
  Future<void> removeGroupMember(String conversationId, String participantId, {bool isStaff = false});
  Future<void> setGroupMemberRole(String conversationId, String participantId, ConnectRole role);
  /// Nhường quyền trưởng nhóm (chỉ trưởng nhóm) để rời được nhóm.
  Future<void> transferGroupOwner(String conversationId, String participantId);

  Future<void> leaveGroup(String conversationId);

  /// Giải tán nhóm (chỉ trưởng nhóm): còn xem lịch sử, không ai gửi tin được nữa.
  Future<void> dissolveGroup(String conversationId);

  /// Link/QR mời vào nhóm (có hạn, thu hồi được). Link đã tạo được nhớ trên máy (mã gốc chỉ trả một lần).
  Future<String> createGroupInviteLink(String conversationId);
  Future<void> revokeGroupInviteLink(String conversationId);

  /// Thiết lập nhóm (trưởng/phó): chỉ gửi khoá cần đổi; trả thiết lập mới.
  Future<ConnectGroupSettings> updateGroupSettings(String conversationId, Map<String, bool> patch);

  /// Duyệt / từ chối người xin vào nhóm (trưởng/phó).
  Future<void> decideJoinRequest(String conversationId, String participantId, {required bool approve});

  /// Ảnh nhóm: đặt từ ảnh đã tải lên vào chính nhóm (trả phiên bản ảnh), gỡ ảnh, lấy URL xem (ký, có hạn; null khi chưa có ảnh).
  Future<int?> setGroupAvatar(String conversationId, String attachmentId);
  Future<void> removeGroupAvatar(String conversationId);
  Future<String?> groupAvatarUrl(String conversationId);

  /// Bảng tin nhóm (ghi chú, bình chọn) cùng giao diện với chat nội bộ.
  GroupBoardApi groupBoard(String conversationId);

  // ---- thông báo trong app
  Future<List<ConnectNotification>> listNotifications();
  Future<void> markNotificationsRead();
}

/// Customer Inbox cho NHÂN VIÊN (cần quyền `connect.inbox.view`; thao tác cần `connect.inbox.manage`).
abstract class ConnectInboxRepository {
  /// Máy chủ đã bật kênh khách cho tenant này chưa (ẩn tab nếu chưa).
  Future<bool> isFeatureEnabled();

  /// Được chat với khách CỦA MÌNH trong danh sách chat nội bộ (`capabilities.enabled && canChat`: quyền `connect.inbox.view` hoặc `connect.invite.manage`).
  Future<bool> isChatEnabled();

  /// Hội thoại khách hiện trong danh sách chat nội bộ (`GET chat-list`): khách mình mời/phụ trách, hội thoại mình là thành viên.
  Future<List<ConnectInboxItem>> chatList();

  /// Một hội thoại theo mã (`GET chat/conversations/:id`), đã kiểm phạm vi ở máy chủ.
  Future<ConnectInboxItem> conversation(String conversationId);

  Future<List<ConnectInboxItem>> listConversations({ConnectInboxFilter filter = const ConnectInboxFilter()});

  Future<ConnectCustomerInfo> getCustomer(String customerId);

  Future<List<ConnectStaffMember>> listAssignableStaff();

  /// [staffId] null là bỏ phân công.
  Future<void> assign(String conversationId, String? staffId);

  Future<void> setStatus(String conversationId, ConnectInboxStatus status);

  Future<List<String>> listLabels();

  Future<void> setLabels(String conversationId, List<String> labels);

  /// Ghi chú nội bộ: CHỈ nhân viên thấy, không bao giờ nằm trong DTO khách.
  Future<List<ConnectInternalNote>> listNotes(String conversationId);

  Future<ConnectInternalNote> addNote(String conversationId, String body);

  /// Số hội thoại khách có tin chưa đọc của tôi (`GET unread`), cho chấm báo ở mục Khách hàng.
  Future<int> unreadTotal();

  /// Cấu hình Connect của công ty (`GET|PUT settings`); chỉ quản trị (`canConfigure`) được đổi.
  Future<ConnectCompanySettings> companySettings();
  Future<ConnectCompanySettings> saveCompanySettings(Map<String, Object?> patch);
}

/// Đăng ký thiết bị nhận push của kênh khách (cùng Firebase, endpoint riêng của kênh khách). Push mang `tenantCode`.
abstract class ConnectPushRepository {
  Future<void> registerDevice({required String token, required String platform, required String deviceId});

  Future<void> unregisterDevice({required String deviceId, String? token});
}

/// Mời khách (nhân viên, tab Khách hàng): quyền `connect.invite.manage`.
abstract class ConnectInviteRepository {
  /// Tạo lời mời cá nhân (tên + số điện thoại tuỳ chọn).
  Future<ConnectInvite> createInvite({required String name, String? phone});

  /// "Mời khách nhanh" (`POST customers/quick-invite`): SĐT và/hoặc tên -> khách do mình phụ trách + link 1 lần. Zalo OA tự gửi khi đã cấu hình.
  /// SĐT đã là khách: chưa vào -> link mới; đã vào -> chỉ mở trò chuyện; của đồng nghiệp khác -> lỗi 409 (thông báo của máy chủ).
  /// [crm]: gắn sẵn khách hàng CRM + quyền cổng (mẫu màn 1 "Mã mời gắn sẵn với khách hàng trong ERP"; cần `connect.crm.link`).
  Future<ConnectQuickInvite> quickInvite({String? phone, String? name, ConnectCrmLinkInput? crm});

  /// "Gửi qua Zalo tự động" có dùng được không (false khi OA chưa cấu hình / hết hạn mức): nút bị khoá/ẩn.
  Future<bool> isZaloAutoAvailable();

  /// Gửi lời mời qua tin Zalo từ OA SVN (cần số điện thoại). Tính vào hạn mức tin của tenant.
  Future<void> sendInviteViaZalo(String inviteId);

  /// Thu hồi lời mời.
  Future<void> revokeInvite(String inviteId);

  /// QR CÔNG TY cố định của doanh nghiệp (`enabled=false` khi không có quyền / máy chủ chưa hỗ trợ). KHÔNG tạo lời mời mới.
  Future<ConnectOrgInvite> orgInvite();

  /// "Đổi mã" QR công ty (chỉ quản trị): link cũ (QR đã in) hết dùng được, trả link mới.
  Future<ConnectOrgInvite> rotateOrgInvite();
}

/// Danh bạ khách của NHÂN VIÊN (tab Khách hàng): tìm khách, nhắn chủ động, tạo khách trước, nhóm, giao/mời đồng nghiệp, chuyển phụ trách.
/// Các thao tác cần quyền tương ứng; giao diện ẩn nút khi `canShare`/quyền không có. KHÔNG bao giờ dùng cho phía khách.
/// Thao tác danh bạ khách mà nguồn hỗ trợ (bản API thật bật dần theo hợp đồng backend; giao diện ẩn nút chưa có).
class ConnectDirectoryCaps {
  const ConnectDirectoryCaps({this.create = true, this.message = true, this.share = true, this.group = true, this.transfer = true, this.zalo = true, this.configure = false, this.moderate = true});

  /// Kiểm duyệt (`capabilities.canModerate`, quyền `connect.moderate`): gỡ tin khách, khoá / mở khoá tài khoản khách, xem nhật ký truy cập.
  final bool moderate;

  /// Quản trị công ty: chỉnh cấu hình Khách hàng (`capabilities.canConfigure`).
  final bool configure;

  /// Gửi link mời qua Zalo (OA đã cấu hình + mẫu ZNS; `capabilities.canSendZalo`).
  final bool zalo;
  final bool create;
  final bool message;
  final bool share;
  final bool group;
  final bool transfer;
}

abstract class ConnectCustomerDirectoryRepository {
  /// Khả năng hiện có (bản thật suy từ `GET capabilities` của máy chủ sau [refreshCaps]).
  ConnectDirectoryCaps get caps;

  /// Tải lại [caps] theo quyền thật của người dùng. Bản mock không làm gì.
  Future<void> refreshCaps();

  Future<List<ConnectDirectoryCustomer>> listCustomers({String query = ''});

  /// Tạo khách TRƯỚC: tên + số tuỳ chọn -> khách "chờ tham gia" + hội thoại + link cá nhân; có thể soạn sẵn tin đầu tiên.
  Future<ConnectCreatedCustomer> createCustomer({required String name, String? phone, String? firstMessage, List<String> groupIds = const []});

  /// Tạo lại link cá nhân (khách chưa vào / mất link).
  Future<String> resendLink(String customerId);

  /// Gửi link mời mới tới số của khách qua Zalo (tối đa một lần/5 phút). Trả `true` nếu đã gửi; `false` thì chia sẻ link cách khác.
  Future<bool> sendZaloInvite(String customerId);

  /// Nhắn chủ động: mở (hoặc tạo) hội thoại 1-1 với khách, trả mã hội thoại.
  Future<String> messageCustomer(String customerId);

  /// Tạo nhóm từ danh bạ: nhân viên + khách.
  Future<String> createGroup({required String title, List<String> customerIds = const [], List<String> staffIds = const []});

  /// "Giao trao đổi": đồng nghiệp có quyền ngay, một lời gọi.
  Future<void> share(String customerId, {required List<String> userIds, String? note, int? expiresInHours});

  /// "Mời đồng nghiệp vào hội thoại" (thêm làm thành viên hội thoại với khách).
  Future<void> inviteColleagues(String conversationId, {required List<String> userIds, String? note});

  /// "Chuyển phụ trách" sang người khác.
  Future<void> transferOwner(String customerId, String userId);

  Future<void> setShareLevel(String customerId, ConnectShareLevel level);

  /// Khoá / mở khoá tài khoản khách (`PUT customers/:id/status`, quyền kiểm duyệt, [reason] bắt buộc ≥ 3 ký tự): khách bị khoá không vào / nhắn được.
  Future<void> setCustomerBlocked(String customerId, bool blocked, {String reason = ''});

  /// Gỡ một tin của khách (`POST moderation/messages/:id`, quyền kiểm duyệt): mọi người thấy "Tin nhắn đã bị gỡ"; bản gốc vào nhật ký kiểm duyệt.
  Future<void> removeCustomerMessage(String messageId, {required String reason});

  /// Nhật ký truy cập của một khách ở doanh nghiệp (`GET moderation/access-log?customerId=`), mới trước.
  Future<List<ConnectAccessLogEntry>> accessLog(String customerId, {int limit = 100});

  /// "Nhắn riêng" từ nhóm khi cùng nhóm với khách (cần `connect.customer.message` hoặc trong phạm vi).
  Future<String> messagePrivately(String customerId);

  /// Phạm vi xem khách (`GET customers/:id/access`): phụ trách, đồng nghiệp cùng xem, các lượt giao trao đổi, có được đổi không.
  Future<ConnectCustomerAccess> access(String customerId);

  /// Bớt một đồng nghiệp khỏi hội thoại với khách (`DELETE conversations/:id/colleagues/:userId`).
  Future<void> removeColleague(String conversationId, String userId);

  /// Thu hồi một lượt giao trao đổi (`DELETE customers/:id/shares/:shareId`).
  Future<void> unshare(String customerId, String shareId);

  /// "Cấp lại link vào" (`POST customers/:id/reentry-link`): khách đã vào mất phiên/đổi máy; [sendZalo] gửi luôn qua Zalo OA tới số của khách.
  Future<ConnectReentryLink> reentryLink(String customerId, {bool sendZalo = false});
}

/// Một dòng nhật ký truy cập của khách (`ConnectAccessLogEntry`): đăng nhập / đăng xuất / hết phiên / thu hồi phiên, thiết bị, IP.
class ConnectAccessLogEntry {
  const ConnectAccessLogEntry({required this.id, required this.at, required this.event, this.device = '', this.platform = '', this.ip});
  final String id;
  final DateTime at;

  /// `login` | `logout` | `expired` | `revoked`.
  final String event;
  final String device;
  final String platform;
  final String? ip;

  factory ConnectAccessLogEntry.fromJson(Map<String, dynamic> j) => ConnectAccessLogEntry(
    id: '${j['id'] ?? ''}',
    at: DateTime.tryParse('${j['at'] ?? ''}')?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0),
    event: '${j['event'] ?? ''}',
    device: '${j['device'] ?? ''}',
    platform: '${j['platform'] ?? ''}',
    ip: j['ip'] is String && (j['ip'] as String).isNotEmpty ? j['ip'] as String : null,
  );
}
