import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/config/app_environment.dart';
import '../../../../core/i18n/app_i18n.dart';
import '../../data/connect_services.dart';
import '../../domain/connect_models.dart';
import '../../domain/connect_repositories.dart';
import '../connect_style.dart';

/// Chia sẻ link mời (thay được khi test; mặc định bảng chia sẻ của hệ thống: Zalo, Messenger, SMS cá nhân...).
typedef ConnectShareFn = Future<void> Function(String text, String subject);

Future<void> defaultConnectShare(String text, String subject) => SharePlus.instance.share(ShareParams(text: text, subject: subject));

/// Tên doanh nghiệp hiện cho khách khi nhân viên chỉ có mã (slug) công ty.
String connectTenantLabel(String slugOrName) {
  final t = slugOrName.trim();
  return t.isNotEmpty && !t.contains(' ') && t.length <= 16 ? t.toUpperCase() : t;
}

/// "Mời khách" của NHÂN VIÊN (quyền `connect.invite.manage`), ba chạm: ngăn trượt nhập Tên (SĐT không bắt buộc) -> "Tạo lời mời" ->
/// màn QR lớn với "Gửi qua Zalo" (bảng chia sẻ, câu mời soạn sẵn) và "Sao chép link". QR chung của công ty mở từ cùng ngăn trượt.
Future<void> showConnectInviteSheet(BuildContext context, {ConnectInviteRepository? repository, ConnectShareFn? share, String tenantName = ''}) async {
  final repo = repository ?? (ConnectServices.instance..ensureReady()).invite;
  final p = ConnectPalette.of(context);
  final navigator = Navigator.of(context);
  final result = await showModalBottomSheet<_InviteResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: p.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => ConnectInviteSheet(repository: repo),
  );
  if (result == null) return;
  await navigator.push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => ConnectInviteQrScreen(
        link: result.link,
        inviteeName: result.invite?.inviteeName,
        expiresAt: result.invite?.expiresAt,
        shared: result.invite == null,
        tenantName: connectTenantLabel(tenantName),
        share: share ?? defaultConnectShare,
      ),
    ),
  );
}

class _InviteResult {
  const _InviteResult({required this.link, this.invite});
  final String link;
  final ConnectInvite? invite;
}

/// Ngăn trượt "Mời khách": chỉ cần tên.
class ConnectInviteSheet extends StatefulWidget {
  const ConnectInviteSheet({super.key, required this.repository});
  final ConnectInviteRepository repository;

  @override
  State<ConnectInviteSheet> createState() => _ConnectInviteSheetState();
}

class _ConnectInviteSheetState extends State<ConnectInviteSheet> {
  final _nameCtl = TextEditingController();
  final _phoneCtl = TextEditingController();
  ConnectOrgInvite? _org;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtl.addListener(() => setState(() => _error = null));
    _loadOrg();
  }

  @override
  void dispose() {
    _nameCtl.dispose();
    _phoneCtl.dispose();
    super.dispose();
  }

  Future<void> _loadOrg() async {
    try {
      final o = await widget.repository.orgInvite();
      if (mounted) setState(() => _org = o);
    } catch (_) {}
  }

  Future<void> _create() async {
    if (_busy) return;
    if (_nameCtl.text.trim().isEmpty) {
      setState(() => _error = 'connect.invite.sheet.need_name'.tr());
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final inv = await widget.repository.createInvite(name: _nameCtl.text.trim(), phone: _phoneCtl.text.trim());
      if (mounted) Navigator.of(context).pop(_InviteResult(link: inv.link, invite: inv));
    } catch (_) {
      if (mounted) setState(() { _busy = false; _error = 'connect.inbox.error'.tr(); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = ConnectPalette.of(context);
    final org = _org;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: ConnectMaxWidth(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('connect.invite.sheet.title'.tr(), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.ink)),
              const SizedBox(height: 16),
              TextField(
                key: const Key('inviteName'),
                controller: _nameCtl,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                style: TextStyle(color: p.ink, fontSize: 16),
                decoration: p.input('connect.invite.sheet.name'.tr(), errorText: _error),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('invitePhone'),
                controller: _phoneCtl,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.done,
                style: TextStyle(color: p.ink, fontSize: 16),
                decoration: p.input('connect.invite.sheet.phone'.tr(), hint: 'connect.invite.sheet.optional'.tr()),
                onSubmitted: (_) => _create(),
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('inviteCreate'),
                style: p.primary(height: 52),
                onPressed: _busy ? null : _create,
                child: _busy ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: p.onBrand)) : Text('connect.invite.sheet.create'.tr()),
              ),
              if (org != null && org.enabled && (org.link ?? '').isNotEmpty) ...[
                const SizedBox(height: 6),
                TextButton.icon(
                  key: const Key('inviteOrg'),
                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48), foregroundColor: p.brand),
                  icon: const Icon(Icons.qr_code_2_rounded),
                  label: Text('connect.invite.sheet.org_show'.tr()),
                  onPressed: () => Navigator.of(context).pop(_InviteResult(link: org.link!)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Màn QR lớn để khách quét tại chỗ (camera hoặc Zalo), "Gửi qua Zalo" (bảng chia sẻ của máy, câu mời soạn sẵn), "Sao chép link".
class ConnectInviteQrScreen extends StatefulWidget {
  const ConnectInviteQrScreen({
    super.key,
    required this.link,
    required this.share,
    this.inviteeName,
    this.expiresAt,
    this.shared = false,
    this.tenantName = '',
  });

  final String link;
  final String? inviteeName;
  final DateTime? expiresAt;

  /// QR chung của công ty (ai quét cũng vào hộp thư chung).
  final bool shared;
  final String tenantName;
  final ConnectShareFn share;

  @override
  State<ConnectInviteQrScreen> createState() => _ConnectInviteQrScreenState();
}

class _ConnectInviteQrScreenState extends State<ConnectInviteQrScreen> {
  bool _copied = false;

  /// Câu mời soạn sẵn: doanh nghiệp + link + cài app.
  String get shareText => 'connect.invite.sheet.share_text'.tr(args: {
    'tenant': widget.tenantName.isEmpty ? 'connect.invite.sheet.us'.tr() : widget.tenantName,
    'link': widget.link,
    'ios': AppEnvironment.appStoreUrl,
    'android': AppEnvironment.playStoreUrl,
  });

  int get _hours {
    final e = widget.expiresAt;
    if (e == null) return 48;
    final h = (e.difference(DateTime.now()).inMinutes / 60).ceil();
    return h <= 0 ? 1 : h;
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.link));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final p = ConnectPalette.of(context);
    final name = (widget.inviteeName ?? '').trim();
    final title = widget.shared ? 'connect.invite.qr.shared_title'.tr() : (name.isEmpty ? 'connect.invite.sheet.title'.tr() : 'connect.invite.qr.title'.tr(args: {'name': name}));
    final hours = _hours;
    final sub = widget.shared
        ? 'connect.invite.sheet.org_hint'.tr()
        : hours > 48
        ? 'connect.invite.qr.once_days'.tr(args: {'d': (hours / 24).round()})
        : 'connect.invite.qr.once'.tr(args: {'h': hours});
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        backgroundColor: p.bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          key: const Key('inviteQrClose'),
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: Icon(Icons.close_rounded, color: p.ink),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            final qr = (c.maxWidth - 72).clamp(180.0, 320.0);
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: ConnectMaxWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(title, key: const Key('inviteQrTitle'), textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: p.ink)),
                    const SizedBox(height: 4),
                    Text(sub, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: p.muted)),
                    const SizedBox(height: 20),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.line)),
                        child: QrImageView(key: const Key('inviteQr'), data: widget.link, size: qr, backgroundColor: Colors.white),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text('connect.invite.sheet.qr_caption'.tr(), key: const Key('inviteQrCaption'), textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: p.ink, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      key: const Key('inviteShare'),
                      style: p.primary(height: 52),
                      icon: const Icon(Icons.send_rounded),
                      label: Text('connect.invite.sheet.share'.tr()),
                      onPressed: () => widget.share(shareText, 'connect.invite.sheet.share_subject'.tr()),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      key: const Key('inviteCopy'),
                      style: p.secondary(height: 52),
                      icon: Icon(_copied ? Icons.check_rounded : Icons.copy_rounded),
                      label: Text((_copied ? 'connect.invite.sheet.copied' : 'connect.invite.sheet.copy').tr()),
                      onPressed: _copy,
                    ),
                    const SizedBox(height: 10),
                    SelectableText(widget.link, key: const Key('inviteLink'), textAlign: TextAlign.center, maxLines: 2, style: TextStyle(fontSize: 12.5, color: p.muted)),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
