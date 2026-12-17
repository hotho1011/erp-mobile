import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../data/connect_services.dart';
import '../../data/connect_workspace_actions.dart';
import '../../domain/connect_models.dart';
import '../auth/otp_input_field.dart';
import '../connect_style.dart';
import 'connect_device_approval.dart';

/// Tab "Tài khoản" của khách: tên, doanh nghiệp, xác minh số điện thoại (TUỲ CHỌN, ẩn khi OA Zalo chưa cấu hình), kênh nhận thông báo
/// (app / Zalo, không có email), thiết bị đang đăng nhập (đăng xuất từ xa), duyệt thiết bị mới bằng QR, ngôn ngữ, đăng xuất.
class CustomerAccountTab extends StatefulWidget {
  const CustomerAccountTab({super.key, this.businesses});

  /// Mục "Doanh nghiệp đã kết nối" (tab Tôi), đặt ngay dưới thẻ tên.
  final Widget? businesses;

  @override
  State<CustomerAccountTab> createState() => _CustomerAccountTabState();
}

class _CustomerAccountTabState extends State<CustomerAccountTab> {
  ConnectProfile? _profile;
  List<ConnectDevice> _devices = const [];
  bool _verificationAvailable = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final auth = context.read<AuthProvider>();
    final session = auth.customerSession;
    if (session == null) return;
    final services = ConnectServices.instance..ensureReady();
    try {
      final opts = await services.auth.loginOptions();
      final profile = await services.auth.getProfile(session);
      final devices = await services.auth.listDevices(session);
      if (!mounted) return;
      setState(() {
        _verificationAvailable = opts.phoneVerificationAvailable;
        _profile = profile;
        _devices = devices;
      });
    } catch (_) {}
  }

  Future<void> _confirmLogout() async {
    final auth = context.read<AuthProvider>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('connect.account.logout_title'.tr()),
        content: Text('connect.account.logout_body'.tr()),
        actions: [
          TextButton(style: TextButton.styleFrom(minimumSize: const Size(48, 48)), onPressed: () => Navigator.pop(ctx, false), child: Text('connect.common.cancel'.tr())),
          TextButton(
            key: const Key('confirmLogout'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: ConnectStyle.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('connect.account.logout'.tr()),
          ),
        ],
      ),
    );
    if (ok == true) await auth.logout();
  }

  Future<void> _verifyPhone() async {
    final auth = context.read<AuthProvider>();
    final session = auth.customerSession;
    if (session == null) return;
    final identity = await showModalBottomSheet<CustomerIdentity>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      builder: (_) => _VerifyPhoneSheet(session: session),
    );
    if (identity == null || !mounted) return;
    await ConnectWorkspaceActions(auth).adoptVerified(identity);
    await _load();
  }

  Future<void> _toggleChannel(ConnectNotifyChannel ch, bool on) async {
    final session = context.read<AuthProvider>().customerSession;
    final p = _profile;
    if (session == null || p == null) return;
    final next = {...p.channels};
    on ? next.add(ch) : next.remove(ch);
    if (next.isEmpty) return;
    try {
      final updated = await _applyAll((s) => ConnectServices.instance.auth.setNotificationChannels(s, next), session);
      if (mounted) setState(() => _profile = updated);
    } catch (_) {
      if (mounted) setState(() => _error = 'connect.inbox.error'.tr());
    }
  }

  Future<void> _togglePreview(bool hide) async {
    final session = context.read<AuthProvider>().customerSession;
    final p = _profile;
    if (session == null || p == null) return;
    try {
      final updated = await _applyAll((s) => ConnectServices.instance.auth.setNotificationChannels(s, p.channels, hidePreview: hide), session);
      if (mounted) setState(() => _profile = updated);
    } catch (_) {
      if (mounted) setState(() => _error = 'connect.inbox.error'.tr());
    }
  }

  /// Cài đặt thông báo áp cho MỌI doanh nghiệp đã kết nối (khách thấy một danh sách tin nhắn chung, không chỉnh từng nơi).
  /// Trả kết quả của doanh nghiệp đang mở; doanh nghiệp khác lỗi thì bỏ qua.
  Future<ConnectProfile> _applyAll(Future<ConnectProfile> Function(CustomerSession s) call, CustomerSession active) async {
    final wallet = context.read<AuthProvider>().customerWallet;
    final result = await call(active);
    for (final s in wallet) {
      if (s.tenantCode == active.tenantCode) continue;
      try {
        await call(s);
      } catch (_) {}
    }
    return result;
  }

  Future<void> _revoke(ConnectDevice d) async {
    final session = context.read<AuthProvider>().customerSession;
    if (session == null) return;
    try {
      await ConnectServices.instance.auth.revokeDevice(session, d.id);
      await _load();
    } catch (_) {
      if (mounted) setState(() => _error = 'connect.inbox.error'.tr());
    }
  }

  Widget _card(List<Widget> children) {
    final p = ConnectPalette.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: p.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }

  TextStyle get _label => TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: ConnectPalette.of(context).ink);

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AuthProvider>().customerSession;
    final i18n = context.watch<AppI18n>();
    final profile = _profile;
    final pal = ConnectPalette.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _card([
          Row(
            children: [
              ConnectAvatar(name: session?.displayName ?? '', size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(session?.displayName ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.ink)),
                  ],
                ),
              ),
            ],
          ),
        ]),
        ?widget.businesses,
        if (_verificationAvailable && profile != null)
          _card([
            Row(children: [Expanded(child: Text('connect.account.phone'.tr(), style: _label)), const ConnectHelpButton('connect.account.phone_hint')]),
            if (profile.verified)
              Text(profile.verifiedPhones.join(', '), key: const Key('verifiedPhone'), style: const TextStyle(color: ConnectStyle.ink))
            else ...[
              OutlinedButton(
                key: const Key('verifyPhoneButton'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(ConnectStyle.touch), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                onPressed: _verifyPhone,
                child: Text('connect.account.phone_verify'.tr()),
              ),
            ],
          ]),
        if (profile != null)
          _card([
            Text('connect.account.notify'.tr(), style: _label),
            SwitchListTile(
              key: const Key('notifyApp'),
              contentPadding: EdgeInsets.zero,
              title: Text('connect.account.notify_app'.tr()),
              value: profile.channels.contains(ConnectNotifyChannel.app),
              onChanged: (v) => _toggleChannel(ConnectNotifyChannel.app, v),
            ),
            SwitchListTile(
              key: const Key('notifyZalo'),
              contentPadding: EdgeInsets.zero,
              title: Text('connect.account.notify_zalo'.tr()),
              subtitle: profile.verified ? null : Text('connect.account.notify_zalo_need'.tr(), style: const TextStyle(fontSize: 12)),
              value: profile.channels.contains(ConnectNotifyChannel.zalo),
              onChanged: profile.verified ? (v) => _toggleChannel(ConnectNotifyChannel.zalo, v) : null,
            ),
            SwitchListTile(
              key: const Key('hidePreview'),
              contentPadding: EdgeInsets.zero,
              title: Text('connect.account.hide_preview'.tr()),
              value: profile.hidePreview,
              onChanged: _togglePreview,
            ),
          ]),
        _card([
          Text('connect.account.devices'.tr(), style: _label),
          const SizedBox(height: 4),
          for (final d in _devices)
            Container(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  const Icon(Icons.smartphone_rounded, size: 20, color: ConnectStyle.muted),
                  const SizedBox(width: 10),
                  Expanded(child: Text(d.current ? '${d.name} · ${'connect.account.this_device'.tr()}' : d.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
                  if (!d.current)
                    TextButton(
                      key: Key('revoke_${d.id}'),
                      style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: ConnectStyle.danger),
                      onPressed: () => _revoke(d),
                      child: Text('connect.account.revoke'.tr()),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            key: const Key('approveDeviceButton'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(ConnectStyle.touch), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
            label: Text('connect.account.approve_device'.tr(), textAlign: TextAlign.center),
            onPressed: () async {
              final auth = context.read<AuthProvider>();
              if (await scanAndApproveDevice(context, auth)) await _load();
            },
          ),
        ]),
        _card([
          Text('connect.account.language'.tr(), style: _label),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            key: const Key('languageToggle'),
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(minimumSize: const Size(48, 44)),
            segments: const [ButtonSegment(value: 'vi', label: Text('Tiếng Việt')), ButtonSegment(value: 'en', label: Text('English'))],
            selected: {i18n.locale.languageCode},
            onSelectionChanged: (s) => i18n.setLocale(Locale(s.first)),
          ),
        ]),
        if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: const TextStyle(color: ConnectStyle.danger, fontSize: 13))),
        OutlinedButton.icon(
          key: const Key('logoutButton'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(ConnectStyle.touch),
            foregroundColor: ConnectStyle.danger,
            side: const BorderSide(color: Color(0xFFFECACA)),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          icon: const Icon(Icons.logout_rounded, size: 20),
          label: Text('connect.account.logout'.tr()),
          onPressed: _confirmLogout,
        ),
      ],
    );
  }
}

class _VerifyPhoneSheet extends StatefulWidget {
  const _VerifyPhoneSheet({required this.session});
  final CustomerSession session;

  @override
  State<_VerifyPhoneSheet> createState() => _VerifyPhoneSheetState();
}

class _VerifyPhoneSheetState extends State<_VerifyPhoneSheet> {
  final _phoneCtl = TextEditingController();
  final _otpCtl = TextEditingController();
  ConnectOtpChallenge? _challenge;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _phoneCtl.dispose();
    _otpCtl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final c = await ConnectServices.instance.auth.requestPhoneVerification(widget.session, _phoneCtl.text.trim());
      if (mounted) setState(() => _challenge = c);
    } catch (_) {
      if (mounted) setState(() => _error = 'connect.login.error.invalid'.tr());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirm(String code) async {
    final c = _challenge;
    if (c == null || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final id = await ConnectServices.instance.auth.confirmPhoneVerification(widget.session, challengeId: c.id, code: code);
      if (mounted) Navigator.pop(context, id);
    } catch (_) {
      if (mounted) {
        _otpCtl.clear();
        setState(() { _busy = false; _error = 'connect.login.error.otp'.tr(); });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _challenge;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('connect.account.phone_verify'.tr(), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ConnectStyle.ink)),
            const SizedBox(height: 12),
            if (c == null) ...[
              TextField(
                key: const Key('verifyPhoneField'),
                controller: _phoneCtl,
                keyboardType: TextInputType.phone,
                decoration: ConnectStyle.field('connect.login.phone.label'.tr(), prefix: const Icon(Icons.phone_outlined)),
                onSubmitted: (_) => _send(),
              ),
              const SizedBox(height: 12),
              FilledButton(key: const Key('verifySend'), style: ConnectStyle.primaryButton(), onPressed: _busy ? null : _send, child: Text('connect.login.send_code'.tr())),
            ] else ...[
              Text('connect.login.otp.sent_zalo'.tr(args: {'target': c.maskedTarget}), style: const TextStyle(color: ConnectStyle.muted)),
              const SizedBox(height: 12),
              OtpInputField(controller: _otpCtl, enabled: !_busy, hasError: _error != null, onCompleted: _confirm),
            ],
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: ConnectStyle.danger, fontSize: 13))),
          ],
        ),
      ),
    );
  }
}
