import '../../domain/chat_sticker_logic.dart' show chatStickerSafeText;
import 'package:power_quality_analysis/shared/widgets/app_bottom_sheet.dart';
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:url_launcher/url_launcher.dart';
import '../../../call/domain/meeting_logic.dart';
import '../../../call/presentation/call_service.dart';
import '../../../shared_docs/data/nas_link_service.dart';
import '../../../shared_docs/domain/shared_nas_link.dart';
import '../../../shared_docs/presentation/nas_link_card.dart';
import '../../data/models/chat_models.dart';
import '../../domain/chat_reply_logic.dart';
import '../widgets/components/chat_attachment_widgets.dart' show ChatAttachmentUrlLoader, ChatReplyThumb;
import 'chat_composer_menu_logic.dart';
import 'chat_thread_message_hooks.dart';
import '../../../../core/utils/user_resolver.dart';
import '../../../../shared/widgets/user_avatar.dart';
import 'package:power_quality_analysis/core/theme/web_theme/web_palette.g.dart';
import 'chat_mine_colors.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/brand_slot_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/mobile_icon_slots.dart';

/// Phần giao diện thuần của khung chat (không giữ state): tách khỏi `chat_thread_screen.dart` cho gọn file.

String chatSenderName(String senderId, List<ChatPerson> people) {
  final person = people.firstWhere(
    (p) => p.id.toLowerCase() == senderId.toLowerCase(),
    orElse: () => ChatPerson(id: senderId, fullName: '', email: ''),
  );
  if (person.fullName.isNotEmpty && person.fullName != 'Người dùng') return person.fullName;

  final resolved = UserResolver.resolveName(senderId, fallback: '');
  if (resolved.isNotEmpty && resolved != '—' && !UserResolver.isUuid(resolved)) {
    return resolved;
  }

  if (senderId.contains('@')) return senderId.split('@').first;
  return 'Người dùng';
}

Color chatSenderColor(String senderId) {
  final colors = [
    WebPalette.warning500, // Amber
    WebPalette.success500X10b981, // Emerald
    WebPalette.info400X3b82f6, // Blue
    const Color(0xFF8B5CF6), // Purple
    const Color(0xFFEC4899), // Pink
    WebPalette.info600X06b6d4, // Cyan
    WebPalette.warning500Xf97316, // Orange
    WebPalette.info700X14b8a6, // Teal
  ];
  int hash = senderId.hashCode.abs();
  return colors[hash % colors.length];
}

String chatFormatTime(String raw) {
  try {
    final parsed = DateTime.parse(raw);
    final dt = (parsed.isUtc || raw.endsWith('Z')) ? parsed.toLocal() : parsed;
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  } catch (_) {
    return '';
  }
}

String chatDateDividerLabel(DateTime dt, {bool includeTime = false}) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final msgDate = DateTime(dt.year, dt.month, dt.day);
  final diffDays = today.difference(msgDate).inDays;

  final timeStr = '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  final dateStr = '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';

  if (includeTime) {
    if (diffDays == 0) return timeStr;
    if (diffDays == 1) return 'Hôm qua $timeStr';
    return '$dateStr $timeStr';
  } else {
    if (diffDays == 0) return 'Hôm nay';
    if (diffDays == 1) return 'Hôm qua';
    return dateStr;
  }
}

String chatReactionEmoji(String reaction) {
  switch (reaction) {
    case 'love':
      return '❤️';
    case 'haha':
      return '😆';
    case 'wow':
      return '😮';
    case 'sad':
      return '😢';
    case 'angry':
      return '😡';
    case 'like':
      return '👍';
    default:
      return '❤️';
  }
}

class ChatDateDividerPill extends StatelessWidget {
  const ChatDateDividerPill({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 14),
      alignment: Alignment.center,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        decoration: BoxDecoration(
          color: WebPalette.neutral100,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: WebPalette.neutral200, width: 0.8),
        ),
        child: Text(
          label,
          style: const TextStyle(color: WebPalette.neutral500, fontSize: 11.5, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class ChatSeenStatusLine extends StatelessWidget {
  const ChatSeenStatusLine({
    super.key,
    required this.msg,
    required this.members,
    required this.myUserId,
    required this.people,
  });

  final ChatMessage msg;
  final List<ChatMember> members;
  final String myUserId;
  final List<ChatPerson> people;

  @override
  Widget build(BuildContext context) {
    final others = members.where((m) => m.userId.toLowerCase() != myUserId.toLowerCase()).toList();
    final readers = others
        .where((m) {
          if (m.lastReadAt == null || m.lastReadAt!.isEmpty) return false;
          try {
            final readDt = DateTime.parse(m.lastReadAt!).toUtc();
            final msgDt = DateTime.parse(msg.createdAt).toUtc();
            return !readDt.isBefore(msgDt);
          } catch (_) {
            return false;
          }
        })
        .map((m) => m.userId)
        .toList();

    if (readers.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 3, right: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const Text(
              'Đã xem',
              style: TextStyle(fontSize: 11, color: WebPalette.neutral500, fontWeight: FontWeight.w500),
            ),
            const SizedBox(width: 5),
            ...readers.take(4).map((readerId) {
              final readerName = chatSenderName(readerId, people);
              return Container(
                margin: const EdgeInsets.only(left: 3),
                width: 17,
                height: 17,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [WebPalette.primary500, WebPalette.primary600Xe8b400],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: UserAvatar(
                  userId: readerId,
                  name: readerName,
                  size: 17,
                  fontSize: 8.5,
                  background: Colors.transparent,
                  foreground: const Color(0xFF18181B),
                ),
              );
            }),
            if (readers.length > 4)
              Padding(
                padding: const EdgeInsets.only(left: 3),
                child: Text(
                  '+${readers.length - 4}',
                  style: const TextStyle(fontSize: 10, color: WebPalette.neutral500, fontWeight: FontWeight.bold),
                ),
              ),
          ],
        ),
      );
    }

    final hasDelivered = others.any((m) {
      if (m.lastDeliveredAt == null || m.lastDeliveredAt!.isEmpty) return false;
      try {
        final delivDt = DateTime.parse(m.lastDeliveredAt!).toUtc();
        final msgDt = DateTime.parse(msg.createdAt).toUtc();
        return !delivDt.isBefore(msgDt);
      } catch (_) {
        return false;
      }
    });

    if (hasDelivered) {
      return Padding(
        padding: const EdgeInsets.only(top: 3, right: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Icon(LucideIcons.checkCheck, size: 14, color: WebPalette.neutral400),
            SizedBox(width: 3),
            Text(
              'Đã nhận',
              style: TextStyle(fontSize: 11, color: WebPalette.neutral500, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 3, right: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: const [
          Icon(LucideIcons.check, size: 13, color: WebPalette.neutral400),
          SizedBox(width: 3),
          Text(
            'Đã gửi',
            style: TextStyle(fontSize: 11, color: WebPalette.neutral500, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

/// Trích dẫn tin gốc trong bong bóng tin trả lời (như Zalo): ảnh thu nhỏ đúng ảnh được trả lời (tệp khác là biểu tượng) + tên người gửi +
/// "Ảnh 3/6" / tên tệp / chữ của tin gốc. Luôn có nội dung (không còn ô trống khi tin gốc chỉ có ảnh). [reply] nên là bản đã bù ảnh từ
/// tin gốc đang có trong máy (`chatReplyPreviewResolved`) khi máy chủ cũ chưa gửi `attachment`.
class ChatQuotedReplyBox extends StatelessWidget {
  const ChatQuotedReplyBox({
    super.key,
    required this.reply,
    required this.isMe,
    required this.people,
    required this.onTap,
    this.urlLoader,
  });

  final ChatReplyPreview reply;
  final bool isMe;
  final List<ChatPerson> people;
  final VoidCallback? onTap;

  /// Lấy URL ảnh đính kèm của khung chat (chat nội bộ / kênh khách / công việc); vắng là API tệp chat nội bộ.
  final ChatAttachmentUrlLoader? urlLoader;

  @override
  Widget build(BuildContext context) {
    final sender = chatSenderName(reply.senderId, people);
    final attachment = reply.isDeleted ? null : reply.attachment;
    return GestureDetector(
      key: Key('replyQuote-${reply.id}'),
      onTap: reply.isDeleted ? null : onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: isMe ? Colors.black.withValues(alpha: 0.12) : WebPalette.neutral100,
          borderRadius: BorderRadius.circular(8),
          border: Border(left: BorderSide(color: isMe ? ChatMine.sub(context) : WebPalette.info500, width: 3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (attachment != null) ...[
              ChatReplyThumb(
                attachment: attachment,
                urlLoader: urlLoader,
                background: isMe ? Colors.white.withValues(alpha: 0.2) : WebPalette.neutral200,
                foreground: isMe ? ChatMine.fg(context) : WebPalette.neutral500,
              ),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    sender,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: isMe ? ChatMine.fg(context) : WebPalette.info500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    chatReplySnippet(reply),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontStyle: reply.isDeleted ? FontStyle.italic : FontStyle.normal,
                      color: isMe ? ChatMine.fg(context).withValues(alpha: 0.85) : WebPalette.neutral600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ChatReactionsDisplay extends StatelessWidget {
  const ChatReactionsDisplay({
    super.key,
    required this.msg,
    required this.isMe,
    required this.myUserId,
    required this.onToggle,
    this.people = const [],
  });

  final ChatMessage msg;
  final bool isMe;
  final String myUserId;
  final void Function(String reaction) onToggle;

  /// Danh bạ để đổi mã người dùng thành tên khi nhấn giữ một cảm xúc (thiếu thì tra `UserResolver`).
  final List<ChatPerson> people;

  @override
  Widget build(BuildContext context) {
    final activeReactions = msg.reactions.where((r) => r.userIds.isNotEmpty).toList();
    if (activeReactions.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.only(top: 2, left: isMe ? 0 : 4, right: isMe ? 4 : 0, bottom: 2),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        alignment: isMe ? WrapAlignment.end : WrapAlignment.start,
        children: activeReactions.map((r) {
          final emoji = chatReactionEmoji(r.reaction);
          final hasMyReaction = r.userIds.contains(myUserId);
          return GestureDetector(
            onTap: () => onToggle(r.reaction),
            // Nhấn giữ: xem ai đã thả cảm xúc này (và các cảm xúc khác của tin).
            onLongPress: () {
              HapticFeedback.selectionClick();
              showChatReactorsSheet(context, msg: msg, people: people, myUserId: myUserId, initial: r.reaction);
            },
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: hasMyReaction ? WebPalette.neutral100Xeff6ff : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: hasMyReaction ? WebPalette.info300X93c5fd : WebPalette.neutral200,
                  width: 0.9,
                ),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4, offset: const Offset(0, 1.5)),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(emoji, style: const TextStyle(fontSize: 17, height: 1.15)),
                  if (r.userIds.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    Text(
                      '${r.userIds.length}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: hasMyReaction ? WebPalette.info600X1d4ed8 : WebPalette.neutral600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

/// Thứ tự các nhóm cảm xúc trong bảng "ai đã thả": nhóm `initial` (cảm xúc vừa nhấn giữ) lên đầu, còn lại giữ thứ tự của tin.
List<ChatReactionSummary> chatReactorGroups(ChatMessage msg, String initial) {
  final active = msg.reactions.where((r) => r.userIds.isNotEmpty).toList();
  final first = active.where((r) => r.reaction == initial).toList();
  return [...first, ...active.where((r) => r.reaction != initial)];
}

/// Tên hiển thị của người thả: "Bạn" cho chính mình, còn lại theo danh bạ / `UserResolver`.
String chatReactorName(String userId, String myUserId, List<ChatPerson> people) {
  if (userId.toLowerCase() == myUserId.toLowerCase()) return 'Bạn';
  return chatSenderName(userId, people);
}

/// Bảng hiện ai đã thả cảm xúc nào cho tin nhắn (nhấn giữ vào biểu tượng cảm xúc dưới tin).
Future<void> showChatReactorsSheet(
  BuildContext context, {
  required ChatMessage msg,
  required List<ChatPerson> people,
  required String myUserId,
  required String initial,
}) {
  final groups = chatReactorGroups(msg, initial);
  if (groups.isEmpty) return Future.value();
  return showAppModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.7),
    builder: (ctx) => SafeArea(
      top: false,
      child: ListView(
        key: const Key('chatReactorsSheet'),
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          for (final group in groups) ...[
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Row(
                children: [
                  Text(chatReactionEmoji(group.reaction), style: const TextStyle(fontSize: 20)),
                  const SizedBox(width: 8),
                  Text(
                    '${group.userIds.length} người',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: WebPalette.neutral700),
                  ),
                ],
              ),
            ),
            for (final userId in group.userIds)
              Builder(builder: (_) {
                final name = chatReactorName(userId, myUserId, people);
                return Padding(
                  key: Key('reactor-${group.reaction}-$userId'),
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      UserAvatar(userId: userId, name: name, size: 34),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14.5, color: WebPalette.neutral900),
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ],
      ),
    ),
  );
}

/// Token của tin có phải liên kết Kho NAS không: trả đích và phần dấu câu dính cuối ("...pdf)." → ")."); không phải thì null.
(NasLinkTarget, String)? _nasLinkOf(String token) {
  if (!token.toLowerCase().startsWith('http')) return null;
  final trailing = RegExp(r'[.,;:!?)\]}]+$').stringMatch(token) ?? '';
  final url = trailing.isEmpty ? token : token.substring(0, token.length - trailing.length);
  final target = NasLinkService.instance.parse(url);
  return target == null ? null : (target, trailing);
}

class ChatMessageBody extends StatelessWidget {
  const ChatMessageBody({super.key, required this.text, required this.isMe, this.mentionNames = const []});

  final String text;
  final bool isMe;

  /// Tên đầy đủ có thể được `@` (có khoảng trắng): để tô cả "@Nguyễn Đăng Khoa" thay vì chỉ chữ đầu.
  final List<String> mentionNames;

  @override
  Widget build(BuildContext context) {
    final baseStyle = TextStyle(color: isMe ? ChatMine.fg(context) : WebPalette.neutral800, fontSize: 13.5, height: 1.35);
    // Tên dài trước để "@Nguyễn Đăng Khoa" không bị khớp thành "@Nguyễn"; `@all` luôn được tô.
    final names = <String>{...mentionNames.where((n) => n.trim().isNotEmpty).map((n) => n.trim()), 'all'}.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final namePattern = names.map(RegExp.escape).join('|');
    final tokenRegex = RegExp(
      '(https?://[^\\s<>"\\x27]+|www\\.[^\\s<>"\\x27]+|@(?:$namePattern)(?=\\s|\$|[.,!?;:]))',
      caseSensitive: false,
    );
    final matches = tokenRegex.allMatches(text).toList();
    if (matches.isEmpty) {
      return Text(text, style: baseStyle);
    }

    final spans = <InlineSpan>[];
    int lastIndex = 0;

    for (final match in matches) {
      if (match.start > lastIndex) {
        spans.add(TextSpan(text: text.substring(lastIndex, match.start), style: baseStyle));
      }

      final token = match.group(0) ?? '';
      if (token.startsWith('@')) {
        spans.add(
          TextSpan(
            text: token,
            style: baseStyle.copyWith(
              color: isMe ? ChatMine.link : WebPalette.info500,
              fontWeight: FontWeight.bold,
            ),
          ),
        );
      } else if (_nasLinkOf(token) case (final nas, final trailing)?) {
        // Liên kết Kho NAS của chính ERP: thẻ gọn (tên, loại, đường dẫn); bấm mở đúng tệp/thư mục trong app. Tin vẫn lưu nguyên URL.
        spans.add(WidgetSpan(alignment: PlaceholderAlignment.middle, child: NasLinkCard(target: nas, isMe: isMe)));
        if (trailing.isNotEmpty) spans.add(TextSpan(text: trailing, style: baseStyle));
      } else {
        final rawUrl = token.startsWith('http') ? token : 'https://$token';
        spans.add(
          TextSpan(
            text: token,
            style: baseStyle.copyWith(
              color: isMe ? ChatMine.link : WebPalette.info500,
              decoration: TextDecoration.underline,
              decorationColor: isMe ? ChatMine.link : WebPalette.info500,
              fontWeight: FontWeight.w500,
            ),
            recognizer: TapGestureRecognizer()
              ..onTap = () {
                // Link họp bằng link của hệ thống: mở màn xem trước mic/camera ngay trong app.
                final meetingCode = parseMeetingCode(rawUrl);
                if (meetingCode != null) {
                  unawaited(CallService.instance.openMeeting(meetingCode));
                  return;
                }
                final uri = Uri.tryParse(rawUrl);
                if (uri != null) {
                  launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
          ),
        );
      }

      lastIndex = match.end;
    }

    if (lastIndex < text.length) {
      spans.add(TextSpan(text: text.substring(lastIndex), style: baseStyle));
    }

    return Text.rich(TextSpan(children: spans));
  }
}

void showChatMessageActionSheet(
  BuildContext context, {
  required ChatMessage msg,
  required bool isMe,
  required String myUserId,
  required List<ChatPerson> people,
  required bool canEdit,
  required bool isPinned,
  required bool hasMessageReminder,
  required bool tombstoneOnRecall,
  // Nguồn không hỗ trợ (kênh khách) ẩn các mục tương ứng; mặc định hiện đủ như chat nội bộ.
  bool showReactions = true,
  bool showReply = true,
  bool showPin = true,
  bool showForward = true,
  bool showRemove = true,
  required void Function(String reaction) onReact,
  required VoidCallback onReply,
  required VoidCallback onCopy,
  required VoidCallback onTogglePin,
  required VoidCallback onForward,
  required void Function(ChatAttachment attachment) onShareOut,
  required VoidCallback onRemind,
  required VoidCallback onEdit,
  required VoidCallback onRecall,
  /// Tải các tệp của tin về máy; vắng thì không hiện mục "Tải xuống".
  void Function(List<ChatAttachment> attachments)? onDownload,
  /// Ảnh/tệp đang được nhấn giữ trong tin (album): khung xem trước ghi rõ "Ảnh 2/5"; nơi gọi cho "Trả lời" trả lời đúng ảnh đó.
  ChatAttachment? focusAttachment,
  /// Mục riêng của nguồn chat ([ChatThreadMessageHooks]), đứng đầu menu (vd. "⚡ Biến thành…").
  List<ChatMessageExtraAction> extraActions = const [],
}) {
  final downloadLabel = onDownload == null ? null : chatDownloadActionLabel(msg);
  String? myCurrentReaction;
  for (final r in msg.reactions) {
    if (r.userIds.contains(myUserId)) {
      myCurrentReaction = r.reaction;
      break;
    }
  }

  showAppModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) {
      return Container(
        padding: EdgeInsets.only(left: 16, right: 16, top: 10, bottom: MediaQuery.of(ctx).padding.bottom + 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showReactions) ...[
            // 1. Floating Reaction Bar (iOS/Messenger style)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: WebPalette.neutral800, // Dark slate pill
                borderRadius: BorderRadius.circular(36),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 18, offset: const Offset(0, 6)),
                ],
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ReactionOption(
                    ctx: ctx,
                    onReact: onReact,
                    reactionKey: 'love',
                    emoji: '❤️',
                    isSelected: myCurrentReaction == 'love',
                  ),
                  _ReactionOption(
                    ctx: ctx,
                    onReact: onReact,
                    reactionKey: 'haha',
                    emoji: '😆',
                    isSelected: myCurrentReaction == 'haha',
                  ),
                  _ReactionOption(
                    ctx: ctx,
                    onReact: onReact,
                    reactionKey: 'wow',
                    emoji: '😮',
                    isSelected: myCurrentReaction == 'wow',
                  ),
                  _ReactionOption(
                    ctx: ctx,
                    onReact: onReact,
                    reactionKey: 'sad',
                    emoji: '😢',
                    isSelected: myCurrentReaction == 'sad',
                  ),
                  _ReactionOption(
                    ctx: ctx,
                    onReact: onReact,
                    reactionKey: 'angry',
                    emoji: '😡',
                    isSelected: myCurrentReaction == 'angry',
                  ),
                  _ReactionOption(
                    ctx: ctx,
                    onReact: onReact,
                    reactionKey: 'like',
                    emoji: '👍',
                    isSelected: myCurrentReaction == 'like',
                  ),
                ],
              ),
              ),
            ),
            const SizedBox(height: 12),
            ],

            // 2. Message preview snippet
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 10, offset: const Offset(0, 3)),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isMe ? 'Bạn' : chatSenderName(msg.senderId, people),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: isMe ? WebPalette.info500 : WebPalette.neutral500,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    // Tin có ảnh/tệp: luôn có chữ ("Ảnh 2/5", tên tệp...), không để trống khi tin chỉ có ảnh.
                    msg.attachments.isEmpty
                        ? chatStickerSafeText(msg.body, sticker: msg.sticker)
                        : chatReplySnippet(chatReplyPreviewOfMessage(msg, attachmentId: focusAttachment?.id)),
                    key: const Key('messageActionPreview'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: WebPalette.neutral800),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // 3. Action Menu (Chỉ cho phép sửa nếu là tin của mình và trong vòng 15 phút, đồng bộ 1:1 React)
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 12, offset: const Offset(0, 4)),
                ],
              ),
              child: Column(
                children: [
                  for (final a in extraActions) ...[
                    _ActionMenuItem(
                      key: a.key,
                      icon: a.icon ?? LucideIcons.zap,
                      leading: a.leading,
                      slot: a.slot,
                      color: a.danger ? WebPalette.danger600Xb91c1c : null,
                      title: a.title,
                      onTap: () {
                        Navigator.pop(ctx);
                        a.onTap();
                      },
                    ),
                    const Divider(height: 1, indent: 48),
                  ],
                  if (showReply) ...[
                    _ActionMenuItem(
                      slot: MobileIconSlots.chatMessageReply,
                      icon: LucideIcons.reply,
                      title: 'Trả lời',
                      onTap: () {
                        Navigator.pop(ctx);
                        onReply();
                      },
                    ),
                    const Divider(height: 1, indent: 48),
                  ],
                  if (msg.sticker == null) ...[
                    _ActionMenuItem(
                      slot: MobileIconSlots.chatMessageCopy,
                      icon: LucideIcons.copy,
                      title: 'Sao chép',
                      onTap: () {
                        Navigator.pop(ctx);
                        onCopy();
                      },
                    ),
                    if (showPin || showForward) const Divider(height: 1, indent: 48),
                  ],
                  if (showPin) ...[
                    _ActionMenuItem(
                      slot: MobileIconSlots.chatMessagePin,
                      icon: isPinned ? LucideIcons.pin : LucideIcons.pin,
                      title: isPinned ? 'Bỏ ghim tin' : 'Ghim tin',
                      onTap: () {
                        Navigator.pop(ctx);
                        onTogglePin();
                      },
                    ),
                    const Divider(height: 1, indent: 48),
                  ],
                  if (showForward)
                    _ActionMenuItem(
                      slot: MobileIconSlots.chatMessageForward,
                      icon: LucideIcons.forward,
                      title: 'Chuyển tiếp',
                      onTap: () {
                        Navigator.pop(ctx);
                        onForward();
                      },
                    ),
                  if (downloadLabel != null) ...[
                    const Divider(height: 1, indent: 48),
                    _ActionMenuItem(
                      slot: MobileIconSlots.chatMessageDownload,
                      icon: LucideIcons.download,
                      title: downloadLabel,
                      onTap: () {
                        Navigator.pop(ctx);
                        onDownload?.call(msg.attachments);
                      },
                    ),
                  ],
                  if (showForward && showShareAction(msg)) ...[
                    const Divider(height: 1, indent: 48),
                    _ActionMenuItem(
                      slot: MobileIconSlots.chatMessageShare,
                      icon: LucideIcons.share,
                      title: 'Chia sẻ tệp',
                      onTap: () {
                        Navigator.pop(ctx);
                        _showShareChoices(context, msg: msg, onForward: onForward, onShareOut: onShareOut);
                      },
                    ),
                  ],
                  if (hasMessageReminder) ...[
                    const Divider(height: 1, indent: 48),
                    _ActionMenuItem(
                      slot: MobileIconSlots.chatMessageRemind,
                      icon: LucideIcons.alarmClockPlus,
                      title: 'Nhắc về tin này',
                      onTap: () {
                        Navigator.pop(ctx);
                        onRemind();
                      },
                    ),
                  ],
                  if (canEdit) ...[
                    const Divider(height: 1, indent: 48),
                    _ActionMenuItem(
                      slot: MobileIconSlots.chatMessageEdit,
                      icon: LucideIcons.pencil,
                      title: 'Chỉnh sửa',
                      onTap: () {
                        Navigator.pop(ctx);
                        onEdit();
                      },
                    ),
                  ],
                  if (isMe && showRemove) ...[
                    const Divider(height: 1, indent: 48),
                    _ActionMenuItem(
                      slot: MobileIconSlots.chatMessageDelete,
                      icon: LucideIcons.trash2,
                      title: tombstoneOnRecall ? 'Xóa / Thu hồi' : 'Xóa tin nhắn',
                      color: Colors.redAccent,
                      onTap: () {
                        Navigator.pop(ctx);
                        onRecall();
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Hai đường chia sẻ một tin có tệp: chuyển tiếp cho người / nhóm khác trong ứng dụng, hoặc đưa tệp ra ứng dụng khác qua bảng chia sẻ của điện thoại.
void _showShareChoices(
  BuildContext context, {
  required ChatMessage msg,
  required VoidCallback onForward,
  required void Function(ChatAttachment attachment) onShareOut,
}) {
  final routes = chatShareRoutes(msg);
  showAppModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Container(
      margin: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(ctx).padding.bottom + 16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
      child: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Align(alignment: Alignment.centerLeft, child: Text('Chia sẻ', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
            ),
            if (routes.contains(ChatShareRoute.forwardInApp))
              _ActionMenuItem(
                slot: MobileIconSlots.chatMessageForward,
                icon: LucideIcons.forward,
                title: 'Chuyển tiếp cho người / nhóm khác',
                onTap: () {
                  Navigator.pop(ctx);
                  onForward();
                },
              ),
            if (routes.contains(ChatShareRoute.shareOut))
              for (final attachment in msg.attachments)
                _ActionMenuItem(
                  slot: MobileIconSlots.chatShareOut,
                  icon: LucideIcons.layoutGrid,
                  title: msg.attachments.length == 1
                      ? 'Chia sẻ ra ứng dụng khác'
                      : 'Ra ứng dụng khác: ${shareFileLabel(attachment.fileName)}',
                  onTap: () {
                    Navigator.pop(ctx);
                    onShareOut(attachment);
                  },
                ),
          ],
        ),
      ),
    ),
  );
}

class _ReactionOption extends StatelessWidget {
  const _ReactionOption({
    required this.ctx,
    required this.onReact,
    required this.reactionKey,
    required this.emoji,
    required this.isSelected,
  });

  final BuildContext ctx;
  final void Function(String reaction) onReact;
  final String reactionKey;
  final String emoji;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        Navigator.pop(ctx);
        onReact(reactionKey);
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white.withValues(alpha: 0.2) : Colors.transparent,
          shape: BoxShape.circle,
        ),
        child: Text(emoji, style: const TextStyle(fontSize: 30, height: 1.15)),
      ),
    );
  }
}

class _ActionMenuItem extends StatelessWidget {
  const _ActionMenuItem({super.key, required this.icon, required this.title, required this.onTap, this.color, this.leading, this.slot});

  final IconData icon;

  /// Vị trí icon (MobileIconSlots) của mục; web gán icon thì vẽ icon web thay [icon].
  final String? slot;

  /// Biểu tượng chữ (emoji) thay cho [icon].
  final String? leading;
  final String title;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final itemColor = color ?? WebPalette.neutral800;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            if (leading != null)
              SizedBox(width: 20, child: Text(leading!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)))
            else
              BrandSlotIcon.lucide(slot, icon, size: 20, color: itemColor),
            const SizedBox(width: 14),
            Text(
              title,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: itemColor),
            ),
          ],
        ),
      ),
    );
  }
}

/// Băng "đang trả lời / đang chỉnh sửa" phía trên ô nhập.
class ChatComposerBanner extends StatelessWidget {
  const ChatComposerBanner({
    super.key,
    required this.color,
    required this.accent,
    required this.icon,
    required this.title,
    required this.snippet,
    required this.snippetColor,
    required this.onClose,
    this.leading,
    this.slot,
  });

  final Color color;
  final Color accent;
  final IconData icon;

  /// Vị trí icon (MobileIconSlots) của [icon].
  final String? slot;
  final String title;
  final String snippet;
  final Color snippetColor;
  final VoidCallback onClose;

  /// Ảnh thu nhỏ / biểu tượng tệp của tin đang trả lời (vắng: như cũ).
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      color: color,
      child: Row(
        children: [
          Container(
            width: 3.5,
            height: 32,
            decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: 8),
          if (leading != null) ...[leading!, const SizedBox(width: 8)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    BrandSlotIcon.lucide(slot, icon, size: 14, color: accent),
                    const SizedBox(width: 4),
                    Text(
                      title,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: accent),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  snippet,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: snippetColor),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(LucideIcons.x, size: 18, color: WebPalette.neutral400),
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}
