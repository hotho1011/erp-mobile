import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/brand_slot_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/mobile_icon_slots.dart';
import 'package:power_quality_analysis/shared/widgets/app_bottom_sheet.dart';
import 'package:power_quality_analysis/core/theme/web_theme/web_palette.g.dart';

/// "Thu hồi trong 15 phút sau khi gửi" / "... 2 giờ ..." / "... 1 ngày ..." / "Thu hồi không giới hạn thời gian" (web `recallWindowText`).
String chatRecallWindowText(int windowMinutes) {
  if (windowMinutes <= 0) return 'Thu hồi không giới hạn thời gian';
  if (windowMinutes % 1440 == 0) return 'Thu hồi trong ${windowMinutes ~/ 1440} ngày sau khi gửi';
  if (windowMinutes % 60 == 0) return 'Thu hồi trong ${windowMinutes ~/ 60} giờ sau khi gửi';
  return 'Thu hồi trong $windowMinutes phút sau khi gửi';
}

/// Một mục phụ của menu (tải xuống, chia sẻ tệp, nhắc về tin này).
class ChatMenuExtraItem {
  const ChatMenuExtraItem({required this.key, required this.icon, required this.label, required this.onTap, this.widgetKey, this.danger = false, this.lucide});
  final String key;
  final String icon;
  final String label;
  final VoidCallback onTap;

  /// Khoá widget riêng của mục (vd. mục "Biến thành…" của M5 cần `Key('workMenuItem')`); null thì dùng `Key('msgMenu-$key')`.
  final Key? widgetKey;

  /// Chữ đỏ (mục nguy hiểm).
  final bool danger;

  /// Icon Lucide theo vị trí icon (`slot`, mặc định); có thì thay cho [icon] chữ.
  final (String, IconData)? lucide;
}

/// Các mục của menu nhấn giữ theo mẫu màn 12 (kênh khách ERP Connect). Mục nào có hàm (khác null) thì hiện.
class ChatExtendedMenuItems {
  const ChatExtendedMenuItems({
    this.onReact,
    this.myReaction,
    this.onReply,
    this.saved = false,
    this.onToggleSave,
    this.pinned = false,
    this.onTogglePin,
    this.onForward,
    this.onMarkUnread,
    this.onCopy,
    this.onEdit,
    this.extras = const [],
    this.onHide,
    this.onRecall,
    this.recallable = true,
    this.recallNote,
  });

  /// Thả cảm xúc (`love`, `haha`...); bấm lại cảm xúc đang chọn là bỏ.
  final void Function(String reaction)? onReact;
  final String? myReaction;
  final VoidCallback? onReply;
  final bool saved;
  final VoidCallback? onToggleSave;
  final bool pinned;
  final VoidCallback? onTogglePin;
  final VoidCallback? onForward;
  final VoidCallback? onMarkUnread;
  final VoidCallback? onCopy;
  final VoidCallback? onEdit;
  final List<ChatMenuExtraItem> extras;
  final VoidCallback? onHide;

  /// Thu hồi với mọi người (chỉ tin của mình). [recallable] false: mục mờ kèm "Quá hạn" và dòng [recallNote].
  final VoidCallback? onRecall;
  final bool recallable;
  final String? recallNote;
}

const _menuBg = Color(0xFF111111);
const _menuDanger = WebPalette.danger300Xf87171;
const _reactions = [('love', '❤️'), ('haha', '😆'), ('wow', '😮'), ('sad', '😢'), ('angry', '😡'), ('like', '👍')];

/// Menu nhấn giữ tin nhắn ĐÚNG mẫu màn 12 (web `ConnectMessageMenu`): nền đen, ↩ Trả lời · Lưu tin nhắn · Ghim · ↪ Chuyển tiếp ·
/// ✔ Đánh dấu chưa đọc · ⧉ Sao chép · ✎ Sửa tin · 🗑 Xoá với tôi · 🗑 Thu hồi với mọi người (hai mục xoá màu đỏ), hàng cảm xúc ở đầu.
/// "Lưu tin nhắn" và "Ghim" vẽ icon Lucide (ngôi sao, ghim) như web, gán được qua vị trí icon; các mục khác là ký tự như web.
Future<void> showChatExtendedMessageMenu(BuildContext context, ChatExtendedMenuItems items) {
  return showAppModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) {
      void choose(VoidCallback work) {
        Navigator.pop(ctx);
        work();
      }

      Widget row(String key, String icon, String label, VoidCallback? onTap, {bool danger = false, bool disabled = false, String? note, Key? widgetKey, (String, IconData)? lucide}) {
        final color = danger ? _menuDanger : Colors.white;
        return InkWell(
          key: widgetKey ?? Key('msgMenu-$key'),
          onTap: disabled || onTap == null ? null : () => choose(onTap),
          child: Opacity(
            opacity: disabled ? 0.45 : 1,
            child: Container(
              constraints: const BoxConstraints(minHeight: 46),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: lucide == null
                        ? Text(icon, style: TextStyle(fontSize: 17, color: color))
                        : Align(alignment: Alignment.centerLeft, child: BrandSlotIcon.lucide(lucide.$1, lucide.$2, size: 17, color: color)),
                  ),
                  const SizedBox(width: 6),
                  Expanded(child: Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: color))),
                  if (note != null) Text(note, style: const TextStyle(fontSize: 12.5, color: WebPalette.neutral300)),
                ],
              ),
            ),
          ),
        );
      }

      final rows = <Widget>[
        if (items.onReply != null) row('reply', '↩', 'Trả lời', items.onReply),
        if (items.onToggleSave != null) row('save', '', items.saved ? 'Bỏ lưu tin nhắn' : 'Lưu tin nhắn', items.onToggleSave, lucide: (MobileIconSlots.connectToolsSavedMessages, LucideIcons.star)),
        if (items.onTogglePin != null) row('pin', '', items.pinned ? 'Bỏ ghim' : 'Ghim', items.onTogglePin, lucide: (MobileIconSlots.chatMessagePin, LucideIcons.pin)),
        if (items.onForward != null) row('forward', '↪', 'Chuyển tiếp', items.onForward),
        if (items.onMarkUnread != null) row('unread', '✔', 'Đánh dấu chưa đọc', items.onMarkUnread),
        if (items.onCopy != null) row('copy', '⧉', 'Sao chép', items.onCopy),
        if (items.onEdit != null) row('edit', '✎', 'Sửa tin', items.onEdit),
        for (final e in items.extras) row(e.key, e.icon, e.label, e.onTap, widgetKey: e.widgetKey, danger: e.danger, lucide: e.lucide),
        if (items.onHide != null) row('hide', '🗑', 'Xoá với tôi', items.onHide, danger: true),
        if (items.onRecall != null)
          row('recall', '🗑', 'Thu hồi với mọi người', items.onRecall, danger: true, disabled: !items.recallable, note: items.recallable ? null : 'Quá hạn'),
        if (items.onRecall != null && !items.recallable && items.recallNote != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
            child: Text('${items.recallNote}.', key: const Key('msgMenu-recallNote'), style: const TextStyle(fontSize: 12.5, color: WebPalette.neutral300)),
          ),
      ];

      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (items.onReact != null) ...[
                Center(
                  child: Container(
                    key: const Key('msgMenu-reactions'),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: _menuBg,
                      borderRadius: BorderRadius.circular(36),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 18, offset: const Offset(0, 6))],
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final (key, emoji) in _reactions)
                            GestureDetector(
                              onTap: () => choose(() => items.onReact!(key)),
                              child: Container(
                                margin: const EdgeInsets.symmetric(horizontal: 2),
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: items.myReaction == key ? Colors.white.withValues(alpha: 0.2) : Colors.transparent,
                                  shape: BoxShape.circle,
                                ),
                                child: Text(emoji, style: const TextStyle(fontSize: 28, height: 1.15)),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Container(
                key: const Key('msgMenu'),
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: _menuBg,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 14, offset: const Offset(0, 4))],
                ),
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.72),
                child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: rows)),
              ),
            ],
          ),
        ),
      );
    },
  );
}
