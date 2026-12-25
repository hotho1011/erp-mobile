import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../data/account/connect_device_prefs.dart';
import '../../data/account/connect_settings_api.dart';
import '../../data/connect_services.dart';
import '../../domain/connect_account_models.dart';
import '../../domain/connect_models.dart';
import '../customer/cx_theme.dart';
import '../connect_terms_view.dart';
import 'customer_security_pages.dart' show CustomerDeleteAccountPage;
import 'customer_settings_tab.dart';
import 'cx_page.dart';

String _on() => 'connect.account.settings.on'.tr();
String _off() => 'connect.account.settings.off'.tr();

/// "📞 Cuộc gọi & họp online": tuỳ chọn THEO MÁY (micro / camera khi vào, đổ chuông).
class CustomerCallPrefsPage extends StatefulWidget {
  const CustomerCallPrefsPage({super.key});

  @override
  State<CustomerCallPrefsPage> createState() => _CustomerCallPrefsPageState();
}

class _CustomerCallPrefsPageState extends State<CustomerCallPrefsPage> {
  ConnectCallDevicePrefs? _prefs;

  @override
  void initState() {
    super.initState();
    ConnectDevicePrefs.readCallPrefs().then((p) {
      if (mounted) setState(() => _prefs = p);
    });
  }

  Future<void> _set(ConnectCallDevicePrefs next) async {
    setState(() => _prefs = next);
    await ConnectDevicePrefs.saveCallPrefs(next);
  }

  @override
  Widget build(BuildContext context) {
    final p = _prefs;
    Widget row(String key, String icon, String label, bool value, ConnectCallDevicePrefs Function(bool v) next) => CxRow(
      key: Key('cxCall_$key'),
      icon: icon,
      label: label,
      trailing: CxSwitch(key: Key('cxCallSwitch_$key'), value: value, onChanged: p == null ? null : (v) => _set(next(v)), onLabel: _on(), offLabel: _off(), semanticLabel: label),
    );
    final v = p ?? const ConnectCallDevicePrefs();
    return CxPage(
      title: 'connect.account.calls.title'.tr(),
      listKey: const Key('cxCallPrefs'),
      children: [
        row('mic', '🎤', 'connect.account.calls.mic'.tr(), v.micOnJoin, (x) => v.copyWith(micOnJoin: x)),
        row('camera', '📹', 'connect.account.calls.camera'.tr(), v.cameraOnJoin, (x) => v.copyWith(cameraOnJoin: x)),
        row('ringtone', '🔔', 'connect.account.calls.ringtone'.tr(), v.ringtone, (x) => v.copyWith(ringtone: x)),
        CxNote('connect.account.calls.note'.tr()),
      ],
    );
  }
}

/// "🔔 Thông báo": kênh nhận (ứng dụng / Zalo khi đã xác minh số) và ẩn nội dung tin — áp cho MỌI doanh nghiệp trong ví.
class CustomerNotifyPage extends StatefulWidget {
  const CustomerNotifyPage({super.key});

  @override
  State<CustomerNotifyPage> createState() => _CustomerNotifyPageState();
}

class _CustomerNotifyPageState extends State<CustomerNotifyPage> {
  ConnectProfile? _profile;
  String? _error;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final session = CustomerSettingsScope.of(context).session;
    if (session == null) return;
    (ConnectServices.instance..ensureReady()).auth.getProfile(session).then((p) {
      if (mounted) setState(() => _profile = p);
    }, onError: (Object e) {
      if (mounted) setState(() => _error = cxErrorText(e));
    });
  }

  /// Cài đặt thông báo áp cho mọi doanh nghiệp đã kết nối; trả kết quả của doanh nghiệp đang mở (doanh nghiệp khác lỗi thì bỏ qua).
  Future<void> _apply(Future<ConnectProfile> Function(CustomerSession s) call) async {
    final active = CustomerSettingsScope.of(context).session;
    if (active == null) return;
    final wallet = context.read<AuthProvider>().customerWallet;
    try {
      final result = await call(active);
      for (final s in wallet) {
        if (s.tenantCode == active.tenantCode) continue;
        try {
          await call(s);
        } catch (_) {}
      }
      if (mounted) setState(() => _profile = result);
    } catch (e) {
      if (mounted) setState(() => _error = cxErrorText(e));
    }
  }

  Future<void> _channel(ConnectNotifyChannel ch, bool on) async {
    final p = _profile;
    if (p == null) return;
    final next = {...p.channels};
    on ? next.add(ch) : next.remove(ch);
    if (next.isEmpty) return;
    await _apply((s) => ConnectServices.instance.auth.setNotificationChannels(s, next));
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile;
    final session = CustomerSettingsScope.of(context).session;
    return CxPage(
      title: 'connect.account.notify_title'.tr(),
      listKey: const Key('cxNotify'),
      children: [
        if (session == null) CxNote('connect.account.privacy.pick_company'.tr()),
        if (session != null && p == null && _error == null) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(color: Cx.accentStrong))),
        if (p != null) ...[
          CxSectionTitle('connect.account.notify'.tr()),
          CxRow(
            label: 'connect.account.notify_app'.tr(),
            trailing: CxSwitch(key: const Key('notifyApp'), value: p.channels.contains(ConnectNotifyChannel.app), onChanged: (v) => _channel(ConnectNotifyChannel.app, v), onLabel: _on(), offLabel: _off()),
          ),
          CxRow(
            label: 'connect.account.notify_zalo'.tr(),
            hint: p.verified ? null : 'connect.account.notify_zalo_need'.tr(),
            trailing: CxSwitch(
              key: const Key('notifyZalo'),
              value: p.channels.contains(ConnectNotifyChannel.zalo),
              onChanged: p.verified ? (v) => _channel(ConnectNotifyChannel.zalo, v) : null,
              onLabel: _on(),
              offLabel: _off(),
            ),
          ),
          CxRow(
            label: 'connect.account.hide_preview'.tr(),
            trailing: CxSwitch(
              key: const Key('hidePreview'),
              value: p.hidePreview,
              onChanged: (v) => _apply((s) => ConnectServices.instance.auth.setNotificationChannels(s, p.channels, hidePreview: v)),
              onLabel: _on(),
              offLabel: _off(),
            ),
          ),
        ],
        CxStatus(error: _error),
      ],
    );
  }
}

/// "💾 Dung lượng & lưu trữ": máy chủ (`chat/storage`: đã gửi / đã nhận, tệp mới nhất) + bộ nhớ đệm trên máy (xem dung lượng, xoá).
class CustomerStoragePage extends StatefulWidget {
  const CustomerStoragePage({super.key});

  /// Bộ nhớ đệm trên máy (test thay thư mục).
  static ConnectLocalCache cache = ConnectLocalCache();

  @override
  State<CustomerStoragePage> createState() => _CustomerStoragePageState();
}

class _CustomerStoragePageState extends State<CustomerStoragePage> {
  ConnectStorageSummary? _summary;
  int? _cache;
  String? _error;
  String? _ok;
  bool _loaded = false;
  bool _clearing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final session = CustomerSettingsScope.of(context).session;
    if (session != null) {
      ConnectSettingsApis.current.storage(session).then((v) {
        if (mounted) setState(() => _summary = v);
      }, onError: (Object e) {
        if (mounted) setState(() => _error = cxErrorText(e));
      });
    }
    _measure();
  }

  Future<void> _measure() async {
    final n = await CustomerStoragePage.cache.sizeBytes();
    if (mounted) setState(() => _cache = n);
  }

  Future<void> _clear() async {
    final ok = await cxConfirm(
      context,
      title: 'connect.account.storage.clear_cache_confirm'.tr(),
      body: 'connect.account.storage.clear_cache_hint'.tr(),
      confirm: 'connect.account.storage.clear_cache'.tr(),
      confirmKey: const Key('cxClearCacheConfirm'),
    );
    if (!ok || !mounted) return;
    setState(() => _clearing = true);
    await CustomerStoragePage.cache.clear();
    await _measure();
    if (mounted) {
      setState(() {
        _clearing = false;
        _ok = 'connect.account.storage.cleared'.tr();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = CustomerSettingsScope.of(context);
    final sum = _summary;
    String files(int n, int bytes) => 'connect.account.storage.files'.tr(args: {'n': n, 'size': connectFormatSize(bytes)});
    String day(DateTime? d) => d == null ? '' : '${d.toLocal().day}/${d.toLocal().month}/${d.toLocal().year}';
    return CxPage(
      title: 'connect.account.storage.title'.tr(),
      listKey: const Key('cxStorage'),
      children: [
        CxSectionTitle('connect.account.storage.device'.tr()),
        CxRow(key: const Key('cxStorageCache'), icon: '📱', label: 'connect.account.storage.device_cache'.tr(), value: _cache == null ? '…' : connectFormatSize(_cache!)),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: CxButton('connect.account.storage.clear_cache'.tr(), key: const Key('cxClearCache'), outline: true, busy: _clearing, onPressed: (_cache ?? 0) > 0 ? _clear : null),
        ),
        if (s.session == null) CxNote('connect.account.privacy.pick_company'.tr()),
        if (s.session != null) CxSectionTitle(s.session!.tenantName),
        if (s.session != null && sum == null && _error == null) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(color: Cx.accentStrong))),
        if (sum != null) ...[
          CxRow(key: const Key('cxStorageSent'), icon: '⬆', label: 'connect.account.storage.sent'.tr(), value: files(sum.sentCount, sum.sentBytes)),
          CxRow(key: const Key('cxStorageReceived'), icon: '⬇', label: 'connect.account.storage.received'.tr(), value: files(sum.receivedCount, sum.receivedBytes)),
          if (sum.items.isEmpty) CxNote('connect.account.storage.empty'.tr()),
          for (final i in sum.items)
            CxRow(
              key: Key('cxStorageItem_${i.attachmentId}'),
              icon: i.isImage ? '🖼' : '📎',
              label: i.fileName,
              hint: '${(i.sent ? 'connect.account.storage.sent' : 'connect.account.storage.received').tr()} · ${i.conversationTitle} · ${day(i.createdAt)}',
              value: connectFormatSize(i.sizeBytes),
            ),
          if (sum.truncated) CxNote('connect.account.storage.more'.tr()),
        ],
        CxStatus(error: _error, ok: _ok),
        CxNote('connect.account.storage.server_note'.tr()),
      ],
    );
  }
}

/// "🌐 Ngôn ngữ": Tiếng Việt / English. Có tài khoản thì lưu vào tài khoản (`PATCH account/me {language}`), máy luôn nhớ.
class CustomerLanguagePage extends StatelessWidget {
  const CustomerLanguagePage({super.key});

  Future<void> _set(BuildContext context, String code) async {
    final s = CustomerSettingsScope.of(context);
    await context.read<AppI18n>().setLocale(Locale(code));
    if (s.account == null) return;
    try {
      await ConnectSettingsApis.current.updateProfile(language: code);
      await s.onAccountChanged();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final current = context.watch<AppI18n>().locale.languageCode;
    return CxPage(
      title: 'connect.account.language.title'.tr(),
      listKey: const Key('cxLanguage'),
      children: [
        for (final (code, name) in const [('vi', 'Tiếng Việt'), ('en', 'English')])
          CxRow(
            key: Key('cxLang_$code'),
            label: name,
            trailing: Icon(current == code ? LucideIcons.circleDot : LucideIcons.circle, color: current == code ? Cx.text : Cx.muted),
            onTap: () => _set(context, code),
          ),
      ],
    );
  }
}

/// "📜 Thoả thuận ứng dụng" (`account/terms`, đồng ý `account/terms/accept`).
class CustomerTermsPage extends StatefulWidget {
  const CustomerTermsPage({super.key});

  @override
  State<CustomerTermsPage> createState() => _CustomerTermsPageState();
}

class _CustomerTermsPageState extends State<CustomerTermsPage> {
  ConnectAccountTerms? _terms;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    ConnectSettingsApis.current.terms().then((t) {
      if (mounted) setState(() => _terms = t);
    }, onError: (Object e) {
      if (mounted) setState(() => _error = cxErrorText(e));
    });
  }

  Future<void> _accept() async {
    final t = _terms;
    if (t == null) return;
    final s = CustomerSettingsScope.of(context);
    setState(() => _busy = true);
    try {
      final next = await ConnectSettingsApis.current.acceptTerms(t.version);
      if (mounted) setState(() => _terms = next);
      await s.onAccountChanged();
    } catch (e) {
      if (mounted) setState(() => _error = cxErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _terms;
    return CxPage(
      title: 'connect.account.terms.title'.tr(),
      listKey: const Key('cxTerms'),
      children: [
        if (t == null && _error == null) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(color: Cx.accentStrong))),
        if (t != null) ...[
          Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(t.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Cx.text))),
          SelectionArea(child: ConnectTermsBody(body: t.body, color: Cx.text)),
          const SizedBox(height: 12),
          if (t.accepted) ...[
            CxStatus(ok: 'connect.account.terms.accepted'.tr(args: {'v': t.version})),
            const SizedBox(height: 8),
            // Rút lại đồng ý = yêu cầu xoá tài khoản (luồng Xoá tài khoản sẵn có).
            CxButton(
              'connect.account.terms.withdraw'.tr(),
              key: const Key('cxTermsWithdraw'),
              outline: true,
              danger: true,
              onPressed: () => openCustomerSettingsPage<void>(context, const CustomerDeleteAccountPage()),
            ),
          ] else ...[
            CxNote('connect.account.terms.new'.tr()),
            CxButton('connect.account.terms.accept'.tr(args: {'v': t.version}), key: const Key('cxTermsAccept'), busy: _busy, onPressed: _accept),
          ],
        ],
        CxStatus(error: _error),
      ],
    );
  }
}

/// "🏢 Doanh nghiệp khác": doanh nghiệp đã kết nối (bấm để rời), thêm doanh nghiệp bằng QR / link mời.
class CustomerCompaniesPage extends StatelessWidget {
  const CustomerCompaniesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = CustomerSettingsScope.of(context);
    return CxPage(
      title: 'connect.account.settings.other_company'.tr(),
      listKey: const Key('cxCompaniesPage'),
      children: [
        CxSectionTitle('connect.workspaces.title'.tr()),
        for (final c in s.companies)
          CxRow(
            key: Key('workspace_${c.tenantCode}'),
            leading: CxAvatar(seed: c.tenantCode, name: c.name, imageUrl: c.logoUrl, size: 36, brand: true, brandColors: CxPalette.tileFor(c.accent)),
            label: c.name,
            trailing: c.inWallet
                ? TextButton(
                    key: Key('workspaceLeave_${c.tenantCode}'),
                    style: TextButton.styleFrom(foregroundColor: Cx.danger, minimumSize: const Size(48, 44)),
                    onPressed: () => s.onLeave(c.tenantCode),
                    child: Text('connect.workspaces.leave'.tr()),
                  )
                : null,
          ),
        const SizedBox(height: 12),
        CxButton('connect.workspaces.add'.tr(), key: const Key('workspaceAdd'), icon: '📷', outline: true, onPressed: () {
          Navigator.of(context).popUntil((r) => r.isFirst);
          s.onAddBusiness();
        }),
      ],
    );
  }
}
