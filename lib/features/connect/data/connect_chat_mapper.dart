import '../../chat/data/models/chat_location.dart';
import '../../chat/data/models/chat_models.dart';
import '../domain/connect_models.dart';

/// Chuyển mô hình kênh khách sang mô hình khung chat dùng chung (`ChatMessage`, `ChatConversation`...).
/// Nguồn thứ ba của `ChatThreadBackend`: dữ liệu ERP và dữ liệu khách không lẫn vào nhau.
const String kConnectConversationKind = 'connect';

String _iso(DateTime t) => t.toUtc().toIso8601String();

String connectRoleName(ConnectRole r) => switch (r) {
  ConnectRole.owner => 'owner',
  ConnectRole.deputy => 'deputy',
  ConnectRole.member => 'member',
};

ConnectRole connectRoleOf(String? name) => switch (name) {
  'owner' => ConnectRole.owner,
  'deputy' => ConnectRole.deputy,
  _ => ConnectRole.member,
};

ChatAttachment connectAttachmentToChat(ConnectAttachment a) => ChatAttachment(
  id: a.id,
  fileName: a.fileName,
  contentType: a.contentType,
  sizeBytes: a.sizeBytes,
  isImage: a.isImage,
);

/// Trang mục chia sẻ của kênh khách sang dạng của màn "Ảnh/Video, File, Link" chat nội bộ.
ChatSharedPage connectSharedPageToChat(ConnectSharedPage p) => ChatSharedPage(
  items: [
    for (final it in p.items)
      ChatSharedItem(
        kind: it.kind.name,
        key: it.key,
        messageId: it.messageId,
        senderId: it.senderId,
        createdAt: _iso(it.createdAt),
        attachment: it.attachment == null ? null : connectAttachmentToChat(it.attachment!),
        url: it.url,
        isVideo: it.isVideo,
      ),
  ],
  hasMore: p.hasMore,
  nextBefore: p.nextBefore,
  nextAfter: p.nextAfter,
);

/// Tin đã tự xoá (phía nhân viên): một dòng "Tin đã tự xoá" kiểu tin thu hồi, không nội dung/tệp/cảm xúc/trích dẫn, không thao tác được.
ChatMessage _autoDeletedToChat(ConnectMessage m) => ChatMessage(
  id: m.id,
  conversationId: m.conversationId,
  senderId: m.senderId,
  body: kChatAutoDeletedText,
  isDeleted: true,
  createdAt: _iso(m.createdAt),
  updatedAt: _iso(m.updatedAt ?? m.createdAt),
);

/// Tin bị quản trị gỡ: như tin thu hồi nhưng câu "Tin nhắn đã bị gỡ".
ChatMessage _moderatedToChat(ConnectMessage m) => ChatMessage(
  id: m.id,
  conversationId: m.conversationId,
  senderId: m.senderId,
  body: kChatModeratedText,
  isDeleted: true,
  createdAt: _iso(m.createdAt),
  updatedAt: _iso(m.updatedAt ?? m.createdAt),
);

ChatMessage connectMessageToChat(ConnectMessage m) => m.autoDeleted ? _autoDeletedToChat(m) : m.moderated ? _moderatedToChat(m) : ChatMessage(
  id: m.id,
  conversationId: m.conversationId,
  senderId: m.senderId,
  kind: m.call != null ? 'call' : (m.erpCard != null ? 'erp_card' : (m.isSystem ? 'system' : 'text')),
  call: m.call,
  systemEvent: m.systemEvent,
  erpCard: m.erpCard,
  body: m.body,
  mentions: m.mentions,
  sticker: m.sticker,
  location: m.location == null
      ? null
      : ChatLocation(
          lat: m.location!.lat,
          lng: m.location!.lng,
          accuracy: m.location!.accuracy,
          label: m.location!.label,
          startedAt: m.createdAt,
          updatedAt: m.createdAt,
        ),
  replyTo: m.replyTo == null
      ? null
      : ChatReplyPreview(
          id: m.replyTo!.id,
          senderId: m.replyTo!.senderId,
          excerpt: m.replyTo!.excerpt,
          isDeleted: m.replyTo!.isDeleted,
          hasAttachments: m.replyTo!.hasAttachments,
          text: m.replyTo!.text,
          attachment: m.replyTo!.attachment == null ? null : ChatReplyAttachment.of(connectAttachmentToChat(m.replyTo!.attachment!)),
          attachmentIndex: m.replyTo!.attachmentIndex,
          attachmentCount: m.replyTo!.attachmentCount,
        ),
  attachments: [for (final a in m.attachments) connectAttachmentToChat(a)],
  reactions: [for (final e in m.reactions.entries) ChatReactionSummary(reaction: e.key, userIds: List.of(e.value))],
  isDeleted: m.isDeleted,
  isEdited: m.isEdited,
  createdAt: _iso(m.createdAt),
  updatedAt: _iso(m.updatedAt ?? m.createdAt),
);

ChatPerson connectParticipantToPerson(ConnectParticipant p) => ChatPerson(id: p.id, fullName: p.displayName, email: '');

ChatConversation connectConversationToChat(ConnectConversation c) => ChatConversation(
  id: c.id,
  kind: kConnectConversationKind,
  title: c.title,
  memberIds: [for (final p in c.participants) p.id],
  memberCount: c.participants.length,
  myRole: connectRoleName(c.myRole),
  muted: c.muted,
  pinnedAt: c.pinned ? _iso(c.lastMessageAt ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)) : null,
  markedUnread: c.markedUnread,
  unreadCount: c.unreadCount,
  lastMessageAt: c.lastMessageAt == null ? null : _iso(c.lastMessageAt!),
  createdAt: _iso(c.lastMessageAt ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)),
);

ChatMessagePageData connectPageToChat(ConnectMessagePage page, ChatConversation conversation) {
  DateTime? readOf(String id) {
    for (final r in page.readMarkers) {
      if (r.participantId == id) return r.lastReadAt;
    }
    return null;
  }

  DateTime? deliveredOf(String id) {
    for (final r in page.readMarkers) {
      if (r.participantId == id) return r.lastDeliveredAt;
    }
    return null;
  }

  return ChatMessagePageData(
    messages: [for (final m in page.messages) connectMessageToChat(m)],
    members: [
      for (final p in page.participants)
        ChatMember(
          userId: p.id,
          role: connectRoleName(p.role),
          lastReadAt: readOf(p.id) == null ? null : _iso(readOf(p.id)!),
          lastDeliveredAt: deliveredOf(p.id) == null ? null : _iso(deliveredOf(p.id)!),
        ),
    ],
    pins: [
      for (final p in page.pins) ChatPinnedMessage(message: connectMessageToChat(p.message), pinnedBy: p.pinnedBy, pinnedAt: _iso(p.pinnedAt)),
    ],
    hasMore: page.hasMore,
  );
}
