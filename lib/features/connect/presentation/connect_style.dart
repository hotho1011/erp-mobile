import 'package:flutter/material.dart';

import '../../../core/i18n/app_i18n.dart';

/// Màu và kích thước dùng chung của giao diện kênh khách (gọn, tối thiểu, vùng chạm >= 44).
class ConnectStyle {
  ConnectStyle._();

  static const Color brand = Color(0xFF0D9488);
  static const Color brandDark = Color(0xFF0F766E);
  static const Color ink = Color(0xFF0F172A);
  static const Color muted = Color(0xFF64748B);
  static const Color line = Color(0xFFE2E8F0);
  static const Color surface = Color(0xFFF8FAFC);
  static const Color danger = Color(0xFFDC2626);

  /// Vùng chạm tối thiểu.
  static const double touch = 48;
  static const double maxFormWidth = 440;

  static ButtonStyle primaryButton() => FilledButton.styleFrom(
    backgroundColor: brand,
    foregroundColor: Colors.white,
    minimumSize: const Size.fromHeight(touch),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
  );

  static InputDecoration field(String label, {String? hint, String? errorText, Widget? prefix}) => InputDecoration(
    labelText: label,
    hintText: hint,
    errorText: errorText,
    prefixIcon: prefix,
    filled: true,
    fillColor: Colors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: line)),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: line)),
    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: brand, width: 1.6)),
  );
}

/// Bảng màu theo sáng/tối của màn kênh khách (mọi màn mới đọc qua [ConnectPalette.of], không đặt màu cứng).
class ConnectPalette {
  const ConnectPalette._({
    required this.dark,
    required this.bg,
    required this.card,
    required this.ink,
    required this.muted,
    required this.line,
    required this.brand,
    required this.brandSoft,
    required this.onBrand,
    required this.danger,
    required this.ok,
    required this.warn,
    required this.field,
    this.family,
  });

  /// Font của giao diện (cá nhân hoá). Kiểu chữ của nút không thừa kế font của theme nên phải gắn tường minh.
  final String? family;

  final bool dark;
  final Color bg;
  final Color card;
  final Color ink;
  final Color muted;
  final Color line;
  final Color brand;
  final Color brandSoft;
  final Color onBrand;
  final Color danger;
  final Color ok;
  final Color warn;
  final Color field;

  static const ConnectPalette light = ConnectPalette._(
    dark: false,
    bg: Color(0xFFF8FAFC),
    card: Colors.white,
    ink: Color(0xFF0F172A),
    muted: Color(0xFF64748B),
    line: Color(0xFFE2E8F0),
    brand: Color(0xFF0D9488),
    brandSoft: Color(0xFFCCFBF1),
    onBrand: Colors.white,
    danger: Color(0xFFDC2626),
    ok: Color(0xFF16A34A),
    warn: Color(0xFFD97706),
    field: Color(0xFFF1F5F9),
  );

  static const ConnectPalette darkPalette = ConnectPalette._(
    dark: true,
    bg: Color(0xFF0B1220),
    card: Color(0xFF111A2B),
    ink: Color(0xFFE2E8F0),
    muted: Color(0xFF94A3B8),
    line: Color(0xFF1E293B),
    brand: Color(0xFF2DD4BF),
    brandSoft: Color(0xFF134E4A),
    onBrand: Color(0xFF042F2E),
    danger: Color(0xFFF87171),
    ok: Color(0xFF4ADE80),
    warn: Color(0xFFFBBF24),
    field: Color(0xFF1E293B),
  );

  static ConnectPalette of(BuildContext context) {
    final theme = Theme.of(context);
    final base = theme.brightness == Brightness.dark ? darkPalette : light;
    final family = theme.textTheme.labelLarge?.fontFamily;
    return family == null ? base : base._withFamily(family);
  }

  ConnectPalette _withFamily(String f) => ConnectPalette._(
    dark: dark,
    bg: bg,
    card: card,
    ink: ink,
    muted: muted,
    line: line,
    brand: brand,
    brandSoft: brandSoft,
    onBrand: onBrand,
    danger: danger,
    ok: ok,
    warn: warn,
    field: field,
    family: f,
  );

  ButtonStyle primary({double height = ConnectStyle.touch}) => FilledButton.styleFrom(
    backgroundColor: brand,
    foregroundColor: onBrand,
    disabledBackgroundColor: brand.withValues(alpha: 0.4),
    disabledForegroundColor: onBrand.withValues(alpha: 0.8),
    minimumSize: Size.fromHeight(height),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    textStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, fontFamily: family),
  );

  ButtonStyle secondary({double height = ConnectStyle.touch}) => OutlinedButton.styleFrom(
    foregroundColor: ink,
    side: BorderSide(color: line, width: 1.2),
    backgroundColor: card,
    minimumSize: Size.fromHeight(height),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    textStyle: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, fontFamily: family),
  );

  InputDecoration input(String label, {String? hint, Widget? prefix, Widget? suffix, String? errorText}) => InputDecoration(
    labelText: label,
    hintText: hint,
    errorText: errorText,
    prefixIcon: prefix,
    suffixIcon: suffix,
    filled: true,
    fillColor: card,
    labelStyle: TextStyle(color: muted),
    hintStyle: TextStyle(color: muted),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: line)),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: line)),
    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: brand, width: 1.6)),
  );

  /// Ô tìm dạng viên thuốc (danh sách tin nhắn, khách hàng).
  InputDecoration search(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(color: muted, fontSize: 15),
    prefixIcon: Icon(Icons.search_rounded, color: muted, size: 22),
    filled: true,
    fillColor: field,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
  );
}

/// Đặt độ rộng tối đa cho nội dung trên máy tính bảng (giữ cột đọc dễ), giữa màn.
class ConnectMaxWidth extends StatelessWidget {
  const ConnectMaxWidth({super.key, required this.child, this.maxWidth = ConnectStyle.maxFormWidth});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
  );
}

/// Logo doanh nghiệp: ảnh nếu có, không thì ô vuông bo góc với chữ viết tắt.
class ConnectTenantLogo extends StatelessWidget {
  const ConnectTenantLogo({super.key, required this.name, this.logoUrl, this.size = 64});
  final String name;
  final String? logoUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = ConnectPalette.of(context);
    final radius = BorderRadius.circular(size * 0.26);
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: p.brand, borderRadius: radius),
      alignment: Alignment.center,
      child: Text(connectInitials(name), style: TextStyle(color: p.onBrand, fontWeight: FontWeight.w800, fontSize: size * 0.34)),
    );
    final url = (logoUrl ?? '').trim();
    if (!url.startsWith('https://')) return fallback;
    return ClipRRect(
      borderRadius: radius,
      child: Image.network(url, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback),
    );
  }
}

/// Chữ viết tắt (hai chữ) cho avatar.
String connectInitials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first.substring(0, parts.first.length >= 2 ? 2 : 1).toUpperCase();
  return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
}

class ConnectAvatar extends StatelessWidget {
  const ConnectAvatar({super.key, required this.name, this.size = 44, this.group = false, this.online = false});
  final String name;
  final double size;
  final bool group;

  /// Chấm xanh "đang hoạt động" ở góc.
  final bool online;

  @override
  Widget build(BuildContext context) {
    final circle = _circle();
    if (!online) return circle;
    final p = ConnectPalette.of(context);
    final dot = size * 0.28;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          circle,
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(width: dot, height: dot, decoration: BoxDecoration(color: p.ok, shape: BoxShape.circle, border: Border.all(color: p.card, width: 2))),
          ),
        ],
      ),
    );
  }

  Widget _circle() {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: group ? ConnectStyle.brandDark : ConnectStyle.brand, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: group
          ? Icon(Icons.groups_rounded, color: Colors.white, size: size * 0.5)
          : Text(
              connectInitials(name),
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: size * 0.34),
            ),
    );
  }
}

/// Thời gian ngắn cho danh sách: hôm nay -> HH:mm, khác -> dd/MM.
String connectShortTime(DateTime? t, {DateTime? now}) {
  if (t == null) return '';
  final local = t.toLocal();
  final n = (now ?? DateTime.now());
  String two(int v) => v.toString().padLeft(2, '0');
  if (local.year == n.year && local.month == n.month && local.day == n.day) return '${two(local.hour)}:${two(local.minute)}';
  return '${two(local.day)}/${two(local.month)}';
}

class ConnectCountBadge extends StatelessWidget {
  const ConnectCountBadge(this.count, {super.key});
  final int count;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return Container(
      constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(color: ConnectStyle.danger, borderRadius: BorderRadius.circular(10)),
      alignment: Alignment.center,
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700, height: 1.1),
      ),
    );
  }
}

/// Nút "?" mở gợi ý NGẮN (thay cho đoạn mô tả dài trên màn hình). [textKey] là khoá i18n của gợi ý.
class ConnectHelpButton extends StatelessWidget {
  const ConnectHelpButton(this.textKey, {super.key});
  final String textKey;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: const Key('helpButton'),
      tooltip: '?',
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: const Icon(Icons.help_outline_rounded, size: 22, color: ConnectStyle.muted),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        backgroundColor: Colors.white,
        showDragHandle: true,
        builder: (_) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Text(textKey.tr(), key: const Key('helpText'), style: const TextStyle(fontSize: 15, height: 1.45, color: ConnectStyle.ink)),
        ),
      ),
    );
  }
}
