import '../widgets/chat_bubble_logic.dart';
import '../../../notifications/domain/chat_push_logic.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../core/realtime/realtime_service.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../../core/i18n/app_i18n.dart';
import '../../data/models/chat_models.dart';
import '../../data/services/chat_draft_store.dart';
import '../../data/services/chat_draft_logic.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../providers/chat_provider.dart';
import '../chat_call_hooks.dart';
import '../../../../core/utils/user_resolver.dart';
import '../../../../core/theme/colors.dart';
import '../../../../shared/widgets/user_avatar.dart';
import '../widgets/components/chat_attachment_widgets.dart';
import '../widgets/components/chat_image_gallery_source.dart';
import '../widgets/components/chat_location_widgets.dart';
import '../../data/services/live_location_service.dart';
import '../../domain/chat_location_logic.dart' show typedTextOfLocationMessage;
import '../widgets/components/chat_composer_extras.dart';
import '../widgets/components/chat_contact_card_widgets.dart';
import '../widgets/components/mention_text_controller.dart';
import '../widgets/sheets/contact_picker_sheet.dart';
import '../thread/chat_composer_menu_logic.dart';
import 'package:power_quality_analysis/shared/widgets/app_bottom_sheet.dart';
import '../thread/chat_contact_card.dart';
import '../widgets/components/chat_emoji_picker.dart';
import '../widgets/components/chat_sticker_widgets.dart';
import '../../domain/chat_sticker_logic.dart';
import '../widgets/components/chat_pinned_messages_bar.dart';
import '../widgets/sheets/group_info_sheet.dart';
import '../../domain/chat_group_logic.dart';
import '../thread/chat_thread_backend.dart';
import '../thread/chat_thread_parts.dart';
import '../thread/core_chat_thread_backend.dart';
import '../../../../core/lifecycle/polling_controller.dart';

/// Dựng thêm nút trên thanh tiêu đề khung chat cho [conversation] (`kind`: `direct`, `group`, `company`, `work`).
typedef ChatThreadHeaderActionsBuilder = List<Widget> Function(BuildContext context, ChatConversation conversation);

/// Khung chat kiểu Messenger dùng chung cho chat nội bộ và chat công việc / dự án.
/// [backend] null là chat nội bộ của [conversation]; chat công việc truyền `WorkChatThreadBackend`.
class ChatThreadScreen extends StatefulWidget {
  final ChatConversation conversation;
  final String title;
  final String? subtitle;
  final ChatThreadBackend? backend;

  /// Mở xong thì cuộn tới tin này (bấm thông báo / nhắc hẹn của một tin), tải thêm luồng nếu tin còn cũ.
  final String? initialMessageId;

  /// Nút thêm riêng cho một lần mở (đặt trước các nút mặc định).
  final List<Widget> trailingActions;

  /// Gom "Tìm tin" và "Nhắc hẹn" vào menu "⋯" để thanh tiêu đề còn chỗ cho nút gọi (khung chat SVN Connect). Mặc định như cũ.
  final bool toolsInMenu;

  /// Dải ngay dưới thanh tiêu đề (vd. trạng thái hội thoại khách + nút Nhận/Xong của nhân viên). Null = không có.
  final Widget? topBanner;

  /// ĐIỂM MÓC cho phân hệ khác gắn nút vào thanh tiêu đề MỌI khung chat (vd. nút gọi thoại/video của `lib/features/call`):
  /// gán một lần lúc khởi động, khung chat tự gọi khi dựng thanh tiêu đề. Trả rỗng cho cuộc không cần nút.
  static ChatThreadHeaderActionsBuilder? headerActionsHook;

  const ChatThreadScreen({
    super.key,
    required this.conversation,
    required this.title,
    this.subtitle,
    this.backend,
    this.initialMessageId,
    this.trailingActions = const [],
    this.topBanner,
    this.toolsInMenu = false,
  });

  @override
  State<ChatThreadScreen> createState() => _ChatThreadScreenState();
}

class _ChatThreadScreenState extends State<ChatThreadScreen> with WidgetsBindingObserver {
  late final ChatThreadBackend _backend;
  final MentionTextEditingController _textController = MentionTextEditingController();
  final ScrollController _scrollController = ScrollController();

  List<ChatMessage> _messages = [];
  List<ChatMember> _members = [];
  List<ChatPinnedMessage> _pins = [];
  bool _isLoading = true;
  bool _hasMore = false;
  bool _isLoadingMore = false;
  PollingController? _poll;

  final FocusNode _focusNode = FocusNode();
  ChatMessage? _replyTo;
  ChatMessage? _editingMessage;
  late ChatConversation _conv = widget.conversation;
  late String _groupTitle = widget.title;

  // Attachments, @mentions, Realtime & Typing
  final List<ChatAttachment> _pendingAttachments = [];
  bool _isUploadingAttachments = false;
  String? _mentionQuery;
  final Set<String> _selectedMentionIds = {};
  final Map<String, Timer> _typingTimers = {};
  VoidCallback? _unsubRealtime;
  Timer? _reloadTimer;
  DateTime? _lastTypingEmit;
  bool _atBottom = true;
  bool _unseenBelow = false;
  Timer? _stopTypingTimer;
  bool _showEmoji = false;

  // Nhãn dán: gợi ý khi gõ đúng một emoji / từ khoá ngắn, gõ tắt (`:)`) đổi thành emoji.
  ChatStickerCatalog? _stickerCatalog;
  List<ChatSticker> _suggestions = const [];
  TextEditingValue _prevComposer = TextEditingValue.empty;
  bool _converting = false;
  bool _jumpedToInitial = false;

  // Nháp tin nhắn (lưu theo hội thoại, như Zalo)
  final ChatDraftStore _drafts = ChatDraftStore.instance;
  Timer? _draftTimer;
  String? _pendingReplyId;
  bool _draftsReady = false;
  String get _draftScope => chatDraftScope('chat', widget.conversation.id);
  String get _editDraftScope => chatDraftScope('chat', widget.conversation.id, edit: true);

  @override
  void initState() {
    super.initState();
    ChatBubbleVisibility.enterChatScreen();
    // Đang xem cuộc này: tin mới của nó không phát thông báo đẩy; thông báo đang chờ của cuộc được gỡ.
    ChatActiveConversation.enter(widget.conversation.id);
    _backend =
        widget.backend ?? CoreChatThreadBackend(conversation: widget.conversation, chat: context.read<ChatProvider>());
    final cached = _backend.cachedPage();
    if (cached != null) {
      _messages = List<ChatMessage>.from(cached.messages);
      _members = cached.members;
      _hasMore = cached.hasMore;
      _isLoading = false;
      _scrollToBottom();
    }
    _scrollController.addListener(_onScroll);
    _textController.addListener(_onComposerTextChanged);
    if (_backend.supportsStickers) {
      ChatStickerCatalog.load().then((c) {
        if (mounted) setState(() => _stickerCatalog = c);
      }, onError: (_) {});
    }
    WidgetsBinding.instance.addObserver(this);
    unawaited(_restoreDraft());
    _subscribeRealtime();
    _loadMessages(silent: cached != null);
    _startPolling();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _backend.usesStaffDirectory) {
        final chat = context.read<ChatProvider>();
        unawaited(chat.loadAliases()); // mở lại màn hình thì lấy lại biệt danh mới nhất từ máy chủ
        if (chat.people.isEmpty) {
          chat.loadPeople();
        }
      }
    });
  }

  void _subscribeRealtime() {
    _unsubRealtime = _backend.subscribe(
      ChatThreadListener(
        onChanged: _onThreadSignal,
        onTyping: _onTypingSignal,
        onReconnected: () {
          if (mounted) _scheduleReload();
        },
      ),
    );
  }

  /// Gộp các tín hiệu liền nhau (~300 ms) rồi tải lại trang mới nhất, như web.
  void _scheduleReload() {
    _reloadTimer?.cancel();
    _reloadTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) unawaited(_pollNewMessages());
    });
  }

  void _onThreadSignal(ChatThreadSignal signal) {
    if (!mounted) return;
    switch (signal.change) {
      case ChatThreadChange.read:
        setState(() => _members = _backend.applyRead(_members, _messages, signal));
      case ChatThreadChange.deleted:
        final id = signal.messageId;
        if (id == null) return;
        setState(() {
          _messages = _messages.where((m) => m.id != id).toList();
          _pins = _pins.where((p) => p.message.id != id).toList();
        });
      case ChatThreadChange.reload:
        _scheduleReload();
    }
  }

  void _onTypingSignal(String uid, bool isTyping) {
    if (!mounted) return;
    final myId = _backend.selfParticipantId ?? context.read<AuthProvider>().userId ?? '';
    if (uid.toLowerCase() == myId.toLowerCase()) return;
    _typingTimers[uid]?.cancel();
    if (isTyping) {
      _typingTimers[uid] = Timer(const Duration(seconds: 4), () {
        if (mounted) {
          setState(() => _typingTimers.remove(uid));
        }
      });
    } else {
      _typingTimers.remove(uid);
    }
    setState(() {});
  }

  void _emitTyping(bool typing) {
    if (typing) {
      final now = DateTime.now();
      if (_lastTypingEmit == null || now.difference(_lastTypingEmit!).inMilliseconds >= 2000) {
        _lastTypingEmit = now;
        _backend.emitTyping(true);
      }
      _stopTypingTimer?.cancel();
      _stopTypingTimer = Timer(const Duration(milliseconds: 2500), () {
        _lastTypingEmit = null;
        _backend.emitTyping(false);
      });
    } else {
      _stopTypingTimer?.cancel();
      _stopTypingTimer = null;
      _lastTypingEmit = null;
      _backend.emitTyping(false);
    }
  }

  // ---- Nháp ----

  Future<void> _restoreDraft() async {
    final auth = context.read<AuthProvider>();
    final connectSelf = _backend.selfParticipantId;
    _drafts.bind(userId: connectSelf ?? auth.userId, tenantId: connectSelf != null ? 'connect' : auth.tenantId);
    await _drafts.ensureLoaded();
    if (!mounted) return;
    final stash = _drafts.attachmentsOf<ChatAttachment>(_draftScope);
    final edit = _drafts.get(_editDraftScope);
    final normal = _drafts.get(_draftScope);
    _draftsReady = true;
    setState(() {
      for (final a in stash) {
        if (!_pendingAttachments.any((x) => x.id == a.id)) _pendingAttachments.add(a);
      }
      if (_textController.text.isEmpty && edit == null && normal != null) {
        _applyNormalDraft(normal);
      }
    });
    _tryRestoreEdit(edit);
    _applyPendingReply();
  }

  void _setComposerText(String text) {
    _textController.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }

  void _applyNormalDraft(ChatDraft d) {
    _setComposerText(d.text);
    _selectedMentionIds
      ..clear()
      ..addAll(d.mentionIds);
    _pendingReplyId = d.replyToId;
  }

  /// Tin đang trả lời có thể chưa nằm trong trang đã tải: chờ tới khi thấy.
  void _applyPendingReply() {
    final id = _pendingReplyId;
    if (id == null || !mounted || _editingMessage != null) return;
    final msg = _messages.where((m) => m.id == id).firstOrNull;
    if (msg != null) {
      setState(() => _replyTo = msg);
      _pendingReplyId = null;
    }
  }

  void _tryRestoreEdit(ChatDraft? edit) {
    if (edit == null || edit.editMessageId == null || _editingMessage != null) return;
    final msg = _messages.where((m) => m.id == edit.editMessageId).firstOrNull;
    if (msg == null) return;
    if (!_canEditMessage(msg, true)) {
      unawaited(_drafts.remove(_editDraftScope));
      return;
    }
    setState(() {
      _editingMessage = msg;
      _replyTo = null;
      _setComposerText(edit.text);
    });
  }

  void _scheduleDraftSave() {
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 300), _persistDraftNow); // đã là debounce theo lần gõ cuối (không ghi mỗi 300ms); rời màn/ra nền thì ghi ngay
  }

  void _persistDraftNow() {
    _draftTimer?.cancel();
    _draftTimer = null;
    if (!_draftsReady) return;
    final text = _textController.text;
    if (_editingMessage != null) {
      unawaited(_drafts.save(_editDraftScope, text, editMessageId: _editingMessage!.id));
    } else {
      unawaited(
        _drafts.save(_draftScope, text, replyToId: _replyTo?.id ?? _pendingReplyId, mentionIds: _selectedMentionIds.toList()),
      );
    }
    _drafts.stashAttachments(_draftScope, List<Object>.from(_pendingAttachments));
  }

  /// Thoát chế độ sửa tin: bỏ nháp sửa, nạp lại nháp thường của hội thoại.
  void _leaveEditMode({bool dropEditDraft = true}) {
    if (dropEditDraft) unawaited(_drafts.remove(_editDraftScope));
    final normal = _drafts.get(_draftScope);
    setState(() {
      _editingMessage = null;
      if (normal != null) {
        _applyNormalDraft(normal);
      } else {
        _textController.clear();
      }
    });
    _applyPendingReply();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _persistDraftNow();
    }
  }

  void _onComposerTextChanged() {
    if (!_converting) {
      final converted = applyEmojiShortcut(_prevComposer, _textController.value);
      if (converted != null) {
        _converting = true;
        _textController.value = converted; // gọi lại hàm này một lần (đã bỏ qua đổi gõ tắt), phần còn lại chạy ở đó
        _converting = false;
        return;
      }
    }
    _prevComposer = _textController.value;
    _scheduleDraftSave();
    _refreshStickerSuggestions();
    final text = _textController.text;
    if (text.trim().isNotEmpty) {
      _emitTyping(true);
    } else {
      _emitTyping(false);
    }

    // Kiểm tra @mention autocomplete tại vị trí con trỏ
    final selection = _textController.selection;
    final cursor = selection.isValid && selection.baseOffset >= 0 ? selection.baseOffset : text.length;
    final beforeCursor = text.substring(0, cursor.clamp(0, text.length));
    final match = RegExp(r'(?:^|\s)@([^\s@]*)$').firstMatch(beforeCursor);
    final nextQuery = match?.group(1);
    if (nextQuery != _mentionQuery && mounted) {
      setState(() => _mentionQuery = nextQuery);
    }
  }

  void _refreshStickerSuggestions() {
    final catalog = _stickerCatalog;
    final next = (catalog == null || _editingMessage != null || !_backend.supportsStickers)
        ? const <ChatSticker>[]
        : suggestStickers(catalog, _textController.text);
    final same = next.length == _suggestions.length && [for (var i = 0; i < next.length; i++) next[i].id == _suggestions[i].id].every((e) => e);
    if (!same && mounted) setState(() => _suggestions = next);
  }

  /// Gửi nhãn dán ngay (bấm trong bảng hoặc ở hàng gợi ý); [fromSuggestion] thì xoá chữ đã gõ. Tin trả lời đang soạn được giữ làm tin gốc.
  Future<void> _sendSticker(String id, {bool fromSuggestion = false}) async {
    if (_isSendingMessage || !_backend.supportsStickers || !isChatStickerId(id)) return;
    final replyId = _replyTo?.id;
    final clientId = 'mob-stk-${DateTime.now().microsecondsSinceEpoch}-${widget.conversation.id.hashCode.abs()}';
    setState(() => _isSendingMessage = true);
    final result = await _backend.sendSticker(sticker: id, replyToId: replyId, clientId: clientId);
    if (!mounted) return;
    setState(() => _isSendingMessage = false);
    final sent = result.message;
    if (sent == null) {
      _snack(result.errorMessage ?? 'Không thể gửi nhãn dán, vui lòng thử lại.', error: true);
      return;
    }
    if (fromSuggestion) _textController.clear();
    setState(() {
      if (replyId != null) {
        _replyTo = null;
        _pendingReplyId = null;
      }
      _suggestions = const [];
      if (!_messages.any((m) => m.id == sent.id)) _messages.add(sent);
    });
    _scrollToBottom();
    _backend.afterSent();
  }

  void _insertMention(ChatPerson person) {
    final text = _textController.text;
    final selection = _textController.selection;
    final cursor = selection.isValid && selection.baseOffset >= 0 ? selection.baseOffset : text.length;
    final beforeCursor = text.substring(0, cursor.clamp(0, text.length));
    final afterCursor = text.substring(cursor.clamp(0, text.length));
    final insertLabel = person.id == kChatMentionAllId ? 'all' : person.fullName;
    final replaced = beforeCursor.replaceFirst(RegExp(r'@([^\s@]*)$'), '@$insertLabel ');
    _selectedMentionIds.add(person.id);
    // Tô xanh ngay từ lần vẽ đầu (trước khi giá trị ô đổi).
    if (person.id != kChatMentionAllId) _textController.addMention(person.fullName);
    _textController.value = TextEditingValue(
      text: replaced + afterCursor,
      selection: TextSelection.collapsed(offset: replaced.length),
    );
    setState(() => _mentionQuery = null);
    _focusNode.requestFocus();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final nearBottom = _scrollController.position.maxScrollExtent - _scrollController.position.pixels < 120;
    if (nearBottom != _atBottom || (nearBottom && _unseenBelow)) {
      setState(() {
        _atBottom = nearBottom;
        if (nearBottom) _unseenBelow = false;
      });
    }
    if (_scrollController.position.pixels <= 80 && _hasMore && !_isLoadingMore && _messages.isNotEmpty) {
      unawaited(_loadOlderMessages());
    }
  }

  Future<void> _loadOlderMessages() async {
    if (_isLoadingMore || !_hasMore || _messages.isEmpty) return;
    setState(() => _isLoadingMore = true);
    final prevMaxExtent = _scrollController.hasClients ? _scrollController.position.maxScrollExtent : 0.0;
    final prevPixels = _scrollController.hasClients ? _scrollController.position.pixels : 0.0;

    final page = await _backend.loadOlder(_messages.first.id);
    if (!mounted) return;
    if (page == null) {
      setState(() => _isLoadingMore = false);
      return;
    }
    final existingIds = _messages.map((m) => m.id).toSet();
    final older = page.messages.where((m) => !existingIds.contains(m.id)).toList();
    setState(() {
      _messages = mergeChatMessages(_messages, older, dropDeleted: !_backend.tombstoneOnRecall);
      _hasMore = page.hasMore;
      _isLoadingMore = false;
    });
    if (older.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          final delta = _scrollController.position.maxScrollExtent - prevMaxExtent;
          if (delta > 0) {
            _scrollController.jumpTo((prevPixels + delta).clamp(0.0, _scrollController.position.maxScrollExtent));
          }
        }
      });
    }
  }

  /// Nguồn ảnh của màn xem ảnh (ảnh trước/sau theo thời gian): chat nội bộ nạp cả cuộc bằng mục Ảnh/Video của hội thoại; chat công
  /// việc (chưa có mục đó) dùng ảnh của các tin đã tải và tải thêm tin cũ khi người xem tới ảnh đầu.
  ChatImageGallerySource _gallerySource(List<ChatGalleryImage> seed, List<ChatPerson> people) {
    String nameOf(String id) => chatSenderName(id, people);
    if (_conv.kind != 'work' && _backend.usesStaffDirectory) return ChatConversationGallery(conversationId: _conv.id, seed: seed, nameOf: nameOf);
    return ChatLoadedGallery(
      images: chatGalleryImagesOfMessages(_messages),
      nameOf: nameOf,
      olderLoader: () async {
        // Đang có lượt tải tin cũ khác (cuộn màn): chờ xong thay vì chồng thêm một lượt.
        while (_isLoadingMore && mounted) {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
        if (!mounted) return null;
        final before = _messages.length;
        if (_hasMore) await _loadOlderMessages();
        if (!mounted) return null;
        // Không thêm được tin nào dù còn tin cũ: lỗi mạng, dừng để khỏi gọi lại mãi.
        if (_hasMore && _messages.length == before) return null;
        return (images: chatGalleryImagesOfMessages(_messages), hasMore: _hasMore);
      },
    );
  }

  Future<void> _pickAndUploadAttachments({bool imagesOnly = false}) async {
    if (_isUploadingAttachments) return;
    setState(() => _isUploadingAttachments = true);
    try {
      final uploaded = await _backend.pickAndUpload(context, imagesOnly: imagesOnly);
      if (!mounted) return;
      setState(() {
        _isUploadingAttachments = false;
        for (final a in uploaded) {
          if (!_pendingAttachments.any((x) => x.id == a.id)) _pendingAttachments.add(a);
        }
      });
    } on ChatUploadFailure catch (e) {
      if (!mounted) return;
      setState(() => _isUploadingAttachments = false);
      _snack('Không thể tải lên ${e.count} tệp đính kèm', error: true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUploadingAttachments = false);
      _snack('Lỗi chọn tệp: $e');
    }
  }

  /// Chọn người trong danh bạ rồi gửi ngay thành danh thiếp (như Zalo).
  Future<void> _sendContactCard() async {
    if (_isSendingMessage) return;
    final card = await showChatContactPicker(context);
    if (card == null || !mounted) return;
    final clientId = 'mob-card-${DateTime.now().microsecondsSinceEpoch}-${widget.conversation.id.hashCode.abs()}';
    setState(() => _isSendingMessage = true);
    final result = await _backend.send(
      body: card.toMessageBody(),
      mentions: const [],
      replyToId: _replyTo?.id,
      attachmentIds: const [],
      clientId: clientId,
    );
    if (!mounted) return;
    setState(() => _isSendingMessage = false);
    if (result.ok) {
      setState(() {
        _replyTo = null;
        if (!_messages.any((m) => m.id == result.message!.id)) _messages.add(result.message!);
      });
      _scrollToBottom();
      _backend.afterSent();
    } else {
      _snack(result.errorMessage ?? 'Không thể gửi danh thiếp, vui lòng thử lại.', error: true);
    }
  }

  /// Chia sẻ vị trí / hành trình: chọn cách chia sẻ, gửi, và với chia sẻ trực tiếp thì bắt đầu theo dõi vị trí để cập nhật lên máy chủ.
  Future<void> _shareLocation() async {
    if (_isSendingMessage) return;
    final choice = await showShareLocationSheet(context, allowLive: widget.conversation.kind != 'company' && widget.conversation.kind != 'connect');
    if (choice == null || !mounted) return;
    final clientId = 'mob-loc-${DateTime.now().microsecondsSinceEpoch}-${widget.conversation.id.hashCode.abs()}';
    setState(() => _isSendingMessage = true);
    final result = await _backend.sendLocation(lat: choice.lat, lng: choice.lng, accuracy: choice.accuracy, label: choice.label, liveMinutes: choice.liveMinutes, clientId: clientId);
    if (!mounted) return;
    setState(() => _isSendingMessage = false);
    final sent = result.message;
    if (sent == null) {
      _snack(result.errorMessage ?? 'Không thể gửi vị trí, vui lòng thử lại.', error: true);
      return;
    }
    setState(() {
      if (!_messages.any((m) => m.id == sent.id)) _messages.add(sent);
    });
    _scrollToBottom();
    _backend.afterSent();
    final until = sent.location?.liveUntil;
    if (sent.location?.live == true && until != null) {
      final started = LiveLocationService.instance.start(LiveShare(conversationId: sent.conversationId, messageId: sent.id, liveUntil: until));
      if (!started) _snack('Thiết bị không theo dõi được vị trí nên không cập nhật vị trí trực tiếp.', error: true);
    }
  }

  void _snack(String text, {bool error = false, Color? color}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: color ?? (error ? Colors.redAccent : null),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _removePendingAttachment(String id) async {
    final att = _pendingAttachments.where((a) => a.id == id).firstOrNull;
    setState(() => _pendingAttachments.removeWhere((a) => a.id == id));
    if (att != null) await _backend.discardAttachment(att);
  }

  Future<void> _setGroupAvatarFromMessage(String attachmentId) async {
    final updated = await context.read<ChatProvider>().setGroupAvatar(_conv.id, attachmentId);
    if (!mounted) return;
    if (updated != null) {
      setState(() => _conv = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã đặt làm ảnh đại diện nhóm'), behavior: SnackBarBehavior.floating),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Không thể đặt ảnh đại diện nhóm'),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _startPolling() {
    // Realtime là kênh chính; polling 15s làm dự phòng khi socket tạm ngắt
    // Dừng khi app ở nền / màn hình bị che; 15 giây khi socket mất, 45 giây khi realtime đang nối tốt.
    _poll?.dispose();
    _poll = PollingController(
      name: 'chat_thread',
      interval: const Duration(seconds: 15),
      intervalResolver: () => RealtimeService.instance.isConnected ? const Duration(seconds: 45) : const Duration(seconds: 15),
      rescheduleOn: RealtimeService.instance.connection,
      onTick: () => mounted ? _pollNewMessages() : null,
    )..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final poll = _poll;
    if (poll != null) syncPollingVisibility(poll, context);
  }

  Future<void> _loadMessages({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() => _isLoading = true);
    }
    final page = await _backend.loadLatest();
    if (!mounted) return;
    if (page == null) {
      setState(() => _isLoading = false);
      return;
    }
    setState(() {
      _messages = List<ChatMessage>.from(page.messages);
      _members = page.members;
      // Nhóm: vai trò và thiết lập quản lý nhóm mới nhất (đổi quyền gửi tin, bổ nhiệm phó nhóm...).
      if (page.conversation != null && page.conversation!.id == _conv.id && _conv.kind == 'group') _conv = page.conversation!;
      _pins = page.pins;
      _hasMore = page.hasMore;
      _isLoading = false;
    });
    if (!silent) {
      _scrollToBottom();
    }
    _markLastRead();
    _jumpToInitialMessage();
    _applyPendingReply();
    _tryRestoreEdit(_drafts.get(_editDraftScope));
  }

  /// Mở từ thông báo của một tin: cuộn tới đúng tin đó (một lần), sau khi trang mới nhất đã vẽ.
  void _jumpToInitialMessage() {
    final id = widget.initialMessageId;
    if (_jumpedToInitial || id == null || id.isEmpty) return;
    _jumpedToInitial = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 350), () {
        if (mounted) unawaited(_scrollToMessageById(id));
      });
    });
  }

  void _toggleEmoji() {
    if (_showEmoji) {
      setState(() => _showEmoji = false);
      _focusNode.requestFocus();
    } else {
      _focusNode.unfocus();
      setState(() => _showEmoji = true);
    }
  }

  void _insertEmoji(String emoji) {
    _textController.value = insertAtCursor(_textController.value, emoji);
  }

  /// Dán / chèn ảnh từ bàn phím (Gboard, bộ nhớ tạm): tải lên rồi để vào hàng tệp chờ gửi, như web dán ảnh vào khung soạn.
  Future<void> _onContentInserted(KeyboardInsertedContent content) async {
    final bytes = content.data;
    final mime = content.mimeType.toLowerCase();
    if (bytes == null || bytes.isEmpty || !_backend.pasteImageTypes.contains(mime)) {
      _snack('Không dán được nội dung này, hãy dùng nút đính kèm.', error: true);
      return;
    }
    if (_isUploadingAttachments) return;
    setState(() => _isUploadingAttachments = true);
    final res = await _backend.uploadPasted(bytes, mime);
    if (!mounted) return;
    setState(() {
      _isUploadingAttachments = false;
      final a = res.attachment;
      if (a != null && !_pendingAttachments.any((x) => x.id == a.id)) _pendingAttachments.add(a);
    });
    if (res.attachment == null) _snack(res.error ?? 'Không tải được ảnh vừa dán.', error: true);
  }

  /// Tải lại trang mới nhất và GỘP vào danh sách đang hiện (giữ các tin cũ đã tải, bắt cả sửa/xoá/cảm xúc/ghim).
  Future<void> _pollNewMessages() async {
    final page = await _backend.loadLatest();
    if (!mounted || page == null) return;
    final merged = mergeChatMessages(_messages, page.messages, dropDeleted: !_backend.tombstoneOnRecall);
    final countChanged =
        merged.length != _messages.length ||
        (merged.isNotEmpty && _messages.isNotEmpty && merged.last.id != _messages.last.id);
    // `mergeChatMessages` giữ nguyên đối tượng tin không đổi nên so tham chiếu là đủ.
    final contentChanged = countChanged || merged.indexed.any((e) => !identical(e.$2, _messages[e.$1]));
    final membersChanged =
        page.members.length != _members.length ||
        page.members.any((pm) {
          final existing = _members.firstWhere(
            (m) => m.userId.toLowerCase() == pm.userId.toLowerCase(),
            orElse: () => ChatMember(userId: ''),
          );
          return existing.lastReadAt != pm.lastReadAt;
        });
    final pinsChanged =
        page.pins.length != _pins.length || page.pins.indexed.any((e) => e.$2.message.id != _pins[e.$1].message.id);
    if (!contentChanged && !membersChanged && !pinsChanged) return;
    setState(() {
      _messages = merged;
      _members = page.members;
      _pins = page.pins;
      if (countChanged && !_atBottom) _unseenBelow = true;
    });
    if (countChanged) {
      if (_atBottom) _scrollToBottom();
      _markLastRead();
    }
  }

  void _markLastRead() {
    if (_messages.isNotEmpty) _backend.markRead(_messages.last.id);
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String? _pendingClientId;
  bool _isSendingMessage = false;

  bool get _supportsMentionAll => _backend.supportsMentionAll;

  Future<void> _sendMessage() async {
    if (_isSendingMessage) return;
    final text = _textController.text.trim();
    if (text.isEmpty && _pendingAttachments.isEmpty) return;
    _emitTyping(false);

    // Check for @mentions & @all token (`00000000-0000-0000-0000-000000000000` chỉ cho nhóm & cuộc chung)
    final hasMentionAll =
        _supportsMentionAll &&
        (RegExp(r'(?:^|\s)@all(?=\s|$)', caseSensitive: false).hasMatch(text) ||
            _selectedMentionIds.contains(kChatMentionAllId));
    final mentionsSet = <String>{
      ..._selectedMentionIds.where((id) => id != kChatMentionAllId),
      if (hasMentionAll) kChatMentionAllId,
    };
    final mentions = mentionsSet.toList();

    // Mode: Edit message
    if (_editingMessage != null) {
      final msg = _editingMessage!;
      final msgId = msg.id;

      // Kiểm tra cửa sổ 15 phút đồng bộ với React & Backend (CHAT_EDIT_WINDOW_MINUTES = 15)
      if (!_canEditMessage(msg, true)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Chỉ có thể chỉnh sửa tin nhắn trong vòng 15 phút sau khi gửi.'),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
        _leaveEditMode();
        return;
      }

      _persistDraftNow();
      _leaveEditMode(dropEditDraft: false);

      final edited = await _backend.edit(msgId, text, mentions);
      final updated = edited.message;

      if (updated != null) unawaited(_drafts.remove(_editDraftScope));
      if (updated != null && mounted) {
        setState(() {
          final idx = _messages.indexWhere((m) => m.id == msgId);
          if (idx != -1) {
            _messages[idx] = updated;
          }
        });
      } else if (mounted) {
        _snack(edited.error ?? 'Không thể chỉnh sửa tin nhắn (đã quá 15 phút hoặc có lỗi xảy ra).', error: true);
      }
      return;
    }

    // Mode: Send new message (with stable clientId for idempotent retry & 429 protection)
    final replyId = _replyTo?.id;
    final attachmentIds = _pendingAttachments.map((a) => a.id).toList();
    final clientId = _pendingClientId ??=
        'mob-${DateTime.now().microsecondsSinceEpoch}-${widget.conversation.id.hashCode.abs()}';

    setState(() => _isSendingMessage = true);
    final result = await _backend.send(
      body: text,
      mentions: mentions,
      replyToId: replyId,
      attachmentIds: attachmentIds,
      clientId: clientId,
    );

    if (!mounted) {
      // Rời màn hình khi đang gửi: gửi xong thì bỏ nháp, lỗi thì giữ.
      if (result.ok) {
        unawaited(_drafts.remove(_draftScope));
        _drafts.stashAttachments(_draftScope, const []);
      }
      return;
    }
    setState(() => _isSendingMessage = false);

    if (result.ok) {
      _pendingClientId = null;
      _draftTimer?.cancel();
      _pendingReplyId = null;
      _textController.clear();
      unawaited(_drafts.remove(_draftScope));
      _drafts.stashAttachments(_draftScope, const []);
      setState(() {
        _replyTo = null;
        _mentionQuery = null;
        _pendingAttachments.clear();
        _selectedMentionIds.clear();
        if (!_messages.any((m) => m.id == result.message!.id)) {
          _messages.add(result.message!);
        }
      });
      _scrollToBottom();
      _backend.afterSent();
      if (result.droppedMentions.isNotEmpty) {
        _snack('chat.thread.dropped_mentions'.tr(), color: const Color(0xFFD97706));
      }
    } else {
      // Giữ nguyên nội dung, tệp và `_pendingClientId` để người dùng bấm gửi lại chống trùng.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.errorMessage ?? 'Không thể gửi tin nhắn, vui lòng thử lại.'),
          backgroundColor: result.rateLimited ? const Color(0xFFD97706) : Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// Giới hạn thời gian cho phép chỉnh sửa tin nhắn (15 phút, đồng bộ 1:1 với React Web ERP & Backend contracts)
  static const int chatEditWindowMinutes = 15;

  bool _canEditMessage(ChatMessage msg, bool isMe) {
    if (!isMe || msg.isDeleted || msg.sticker != null) return false;
    try {
      final createdAt = DateTime.parse(msg.createdAt).toUtc();
      final now = DateTime.now().toUtc();
      final diffMinutes = now.difference(createdAt).inMinutes;
      return diffMinutes < chatEditWindowMinutes;
    } catch (_) {
      return false;
    }
  }

  void _startReply(ChatMessage msg) {
    if (_editingMessage != null) _leaveEditMode();
    setState(() {
      _replyTo = msg;
      _pendingReplyId = null;
    });
    _scheduleDraftSave();
    _focusNode.requestFocus();
  }

  void _startEdit(ChatMessage msg) {
    if (_editingMessage == null) _persistDraftNow();
    setState(() {
      _editingMessage = msg;
      _replyTo = null;
      _textController.text = msg.body;
      _textController.selection = TextSelection.fromPosition(TextPosition(offset: _textController.text.length));
    });
    _focusNode.requestFocus();
  }

  /// Bấm avatar / tên người gửi: nhắn tin riêng với họ (web `onOpenDirect`).
  Future<void> _openDirectChat(String userId, String name) async {
    final conv = await _backend.openDirect(userId);
    if (!mounted) return;
    if (conv == null) {
      _snack('Không mở được cuộc trò chuyện.', error: true);
      return;
    }
    unawaited(context.read<ChatProvider>().loadConversations(silent: true));
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ChatThreadScreen(conversation: conv, title: name),
      ),
    );
  }

  void _copyMessage(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã sao chép tin nhắn'),
        duration: Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _toggleReaction(ChatMessage msg, String reaction, String myUserId) async {
    final existing = msg.reactions.firstWhere(
      (r) => r.reaction == reaction && r.userIds.contains(myUserId),
      orElse: () => ChatReactionSummary(reaction: '', userIds: []),
    );

    final bool removing = existing.reaction.isNotEmpty;
    final String? newReaction = removing ? null : reaction;

    // Optimistic local update
    setState(() {
      final idx = _messages.indexWhere((m) => m.id == msg.id);
      if (idx != -1) {
        final oldMsg = _messages[idx];
        final newReactions = <ChatReactionSummary>[];

        for (final r in oldMsg.reactions) {
          final filteredUsers = r.userIds.where((uid) => uid != myUserId).toList();
          if (filteredUsers.isNotEmpty || (r.reaction == reaction && !removing)) {
            newReactions.add(ChatReactionSummary(reaction: r.reaction, userIds: filteredUsers));
          }
        }

        if (!removing) {
          final existingIdx = newReactions.indexWhere((r) => r.reaction == reaction);
          if (existingIdx != -1) {
            final users = List<String>.from(newReactions[existingIdx].userIds);
            if (!users.contains(myUserId)) users.add(myUserId);
            newReactions[existingIdx] = ChatReactionSummary(reaction: reaction, userIds: users);
          } else {
            newReactions.add(ChatReactionSummary(reaction: reaction, userIds: [myUserId]));
          }
        }

        _messages[idx] = ChatMessage(
          id: oldMsg.id,
          conversationId: oldMsg.conversationId,
          senderId: oldMsg.senderId,
          kind: oldMsg.kind,
          body: oldMsg.body,
          mentions: oldMsg.mentions,
          systemEvent: oldMsg.systemEvent,
          call: oldMsg.call,
          replyTo: oldMsg.replyTo,
          attachments: oldMsg.attachments,
          reactions: newReactions,
          isDeleted: oldMsg.isDeleted,
          isEdited: oldMsg.isEdited,
          createdAt: oldMsg.createdAt,
          updatedAt: oldMsg.updatedAt,
        );
      }
    });

    final updated = await _backend.react(msg.id, newReaction);
    if (updated != null && mounted) {
      setState(() {
        final idx = _messages.indexWhere((m) => m.id == msg.id);
        if (idx != -1) {
          _messages[idx] = updated;
        }
      });
    }
  }

  Future<void> _togglePinMessage(ChatMessage msg) async {
    final alreadyPinned = _pins.any((p) => p.message.id == msg.id);
    final res = await _backend.setPinned(msg.id, pinned: !alreadyPinned);
    if (!mounted) return;
    if (res.pins != null) {
      setState(() => _pins = res.pins!);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(alreadyPinned ? 'Đã bỏ ghim tin nhắn.' : 'Đã ghim tin nhắn.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else if (res.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.error!),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _unpinById(String messageId) async {
    final res = await _backend.setPinned(messageId, pinned: false);
    if (!mounted) return;
    if (res.pins != null) {
      setState(() => _pins = res.pins!);
    } else if (res.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.error!),
          backgroundColor: const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _scrollToMessageById(String messageId) async {
    // Tin chưa tải (tìm thấy ở trang cũ): xin luồng "từ tin đó tới mới nhất" rồi gộp vào, như web.
    if (!_messages.any((m) => m.id == messageId)) {
      final page = await _backend.loadAround(messageId);
      if (!mounted) return;
      if (page == null) {
        _snack('chat.thread.jump_failed'.tr(), error: true);
        return;
      }
      setState(() {
        _messages = mergeChatMessages(_messages, page.messages, dropDeleted: !_backend.tombstoneOnRecall);
        _hasMore = page.hasMore || _hasMore;
        _atBottom = false;
      });
      await WidgetsBinding.instance.endOfFrame;
    }
    final idx = _messages.indexWhere((m) => m.id == messageId);
    if (idx < 0 || !_scrollController.hasClients || !mounted) return;
    final ratio = _messages.length <= 1 ? 0.0 : idx / (_messages.length - 1);
    final target = (_scrollController.position.maxScrollExtent * ratio).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    unawaited(
      _scrollController.animateTo(target, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic),
    );
  }

  Future<void> _handleRecall(ChatMessage msg) async {
    final recall = _backend.tombstoneOnRecall;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(recall ? 'Thu hồi tin nhắn' : 'Xóa tin nhắn'),
        content: Text(
          recall
              ? 'Bạn có chắc chắn muốn thu hồi tin nhắn này đối với mọi người?'
              : 'Bạn có chắc chắn muốn xóa tin nhắn này đối với mọi người? Tin sẽ biến mất hoàn toàn.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(recall ? 'Thu hồi' : 'Xóa', style: const TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );

    if (confirm != true) return;
    final ok = await _backend.remove(msg.id);
    if (!mounted) return;
    if (!ok) {
      _snack(recall ? 'Không thể thu hồi tin nhắn.' : 'Không xóa được tin nhắn.', error: true);
      return;
    }
    if (recall) {
      unawaited(_loadMessages());
      return;
    }
    // Chat công việc: xoá là biến mất luôn, không để lại dòng "đã thu hồi".
    setState(() {
      _messages = _messages.where((m) => m.id != msg.id).toList();
      _pins = _pins.where((p) => p.message.id != msg.id).toList();
      if (_replyTo?.id == msg.id) _replyTo = null;
    });
    if (_editingMessage?.id == msg.id) _leaveEditMode();
  }

  @override
  void dispose() {
    ChatBubbleVisibility.leaveChatScreen();
    ChatActiveConversation.leave(widget.conversation.id);
    WidgetsBinding.instance.removeObserver(this);
    _persistDraftNow();
    _emitTyping(false);
    _poll?.dispose();
    _reloadTimer?.cancel();
    _stopTypingTimer?.cancel();
    for (final t in _typingTimers.values) {
      t.cancel();
    }
    _typingTimers.clear();
    _unsubRealtime?.call();
    _scrollController.removeListener(_onScroll);
    _textController.removeListener(_onComposerTextChanged);
    _textController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    _backend.dispose();
    super.dispose();
  }

  void _openGroupInfo(String myUserId) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GroupInfoSheet(
          conversationId: _conv.id,
          initialTitle: _groupTitle,
          members: _members,
          fallbackMemberIds: _conv.memberIds,
          myUserId: myUserId,
          conversation: _conv,
          onRenamed: (newTitle) {
            if (mounted) {
              setState(() => _groupTitle = newTitle);
              context.read<ChatProvider>().loadConversations(silent: true);
            }
          },
          onMembersChanged: () {
            _loadMessages(silent: true);
            context.read<ChatProvider>().loadConversations(silent: true);
          },
          onLeftGroup: () {
            context.read<ChatProvider>().loadConversations(silent: true);
            if (mounted) Navigator.of(context).pop();
          },
          onHistoryCleared: () {
            if (mounted) {
              setState(() {
                _messages = [];
                _hasMore = false;
              });
            }
          },
          onConversationUpdated: (updated) {
            if (mounted) setState(() => _conv = updated);
          },
          pins: _pins,
          onJumpToMessage: (id) => unawaited(_scrollToMessageById(id)),
          onUnpin: _unpinById,
          onOpenDirect: _openDirectChat,
          onOpenConversation: (created) {
            if (!mounted) return;
            Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => ChatThreadScreen(conversation: created, title: created.title ?? 'Nhóm mới')),
            );
          },
          onHidden: () {
            if (mounted) Navigator.of(context).pop();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authUserId = context.select<AuthProvider, String>((a) => a.userId ?? '');
    final staffPeople = context.select<ChatProvider, List<ChatPerson>>((p) => p.people);
    final myUserId = _backend.selfParticipantId ?? authUserId;
    final people = _backend.participantDirectory ?? staffPeople;
    final mentionPeople = _backend.mentionPeople ?? chatMentionCandidates(_conv, _members, people);
    // Tô xanh tên đã chọn (kể cả khi khôi phục bản nháp: chỉ có mã người, tên lấy từ danh sách).
    final pickedNames = <String>{
      for (final p in [...mentionPeople, ...people])
        if (_selectedMentionIds.contains(p.id) && p.id != kChatMentionAllId) p.fullName,
    };
    if (!_textController.hasMentions(pickedNames, allowAll: _supportsMentionAll)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _textController.setMentions(pickedNames, allowAll: _supportsMentionAll);
      });
    }
    context.select<ChatProvider, PresenceSnapshot?>((p) => p.presence);
    context.select<ChatProvider, Map<String, String>>((p) => p.aliasesSnapshot); // biệt danh đổi → vẽ lại tiêu đề
    final chatProvider = context.read<ChatProvider>();

    // Xác định peerUserId cho cuộc trò chuyện 1-1
    String? peerUserId = widget.conversation.peerUserId;
    if ((peerUserId == null || peerUserId.isEmpty) && widget.conversation.kind == 'direct') {
      peerUserId = widget.conversation.memberIds.firstWhere(
        (id) => id.toLowerCase() != myUserId.toLowerCase(),
        orElse: () => '',
      );
    }

    final bool isPeerOnline = peerUserId != null && peerUserId.isNotEmpty && chatProvider.isUserOnline(peerUserId);

    // Xác định tiêu đề hiển thị
    String displayTitle = _groupTitle;
    if (widget.conversation.kind == 'direct' && peerUserId != null && peerUserId.isNotEmpty) {
      // Chat 1-1: tên gợi nhớ (đồng bộ với web/Trợ lý) > tên thật. Nhóm/@ vẫn dùng tên thật như web.
      final peerName = chatProvider.aliasOf(peerUserId) ?? chatSenderName(peerUserId, people);
      if (peerName.isNotEmpty && peerName != 'Người dùng') {
        displayTitle = peerName;
      }
    }

    // Xác định phụ đề hiển thị & trạng thái trực tuyến
    String displaySubtitle = widget.subtitle ?? '';
    bool isSubtitleOnline = false;

    if (widget.conversation.kind == 'company') {
      displaySubtitle = 'Tin nhắn gửi đến toàn bộ ${widget.conversation.memberCount} người trong công ty';
    } else if (widget.conversation.kind == 'group') {
      final onlineCount = widget.conversation.memberIds.where((m) => chatProvider.isUserOnline(m)).length;
      displaySubtitle = '${widget.conversation.memberCount} thành viên · $onlineCount đang trực tuyến';
    } else if (widget.conversation.kind == 'direct') {
      if (isPeerOnline) {
        displaySubtitle = 'Đang trực tuyến';
        isSubtitleOnline = true;
      } else {
        final lastSeen = peerUserId != null ? chatProvider.lastSeenOf(peerUserId) : null;
        if (lastSeen != null && lastSeen.isNotEmpty) {
          displaySubtitle = chatProvider.formatLastSeen(lastSeen);
        } else if (widget.subtitle != null && widget.subtitle!.isNotEmpty) {
          displaySubtitle = widget.subtitle!;
        } else {
          displaySubtitle = 'Ngoại tuyến';
        }
      }
    }

    final headerOpensTarget = !_backend.hasInfoScreen && _backend.onHeaderTap != null;

    // Tìm tin nhắn cuối cùng của chính mình để hiển thị trạng thái "Đã xem" / "Đã gửi"
    ChatMessage? lastOwnMsg;
    for (int i = _messages.length - 1; i >= 0; i--) {
      final m = _messages[i];
      final isSystemMsg = m.kind == 'system' || (m.body.trim().isEmpty && m.attachments.isEmpty);
      if (!isSystemMsg && m.senderId.toLowerCase() == myUserId.toLowerCase() && !m.isDeleted) {
        lastOwnMsg = m;
        break;
      }
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        elevation: 0.5,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 18, color: Color(0xFF0F172A)),
          onPressed: () => Navigator.pop(context),
        ),
        titleSpacing: 0,
        actions: [
          ...widget.trailingActions,
          ...?ChatThreadScreen.headerActionsHook?.call(context, _conv),
          if (_backend.supportsSearch && !widget.toolsInMenu)
            IconButton(
              icon: const Icon(Icons.search_rounded, size: 22, color: Color(0xFF475569)),
              tooltip: 'Tìm tin nhắn',
              onPressed: () async {
                final hitId = await _backend.openSearch(context);
                if (hitId != null && mounted) unawaited(_scrollToMessageById(hitId));
              },
            ),
          if (_backend.supportsReminders && !widget.toolsInMenu)
            IconButton(
              icon: const Icon(Icons.alarm_rounded, size: 21, color: Color(0xFF475569)),
              tooltip: 'Nhắc hẹn',
              onPressed: () => _backend.openReminders(context),
            ),
          if (_backend.hasInfoScreen)
            IconButton(
              icon: const Icon(Icons.info_outline_rounded, size: 22, color: Color(0xFF475569)),
              tooltip: _conv.kind == 'group' ? 'Thông tin nhóm' : 'Thông tin hội thoại',
              onPressed: () => _openGroupInfo(myUserId),
            ),
          ..._backend.headerActions(context),
          if (widget.toolsInMenu && (_backend.supportsSearch || _backend.supportsReminders))
            PopupMenuButton<String>(
              key: const Key('chatToolsMenu'),
              tooltip: 'Thêm',
              icon: const Icon(Icons.more_horiz_rounded, size: 24, color: Color(0xFF475569)),
              onSelected: (v) async {
                if (v == 'search') {
                  final hitId = await _backend.openSearch(context);
                  if (hitId != null && mounted) unawaited(_scrollToMessageById(hitId));
                } else if (v == 'reminders' && mounted) {
                  await _backend.openReminders(context);
                }
              },
              itemBuilder: (_) => [
                if (_backend.supportsSearch)
                  const PopupMenuItem(
                    key: Key('chatToolsSearch'),
                    value: 'search',
                    child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.search_rounded), title: Text('Tìm tin nhắn')),
                  ),
                if (_backend.supportsReminders)
                  const PopupMenuItem(
                    key: Key('chatToolsReminders'),
                    value: 'reminders',
                    child: ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(Icons.alarm_rounded), title: Text('Nhắc hẹn')),
                  ),
              ],
            ),
        ],
        title: InkWell(
          key: const Key('chatThreadHeader'),
          onTap: _backend.hasInfoScreen
              ? () => _openGroupInfo(myUserId)
              : (_backend.onHeaderTap == null ? null : () => _backend.onHeaderTap!(context)),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                ChatConversationAvatar(
                  conversation: _conv,
                  displayName: displayTitle,
                  size: 38,
                  isOnline: widget.conversation.kind == 'direct' && isPeerOnline,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                      ),
                      if (displaySubtitle.isNotEmpty)
                        Text(
                          displaySubtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isSubtitleOnline
                                ? const Color(0xFF10B981)
                                : (headerOpensTarget ? const Color(0xFF1D4ED8) : const Color(0xFF64748B)),
                            fontWeight: isSubtitleOnline || headerOpensTarget ? FontWeight.w600 : FontWeight.w500,
                          ),
                        ),
                    ],
                  ),
                ),
                // Chat công việc: bấm tiêu đề để nhảy sang dự án; mũi tên báo là bấm được.
                if (headerOpensTarget)
                  const Icon(Icons.chevron_right_rounded, key: Key('chatThreadHeaderChevron'), size: 20, color: Color(0xFF64748B)),
              ],
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          ?widget.topBanner,
          if (_pins.isNotEmpty)
            ChatPinnedMessagesBar(pins: _pins, onTapMessage: _scrollToMessageById, onUnpin: _unpinById),
          // Message List
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: _isLoading
                      ? const Center(child: CircularProgressIndicator(color: AppColors.emerald, strokeWidth: 2))
                      : _messages.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.chat_bubble_outline_rounded, size: 48, color: AppColors.slate400),
                              const SizedBox(height: 10),
                              Text(
                                'Chưa có tin nhắn nào',
                                style: TextStyle(color: AppColors.slate500, fontSize: 14, fontWeight: FontWeight.w500),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Hãy gửi lời chào đến mọi người!',
                                style: TextStyle(color: AppColors.slate400, fontSize: 12),
                              ),
                            ],
                          ),
                        )
                      : ListView.builder(
                          controller: _scrollController,
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
                          itemCount: _messages.length + (_isLoadingMore ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (_isLoadingMore && index == 0) {
                              return const Padding(
                                padding: EdgeInsets.only(bottom: 12),
                                child: Center(
                                  child: SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                ),
                              );
                            }
                            final msgIndex = _isLoadingMore ? index - 1 : index;
                            final msg = _messages[msgIndex];
                            final isMe = msg.senderId.toLowerCase() == myUserId.toLowerCase();
                            final prevMsg = msgIndex > 0 ? _messages[msgIndex - 1] : null;
                            final isLastOwnMessage =
                                isMe && (lastOwnMsg != null && lastOwnMsg.id.isNotEmpty && msg.id == lastOwnMsg.id);

                            return _buildMessageRowWithDivider(
                              msg: msg,
                              prevMsg: prevMsg,
                              isMe: isMe,
                              isLastOwnMessage: isLastOwnMessage,
                              members: _members,
                              people: people,
                              myUserId: myUserId,
                            );
                          },
                        ),
                ),
                // Nút "xuống tin mới nhất" khi đang đọc tin cũ (web `unseenBelow`)
                if (!_atBottom && !_isLoading && _messages.isNotEmpty)
                  Positioned(
                    right: 14,
                    bottom: 12,
                    child: Material(
                      color: Colors.white,
                      elevation: 3,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () {
                          setState(() => _unseenBelow = false);
                          _scrollToBottom();
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Badge(
                            isLabelVisible: _unseenBelow,
                            smallSize: 9,
                            child: const Icon(Icons.arrow_downward_rounded, size: 20, color: Color(0xFF2563EB)),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Typing indicator
          ChatTypingIndicatorBar(
            typingNames: _typingTimers.keys.map((uid) {
              final p = people.where((x) => x.id.toLowerCase() == uid.toLowerCase()).firstOrNull;
              if (p != null && p.fullName.isNotEmpty) return p.fullName;
              final resolved = UserResolver.resolveName(uid, fallback: '');
              return (resolved.isNotEmpty && !UserResolver.isUuid(resolved)) ? resolved : 'Ai đó';
            }).toList(),
          ),

          // @mention autocomplete suggestions (hỗ trợ @all ở nhóm & cuộc chung)
          if (_mentionQuery != null)
            ChatMentionSuggestionsBar(
              suggestions: [
                if (_supportsMentionAll && (_mentionQuery!.isEmpty || 'all'.startsWith(_mentionQuery!.toLowerCase())))
                  ChatPerson(
                    id: kChatMentionAllId,
                    fullName: 'all · Nhắc tất cả mọi người',
                    email: 'Thông báo đến toàn bộ thành viên',
                  ),
                ...mentionPeople
                    .where(
                      (p) =>
                          p.id.toLowerCase() != myUserId.toLowerCase() &&
                          (_mentionQuery!.isEmpty ||
                              p.fullName.toLowerCase().contains(_mentionQuery!.toLowerCase()) ||
                              p.email.toLowerCase().contains(_mentionQuery!.toLowerCase())),
                    )
                    .take(6),
              ],
              onSelect: _insertMention,
            ),

          // Composer
          _buildComposer(),
        ],
      ),
    );
  }

  Widget _buildMessageRowWithDivider({
    required ChatMessage msg,
    required ChatMessage? prevMsg,
    required bool isMe,
    required bool isLastOwnMessage,
    required List<ChatMember> members,
    required List<ChatPerson> people,
    required String myUserId,
  }) {
    DateTime? currentDate;
    DateTime? prevDate;
    try {
      final parsed = DateTime.parse(msg.createdAt);
      currentDate = (parsed.isUtc || msg.createdAt.endsWith('Z')) ? parsed.toLocal() : parsed;
    } catch (_) {}
    if (prevMsg != null) {
      try {
        final parsed = DateTime.parse(prevMsg.createdAt);
        prevDate = (parsed.isUtc || prevMsg.createdAt.endsWith('Z')) ? parsed.toLocal() : parsed;
      } catch (_) {}
    }

    // 1. Kiểm tra ngày hoặc khoảng gián đoạn >= 30 phút
    bool showDateDivider = false;
    String dividerLabel = '';

    if (currentDate != null) {
      if (prevDate == null) {
        showDateDivider = true;
        dividerLabel = chatDateDividerLabel(currentDate);
      } else {
        final sameDay =
            currentDate.year == prevDate.year && currentDate.month == prevDate.month && currentDate.day == prevDate.day;
        final minuteDiff = currentDate.difference(prevDate).inMinutes.abs();

        if (!sameDay) {
          showDateDivider = true;
          dividerLabel = chatDateDividerLabel(currentDate);
        } else if (minuteDiff >= 30) {
          showDateDivider = true;
          // Hiển thị mốc giờ phút gián đoạn 30p như Web ERP (ví dụ: 14:38)
          dividerLabel = chatFormatTime(msg.createdAt);
        }
      }
    }

    // 2. Kiểm tra xem có hiển thị tên người gửi & avatar không
    // Bắt buộc hiển thị tên nếu không phải tôi AND (sau mốc ngày/30p, hoặc tin đầu, hoặc đổi người gửi, hoặc cách xa >= 5 phút)
    bool showSenderHeader = false;
    if (!isMe) {
      if (showDateDivider ||
          prevMsg == null ||
          prevMsg.senderId.toLowerCase() != msg.senderId.toLowerCase() ||
          (prevDate != null && currentDate != null && currentDate.difference(prevDate).inMinutes.abs() >= 5)) {
        showSenderHeader = true;
      }
    }

    final senderName = chatSenderName(msg.senderId, people);
    final avatarColor = chatSenderColor(msg.senderId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showDateDivider) ChatDateDividerPill(label: dividerLabel),
        _buildMessageItem(
          msg: msg,
          isMe: isMe,
          isLastOwnMessage: isLastOwnMessage,
          members: members,
          showSenderHeader: showSenderHeader,
          senderName: senderName,
          avatarColor: avatarColor,
          myUserId: myUserId,
          people: people,
        ),
      ],
    );
  }

  Widget _buildMessageItem({
    required ChatMessage msg,
    required bool isMe,
    required bool isLastOwnMessage,
    required List<ChatMember> members,
    required bool showSenderHeader,
    required String senderName,
    required Color avatarColor,
    required String myUserId,
    required List<ChatPerson> people,
  }) {
    // Thẻ cuộc gọi (máy chủ tạo khi cuộc gọi kết thúc): không có menu sửa/thu hồi/trả lời. Khối `call` thiếu → bong bóng chữ.
    if (msg.call != null && !msg.isDeleted) {
      final card = ChatCallHooks.cardBuilder?.call(
        context,
        msg,
        _conv,
        isMe: isMe,
        myUserId: myUserId,
        time: chatFormatTime(msg.createdAt),
      );
      if (card != null) return Padding(padding: EdgeInsets.only(top: showSenderHeader ? 8 : 4, bottom: 4), child: card);
    }

    // Tin nhắn hệ thống (tạo nhóm, đổi tên, đổi/gỡ ảnh, thêm/xóa/rời nhóm) — khớp 1:1 Web `systemText`
    if (msg.kind == 'system' || (msg.body.trim().isEmpty && msg.attachments.isEmpty && msg.sticker == null && !msg.isDeleted)) {
      String resolveMemberName(String uid) {
        if (uid.toLowerCase() == myUserId.toLowerCase()) return 'Bạn';
        final p = people.where((x) => x.id.toLowerCase() == uid.toLowerCase()).firstOrNull;
        if (p != null && p.fullName.isNotEmpty) return p.fullName;
        final r = UserResolver.resolveName(uid, fallback: '');
        return (r.isNotEmpty && !UserResolver.isUuid(r)) ? r : 'Thành viên';
      }

      final actor = isMe ? 'Bạn' : senderName;
      final formattedEvent = formatChatSystemEvent(msg.systemEvent, actor, resolveMemberName);
      final groupName = _groupTitle.trim();
      final systemText =
          formattedEvent ?? (msg.body.trim().isNotEmpty ? msg.body.trim() : '$actor đã tạo nhóm "$groupName"');
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        child: Center(
          child: Text(
            systemText,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
          ),
        ),
      );
    }

    if (msg.isDeleted) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Align(
          alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: EdgeInsets.only(left: isMe ? 0 : 36),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.shade300, width: 0.8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.block_outlined, size: 13, color: Colors.grey.shade500),
                const SizedBox(width: 5),
                Text(
                  'Tin nhắn đã được thu hồi',
                  style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Colors.grey.shade500),
                ),
              ],
            ),
          ),
        ),
      );
    }

    void openActions() => showChatMessageActionSheet(
        context,
        msg: msg,
        isMe: isMe,
        myUserId: myUserId,
        people: people,
        canEdit: _backend.supportsEditAndRemove && _canEditMessage(msg, isMe),
        isPinned: _pins.any((p) => p.message.id == msg.id),
        hasMessageReminder: _backend.hasMessageReminder,
        showReactions: _backend.supportsReactions,
        showReply: _backend.supportsReply,
        showPin: _backend.supportsPins,
        showForward: _backend.supportsForward,
        showRemove: _backend.supportsEditAndRemove,
        tombstoneOnRecall: _backend.tombstoneOnRecall,
        onReact: (r) => _toggleReaction(msg, r, myUserId),
        onReply: () => _startReply(msg),
        onCopy: () => _copyMessage(msg.body),
        onTogglePin: () => _togglePinMessage(msg),
        onForward: () => _backend.forward(context, msg),
        onShareOut: (attachment) => downloadAndShareChatAttachment(
          context,
          attachment,
          urlLoader: _backend.attachmentUrl,
          downloadUrlLoader: _backend.attachmentDownloadUrl,
        ),
        onDownload: (attachments) => downloadChatAttachmentsToDevice(
          context,
          attachments,
          urlLoader: _backend.attachmentUrl,
          downloadUrlLoader: _backend.attachmentDownloadUrl,
        ),
        onRemind: () => _backend.openReminders(context, message: msg),
        onEdit: () => _startEdit(msg),
        onRecall: () => _handleRecall(msg),
      );

    return Padding(
      padding: EdgeInsets.only(top: showSenderHeader ? 8 : 2, bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
        children: [
          // Avatar for other senders
          if (!isMe) ...[
            if (showSenderHeader)
              GestureDetector(
                onTap: () => _openDirectChat(msg.senderId, senderName),
                child: UserAvatar(
                  userId: msg.senderId,
                  name: senderName,
                  size: 28,
                  background: avatarColor,
                  foreground: Colors.white,
                  fontSize: 10,
                ),
              )
            else
              const SizedBox(width: 28), // Spacing alignment if same sender
            const SizedBox(width: 8),
          ],

          // Bubble & Sender Name & Reactions
          Flexible(
            child: Column(
              crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                if (!isMe && showSenderHeader)
                  GestureDetector(
                    onTap: () => _openDirectChat(msg.senderId, senderName),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 2, bottom: 3),
                      child: Text(
                        senderName,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
                      ),
                    ),
                  ),

                // Nút "⋯" cạnh bong bóng (như Zalo): bấm là ra cùng menu với nhấn giữ (trả lời, chuyển tiếp, chia sẻ...).
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (isMe) _MessageMoreButton(key: Key('msgMore-${msg.id}'), onTap: openActions),
                    Flexible(
                      child: GestureDetector(
                  onLongPress: openActions,
                  child: msg.sticker != null
                      ? _buildStickerBody(msg, isMe: isMe, people: people)
                      : Container(
                    constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.74),
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                    decoration: BoxDecoration(
                      color: isMe ? const Color(0xFF2563EB) : Colors.white,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(16),
                        topRight: const Radius.circular(16),
                        bottomLeft: Radius.circular(isMe ? 16 : 4),
                        bottomRight: Radius.circular(isMe ? 4 : 16),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                      border: isMe ? null : Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                      children: [
                        // Quoted reply if any
                        if (msg.replyTo != null)
                          ChatQuotedReplyBox(
                            reply: msg.replyTo!,
                            isMe: isMe,
                            people: people,
                            onTap: () => _scrollToMessageById(msg.replyTo!.id),
                          ),

                        if (msg.attachments.isNotEmpty) ...[
                          ChatAttachmentBubbleList(
                            attachments: msg.attachments,
                            isMe: isMe,
                            isGroup: _conv.kind == 'group',
                            onSetGroupAvatar: _conv.kind == 'group' ? _setGroupAvatarFromMessage : null,
                            urlLoader: _backend.attachmentUrl,
                            downloadUrlLoader: _backend.attachmentDownloadUrl,
                            pdfLoader: _backend.attachmentPdfPreview,
                            onReply: () => _startReply(msg),
                            onForward: () => _backend.forward(context, msg),
                            messageId: msg.id,
                            senderId: msg.senderId,
                            createdAt: msg.createdAt,
                            gallerySource: (seed) => _gallerySource(seed, people),
                          ),
                          if (msg.body.trim().isNotEmpty) const SizedBox(height: 6),
                        ],
                        if (msg.location != null) ...[
                          if (typedTextOfLocationMessage(msg.body).isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: ChatMessageBody(text: typedTextOfLocationMessage(msg.body), isMe: isMe, mentionNames: [for (final p in people) p.fullName]),
                            ),
                          ChatLocationCard(message: msg, isMe: isMe),
                        ]
                        else if (msg.body.trim().isNotEmpty && ChatContactCard.tryParse(msg.body) != null)
                          ChatContactCardView(card: ChatContactCard.tryParse(msg.body)!, isMe: isMe)
                        else if (msg.body.trim().isNotEmpty)
                          ChatMessageBody(
                            text: msg.body,
                            isMe: isMe,
                            mentionNames: [for (final p in people) p.fullName],
                          ),
                        const SizedBox(height: 3),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (msg.isEdited) ...[
                              Text(
                                'Đã sửa • ',
                                style: TextStyle(
                                  color: isMe ? Colors.white60 : const Color(0xFF94A3B8),
                                  fontSize: 9.5,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ],
                            Text(
                              chatFormatTime(msg.createdAt),
                              style: TextStyle(color: isMe ? Colors.white70 : const Color(0xFF94A3B8), fontSize: 10),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                    ),
                    if (!isMe) _MessageMoreButton(key: Key('msgMore-${msg.id}'), onTap: openActions),
                  ],
                ),

                // Reactions display capsule under the bubble
                ChatReactionsDisplay(
                  msg: msg,
                  isMe: isMe,
                  myUserId: myUserId,
                  people: people,
                  onToggle: (r) => _toggleReaction(msg, r, myUserId),
                ),

                // Seen / Delivered / Sent status line under last own message
                if (isLastOwnMessage)
                  ChatSeenStatusLine(msg: msg, members: members, myUserId: myUserId, people: people),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Tin nhãn dán: lớn, không bong bóng; trả lời (nếu có) ở trên, giờ ở dưới.
  Widget _buildStickerBody(ChatMessage msg, {required bool isMe, required List<ChatPerson> people}) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: math.min(MediaQuery.sizeOf(context).width * 0.62, 180)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (msg.replyTo != null)
            ChatQuotedReplyBox(reply: msg.replyTo!, isMe: false, people: people, onTap: () => _scrollToMessageById(msg.replyTo!.id)),
          ChatStickerMessage(id: msg.sticker!),
          Padding(
            padding: const EdgeInsets.only(top: 2, left: 4, right: 4),
            child: Text(chatFormatTime(msg.createdAt), style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 10)),
          ),
        ],
      ),
    );
  }

  /// Menu ba chấm của ô soạn tin: ảnh, tệp, danh thiếp (mục theo [composerMenuActions]).
  Future<void> _openComposerMenu() async {
    final actions = composerMenuActions(hasImageButton: _backend.hasImageButton, editing: _editingMessage != null, hasLocation: _backend.supportsLocation);
    if (actions.isEmpty) return;
    final picked = await showAppModalBottomSheet<ChatComposerAction>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ChatComposerMenuSheet(actions: actions),
    );
    if (!mounted || picked == null) return;
    switch (picked) {
      case ChatComposerAction.image:
        await _pickAndUploadAttachments(imagesOnly: true);
      case ChatComposerAction.file:
        await _pickAndUploadAttachments();
      case ChatComposerAction.contact:
        if (!_isUploadingAttachments && !_isSendingMessage) await _sendContactCard();
      case ChatComposerAction.location:
        if (!_isUploadingAttachments && !_isSendingMessage) await _shareLocation();
    }
  }

  /// Nhóm đã tắt quyền gửi tin của thành viên: thành viên thường không soạn được tin (trưởng/phó nhóm vẫn gửi).
  bool get _postLocked => _conv.kind == 'group' && !chatMayPost(_conv.myRole, _conv.groupSettings);

  Widget _buildComposer() {
    if (_postLocked) {
      return Container(
        key: const Key('chatPostLocked'),
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(16, 14, 16, 14 + MediaQuery.of(context).padding.bottom),
        decoration: BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Colors.grey.shade200))),
        child: const Text(
          'Chỉ trưởng nhóm và phó nhóm được gửi tin',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13.5, color: Color(0xFF64748B)),
        ),
      );
    }
    final hasReply = _replyTo != null;
    final hasEdit = _editingMessage != null;
    final staffPeople = context.watch<ChatProvider>().people;
    final people = _backend.participantDirectory ?? staffPeople;

    // Khung soạn tin tính là "trong ô nhập": bấm Gửi/đính kèm không làm ẩn bàn phím (bố cục chat).
    return TextFieldTapRegion(child: Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Colors.grey.shade200)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasReply)
            ChatComposerBanner(
              color: const Color(0xFFF1F5F9),
              accent: const Color(0xFF2563EB),
              icon: Icons.reply_rounded,
              title: 'Trả lời ${chatSenderName(_replyTo!.senderId, people)}',
              snippet: chatStickerSafeText(_replyTo!.body, sticker: _replyTo!.sticker),
              snippetColor: const Color(0xFF64748B),
              onClose: () {
                setState(() {
                  _replyTo = null;
                  _pendingReplyId = null;
                });
                _scheduleDraftSave();
              },
            ),
          if (hasEdit)
            ChatComposerBanner(
              color: const Color(0xFFFFFBEB),
              accent: const Color(0xFFD97706),
              icon: Icons.edit_outlined,
              title: 'Chỉnh sửa tin nhắn',
              snippet: _editingMessage!.body,
              snippetColor: const Color(0xFF78350F),
              onClose: _leaveEditMode,
            ),

          if (!hasEdit && _suggestions.isNotEmpty) ChatStickerSuggestionBar(stickers: _suggestions, onPick: (id) => _sendSticker(id, fromSuggestion: true)),

          // Pending attachments preview
          ChatPendingAttachmentsBar(
            attachments: _pendingAttachments,
            isUploading: _isUploadingAttachments,
            onRemove: _removePendingAttachment,
          ),

          // Input Row
          Padding(
            padding: EdgeInsets.only(
              left: 8,
              right: 12,
              top: 10,
              bottom: (_showEmoji ? 0 : MediaQuery.of(context).padding.bottom) + 10,
            ),
            child: Row(
              children: [
                // Ảnh / tệp / danh thiếp gom vào MỘT nút ba chấm (như Zalo): bấm mới hiện các chức năng, ô soạn tin gọn.
                if (!hasEdit)
                  IconButton(
                    icon: _isUploadingAttachments
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.more_horiz_rounded, color: Color(0xFF475569), size: 24),
                    tooltip: 'Thêm',
                    visualDensity: VisualDensity.compact,
                    onPressed: _isUploadingAttachments ? null : _openComposerMenu,
                  ),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(24)),
                    child: TextField(
                      controller: _textController,
                      focusNode: _focusNode,
                      minLines: 1,
                      maxLines: 6,
                      textInputAction: TextInputAction.newline,
                      onSubmitted: (_) => _sendMessage(),
                      onTap: () {
                        if (_showEmoji) setState(() => _showEmoji = false);
                      },
                      contentInsertionConfiguration: (_backend.pasteImageTypes.isEmpty || hasEdit)
                          ? null
                          : ContentInsertionConfiguration(
                              allowedMimeTypes: _backend.pasteImageTypes.toList(),
                              onContentInserted: _onContentInserted,
                            ),
                      decoration: InputDecoration(
                        suffixIcon: IconButton(
                          tooltip: _showEmoji ? 'Bàn phím' : 'Biểu tượng cảm xúc',
                          visualDensity: VisualDensity.compact,
                          onPressed: _toggleEmoji,
                          icon: Icon(
                            _showEmoji ? Icons.keyboard_alt_outlined : Icons.emoji_emotions_outlined,
                            size: 21,
                            color: _showEmoji ? const Color(0xFF2563EB) : const Color(0xFF64748B),
                          ),
                        ),
                        hintText: hasEdit
                            ? 'Chỉnh sửa nội dung...'
                            : (hasReply ? 'Nhập câu trả lời...' : 'Nhập tin nhắn hoặc gõ @...'),
                        hintStyle: const TextStyle(fontSize: 13.5, color: Color(0xFF94A3B8)),
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: hasEdit ? const Color(0xFFD97706) : const Color(0xFF2563EB),
                  ),
                  child: IconButton(
                    icon: Icon(hasEdit ? Icons.check_rounded : Icons.send_rounded, color: Colors.white, size: 18),
                    onPressed: _sendMessage,
                  ),
                ),
              ],
            ),
          ),
          if (_showEmoji)
            Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom),
              child: ChatEmojiPicker(onPick: _insertEmoji, onSticker: _backend.supportsStickers ? _sendSticker : null),
            ),
        ],
      ),
    ));
  }
}

/// Nút "⋯" nhỏ cạnh bong bóng tin: mở menu thao tác của tin (như nhấn giữ).
class _MessageMoreButton extends StatelessWidget {
  const _MessageMoreButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Thêm thao tác với tin nhắn',
      child: InkResponse(
        onTap: onTap,
        radius: 18,
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Icon(Icons.more_horiz, size: 18, color: Color(0xFF94A3B8)),
        ),
      ),
    );
  }
}

/// Người có thể nhắc tên (@) trong một cuộc chat: nhóm chỉ gồm THÀNH VIÊN nhóm (không gợi ý người ngoài nhóm), chat 1-1 chỉ người kia,
/// kênh chung công ty thì mọi người. Chưa tải được danh sách thành viên thì dùng danh sách mã thành viên của hội thoại.
List<ChatPerson> chatMentionCandidates(ChatConversation conv, List<ChatMember> members, List<ChatPerson> people) {
  if (conv.kind == 'company') return people;
  final ids = <String>{
    for (final m in members) m.userId.toLowerCase(),
    for (final id in conv.memberIds) id.toLowerCase(),
    if (conv.kind == 'direct' && (conv.peerUserId ?? '').isNotEmpty) conv.peerUserId!.toLowerCase(),
  };
  if (ids.isEmpty) return const [];
  return [for (final p in people) if (ids.contains(p.id.toLowerCase())) p];
}
