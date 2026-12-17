import 'package:flutter/material.dart';

import '../../../core/i18n/app_i18n.dart';
import '../domain/connect_models.dart';
import 'connect_style.dart';

/// Dòng danh sách kiểu Zalo: avatar, tên + giờ, xem trước + số chưa đọc. Dùng cho "Tin nhắn" của khách và "Khách hàng" của nhân viên.
/// Chữ to (1.3-1.6x) vẫn không tràn: tên/xem trước một dòng, cắt "…"; giờ và huy hiệu co theo nội dung.
class ConnectThreadTile extends StatelessWidget {
  const ConnectThreadTile({
    super.key,
    required this.avatar,
    required this.title,
    required this.preview,
    this.time,
    this.unread = 0,
    this.markedUnread = false,
    this.pinned = false,
    this.muted = false,
    this.trailing,
    required this.onTap,
    this.onLongPress,
  });

  final Widget avatar;
  final String title;
  final String preview;
  final DateTime? time;
  final int unread;
  final bool markedUnread;
  final bool pinned;
  final bool muted;

  /// Phần thêm ở dòng dưới bên phải (vd. nhãn trạng thái của nhân viên).
  final Widget? trailing;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final p = ConnectPalette.of(context);
    final bold = unread > 0 || markedUnread;
    return Material(
      color: p.card,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              avatar,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 16, fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: p.ink),
                          ),
                        ),
                        if (pinned) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.push_pin_rounded, size: 14, color: p.muted)),
                        if (muted) Padding(padding: const EdgeInsets.only(left: 4), child: Icon(Icons.notifications_off_outlined, size: 14, color: p.muted)),
                        if (time != null) ...[
                          const SizedBox(width: 8),
                          Text(connectListTime(time), style: TextStyle(fontSize: 12.5, color: bold ? p.brand : p.muted, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, color: bold ? p.ink : p.muted, fontWeight: bold ? FontWeight.w600 : FontWeight.w400),
                          ),
                        ),
                        if (trailing != null) ...[const SizedBox(width: 6), trailing!],
                        if (unread > 0) ...[const SizedBox(width: 8), ConnectCountBadge(unread)] else if (markedUnread) ...[const SizedBox(width: 8), Icon(Icons.circle, size: 10, color: p.brand)],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Giờ trong danh sách: hôm nay HH:mm, hôm qua "Hôm qua", trong tuần "T2..CN", cũ hơn dd/MM.
String connectListTime(DateTime? t, {DateTime? now}) {
  if (t == null) return '';
  final local = t.toLocal();
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(local.year, local.month, local.day);
  final diff = today.difference(day).inDays;
  String two(int v) => v.toString().padLeft(2, '0');
  if (diff <= 0) return '${two(local.hour)}:${two(local.minute)}';
  if (diff == 1) return 'connect.time.yesterday'.tr();
  if (diff < 7) return local.weekday == DateTime.sunday ? 'connect.time.sunday'.tr() : 'connect.time.weekday'.tr(args: {'n': local.weekday + 1});
  return '${two(local.day)}/${two(local.month)}';
}

/// Xem trước tin cuối: "Bạn: …" khi là tin của mình, "Tên: …" khi người khác gửi ở nhóm hoặc khi [alwaysSender].
String connectPreviewText(ConnectConversation c, {required String selfId, bool alwaysSender = false}) {
  final m = c.lastMessage;
  if (m == null) return '';
  var text = m.body.trim();
  if (m.sticker != null && text.isEmpty) text = 'connect.chat.preview_sticker'.tr();
  if (text.isEmpty && m.attachments.isNotEmpty) {
    text = m.attachments.first.isImage ? 'connect.chat.preview_image'.tr() : 'connect.chat.preview_file'.tr();
  }
  if (m.isDeleted) text = 'connect.chat.preview_recalled'.tr();
  if (m.isSystem) return text;
  if (m.senderId == selfId) return '${'connect.chat.you'.tr()}: $text';
  if (c.isGroup || alwaysSender) {
    for (final p in c.participants) {
      if (p.id == m.senderId) return '${_firstName(p.displayName)}: $text';
    }
  }
  return text;
}

/// Tên gọi ngắn trong xem trước (Hồ Thọ -> Thọ như Zalo nhóm thì dài; giữ nguyên tên đầy đủ khi ngắn).
String _firstName(String name) {
  final t = name.trim();
  return t.length <= 14 ? t : t.split(RegExp(r'\s+')).last;
}
