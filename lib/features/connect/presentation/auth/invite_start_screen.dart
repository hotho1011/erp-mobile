import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../data/connect_services.dart';
import '../../data/connect_workspace_actions.dart';
import '../../domain/connect_links.dart';
import '../../domain/connect_models.dart';
import '../connect_style.dart';
import '../shell/customer_shell.dart';

/// Mở link / quét QR mời: "Trò chuyện với (Doanh nghiệp)", logo, tên nhân viên mời, tên khách điền sẵn, MỘT nút "Bắt đầu" -> vào chat
/// ngay, KHÔNG OTP. Thẻ doanh nghiệp vào "ví phiên" của máy; lần sau mở app là vào thẳng danh sách tin nhắn.
class InviteStartScreen extends StatefulWidget {
  const InviteStartScreen({super.key, required this.tenantCode, this.inviteCode});

  final String tenantCode;
  final String? inviteCode;

  @override
  State<InviteStartScreen> createState() => _InviteStartScreenState();
}

class _InviteStartScreenState extends State<InviteStartScreen> {
  final _nameCtl = TextEditingController();
  ConnectInvitePreview? _preview;
  bool _loading = true;
  bool _busy = false;
  bool _invalid = false;
  bool _failed = false;
  String _failKey = 'connect.invite.failed';

  @override
  void initState() {
    super.initState();
    _nameCtl.addListener(_onName);
    _load();
  }

  void _onName() {
    if (mounted) setState(() => _failed = false);
  }

  @override
  void dispose() {
    _nameCtl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final services = ConnectServices.instance..ensureReady();
    try {
      final p = await services.auth.resolveInvite(widget.tenantCode, inviteCode: widget.inviteCode);
      if (!mounted) return;
      setState(() {
        _preview = p;
        _loading = false;
        if (_nameCtl.text.isEmpty) {
          final known = context.read<AuthProvider>().customerWallet.map((s) => s.displayName).where((n) => n.trim().isNotEmpty).firstOrNull;
          final name = (p.inviteeName ?? '').trim().isNotEmpty ? p.inviteeName! : (known ?? '');
          if (name.isNotEmpty) _nameCtl.text = name;
        }
      });
    } catch (_) {
      // Mã sai / hết hạn / đã dùng: một thông báo chung (chống dò).
      if (mounted) setState(() { _loading = false; _invalid = true; });
    }
  }

  Future<void> _start() async {
    final name = _nameCtl.text.trim();
    if (name.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    final auth = context.read<AuthProvider>();
    final navigator = Navigator.of(context);
    setState(() { _busy = true; _failed = false; });
    try {
      final session = await ConnectWorkspaceActions(auth).startWithInvite(tenantCode: widget.tenantCode, inviteCode: widget.inviteCode, displayName: name);
      if (!mounted) return;
      // Vào thẳng cuộc trò chuyện vừa tạo: vỏ khách nhận link hội thoại khi dựng xong. Đã có vỏ khách bên dưới (thêm doanh nghiệp
      // khi đang là khách) thì quay về đó, không dựng vỏ mới.
      final conv = session.joinedConversationId;
      ConnectLinkInbox.pending.value = ConnectLink(tenantCode: session.tenantCode, conversationId: (conv ?? '').isEmpty ? null : conv);
      if (CustomerShell.mounted > 0) {
        navigator.popUntil((r) => r.isFirst);
      } else {
        navigator.pushAndRemoveUntil(MaterialPageRoute<void>(builder: (_) => const CustomerShell()), (r) => false);
      }
    } catch (e) {
      // Link cá nhân gắn thiết bị đầu tiên (409), giới hạn tốc độ (429), mạng: nói gọn, chỉ cách xử lý.
      final key = e is ConnectAuthException
          ? switch (e.error) {
              ConnectAuthError.deviceBound => 'connect.invite.device_bound',
              ConnectAuthError.rateLimited => 'connect.login.error.rate',
              ConnectAuthError.network => 'connect.login.error.network',
              _ => 'connect.invite.failed',
            }
          : 'connect.invite.failed';
      if (mounted) setState(() { _busy = false; _failed = true; _failKey = key; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ConnectPalette.of(context);
    final preview = _preview;
    final tenant = preview?.tenant;
    final inviter = [preview?.inviterName, preview?.inviterTitle].where((s) => (s ?? '').trim().isNotEmpty).join(' · ');
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: Icon(Icons.arrow_back_ios_new, size: 18, color: p.ink),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: ConnectMaxWidth(
            child: _loading
                ? Padding(padding: const EdgeInsets.only(top: 80), child: Center(child: CircularProgressIndicator(color: p.brand)))
                : _invalid || tenant == null
                ? Column(
                    key: const Key('inviteInvalid'),
                    children: [
                      const SizedBox(height: 48),
                      Icon(Icons.link_off_rounded, size: 52, color: p.muted),
                      const SizedBox(height: 12),
                      Text('connect.invite.invalid'.tr(), textAlign: TextAlign.center, style: TextStyle(color: p.ink, fontSize: 17, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Text('connect.invite.invalid_hint'.tr(), textAlign: TextAlign.center, style: TextStyle(color: p.muted, fontSize: 14, height: 1.4)),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 8),
                      Center(child: ConnectTenantLogo(name: tenant.name, logoUrl: tenant.logoUrl, size: 76)),
                      const SizedBox(height: 18),
                      Text(
                        'connect.invite.chat_with'.tr(args: {'tenant': tenant.name}),
                        key: const Key('inviteTenantName'),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: p.ink, height: 1.25),
                      ),
                      if (inviter.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(inviter, key: const Key('inviteInviter'), textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: p.muted)),
                      ],
                      const SizedBox(height: 28),
                      TextField(
                        key: const Key('inviteNameField'),
                        controller: _nameCtl,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.done,
                        style: TextStyle(color: p.ink, fontSize: 16),
                        decoration: p.input('connect.invite.name'.tr(), prefix: Icon(Icons.person_outline_rounded, color: p.muted)),
                        onSubmitted: (_) => _start(),
                      ),
                      const SizedBox(height: 16),
                      if (preview?.captchaRequired == true)
                        OutlinedButton.icon(
                          key: const Key('inviteOpenBrowser'),
                          style: p.secondary(height: 52),
                          icon: const Icon(Icons.open_in_browser_rounded),
                          label: Text('connect.invite.open_browser'.tr()),
                          onPressed: () => launchUrl(Uri.parse(ConnectLink(tenantCode: widget.tenantCode, inviteCode: widget.inviteCode).toWebLink()), mode: LaunchMode.externalApplication),
                        )
                      else
                        FilledButton(
                          key: const Key('inviteStart'),
                          style: p.primary(height: 52),
                          onPressed: _busy || _nameCtl.text.trim().isEmpty ? null : _start,
                          child: _busy ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: p.onBrand)) : Text('connect.invite.start'.tr()),
                        ),
                      if (_failed) ...[
                        const SizedBox(height: 12),
                        Text(_failKey.tr(), key: const Key('inviteFailed'), textAlign: TextAlign.center, style: TextStyle(color: p.danger, fontSize: 14)),
                      ],
                      const SizedBox(height: 14),
                      Text('connect.invite.next_time'.tr(), textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: p.muted)),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
