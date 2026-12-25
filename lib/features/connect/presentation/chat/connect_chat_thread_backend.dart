import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../../call/domain/call_launch_inbox.dart';
import '../../../chat/data/models/chat_models.dart';
import '../../../chat/data/services/chat_image_compress.dart';
import '../../../chat/presentation/thread/chat_attachment_mime.dart';
import '../../../chat/presentation/thread/chat_thread_backend.dart';
import '../../../chat/presentation/thread/chat_thread_card_hooks.dart';
import '../../../chat/presentation/thread/core_chat_thread_backend.dart' show ChatUploadFailure;
import '../../../chat/presentation/widgets/sheets/chat_thread_search_sheet.dart';
import '../../call/connect_goi_hop_api.dart';
import '../../call/connect_meeting_chat_card.dart';
import '../../data/connect_chat_mapper.dart';
import '../../data/api/connect_http.dart' show ConnectApiException;
import '../../domain/connect_message_actions.dart';
import '../../domain/connect_models.dart';
import '../../domain/connect_repositories.dart';
import '../crm/connect_erp_chat_binding.dart';
import 'connect_chat_sheets.dart';
import 'connect_composer_triggers.dart';
import 'connect_quick_replies.dart';
import 'connect_saved_messages.dart';
import 'connect_group_info_screen.dart';
import '../../data/api/connect_w3_api.dart';
import '../../domain/connect_w3_models.dart';
import '../w3/connect_group_events.dart';
import 'package:power_quality_analysis/core/theme/web_theme/web_palette.g.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/brand_slot_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/mobile_icon_slots.dart';

/// Mã "người gõ" ẩn danh ở dòng "đang nhập" (nhân viên mà khách chưa được biết: máy chủ gửi `actorId: null`, không tên).
const String connectAnonymousTypingId = 'connect-typing-anonymous';

/// Chọn tệp để đính kèm (thay được khi test). Trả (tên, nội dung).
typedef ConnectFilePicker = Future<List<({String name, List<int> bytes})>> Function({required bool imagesOnly});

Future<List<({String name, List<int> bytes})>> _defaultPicker({required bool imagesOnly}) async {
  // Ảnh và video (máy chủ nhận video); iPhone trả bản tương thích (HEIC thành JPEG, HEVC thành H.264).
  final files = await FilePicker.pickFiles(
    type: imagesOnly ? FileType.media : FileType.any,
    darwinOptions: const DarwinOptions(assetRepresentationMode: DarwinAssetRepresentationMode.compatible),
  );
  final out = <({String name, List<int> bytes})>[];
  for (final f in files) {
    out.add((name: f.name, bytes: await f.readAsBytes()));
  }
  return out;
}

/// Nguồn thứ ba của `ChatThreadBackend` (cạnh chat nội bộ và chat công việc): hội thoại kênh khách ERP Connect, NGANG BẰNG chat nội bộ:
/// trả lời, sửa/thu hồi, cảm xúc, ghim tin, chuyển tiếp (chỉ trong kênh khách), @nhắc, tệp/ảnh, nhãn dán, vị trí, nhắc hẹn, tìm tin,
/// đã nhận/đã xem, đang gõ, cuộn tải thêm, quản lý nhóm theo vai trò. Dùng chung cho hai phía: KHÁCH (`selfId` = mã người tham gia của
/// khách trong doanh nghiệp) và NHÂN VIÊN trong tab "Khách hàng" (`selfId` = mã nhân viên). Không gọi API ERP nào: mọi thứ qua
/// [ConnectChatRepository]. Không có ghi chú nội bộ (không nằm trong DTO tin nhắn).
class ConnectChatThreadBackend extends ChatThreadBackend with ChatThreadCardHooks {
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
    this.onRead,
    this.onDirectInfo,
    this.onOpenMessage,
    ConnectConversation? initialConversation,
    ConnectGroupW3Api? w3Api,
    this.erp,
  }) : _picker = picker ?? _defaultPicker,
       _w3Api = w3Api,
       _participants = List.of(participants),
       _state = initialConversation,
       _baseTitle = title,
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

  /// Gọi sau khi máy chủ đã ghi "đã đọc" (nhân viên: làm mới ngay số chưa đọc ở huy hiệu chat, tab, mục Khách hàng).
  final VoidCallback? onRead;

  /// Chat 1-1: bấm tiêu đề mở màn thông tin (khách: thông tin hội thoại; nhân viên: thông tin khách). Null là tiêu đề không bấm được.
  final Future<void> Function(BuildContext context, ConnectChatThreadBackend backend)? onDirectInfo;

  /// Mở tin [messageId] ở hội thoại KHÁC (bấm "Xem trong cuộc trò chuyện" ở "Tin nhắn đã lưu"); null = chỉ nhảy trong hội thoại này.
  final Future<void> Function(BuildContext context, String conversationId, String messageId)? onOpenMessage;

  /// Thẻ nghiệp vụ ERP (đơn hàng, hoá đơn, hợp đồng, công nợ, khuyến mãi...) và bảng chọn "#" của ô soạn. Null = không có (vẽ tin thẻ như chữ).
  final ConnectErpChatBinding? erp;

  @override
  Widget? buildMessageCard(BuildContext context, ChatMessage message, {required bool isMe, required VoidCallback refresh}) =>
      erp?.buildCard(context, conversationId, message, isMe: isMe, refresh: refresh);

  @override
  bool get supportsHashRefs => erp != null && composerLockedReason == null;

  @override
  String? get hashComposerHint => erp?.composerHint;

  @override
  Future<bool> openHashPicker(BuildContext context, {String query = ''}) async => erp == null ? false : erp!.openPicker(context, conversationId, query: query);

  /// Trạng thái hội thoại mới nhất (giải tán, thiết lập nhóm, vai trò, tên gợi nhớ): khoá ô soạn và tên đầu khung theo đó.
  ConnectConversation? _state;
  String? _liveTitle;
  final String _baseTitle;
  final ValueNotifier<int> _ui = ValueNotifier<int>(0);
  bool _uiDisposed = false;

  ConnectConversation? get state => _state;

  /// API phần W3 (sự kiện nhóm, lịch nhóm) theo đúng phía của [repository]; null khi nguồn không hỗ trợ.
  ConnectGroupW3Api? _w3Api;
  bool _w3Resolved = false;
  ConnectGroupW3Api? get w3Api {
    if (!_w3Resolved) {
      _w3Resolved = true;
      _w3Api ??= ConnectGroupW3Api.forRepository(repository);
    }
    return _w3Api;
  }

  /// Cập nhật trạng thái hội thoại (màn thông tin đổi tên gợi nhớ, nhóm giải tán...): đầu khung và ô soạn vẽ lại.
  void applyConversation(ConnectConversation c) {
    final before = (composerLockedReason, _liveTitle);
    _state = c;
    // 1-1: tên gợi nhớ nếu có, không thì giữ tên lúc mở (khách: tên nhân viên phụ trách). Nhóm: tên nhóm mới nhất.
    _liveTitle = c.isGroup ? c.title : (c.hasAlias ? c.alias!.trim() : _baseTitle);
    if (!_uiDisposed && before != (composerLockedReason, _liveTitle)) _ui.value++;
  }

  @override
  Listenable? get uiChanges => _ui;

  @override
  String? get liveTitle => _liveTitle;

  /// Nhóm đã giải tán: chỉ xem lịch sử. Nhóm tắt "thành viên gửi tin": chỉ trưởng/phó gửi.
  @override
  String? get composerLockedReason {
    final c = _state;
    if (c == null) return null;
    if (c.isDissolved) return 'connect.group.dissolved_notice'.tr();
    if (c.isGroup && !connectMayPost(c.myRole, c.groupSettings)) return 'connect.group.post_locked'.tr();
    return null;
  }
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

  /// Tiêu đề nhóm bấm được -> thông tin nhóm (vai trò, thêm/bớt, link mời, rời nhóm, giải tán...). Chat 1-1: màn thông tin [onDirectInfo].
  @override
  Future<void> Function(BuildContext context)? get onHeaderTap => isGroup
      ? (context) async {
          final left = await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => ConnectGroupInfoScreen(repository: repository, conversationId: conversationId, selfId: selfId, onConversationChanged: applyConversation),
            ),
          );
          if (left == true) onLeftGroup?.call();
        }
      : (onDirectInfo == null ? null : (context) => onDirectInfo!(context, this));

  @override
  ChatMessagePageData? cachedPage() => _cache;

  ChatMessagePageData _map(ConnectMessagePage page) {
    for (final m in page.messages) {
      if (m.saved) {
        _saved.add(m.id);
      } else {
        _saved.remove(m.id);
      }
    }
    if (page.participants.isNotEmpty) _participants = List.of(page.participants);
    final c = page.conversation;
    if (c != null) applyConversation(c);
    return connectPageToChat(page, conversation);
  }

  @override
  void dispose() {
    _uiDisposed = true;
    _ui.dispose();
    super.dispose();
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
  bool get supportsReplyToAttachment => true;

  @override
  Future<ChatSendResult> send({
    required String body,
    required List<String> mentions,
    String? replyToId,
    String? replyToAttachmentId,
    required List<String> attachmentIds,
    required String clientId,
  }) => _send(
    () => repository.sendMessage(
      conversationId: conversationId,
      body: body,
      attachmentIds: attachmentIds,
      clientId: clientId,
      replyToId: replyToId,
      replyToAttachmentId: replyToAttachmentId,
      mentions: mentions,
    ),
  );

  @override
  Future<ChatSendResult> sendSticker({required String sticker, String? replyToId, String? replyToAttachmentId, required String clientId}) => _send(
    () => repository.sendMessage(
      conversationId: conversationId,
      body: '',
      clientId: clientId,
      replyToId: replyToId,
      replyToAttachmentId: replyToAttachmentId,
      sticker: sticker,
    ),
  );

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
      if (f.bytes.isEmpty) {
        failed++;
        continue;
      }
      try {
        final contentType = guessChatMimeType(f.name);
        // Nút "Ảnh, video": ảnh được nén trước khi tải lên (nút "Tệp" gửi nguyên bản); giới hạn dung lượng tính theo bản gửi đi.
        final compressed = imagesOnly ? await compressChatImage(f.bytes, fileName: f.name, contentType: contentType) : null;
        if ((compressed?.bytes.length ?? f.bytes.length) > maxUploadBytes) {
          failed++;
          continue;
        }
        final a = await repository.uploadAttachment(
          conversationId: conversationId,
          bytes: compressed?.bytes ?? f.bytes,
          fileName: compressed?.fileName ?? f.name,
          contentType: compressed?.contentType ?? contentType,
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

  // Tin nhắn thoại (mẫu composer 🎤): máy chủ nhận tệp âm thanh như mọi đính kèm. Dùng chung đường tải đính kèm của kênh khách.
  @override
  bool get supportsVoiceMessages => true;

  @override
  Future<({ChatAttachment? attachment, String? error})> uploadVoice({required List<int> bytes, required String fileName, required String contentType}) async {
    try {
      final a = await repository.uploadAttachment(conversationId: conversationId, bytes: bytes, fileName: fileName, contentType: contentType);
      return (attachment: connectAttachmentToChat(a), error: null);
    } catch (_) {
      return (attachment: null, error: 'Không gửi được tin nhắn thoại.');
    }
  }

  @override
  void markRead(String lastMessageId) {
    unawaited(repository.markRead(conversationId, lastMessageId).then((_) => onRead?.call()).catchError((_) {}));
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
    _loadMessageSettings();
    _disposedViewing = false;
    _viewingTimer?.cancel();
    _beat();
    Timer? broadReload;
    final sub = repository.events().where((e) => e.conversationId == conversationId || e.conversationId.isEmpty).listen((e) {
      // Tín hiệu chung tới nhân viên (không kèm mã hội thoại): tin/hội thoại đổi thì tải lại khung đang mở (gom nhịp), "đã đọc" chung bỏ qua.
      if (e.conversationId.isEmpty) {
        if (e.kind == ConnectEventKind.message || e.kind == ConnectEventKind.conversation) {
          broadReload?.cancel();
          broadReload = Timer(const Duration(milliseconds: 350), () => listener.onChanged(const ChatThreadSignal(ChatThreadChange.reload)));
        }
        return;
      }
      switch (e.kind) {
        case ConnectEventKind.message:
        case ConnectEventKind.conversation:
          listener.onChanged(ChatThreadSignal(ChatThreadChange.reload, messageId: e.messageId, actorUserId: e.participantId));
        case ConnectEventKind.read:
          listener.onChanged(ChatThreadSignal(ChatThreadChange.read, actorUserId: e.participantId));
        case ConnectEventKind.typing:
          final who = e.participantId;
          // Tín hiệu của chính mình (máy chủ không gửi lại, phòng hờ): bỏ qua.
          if (who != null && who.toLowerCase() == selfId.toLowerCase()) return;
          // Nhân viên khách chưa được biết (`actorId: null`): một "người gõ" ẩn danh, hiện "Đang soạn tin...".
          final key = who ?? connectAnonymousTypingId;
          _typingNames[key] = who == null ? '' : _typingName(who, e.actorType, e.actorName);
          listener.onTyping(key, e.typing);
      }
    });
    return () {
      _disposedViewing = true;
      _viewingTimer?.cancel();
      broadReload?.cancel();
      unawaited(sub.cancel());
    };
  }

  @override
  void emitTyping(bool typing) {
    unawaited(repository.sendTyping(conversationId, typing).catchError((_) {}));
  }

  /// Tên người đang gõ theo mã (đã tra lúc nhận tín hiệu); rỗng = ẩn danh.
  final Map<String, String> _typingNames = {};

  /// Tra người gõ theo LOẠI + mã (`actorType` + `actorId`): thành viên hội thoại đúng loại, không thì tên máy chủ gửi kèm.
  String _typingName(String id, String? actorType, String? serverName) {
    final staff = actorType == null ? null : actorType == 'staff';
    for (final p in _participants) {
      if (p.id.toLowerCase() == id.toLowerCase() && (staff == null || p.isStaff == staff) && p.displayName.trim().isNotEmpty) return p.displayName;
    }
    final n = (serverName ?? '').trim();
    if (n.isNotEmpty) return n;
    return staff == true ? 'Nhân viên' : 'Khách';
  }

  @override
  String? typingNameOf(String userId) => _typingNames[userId];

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

  /// Thẻ sự kiện nhóm (tin hệ thống `{type: 'group.event', eventId}`, mẫu màn 22) hoặc thẻ cuộc họp online
  /// (lời mời / nhắc giờ / huỷ / biên bản, tin hệ thống `connect.meeting`, mẫu màn 14).
  @override
  Widget? systemCard(BuildContext context, ChatMessage message) {
    // Thẻ cuộc họp online (m6) trước.
    final meeting = connectMeetingChatCardFor(message);
    if (meeting != null) return meeting;
    // Thẻ sự kiện nhóm (m3).
    final eventId = connectGroupEventIdOf(message.systemEvent);
    final api = w3Api;
    if (eventId == null || api == null) return null;
    return ConnectGroupEventCard(key: ValueKey('groupEvent_$eventId'), api: api, conversationId: conversationId, eventId: eventId, fallback: message.body);
  }

  /// 📅 Lịch nhóm ở đầu khung chat nhóm (hai phía, mẫu màn 22).
  /// 📅 "Lịch nhóm & sự kiện" (nhóm, hai phía): mục trong menu "⋯" của thanh đầu.
  ChatThreadMenuAction _calendarAction(ConnectGroupW3Api api) => ChatThreadMenuAction(
    id: 'calendar',
    label: 'Lịch nhóm & sự kiện',
    slot: MobileIconSlots.connectGroupCalendar,
    icon: LucideIcons.calendarDays,
    run: (ctx) async {
      final c = _state;
      final canCreate = c == null || (!c.isDissolved && connectMayPin(c.myRole, c.groupSettings));
      await showConnectGroupCalendar(ctx, api: api, conversationId: conversationId, groupTitle: _liveTitle ?? _baseTitle, canCreate: canCreate);
      return null;
    },
  );

  /// Nút "Gọi" họp bằng link (chỉ nhân viên, chỉ NHÓM khách: hội thoại 1-1 gọi thoại/video thật qua `ConnectCallButtons`).
  @override
  List<Widget> headerActions(BuildContext context) => _callActions(context);

  /// Nút "Gọi" họp bằng link; có máy chủ họp thật (đợt 23/12, `ConnectGoiHop.staff()`) thì ẩn (nhóm gọi thật + "Họp online" thay thế).
  List<Widget> _callActions(BuildContext context) => !repository.capabilities.calls || !isGroup || ConnectGoiHop.staff() != null
      ? const []
      : [
          IconButton(
            key: const Key('callButton'),
            tooltip: 'connect.chat.call'.tr(),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: BrandSlotIcon.lucide(MobileIconSlots.connectActionCallLink, LucideIcons.video, size: 22, color: WebPalette.neutral600),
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

  // ---------------------------------------------------------------- Thao tác tin theo mẫu màn 12 (web W2)

  /// Nguồn có thao tác tin nhắn (bản API thật và mock); nguồn giả trong test không có thì menu giữ như cũ.
  ConnectMessageActions? get messageActions => repository is ConnectMessageActions ? repository as ConnectMessageActions : null;

  /// Phía nhân viên (`/api/platform/v1/connect`).
  bool get staffSide => messageActions?.messageActionsStaffSide ?? false;

  final Set<String> _saved = {};
  int _recallWindow = kConnectDefaultRecallWindowMinutes;
  bool _recallLate = false;
  bool _settingsLoaded = false;

  void _loadMessageSettings() {
    final a = messageActions;
    if (a == null || _settingsLoaded) return;
    _settingsLoaded = true;
    unawaited(a.messageSettings().then((v) {
      _recallWindow = v.recallWindowMinutes;
      _recallLate = v.canRecallLate;
    }).catchError((Object _) {}));
  }

  static String _errorText(Object e, String fallback) => e is ConnectApiException && (e.message ?? '').trim().isNotEmpty ? e.message!.trim() : fallback;

  @override
  bool get extendedMessageMenu => messageActions != null;

  @override
  bool isMessageSaved(String messageId) => _saved.contains(messageId);

  @override
  Future<String?> setMessageSaved(String messageId, bool saved) async {
    final a = messageActions;
    if (a == null) return super.setMessageSaved(messageId, saved);
    try {
      final now = await a.setMessageSaved(messageId, saved);
      now ? _saved.add(messageId) : _saved.remove(messageId);
      return null;
    } catch (e) {
      return _errorText(e, 'Không lưu được tin nhắn.');
    }
  }

  @override
  Future<String?> hideForMe(String messageId) async {
    final a = messageActions;
    if (a == null) return super.hideForMe(messageId);
    try {
      await a.hideMessage(messageId);
      _saved.remove(messageId);
      return null;
    } catch (e) {
      return _errorText(e, 'Không xoá được tin nhắn.');
    }
  }

  @override
  Future<String?> markUnreadFrom(String messageId) async {
    final a = messageActions;
    if (a == null) return super.markUnreadFrom(messageId);
    try {
      await a.markUnreadFrom(messageId);
      onRead?.call();
      return null;
    } catch (e) {
      return _errorText(e, 'Không đánh dấu chưa đọc được.');
    }
  }

  @override
  int get recallWindowMinutes => messageActions == null ? 0 : _recallWindow;

  @override
  bool get canRecallLate => _recallLate;

  @override
  Future<String?> recall(String messageId) async {
    try {
      await repository.recallMessage(messageId);
      _saved.remove(messageId);
      return null;
    } catch (e) {
      return _errorText(e, 'Không thể thu hồi tin nhắn.');
    }
  }

  @override
  String get recalledText => kConnectRecalledText;

  @override
  bool get receiptsInBubble => true;

  /// "10:42 ✔ / ✔✔ / ✔✔ Đã xem" trong bong bóng tin của mình (web `connectBubbleReceipt`).
  @override
  String? bubbleReceipt(ChatMessage message, List<ChatMember> members, String myUserId) {
    final at = DateTime.tryParse(message.createdAt);
    if (at == null) return null;
    final receipt = connectReceiptOf(at, [
      for (final m in members)
        ConnectReceiptMember(userId: m.userId, lastReadAt: m.lastReadAt == null ? null : DateTime.tryParse(m.lastReadAt!), lastDeliveredAt: m.lastDeliveredAt == null ? null : DateTime.tryParse(m.lastDeliveredAt!)),
    ], myUserId);
    return connectBubbleReceiptText(at, receipt.state);
  }

  /// Gợi ý ô soạn theo mẫu: khách màn 4, nhân viên màn 7. Có thẻ nghiệp vụ ERP (M4) thì dùng gợi ý "#" của nó (gắn đơn/chứng từ);
  /// không có thì gợi ý chung (nhân viên có thêm "/" chèn mẫu trả lời nhanh của M2).
  @override
  String? get composerHint => erp?.composerHint ?? (staffSide ? 'Trả lời… (gõ / để chèn mẫu, # để gắn chứng từ)' : 'Nhắn tin, gõ # để gắn đơn…');

  /// Tên khách cho biến `{ten_khach}` (1-1: khách đối diện; nhóm: để trống thành "anh/chị").
  String? get customerName {
    if (isGroup) return null;
    for (final p in _participants) {
      if (!p.isStaff && p.id != selfId) return p.displayName;
    }
    return null;
  }

  /// Tên của chính mình (biến `{ten_nhan_vien}`).
  String? get selfName {
    for (final p in _participants) {
      if (p.id.toLowerCase() == selfId.toLowerCase()) return p.displayName;
    }
    return null;
  }

  @override
  List<ChatComposerTrigger> get composerTriggers {
    final a = messageActions;
    if (a == null) return const [];
    final out = <String, ChatComposerTrigger>{};
    if (staffSide) out['/'] = connectQuickReplyTrigger(this, a);
    for (final e in ConnectComposerTriggers.of(staff: staffSide).entries) {
      out[e.key] = e.value(this);
    }
    return out.values.toList();
  }

  @override
  List<ChatThreadMenuAction> threadMenuActions(BuildContext context) {
    final calendar = isGroup && w3Api != null ? _calendarAction(w3Api!) : null;
    final a = messageActions;
    if (a == null) return [?calendar];
    return [
      ?calendar,
      ChatThreadMenuAction(
        id: 'saved',
        label: 'Tin nhắn đã lưu',
        slot: MobileIconSlots.connectToolsSavedMessages,
        icon: LucideIcons.star,
        run: (ctx) async {
          final pick = await Navigator.of(ctx).push<ConnectSavedPick>(
            MaterialPageRoute(
              builder: (_) => ConnectSavedMessagesScreen(
                sources: [ConnectSavedSource(key: 'self', actions: a, meId: selfId)],
                conversationId: conversationId,
                conversationTitle: liveTitle ?? _baseTitle,
                customerSide: !staffSide,
              ),
            ),
          );
          if (pick == null) return null;
          if (pick.conversationId == conversationId) return pick.messageId;
          final open = onOpenMessage;
          if (open != null && ctx.mounted) await open(ctx, pick.conversationId, pick.messageId);
          return null;
        },
      ),
      if (staffSide)
        ChatThreadMenuAction(
          id: 'quickReplies',
          label: 'Mẫu trả lời nhanh',
          slot: MobileIconSlots.connectToolsQuickReplies,
          icon: LucideIcons.messageSquareText,
          run: (ctx) async {
            await openConnectQuickRepliesManager(ctx, a);
            return null;
          },
        ),
    ];
  }

  /// Nhảy tới tin chưa tải: luồng "từ tin đó tới mới nhất" (tải lùi theo trang tới khi thấy, tối đa 10 trang).
  @override
  Future<ChatMessagePageData?> loadAround(String messageId) async {
    try {
      final pages = <ConnectMessagePage>[await repository.loadMessages(conversationId)];
      for (var i = 0; i < 10; i++) {
        if (pages.any((p) => p.messages.any((m) => m.id == messageId))) break;
        final oldest = pages.last.messages.isEmpty ? null : pages.last.messages.first.id;
        if (oldest == null || !pages.last.hasMore) return null;
        pages.add(await repository.loadMessages(conversationId, beforeId: oldest));
      }
      if (!pages.any((p) => p.messages.any((m) => m.id == messageId))) return null;
      final latest = pages.first;
      final merged = ConnectMessagePage(
        messages: [for (final p in pages.reversed) ...p.messages],
        participants: latest.participants,
        readMarkers: latest.readMarkers,
        pins: latest.pins,
        hasMore: pages.last.hasMore,
        conversation: latest.conversation,
      );
      return _map(merged);
    } catch (_) {
      return null;
    }
  }
}
