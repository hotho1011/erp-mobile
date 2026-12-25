import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../../core/realtime/realtime_service.dart';
import '../../data/models/chat_models.dart';
import '../providers/chat_provider.dart';
import '../../data/services/chat_service.dart';
import '../../data/services/chat_image_compress.dart';
import '../../data/services/chat_upload_source.dart';
import '../widgets/sheets/chat_forward_sheet.dart';
import '../widgets/sheets/chat_reminders_sheet.dart';
import '../widgets/sheets/chat_thread_search_sheet.dart';
import 'chat_attachment_mime.dart';
import 'chat_thread_backend.dart';

/// Nguồn dữ liệu chat nội bộ (`/api/platform/v1/chat`): 1-1, nhóm và cuộc chung "Tất cả nội bộ".
class CoreChatThreadBackend extends ChatThreadBackend {
  final ChatService _service;
  final ChatProvider _chat;
  @override
  final ChatConversation conversation;
  int _pollCount = 0;

  CoreChatThreadBackend({required this.conversation, required ChatProvider chat, ChatService? service})
    : _chat = chat,
      _service = service ?? ChatService();

  @override
  bool get tombstoneOnRecall => true;

  @override
  bool get supportsMentionAll => conversation.kind == 'group' || conversation.kind == 'company';

  @override
  bool get hasInfoScreen => true;

  @override
  ChatMessagePageData? cachedPage() => _chat.getCachedThread(conversation.id);

  @override
  Future<ChatMessagePageData?> loadLatest() async {
    _pollCount++;
    if (_pollCount % 3 == 0) unawaited(_chat.loadPresence(silent: true));
    final page = await _service.getMessagesPage(conversation.id);
    _chat.setCachedThread(conversation.id, page);
    return page;
  }

  @override
  Future<ChatMessagePageData?> loadOlder(String beforeId) =>
      _service.getMessagesPage(conversation.id, before: beforeId);

  @override
  bool get supportsReplyToAttachment => true;

  @override
  Future<ChatSendResult> send({
    required String body,
    required List<String> mentions,
    String? replyToId,
    String? replyToAttachmentId,
    required List<String> attachmentIds,
    required String clientId,
  }) => _service.sendMessageWithStatus(
    conversation.id,
    body,
    mentions: mentions,
    replyToId: replyToId,
    replyToAttachmentId: replyToAttachmentId,
    attachmentIds: attachmentIds,
    clientId: clientId,
  );

  @override
  bool get supportsLocation => true;

  @override
  Future<ChatSendResult> sendLocation({
    required double lat,
    required double lng,
    double? accuracy,
    String? label,
    int? liveMinutes,
    required String clientId,
  }) => _service.sendLocation(conversation.id, lat: lat, lng: lng, accuracy: accuracy, label: label, liveMinutes: liveMinutes, clientId: clientId);

  @override
  bool get supportsStickers => true;

  @override
  Future<ChatSendResult> sendSticker({required String sticker, String? replyToId, String? replyToAttachmentId, required String clientId}) =>
      _service.sendSticker(conversation.id, sticker, replyToId: replyToId, replyToAttachmentId: replyToAttachmentId, clientId: clientId);

  @override
  Future<ChatEditResult> edit(String messageId, String body, List<String> mentions) async {
    final updated = await _service.editMessage(messageId, body, mentions: mentions);
    return (message: updated, error: null);
  }

  @override
  Future<bool> remove(String messageId) => _service.recallMessage(messageId);

  @override
  Future<ChatMessage?> react(String messageId, String? reaction) => _service.reactToMessage(messageId, reaction);

  @override
  Future<ChatPinResult> setPinned(String messageId, {required bool pinned}) =>
      pinned ? _service.pinMessage(messageId) : _service.unpinMessage(messageId);

  @override
  Future<List<ChatAttachment>> pickAndUpload(BuildContext context, {required bool imagesOnly}) async {
    // Nút "Ảnh, video": chọn cả ảnh lẫn video. iPhone trả bản tương thích (ảnh HEIC thành JPEG, video HEVC thành H.264) để
    // máy Android và web xem được.
    final files = await FilePicker.pickFiles(
      type: imagesOnly ? FileType.media : FileType.any,
      darwinOptions: const DarwinOptions(assetRepresentationMode: DarwinAssetRepresentationMode.compatible),
    );
    if (files.isEmpty) return const [];
    final uploaded = <ChatAttachment>[];
    final errors = <String>[];
    // Lần lượt từng tệp, đọc theo luồng; đang có cuộc gọi thì tải chậm lại để cuộc gọi không giật.
    for (final file in files) {
      final size = file.lengthSync() ?? await file.length() ?? 0;
      final contentType = chatUploadContentType(file.name);
      // Nút "Ảnh, video": ảnh được nén trước khi tải lên (nút "Tệp" gửi nguyên bản).
      final compressed = imagesOnly && chatImageWorthCompressing(fileName: file.name, contentType: contentType, sizeBytes: size)
          ? await compressChatImage(await file.readAsBytes(), fileName: file.name, contentType: contentType)
          : null;
      final result = await _service.uploadAttachmentFrom(
        conversationId: conversation.id,
        source: compressed != null
            ? ChatUploadSource.bytes(compressed.bytes, fileName: compressed.fileName, contentType: compressed.contentType)
            : ChatUploadSource(
                fileName: file.name,
                contentType: contentType,
                sizeBytes: size,
                open: file.readAsByteStream,
              ),
      );
      final attachment = result.attachment;
      if (attachment != null) {
        uploaded.add(attachment);
      } else {
        errors.add(result.error ?? '${file.name}: không tải lên được.');
      }
    }
    if (errors.isNotEmpty) throw ChatUploadFailure(errors.length, uploaded: uploaded, messages: errors);
    return uploaded;
  }

  @override
  Set<String> get pasteImageTypes => const {'image/png', 'image/jpeg', 'image/gif', 'image/webp'};

  @override
  Future<({ChatAttachment? attachment, String? error})> uploadPasted(List<int> bytes, String mimeType) async {
    final attachment = await _service.uploadAttachment(
      conversationId: conversation.id,
      bytes: bytes,
      fileName: pastedImageFileName(mimeType),
      contentType: mimeType,
    );
    return (attachment: attachment, error: attachment == null ? 'Không tải được ảnh vừa dán.' : null);
  }

  // Tin nhắn thoại: chat nội bộ nhận tệp âm thanh như mọi đính kèm.
  @override
  bool get supportsVoiceMessages => true;

  @override
  Future<({ChatAttachment? attachment, String? error})> uploadVoice({required List<int> bytes, required String fileName, required String contentType}) async {
    final attachment = await _service.uploadAttachment(conversationId: conversation.id, bytes: bytes, fileName: fileName, contentType: contentType);
    return (attachment: attachment, error: attachment == null ? 'Không gửi được tin nhắn thoại.' : null);
  }

  @override
  void markRead(String lastMessageId) {
    // Bớt ngay số chưa đọc của lần mở đầu (giao diện phản hồi tức thì), một lần thôi: tin mới đến khi đang mở chat không trừ lặp.
    if (!_readOnce && conversation.unreadCount > 0) _chat.decrementUnread(conversation.unreadCount);
    _readOnce = true;
    // Máy chủ ghi "đã đọc" xong thì tải lại số chưa đọc và danh sách: dấu chưa đọc ở dòng hội thoại tắt ngay, không đợi lần làm mới sau.
    unawaited(_service.markRead(conversation.id, lastMessageId).then((_) => _chat.refreshAfterRead()));
  }

  bool _readOnce = false;

  @override
  void afterSent() => unawaited(_chat.loadConversations(silent: true));

  @override
  VoidCallback subscribe(ChatThreadListener listener) {
    final offChanged = RealtimeService.instance.listen('core.chat.changed', (data) {
      final change = data['change']?.toString() ?? '';
      // `prefs.changed`, `delivered`, `read` không cần tải lại trang tin nhắn.
      if (change == 'prefs.changed' || change == 'delivered' || change == 'read') return;
      if (data['conversationId']?.toString() == conversation.id) {
        listener.onChanged(const ChatThreadSignal(ChatThreadChange.reload));
      }
    }, onReconnected: listener.onReconnected);
    final offTyping = RealtimeService.instance.listen('core.chat.typing', (data) {
      if (data['conversationId']?.toString() != conversation.id) return;
      final uid = data['userId']?.toString() ?? '';
      if (uid.isEmpty) return;
      listener.onTyping(uid, data['typing'] == true);
    });
    // Cuộc gọi của hội thoại này kết thúc: máy chủ ghi thẻ cuộc gọi chậm một nhịp và người gọi KHÔNG nhận `core.chat.changed`
    // cho tin đó, nên tải lại hai lần (sau 1,5 s và 4 s) để thẻ hiện ra mà không phải thoát ra vào lại.
    final callTimers = <Timer>[];
    final offCall = RealtimeService.instance.listen('call.state', (data) {
      if (data['status']?.toString() != 'ended' || data['conversationId']?.toString() != conversation.id) return;
      for (final timer in callTimers) {
        timer.cancel();
      }
      callTimers
        ..clear()
        ..addAll([
          for (final delay in const [1500, 4000])
            Timer(Duration(milliseconds: delay), () {
              listener.onChanged(const ChatThreadSignal(ChatThreadChange.reload));
              unawaited(_chat.loadConversations(silent: true));
            }),
        ]);
    });
    return () {
      offChanged();
      offTyping();
      offCall();
      for (final timer in callTimers) {
        timer.cancel();
      }
    };
  }

  @override
  void emitTyping(bool typing) {
    RealtimeService.instance.emit('core-chat.typing', {'conversationId': conversation.id, 'typing': typing});
  }

  @override
  Future<String?> openSearch(BuildContext context) => showChatThreadSearchSheet(
    context,
    search: (q, {before}) => _service.searchMessages(conversation.id, q, before: before),
  );

  @override
  Future<void> forward(BuildContext context, ChatMessage message) => showChatForwardSheet(
    context,
    message: message,
    currentConversationId: conversation.id,
    forward: (ids) => _service.forwardMessage(message.id, ids),
  ).then((_) {});

  @override
  Future<void> openReminders(BuildContext context, {ChatMessage? message}) => showChatRemindersSheet(
    context,
    conversationId: conversation.id,
    initialMessageId: message?.id,
    initialTitle: (message?.body.trim().isNotEmpty ?? false) ? message!.body.trim() : null,
  );

  @override
  Future<String?> attachmentUrl(ChatAttachment attachment) => _service.getAttachmentUrl(attachment.id);

  @override
  Future<String?> attachmentDownloadUrl(ChatAttachment attachment) =>
      _service.getAttachmentUrl(attachment.id, download: true);

  @override
  Future<({String? url, String? error})> attachmentPdfPreview(ChatAttachment attachment) =>
      _service.getAttachmentPdfPreview(attachment.id);
}

/// Một số tệp không tải lên được (hiện thông báo kèm số lượng).
class ChatUploadFailure implements Exception {
  final int count;

  /// Các tệp vẫn tải lên được trong cùng lượt (không bỏ phí khi chỉ một tệp lỗi).
  final List<ChatAttachment> uploaded;

  /// Lời báo lỗi theo từng tệp (`tên: lý do`).
  final List<String> messages;

  const ChatUploadFailure(this.count, {this.uploaded = const [], this.messages = const []});
}
