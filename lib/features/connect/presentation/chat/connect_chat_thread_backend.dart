import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../../call/domain/call_launch_inbox.dart';
import '../../../chat/data/models/chat_models.dart';
import '../../../chat/presentation/thread/chat_attachment_mime.dart';
import '../../../chat/presentation/thread/chat_thread_backend.dart';
import '../../../chat/presentation/thread/core_chat_thread_backend.dart' show ChatUploadFailure;
import '../../../chat/presentation/widgets/sheets/chat_thread_search_sheet.dart';
import '../../data/connect_chat_mapper.dart';
import '../../domain/connect_models.dart';
import '../../domain/connect_repositories.dart';
import 'connect_chat_sheets.dart';
import 'connect_group_info_screen.dart';

/// Chọn tệp để đính kèm (thay được khi test). Trả (tên, nội dung).
typedef ConnectFilePicker = Future<List<({String name, List<int> bytes})>> Function({required bool imagesOnly});

Future<List<({String name, List<int> bytes})>> _defaultPicker({required bool imagesOnly}) async {
  final files = await FilePicker.pickFiles(type: imagesOnly ? FileType.image : FileType.any);
  final out = <({String name, List<int> bytes})>[];
  for (final f in files) {
    out.add((name: f.name, bytes: await f.readAsBytes()));
  }
  return out;
}

/// Nguồn thứ ba của `ChatThreadBackend` (cạnh chat nội bộ và chat công việc): hội thoại kênh khách SVN Connect, NGANG BẰNG chat nội bộ:
/// trả lời, sửa/thu hồi, cảm xúc, ghim tin, chuyển tiếp (chỉ trong kênh khách), @nhắc, tệp/ảnh, nhãn dán, vị trí, nhắc hẹn, tìm tin,
/// đã nhận/đã xem, đang gõ, cuộn tải thêm, quản lý nhóm theo vai trò. Dùng chung cho hai phía: KHÁCH (`selfId` = mã người tham gia của
/// khách trong doanh nghiệp) và NHÂN VIÊN trong tab "Khách hàng" (`selfId` = mã nhân viên). Không gọi API ERP nào: mọi thứ qua
/// [ConnectChatRepository]. Không có ghi chú nội bộ (không nằm trong DTO tin nhắn).
class ConnectChatThreadBackend extends ChatThreadBackend {
  ConnectChatThreadBackend({
    required this.repository,
    required this.conversationId,
    required String title,
    required this.selfId,
    List<ConnectParticipant> participants = const [],
    this.maxUploadBytes = 25 * 1024 * 1024,
    ConnectFilePicker? picker,
    this.isGroup = false,
    this.onLeftGroup,
  }) : _picker = picker ?? _defaultPicker,
       _participants = List.of(participants),
       conversation = ChatConversation(
         id: conversationId,
         kind: kConnectConversationKind,
         title: title,
         memberIds: [for (final p in participants) p.id],
         memberCount: participants.length,
         createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true).toIso8601String(),
       );

  final ConnectChatRepository repository;
  final String conversationId;
  final String selfId;
  final int maxUploadBytes;
  final bool isGroup;

  /// Gọi khi người dùng rời nhóm từ màn thông tin nhóm (để đóng màn chat).
  final VoidCallback? onLeftGroup;
  final ConnectFilePicker _picker;
  List<ConnectParticipant> _participants;
  ChatMessagePageData? _cache;

  @override
  final ChatConversation conversation;

  // Chat kênh khách để lại dòng "Tin nhắn đã được thu hồi" như chat nội bộ.
  @override
  bool get tombstoneOnRecall => true;
  @override
  bool get supportsMentionAll => false;
  @override
  bool get usesStaffDirectory => false;
  @override
  String? get selfParticipantId => selfId;
  @override
  List<ChatPerson>? get participantDirectory => [for (final p in _participants) connectParticipantToPerson(p)];

  /// @nhắc: các thành viên khác trong hội thoại (không có danh bạ toàn nhân viên ERP).
  @override
  List<ChatPerson>? get mentionPeople => [for (final p in _participants) if (p.id != selfId) connectParticipantToPerson(p)];

  // Chức năng tuỳ nguồn: bản API thật chưa có nhắc hẹn / nhãn dán / vị trí thì ẩn thay vì lỗi (`ConnectChatCapabilities`).
  @override
  bool get supportsStickers => repository.capabilities.stickers;
  @override
  bool get supportsLocation => repository.capabilities.location;
  @override
  bool get supportsReminders => repository.capabilities.reminders;
  @override
  bool get hasMessageReminder => repository.capabilities.reminders;

  /// Tiêu đề nhóm bấm được -> thông tin nhóm (vai trò, thêm/bớt, link mời, rời nhóm). Chat 1-1 không có.
  @override
  Future<void> Function(BuildContext context)? get onHeaderTap => isGroup
      ? (context) async {
          final left = await Navigator.of(context).push<bool>(
            MaterialPageRoute(builder: (_) => ConnectGroupInfoScreen(repository: repository, conversationId: conversationId, selfId: selfId)),
          );
          if (left == true) onLeftGroup?.call();
        }
      : null;

  @override
  ChatMessagePageData? cachedPage() => _cache;

  ChatMessagePageData _map(ConnectMessagePage page) {
    if (page.participants.isNotEmpty) _participants = List.of(page.participants);
    return connectPageToChat(page, conversation);
  }

  @override
  Future<ChatMessagePageData?> loadLatest() async {
    try {
      return _cache = _map(await repository.loadMessages(conversationId));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ChatMessagePageData?> loadOlder(String beforeId) async {
    try {
      return _map(await repository.loadMessages(conversationId, beforeId: beforeId));
    } catch (_) {
      return null;
    }
  }

  Future<ChatSendResult> _send(Future<ConnectMessage> Function() call) async {
    try {
      return ChatSendResult(message: connectMessageToChat(await call()));
    } catch (_) {
      return const ChatSendResult(errorMessage: 'Không gửi được tin nhắn. Vui lòng thử lại.');
    }
  }

  @override
  Future<ChatSendResult> send({
    required String body,
    required List<String> mentions,
    String? replyToId,
    required List<String> attachmentIds,
    required String clientId,
  }) => _send(
    () => repository.sendMessage(
      conversationId: conversationId,
      body: body,
      attachmentIds: attachmentIds,
      clientId: clientId,
      replyToId: replyToId,
      mentions: mentions,
    ),
  );

  @override
  Future<ChatSendResult> sendSticker({required String sticker, String? replyToId, required String clientId}) =>
      _send(() => repository.sendMessage(conversationId: conversationId, body: '', clientId: clientId, replyToId: replyToId, sticker: sticker));

  /// Vị trí tĩnh. Chia sẻ trực tiếp (có hạn) cần API realtime riêng nên chưa có: gửi như vị trí tĩnh.
  @override
  Future<ChatSendResult> sendLocation({
    required double lat,
    required double lng,
    double? accuracy,
    String? label,
    int? liveMinutes,
    required String clientId,
  }) => _send(
    () => repository.sendMessage(
      conversationId: conversationId,
      body: label ?? '',
      clientId: clientId,
      location: ConnectLocation(lat: lat, lng: lng, label: label, accuracy: accuracy),
    ),
  );

  @override
  Future<ChatEditResult> edit(String messageId, String body, List<String> mentions) async {
    try {
      final m = await repository.editMessage(messageId, body, mentions: mentions);
      return (message: connectMessageToChat(m), error: null);
    } catch (_) {
      return (message: null, error: 'Không sửa được tin nhắn.');
    }
  }

  @override
  Future<bool> remove(String messageId) async {
    try {
      await repository.recallMessage(messageId);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<ChatMessage?> react(String messageId, String? reaction) async {
    try {
      return connectMessageToChat(await repository.reactToMessage(messageId, reaction));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ChatPinResult> setPinned(String messageId, {required bool pinned}) async {
    try {
      final pins = await repository.setMessagePinned(conversationId, messageId, pinned);
      return (
        pins: [for (final p in pins) ChatPinnedMessage(message: connectMessageToChat(p.message), pinnedBy: p.pinnedBy, pinnedAt: p.pinnedAt.toUtc().toIso8601String())],
        error: null,
      );
    } catch (_) {
      return (pins: null, error: 'Không ghim được tin nhắn.');
    }
  }

  @override
  Future<List<ChatAttachment>> pickAndUpload(BuildContext context, {required bool imagesOnly}) async {
    final files = await _picker(imagesOnly: imagesOnly);
    if (files.isEmpty) return const [];
    final uploaded = <ChatAttachment>[];
    var failed = 0;
    for (final f in files) {
      if (f.bytes.isEmpty || f.bytes.length > maxUploadBytes) {
        failed++;
        continue;
      }
      try {
        final a = await repository.uploadAttachment(
          conversationId: conversationId,
          bytes: f.bytes,
          fileName: f.name,
          contentType: guessChatMimeType(f.name),
        );
        uploaded.add(connectAttachmentToChat(a));
      } catch (_) {
        failed++;
      }
    }
    if (failed > 0) throw ChatUploadFailure(failed);
    return uploaded;
  }

  @override
  Set<String> get pasteImageTypes => const {'image/png', 'image/jpeg', 'image/gif', 'image/webp'};

  @override
  Future<({ChatAttachment? attachment, String? error})> uploadPasted(List<int> bytes, String mimeType) async {
    try {
      final a = await repository.uploadAttachment(
        conversationId: conversationId,
        bytes: bytes,
        fileName: pastedImageFileName(mimeType),
        contentType: mimeType,
      );
      return (attachment: connectAttachmentToChat(a), error: null);
    } catch (_) {
      return (attachment: null, error: 'Không tải được ảnh vừa dán.');
    }
  }

  @override
  void markRead(String lastMessageId) {
    unawaited(repository.markRead(conversationId, lastMessageId).catchError((_) {}));
  }

  Timer? _viewingTimer;
  bool _disposedViewing = false;

  /// Nhịp "đang xem" mỗi 15 giây khi màn chat mở: máy chủ không đẩy thông báo cho hội thoại khách đang xem.
  void _beat() {
    if (_disposedViewing) return;
    unawaited(repository.markViewing(conversationId).catchError((_) {}));
    _viewingTimer = Timer(const Duration(seconds: 15), _beat);
  }

  @override
  VoidCallback subscribe(ChatThreadListener listener) {
    _disposedViewing = false;
    _viewingTimer?.cancel();
    _beat();
    final sub = repository.events().where((e) => e.conversationId == conversationId).listen((e) {
      switch (e.kind) {
        case ConnectEventKind.message:
        case ConnectEventKind.conversation:
          listener.onChanged(ChatThreadSignal(ChatThreadChange.reload, messageId: e.messageId, actorUserId: e.participantId));
        case ConnectEventKind.read:
          listener.onChanged(ChatThreadSignal(ChatThreadChange.read, actorUserId: e.participantId));
        case ConnectEventKind.typing:
          final who = e.participantId;
          if (who != null && who != selfId) listener.onTyping(who, e.typing);
      }
    });
    return () {
      _disposedViewing = true;
      _viewingTimer?.cancel();
      unawaited(sub.cancel());
    };
  }

  @override
  void emitTyping(bool typing) {
    unawaited(repository.sendTyping(conversationId, typing).catchError((_) {}));
  }

  @override
  List<ChatMember> applyRead(List<ChatMember> members, List<ChatMessage> messages, ChatThreadSignal signal) {
    final who = signal.actorUserId;
    if (who == null) return members;
    final now = DateTime.now().toUtc().toIso8601String();
    return [
      for (final m in members)
        if (m.userId == who) ChatMember(userId: m.userId, role: m.role, lastReadAt: now, lastDeliveredAt: now) else m,
    ];
  }

  @override
  Future<String?> openSearch(BuildContext context) => showChatThreadSearchSheet(
    context,
    search: (q, {before}) async {
      final page = await repository.searchMessages(conversationId, q, beforeId: before);
      return (messages: [for (final m in page.messages) connectMessageToChat(m)], hasMore: page.hasMore);
    },
  );

  @override
  Future<void> forward(BuildContext context, ChatMessage message) async {
    final ok = await showConnectForwardSheet(context, repository: repository, messageId: message.id, currentConversationId: conversationId);
    if (ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã chuyển tiếp tin nhắn.'), behavior: SnackBarBehavior.floating));
    }
  }

  @override
  Future<void> openReminders(BuildContext context, {ChatMessage? message}) => showConnectRemindersSheet(
    context,
    repository: repository,
    conversationId: conversationId,
    messageId: message?.id,
    initialTitle: (message?.body.trim().isNotEmpty ?? false) ? message!.body.trim() : null,
  );

  /// Nút "Gọi" họp bằng link (chỉ nhân viên, chỉ NHÓM khách: hội thoại 1-1 gọi thoại/video thật qua `ConnectCallButtons`).
  @override
  List<Widget> headerActions(BuildContext context) => !repository.capabilities.calls || !isGroup
      ? const []
      : [
          IconButton(
            key: const Key('callButton'),
            tooltip: 'connect.chat.call'.tr(),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: const Icon(Icons.videocam_outlined, size: 22, color: Color(0xFF475569)),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              try {
                final code = await repository.startCall(conversationId, title: conversation.title ?? '');
                if (code.isNotEmpty) CallLaunchInbox.putMeeting(code);
              } catch (_) {
                messenger.showSnackBar(SnackBar(content: Text('connect.inbox.error'.tr())));
              }
            },
          ),
        ];

  @override
  Future<String?> attachmentUrl(ChatAttachment attachment) => repository.attachmentUrl(attachment.id);

  @override
  Future<String?> attachmentDownloadUrl(ChatAttachment attachment) => repository.attachmentUrl(attachment.id, download: true);

  /// Bấm tên/avatar người gửi: kênh khách không mở chat riêng với người khác (cô lập, khách không thấy danh bạ).
  @override
  Future<ChatConversation?> openDirect(String userId) async => null;
}
