import '../../domain/chat_sticker_logic.dart' show chatStickerSafeText;
import 'chat_group_models.dart';
import 'chat_location.dart';

String? _stickerOf(Object? raw) => raw is String && raw.trim().isNotEmpty ? raw.trim() : null;

/// Cài đặt chat của người dùng (`GET/PUT /chat/settings`). [hideReadReceipts]: bật thì máy chủ trả `members[].lastReadAt = null` của mình cho
/// người khác (giữ `lastDeliveredAt`), nên họ chỉ thấy "Đã nhận"; app không tự suy luận, chỉ hiểu `lastReadAt` rỗng là chưa có mốc đọc.
class ChatSettings {
  const ChatSettings({this.hideReadReceipts = false});

  final bool hideReadReceipts;

  static ChatSettings? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final inner = raw['settings'] is Map ? raw['settings'] as Map : raw;
    final v = inner['hideReadReceipts'];
    return v is bool ? ChatSettings(hideReadReceipts: v) : null;
  }

  @override
  bool operator ==(Object other) => other is ChatSettings && other.hideReadReceipts == hideReadReceipts;

  @override
  int get hashCode => hideReadReceipts.hashCode;
}

class ChatPerson {
  final String id;
  final String fullName;
  final String email;
  final int? avatarVersion;

  ChatPerson({
    required this.id,
    required this.fullName,
    required this.email,
    this.avatarVersion,
  });

  factory ChatPerson.fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? json['userId']?.toString() ?? json['user_id']?.toString() ?? '';
    final rawName = json['fullName']?.toString() ??
        json['full_name']?.toString() ??
        json['displayName']?.toString() ??
        json['display_name']?.toString() ??
        json['name']?.toString() ??
        '';
    final email = json['email']?.toString() ?? '';
    final name = rawName.trim().isNotEmpty
        ? rawName.trim()
        : (email.isNotEmpty && email.contains('@') ? email.split('@').first : 'Người dùng');

    return ChatPerson(
      id: id,
      fullName: name,
      email: email,
      avatarVersion: json['avatarVersion'] is int
          ? json['avatarVersion'] as int
          : (json['avatar_version'] is int ? json['avatar_version'] as int : null),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'fullName': fullName,
    'email': email,
    'avatarVersion': avatarVersion,
  };
}

class ChatMessagePreview {
  final String id;
  final String senderId;
  final String kind;
  final String excerpt;
  final Map<String, dynamic>? systemEvent;

  /// Khối `call` của tin cuộc gọi (kind `call`), nếu máy chủ gửi kèm ở dòng cuối danh sách hội thoại.
  final Map<String, dynamic>? call;
  final int attachmentCount;
  final bool hasImage;
  final bool isDeleted;
  final String createdAt;

  /// Mã nhãn dán (`noto-1f600`) khi tin cuối là nhãn dán; xem trước hiện "Nhãn dán", không lộ mã.
  final String? sticker;

  ChatMessagePreview({
    required this.id,
    required this.senderId,
    required this.kind,
    required this.excerpt,
    this.systemEvent,
    this.call,
    this.attachmentCount = 0,
    this.hasImage = false,
    this.isDeleted = false,
    required this.createdAt,
    this.sticker,
  });

  factory ChatMessagePreview.fromJson(Map<String, dynamic> json) {
    final sysRaw = json['systemEvent'] ?? json['system_event'];
    return ChatMessagePreview(
      id: json['id']?.toString() ?? '',
      senderId: json['senderId']?.toString() ?? '',
      kind: json['kind']?.toString() ?? 'text',
      excerpt: chatStickerSafeText(json['excerpt']?.toString() ?? '', sticker: _stickerOf(json['sticker'])),
      sticker: _stickerOf(json['sticker']),
      systemEvent: sysRaw is Map ? Map<String, dynamic>.from(sysRaw) : null,
      call: json['call'] is Map ? Map<String, dynamic>.from(json['call'] as Map) : null,
      attachmentCount: json['attachmentCount'] is int ? json['attachmentCount'] as int : 0,
      hasImage: json['hasImage'] == true,
      isDeleted: json['isDeleted'] == true,
      createdAt: json['createdAt']?.toString() ?? '',
    );
  }
}

/// Format tin nhắn hệ thống khớp 1:1 với Web `systemText()` trong `chat-model.ts`.
String? formatChatSystemEvent(
  Map<String, dynamic>? event,
  String actor,
  String Function(String userId) nameOf,
) {
  if (event == null) return null;
  final type = event['type']?.toString() ?? '';
  switch (type) {
    case 'group.created':
      final title = event['title']?.toString() ?? '';
      return '$actor đã tạo nhóm "$title"';
    case 'members.added':
      final rawIds = event['userIds'] ?? event['user_ids'];
      final names = rawIds is List
          ? rawIds.map((e) => nameOf(e.toString())).where((n) => n.isNotEmpty).join(', ')
          : '';
      return names.isNotEmpty ? '$actor đã thêm $names vào nhóm' : '$actor đã thêm thành viên vào nhóm';
    case 'member.removed':
      final uid = event['userId']?.toString() ?? event['user_id']?.toString() ?? '';
      return '$actor đã mời ${nameOf(uid)} ra khỏi nhóm';
    case 'member.left':
      // Rời trong im lặng: máy chủ chỉ gửi tin này cho trưởng/phó nhóm.
      return event['silent'] == true ? '$actor đã rời nhóm trong im lặng' : '$actor đã rời nhóm';
    case 'title.changed':
      final title = event['title']?.toString() ?? '';
      return '$actor đã đổi tên nhóm thành "$title"';
    case 'avatar.changed':
      return event['removed'] == true ? '$actor đã gỡ ảnh nhóm' : '$actor đã đổi ảnh nhóm';
    case 'role.changed':
      final uid = event['userId']?.toString() ?? '';
      return event['role'] == 'deputy'
          ? '$actor đã bổ nhiệm ${nameOf(uid)} làm phó nhóm'
          : '$actor đã gỡ vai trò phó nhóm của ${nameOf(uid)}';
    case 'owner.transferred':
      return '$actor đã nhường quyền trưởng nhóm cho ${nameOf(event['userId']?.toString() ?? '')}';
    case 'member.joined':
      return event['viaLink'] == true ? '$actor đã tham gia nhóm bằng liên kết' : '$actor đã tham gia nhóm';
    case 'note.created':
      return '$actor đã tạo ghi chú "${event['title'] ?? ''}"';
    case 'poll.created':
      return '$actor đã tạo bình chọn "${event['question'] ?? ''}"';
    default:
      return null;
  }
}

/// Token `@all` trong danh sách `mentions` (chỉ dùng cho nhóm ≥2 người và cuộc chung "Tất cả nội bộ").
const String kChatMentionAllId = '00000000-0000-0000-0000-000000000000';

class ChatSendResult {
  final ChatMessage? message;
  final bool rateLimited;
  final String? errorMessage;

  /// Người được nhắc nhưng không phải thành viên (chat công việc/dự án): họ sẽ không nhận được thông báo.
  final List<String> droppedMentions;

  const ChatSendResult({
    this.message,
    this.rateLimited = false,
    this.errorMessage,
    this.droppedMentions = const [],
  });

  bool get ok => message != null;
}

class ChatOrgUnit {
  final String id;
  final String name;
  final List<String> memberIds;

  const ChatOrgUnit({
    required this.id,
    required this.name,
    this.memberIds = const [],
  });

  factory ChatOrgUnit.fromJson(Map<String, dynamic> json) {
    final rawMembers = json['members'] ?? json['people'] ?? json['users'] ?? json['memberIds'];
    final ids = <String>[];
    if (rawMembers is List) {
      for (final m in rawMembers) {
        if (m is String && m.isNotEmpty) {
          ids.add(m);
        } else if (m is Map) {
          final uid = (m['userId'] ?? m['id'] ?? m['sub'])?.toString().trim() ?? '';
          if (uid.isNotEmpty) ids.add(uid);
        }
      }
    }
    return ChatOrgUnit(
      id: (json['id'] ?? json['unitId'] ?? json['departmentId'] ?? '').toString(),
      name: (json['name'] ?? json['title'] ?? json['label'] ?? 'Đơn vị').toString(),
      memberIds: ids,
    );
  }
}

class ChatConversation {
  final String id;
  final String kind; // 'company', 'direct', 'group'
  final String? title;
  final String? peerUserId;
  final List<String> memberIds;
  final int memberCount;
  final String? myRole;
  final bool canManage;
  /// Nhóm chung toàn công ty (máy chủ: migration 0080, cuộc 'company' cũ thành nhóm có thành viên). Vẫn là `kind == 'group'`
  /// (thêm/xoá/duyệt như nhóm) nhưng ghim đầu danh sách, nhãn "Nhóm chung công ty"; đổi tên/ảnh chỉ khi `canManage`.
  final bool companyWide;
  /// Nhóm: thiết lập quản lý nhóm (máy chủ cũ không gửi → mặc định cho phép hết).
  final ChatGroupSettings groupSettings;
  final int? avatarVersion;
  final bool muted;
  final String? mutedUntil;
  final String? pinnedAt;
  final bool markedUnread;
  final int unreadCount;
  final int unreadMentionCount;
  final ChatMessagePreview? lastMessage;
  final String? lastMessageAt;
  final String createdAt;

  bool get isPinned => (pinnedAt ?? '').isNotEmpty;

  /// Nhãn của nhóm chung toàn công ty (giống web: `CHAT_COMPANY_GROUP_LABEL`).
  static const String companyGroupLabel = 'Nhóm chung công ty';

  /// Cuộc chung toàn công ty: cuộc 'company' cũ (máy chủ/tenant chưa chuyển) hoặc nhóm `companyWide`. Luôn đứng đầu danh sách.
  bool get isCompanyWide => kind == 'company' || companyWide;

  /// Bản sao đổi vài trường (thông tin hội thoại cập nhật tại chỗ).
  ChatConversation copyWith({ChatGroupSettings? groupSettings}) => ChatConversation(
    id: id,
    kind: kind,
    title: title,
    peerUserId: peerUserId,
    memberIds: memberIds,
    memberCount: memberCount,
    myRole: myRole,
    canManage: canManage,
    companyWide: companyWide,
    groupSettings: groupSettings ?? this.groupSettings,
    avatarVersion: avatarVersion,
    muted: muted,
    mutedUntil: mutedUntil,
    pinnedAt: pinnedAt,
    markedUnread: markedUnread,
    unreadCount: unreadCount,
    unreadMentionCount: unreadMentionCount,
    lastMessage: lastMessage,
    lastMessageAt: lastMessageAt,
    createdAt: createdAt,
  );

  ChatConversation({
    required this.id,
    required this.kind,
    this.title,
    this.peerUserId,
    this.memberIds = const [],
    this.memberCount = 0,
    this.myRole,
    this.canManage = false,
    this.companyWide = false,
    this.groupSettings = const ChatGroupSettings(),
    this.avatarVersion,
    this.muted = false,
    this.mutedUntil,
    this.pinnedAt,
    this.markedUnread = false,
    this.unreadCount = 0,
    this.unreadMentionCount = 0,
    this.lastMessage,
    this.lastMessageAt,
    required this.createdAt,
  });

  factory ChatConversation.fromJson(Map<String, dynamic> json) {
    final membersRaw = json['memberIds'] ?? json['member_ids'];
    final membersList = membersRaw is List ? membersRaw.map((e) => e.toString()).toList() : <String>[];

    return ChatConversation(
      id: json['id']?.toString() ?? '',
      kind: json['kind']?.toString() ?? 'direct',
      title: json['title']?.toString(),
      peerUserId: json['peerUserId']?.toString() ?? json['peer_user_id']?.toString(),
      memberIds: membersList,
      memberCount: json['memberCount'] is int
          ? json['memberCount'] as int
          : (json['member_count'] is int ? json['member_count'] as int : membersList.length),
      myRole: json['myRole']?.toString() ?? json['my_role']?.toString(),
      canManage: json['canManage'] == true || json['can_manage'] == true,
      companyWide: json['companyWide'] == true || json['company_wide'] == true,
      groupSettings: ChatGroupSettings.fromJson(json['groupSettings']),
      avatarVersion: json['avatarVersion'] is int
          ? json['avatarVersion'] as int
          : (json['avatar_version'] is int ? json['avatar_version'] as int : null),
      muted: json['muted'] == true,
      mutedUntil: json['mutedUntil']?.toString() ?? json['muted_until']?.toString(),
      pinnedAt: json['pinnedAt']?.toString() ?? json['pinned_at']?.toString(),
      markedUnread: json['markedUnread'] == true || json['marked_unread'] == true,
      unreadCount: json['unreadCount'] is int
          ? json['unreadCount'] as int
          : (json['unread_count'] is int ? json['unread_count'] as int : 0),
      unreadMentionCount: json['unreadMentionCount'] is int
          ? json['unreadMentionCount'] as int
          : (json['unread_mention_count'] is int ? json['unread_mention_count'] as int : 0),
      lastMessage: json['lastMessage'] is Map<String, dynamic>
          ? ChatMessagePreview.fromJson(json['lastMessage'])
          : (json['last_message'] is Map<String, dynamic>
              ? ChatMessagePreview.fromJson(json['last_message'])
              : null),
      lastMessageAt: json['lastMessageAt']?.toString() ?? json['last_message_at']?.toString(),
      createdAt: json['createdAt']?.toString() ?? json['created_at']?.toString() ?? '',
    );
  }
}

class ChatAttachment {
  final String id;
  final String fileName;
  final String contentType;
  final int sizeBytes;
  final bool isImage;

  ChatAttachment({
    required this.id,
    required this.fileName,
    required this.contentType,
    this.sizeBytes = 0,
    this.isImage = false,
  });

  factory ChatAttachment.fromJson(Map<String, dynamic> json) {
    return ChatAttachment(
      id: json['id']?.toString() ?? '',
      fileName: json['fileName']?.toString() ?? 'Tệp tin',
      contentType: json['contentType']?.toString() ?? 'application/octet-stream',
      sizeBytes: json['sizeBytes'] is int ? json['sizeBytes'] as int : 0,
      isImage: json['isImage'] == true,
    );
  }
}

class ChatReactionSummary {
  final String reaction;
  final List<String> userIds;

  ChatReactionSummary({
    required this.reaction,
    this.userIds = const [],
  });

  factory ChatReactionSummary.fromJson(Map<String, dynamic> json) {
    final rawUsers = json['userIds'];
    final users = rawUsers is List ? rawUsers.map((e) => e.toString()).toList() : <String>[];
    return ChatReactionSummary(
      reaction: json['reaction']?.toString() ?? '',
      userIds: users,
    );
  }
}

/// Ảnh/tệp của tin gốc được trích trong tin trả lời (`replyTo.attachment`, máy chủ mới): đủ để vẽ ảnh thu nhỏ bằng đường lấy URL tệp
/// sẵn có của khung chat, hoặc biểu tượng + tên tệp.
class ChatReplyAttachment {
  final String id;
  final bool isImage;
  final String fileName;
  final String contentType;

  const ChatReplyAttachment({required this.id, this.isImage = false, this.fileName = '', this.contentType = ''});

  /// Đọc `replyTo.attachment`; thiếu `id` (hoặc không phải object) là không có.
  static ChatReplyAttachment? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    return ChatReplyAttachment(
      id: id,
      isImage: raw['isImage'] == true,
      fileName: raw['fileName']?.toString() ?? '',
      contentType: raw['contentType']?.toString() ?? '',
    );
  }

  factory ChatReplyAttachment.of(ChatAttachment a) =>
      ChatReplyAttachment(id: a.id, isImage: a.isImage, fileName: a.fileName, contentType: a.contentType);

  /// Dạng tệp đính kèm của khung chat (để xin URL ảnh, chọn biểu tượng theo loại tệp).
  ChatAttachment toAttachment() => ChatAttachment(id: id, fileName: fileName, contentType: contentType, isImage: isImage);
}

class ChatReplyPreview {
  final String id;
  final String senderId;

  /// Chữ trích của tin gốc. Máy chủ mới điền "[Ảnh]", "[Ảnh 3/6]", "[Tệp] tên" khi tin gốc không có chữ (cho app bản cũ); app này vẽ
  /// theo [text] + [attachment] khi có (xem `chatReplySnippet`).
  final String excerpt;
  final bool isDeleted;
  final bool hasAttachments;

  /// Chữ THẬT của tin gốc (rỗng khi tin gốc chỉ có tệp). Null ở máy chủ cũ: dùng [excerpt].
  final String? text;

  /// Ảnh/tệp được trả lời (ảnh đã chọn trong album; không chọn thì ảnh đầu, không có ảnh thì tệp đầu). Null ở máy chủ cũ, khi tin gốc
  /// đã thu hồi hoặc ảnh đã chọn không còn.
  final ChatReplyAttachment? attachment;

  /// Vị trí (từ 0) của [attachment] giữa các tệp CÙNG LOẠI (ảnh/không phải ảnh) của tin gốc, và số tệp cùng loại: "Ảnh 3/6".
  final int? attachmentIndex;
  final int? attachmentCount;

  ChatReplyPreview({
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

  factory ChatReplyPreview.fromJson(Map<String, dynamic> json) {
    final sticker = _stickerOf(json['sticker']);
    final rawText = json['text'];
    return ChatReplyPreview(
      id: json['id']?.toString() ?? '',
      senderId: json['senderId']?.toString() ?? '',
      excerpt: chatStickerSafeText(json['excerpt']?.toString() ?? '', sticker: sticker),
      isDeleted: json['isDeleted'] == true,
      hasAttachments: json['hasAttachments'] == true,
      text: rawText is String ? chatStickerSafeText(rawText, sticker: sticker) : null,
      attachment: ChatReplyAttachment.tryParse(json['attachment']),
      attachmentIndex: json['attachmentIndex'] is num ? (json['attachmentIndex'] as num).toInt() : null,
      attachmentCount: json['attachmentCount'] is num ? (json['attachmentCount'] as num).toInt() : null,
    );
  }
}

/// Chữ của tin đã TỰ XOÁ (khách ERP Connect bật "Tự xoá tin nhắn sau…"): tin mang `isDeleted` với `body` này hiện "Tin đã tự xoá" thay cho
/// "Tin nhắn đã được thu hồi".
const String kChatAutoDeletedText = 'Tin đã tự xoá';

/// Tin bị quản trị gỡ (ERP Connect, kiểm duyệt): dòng kiểu tin thu hồi với câu này (web `CONNECT_MODERATED_TEXT`).
const String kChatModeratedText = 'Tin nhắn đã bị gỡ';

class ChatMessage {
  final String id;
  final String conversationId;
  final String senderId;
  final String kind; // 'text' or 'system'
  final String body;
  final List<String> mentions;
  final Map<String, dynamic>? systemEvent;

  /// Khối `call` của tin cuộc gọi (máy chủ tạo khi cuộc gọi kết thúc): `callId`, `media`, `mode`, `initiatorId`, `startedAt`,
  /// `answeredAt`, `endedAt`, `durationSeconds`, `endReason`, `participants`. Đọc bằng `CallCardInfo.tryParse`.
  final Map<String, dynamic>? call;

  /// Thẻ nghiệp vụ ERP của kênh khách ERP Connect (`kind: erp_card`): JSON thô, nguồn chat tự vẽ qua `ChatThreadCardHooks`. Null với tin thường.
  final Map<String, dynamic>? erpCard;

  /// Vị trí / hành trình chia sẻ kèm tin (tin vẫn là `kind: text`, `body` là chữ + link bản đồ cho bản cũ); null với tin thường.
  final ChatLocation? location;

  /// Mã nhãn dán (`noto-<mã điểm>`) khi tin là nhãn dán (tin vẫn là `kind: text`, `body` là `[Nhãn dán]` cho bản cũ); null với tin thường.
  final String? sticker;
  final ChatReplyPreview? replyTo;
  final List<ChatAttachment> attachments;
  final List<ChatReactionSummary> reactions;
  final bool isDeleted;
  final bool isEdited;
  final String createdAt;
  final String updatedAt;

  ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    this.kind = 'text',
    required this.body,
    this.mentions = const [],
    this.systemEvent,
    this.call,
    this.erpCard,
    this.location,
    this.sticker,
    this.replyTo,
    this.attachments = const [],
    this.reactions = const [],
    this.isDeleted = false,
    this.isEdited = false,
    required this.createdAt,
    required this.updatedAt,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final mentionsRaw = json['mentions'];
    final mentionsList = mentionsRaw is List ? mentionsRaw.map((e) => e.toString()).toList() : <String>[];

    final sysRaw = json['systemEvent'] ?? json['system_event'];
    final sysEvent = sysRaw is Map ? Map<String, dynamic>.from(sysRaw) : null;

    final replyRaw = json['replyTo'];
    final replyObj = replyRaw is Map<String, dynamic> ? ChatReplyPreview.fromJson(replyRaw) : null;

    final attachRaw = json['attachments'];
    final attachList = attachRaw is List
        ? attachRaw.whereType<Map<String, dynamic>>().map((a) => ChatAttachment.fromJson(a)).toList()
        : <ChatAttachment>[];

    final reactRaw = json['reactions'];
    final reactList = reactRaw is List
        ? reactRaw.whereType<Map<String, dynamic>>().map((r) => ChatReactionSummary.fromJson(r)).toList()
        : <ChatReactionSummary>[];

    return ChatMessage(
      id: json['id']?.toString() ?? '',
      conversationId: json['conversationId']?.toString() ?? '',
      senderId: json['senderId']?.toString() ?? '',
      kind: json['kind']?.toString() ?? 'text',
      body: json['body']?.toString() ??
          json['text']?.toString() ??
          json['excerpt']?.toString() ??
          '',
      mentions: mentionsList,
      systemEvent: sysEvent,
      call: json['call'] is Map ? Map<String, dynamic>.from(json['call'] as Map) : null,
      location: ChatLocation.tryParse(json['location']),
      sticker: _stickerOf(json['sticker']),
      replyTo: replyObj,
      attachments: attachList,
      reactions: reactList,
      isDeleted: json['isDeleted'] == true,
      isEdited: json['isEdited'] == true,
      createdAt: json['createdAt']?.toString() ?? '',
      updatedAt: json['updatedAt']?.toString() ?? '',
    );
  }
}

class ChatMember {
  final String userId;
  final String role;
  final String? lastReadAt;
  final String? lastDeliveredAt;

  ChatMember({
    required this.userId,
    this.role = 'member',
    this.lastReadAt,
    this.lastDeliveredAt,
  });

  factory ChatMember.fromJson(Map<String, dynamic> json) {
    return ChatMember(
      userId: json['userId']?.toString() ?? json['user_id']?.toString() ?? '',
      role: json['role']?.toString() ?? 'member',
      lastReadAt: json['lastReadAt']?.toString() ?? json['last_read_at']?.toString(),
      lastDeliveredAt: json['lastDeliveredAt']?.toString() ?? json['last_delivered_at']?.toString(),
    );
  }
}

class ChatPinnedMessage {
  final ChatMessage message;
  final String pinnedBy;
  final String pinnedAt;

  ChatPinnedMessage({
    required this.message,
    required this.pinnedBy,
    required this.pinnedAt,
  });

  factory ChatPinnedMessage.fromJson(Map<String, dynamic> json) {
    final msgRaw = json['message'];
    return ChatPinnedMessage(
      message: msgRaw is Map<String, dynamic>
          ? ChatMessage.fromJson(msgRaw)
          : ChatMessage.fromJson(msgRaw is Map ? Map<String, dynamic>.from(msgRaw) : const {}),
      pinnedBy: json['pinnedBy']?.toString() ?? json['pinned_by']?.toString() ?? '',
      pinnedAt: json['pinnedAt']?.toString() ?? json['pinned_at']?.toString() ?? '',
    );
  }
}

class ChatReminder {
  final String id;
  final String conversationId;
  final String? messageId;
  final String title;
  final String remindAt;
  final String repeat; // 'NONE' | 'DAILY' | 'WEEKLY' | 'MONTHLY'
  final String audience; // 'SELF' | 'ALL'
  final String createdBy;
  final String createdByName;
  final bool done;
  final bool fired;
  final bool canManage;

  ChatReminder({
    required this.id,
    required this.conversationId,
    this.messageId,
    required this.title,
    required this.remindAt,
    this.repeat = 'NONE',
    this.audience = 'SELF',
    this.createdBy = '',
    this.createdByName = '',
    this.done = false,
    this.fired = false,
    this.canManage = false,
  });

  factory ChatReminder.fromJson(Map<String, dynamic> json) {
    return ChatReminder(
      id: json['id']?.toString() ?? '',
      conversationId: json['conversationId']?.toString() ?? json['conversation_id']?.toString() ?? '',
      messageId: json['messageId']?.toString() ?? json['message_id']?.toString(),
      title: json['title']?.toString() ?? '',
      remindAt: json['remindAt']?.toString() ?? json['remind_at']?.toString() ?? '',
      repeat: json['repeat']?.toString() ?? 'NONE',
      audience: json['audience']?.toString() ?? 'SELF',
      createdBy: json['createdBy']?.toString() ?? json['created_by']?.toString() ?? '',
      createdByName: json['createdByName']?.toString() ?? json['created_by_name']?.toString() ?? '',
      done: json['done'] == true,
      fired: json['fired'] == true,
      canManage: json['canManage'] == true || json['can_manage'] == true,
    );
  }

  static String repeatLabel(String repeat) {
    switch (repeat) {
      case 'DAILY':
        return 'Hằng ngày';
      case 'WEEKLY':
        return 'Hằng tuần';
      case 'MONTHLY':
        return 'Hằng tháng';
      default:
        return 'Không lặp lại';
    }
  }
}

class ChatMessagePageData {
  /// Cuộc trò chuyện kèm trang tin (vai trò và thiết lập nhóm mới nhất); vắng ở máy chủ cũ.
  final ChatConversation? conversation;
  final List<ChatMessage> messages;
  final List<ChatMember> members;
  final List<ChatPinnedMessage> pins;
  final bool hasMore;

  ChatMessagePageData({
    this.conversation,
    required this.messages,
    required this.members,
    this.pins = const [],
    this.hasMore = false,
  });
}

class PresenceSnapshot {
  final Set<String> onlineUserIds;
  final Map<String, String> lastSeen;

  PresenceSnapshot({
    required this.onlineUserIds,
    required this.lastSeen,
  });

  factory PresenceSnapshot.fromJson(Map<String, dynamic> json) {
    final rawOnline = json['online'];
    final onlineSet = <String>{};
    if (rawOnline is List) {
      for (final id in rawOnline) {
        if (id != null) onlineSet.add(id.toString().toLowerCase());
      }
    }

    final rawLastSeen = json['lastSeen'];
    final lastSeenMap = <String, String>{};
    if (rawLastSeen is Map) {
      for (final entry in rawLastSeen.entries) {
        if (entry.key != null && entry.value != null) {
          lastSeenMap[entry.key.toString().toLowerCase()] = entry.value.toString();
        }
      }
    }

    return PresenceSnapshot(
      onlineUserIds: onlineSet,
      lastSeen: lastSeenMap,
    );
  }
}

class ChatSharedItem {
  final String kind; // 'media', 'file', 'link'
  final String key;
  final String messageId;
  final String senderId;
  final String createdAt;
  final ChatAttachment? attachment;
  final String? url;
  final bool isVideo;

  ChatSharedItem({
    required this.kind,
    required this.key,
    required this.messageId,
    required this.senderId,
    required this.createdAt,
    this.attachment,
    this.url,
    this.isVideo = false,
  });

  factory ChatSharedItem.fromJson(Map<String, dynamic> json) {
    final attRaw = json['attachment'];
    return ChatSharedItem(
      kind: json['kind']?.toString() ?? 'file',
      key: json['key']?.toString() ?? '',
      messageId: json['messageId']?.toString() ?? json['message_id']?.toString() ?? '',
      senderId: json['senderId']?.toString() ?? json['sender_id']?.toString() ?? '',
      createdAt: json['createdAt']?.toString() ?? json['created_at']?.toString() ?? '',
      attachment: attRaw is Map<String, dynamic> ? ChatAttachment.fromJson(attRaw) : null,
      url: json['url']?.toString(),
      isVideo: json['isVideo'] == true || json['is_video'] == true,
    );
  }
}

class ChatSharedPage {
  final List<ChatSharedItem> items;
  final bool hasMore;
  final String? nextBefore;

  /// Chỉ khi hỏi bằng `after` (trang cũ đến mới): mốc của trang mới hơn kế tiếp; null khi hết.
  final String? nextAfter;

  ChatSharedPage({
    required this.items,
    this.hasMore = false,
    this.nextBefore,
    this.nextAfter,
  });

  factory ChatSharedPage.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final items = rawItems is List
        ? rawItems.whereType<Map<String, dynamic>>().map(ChatSharedItem.fromJson).toList()
        : <ChatSharedItem>[];
    return ChatSharedPage(
      items: items,
      hasMore: json['hasMore'] == true || json['has_more'] == true,
      nextBefore: json['nextBefore']?.toString() ?? json['next_before']?.toString(),
      nextAfter: json['nextAfter']?.toString() ?? json['next_after']?.toString(),
    );
  }
}

class ChatAttachmentUrl {
  final String url;
  final String expiresAt;

  ChatAttachmentUrl({required this.url, required this.expiresAt});

  factory ChatAttachmentUrl.fromJson(Map<String, dynamic> json) {
    return ChatAttachmentUrl(
      url: json['url']?.toString() ?? '',
      expiresAt: json['expiresAt']?.toString() ?? json['expires_at']?.toString() ?? '',
    );
  }
}



