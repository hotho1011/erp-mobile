import 'package:flutter/widgets.dart';

import '../../data/models/chat_models.dart';

/// Một mục thêm vào menu nhấn giữ / "⋯" của tin (vd. "⚡ Biến thành…" của kênh khách ERP Connect, mẫu màn 15).
class ChatMessageExtraAction {
  const ChatMessageExtraAction({required this.title, required this.onTap, this.leading, this.icon, this.key, this.slot, this.danger = false});

  final String title;
  final VoidCallback onTap;

  /// Biểu tượng chữ (emoji) đứng đầu dòng; vắng thì dùng [icon].
  final String? leading;
  final IconData? icon;
  final Key? key;

  /// Vị trí icon web gán được (`MobileIconSlots`); chưa gán thì vẽ [icon].
  final String? slot;

  /// Mục nguy hiểm (chữ đỏ, như "Thu hồi với mọi người").
  final bool danger;
}

/// Chỗ cắm TUỲ CHỌN của một nguồn chat (`ChatThreadBackend`) cho từng TIN trong khung chat dùng chung — kênh khách phía nhân viên dùng để
/// "biến tin thành nghiệp vụ ERP" (mẫu màn 15–18):
/// - mục thêm trong menu của tin;
/// - tô viền một tin (tin của khách có từ khoá gợi ý);
/// - khối dưới bong bóng (chip gợi ý "⚡ Biến thành 🛠 Maint.?", chip bản ghi đã tạo từ tin).
/// Nguồn khác không cài nên giữ nguyên hành vi cũ. Khung chat chỉ dùng khi `backend is ChatThreadMessageHooks`; đổi dữ liệu thì nguồn báo
/// qua `uiChanges` để khung chat vẽ lại.
abstract mixin class ChatThreadMessageHooks {
  List<ChatMessageExtraAction> extraMessageActions(BuildContext context, ChatMessage message) => const [];

  /// Tô viền vàng bong bóng của tin này.
  bool highlightMessage(ChatMessage message) => false;

  /// Khối dưới bong bóng; null = không có.
  Widget? buildMessageFooter(BuildContext context, ChatMessage message, {required bool isMe}) => null;
}
