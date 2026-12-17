import 'package:flutter/material.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../../auth/presentation/screens/login_screen.dart';
import '../../domain/connect_links.dart';
import '../connect_style.dart';
import 'customer_entry_screen.dart';
import 'device_login_screen.dart';
import 'invite_start_screen.dart';

/// Màn đầu khi CHƯA đăng nhập (chỉ hiện khi kênh khách bật): hai thẻ lớn "Nhân viên" (đăng nhập ERP như cũ, không đổi gì)
/// và "Khách hàng" (quét QR / dán link mời). Link mời mở app sẽ vào thẳng màn "Trò chuyện với (Doanh nghiệp)".
class LoginChoiceScreen extends StatefulWidget {
  const LoginChoiceScreen({super.key});

  @override
  State<LoginChoiceScreen> createState() => _LoginChoiceScreenState();
}

class _LoginChoiceScreenState extends State<LoginChoiceScreen> {
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    ConnectLinkInbox.pending.addListener(_consumeLink);
    WidgetsBinding.instance.addPostFrameCallback((_) => _consumeLink());
  }

  @override
  void dispose() {
    ConnectLinkInbox.pending.removeListener(_consumeLink);
    super.dispose();
  }

  void _consumeLink() {
    if (!mounted || _opening) return;
    final link = ConnectLinkInbox.pending.value;
    if (link == null) return;
    final route = ModalRoute.of(context);
    if (route?.isCurrent != true) {
      // Màn khác đang phủ lên (màn quét, màn đăng nhập): link mời / QR thiết bị vẫn phải mở, đưa về màn này trước.
      if (!(link.isInvite || link.isDeviceLogin) || route == null) return;
      Navigator.of(context).popUntil((r) => r == route);
    }
    ConnectLinkInbox.take();
    _opening = true;
    Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => link.isInvite ? InviteStartScreen(tenantCode: link.tenantCode, inviteCode: link.inviteCode) : link.isDeviceLogin ? const DeviceLoginScreen() : const CustomerEntryScreen()))
        .whenComplete(() => _opening = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = ConnectPalette.of(context);
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: (c.maxHeight - 48).clamp(0, double.infinity)),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: ConnectStyle.maxFormWidth),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 76,
                          height: 76,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.line)),
                          child: Image.asset('assets/images/svn_logo.png', fit: BoxFit.contain, errorBuilder: (_, _, _) => Icon(Icons.chat_bubble_outline, color: p.brand)),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text('connect.choice.title'.tr(), textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: p.ink)),
                      const SizedBox(height: 28),
                      ConnectChoiceCard(
                        key: const Key('choiceStaff'),
                        icon: Icons.badge_outlined,
                        title: 'connect.choice.staff'.tr(),
                        subtitle: 'connect.choice.staff_desc'.tr(),
                        onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const LoginScreen())),
                      ),
                      const SizedBox(height: 14),
                      ConnectChoiceCard(
                        key: const Key('choiceCustomer'),
                        icon: Icons.forum_outlined,
                        title: 'connect.choice.customer'.tr(),
                        subtitle: 'connect.choice.customer_desc'.tr(),
                        onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const CustomerEntryScreen())),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Thẻ chọn lớn: icon trong ô màu, tên, MỘT dòng mô tả, mũi tên.
class ConnectChoiceCard extends StatelessWidget {
  const ConnectChoiceCard({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ConnectPalette.of(context);
    return Material(
      color: p.card,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 96),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: p.line)),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: p.brandSoft, borderRadius: BorderRadius.circular(14)),
                child: Icon(icon, color: p.brand, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: p.ink)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: TextStyle(fontSize: 14, color: p.muted, height: 1.3)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, color: p.muted),
            ],
          ),
        ),
      ),
    );
  }
}
