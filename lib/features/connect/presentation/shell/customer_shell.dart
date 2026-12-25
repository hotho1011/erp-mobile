import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../call/presentation/call_service.dart';
import '../../../chat/presentation/screens/chat_thread_screen.dart';
import '../../../notifications/data/services/push_notification_service.dart';
import '../../../chat/presentation/thread/chat_composer_trigger.dart';
import '../../call/connect_call_buttons.dart';
import '../../call/connect_meetings_screen.dart';
import '../../data/account/connect_account_gateway.dart';
import '../../data/account/connect_device_prefs.dart';
import '../../data/account/connect_media_autosave.dart';
import '../../data/account/connect_settings_api.dart';
import '../../data/connect_brand_themes.dart';
import '../../data/connect_chat_mapper.dart';
import '../../data/connect_crm_services.dart';
import '../../data/connect_push_registrar.dart';
import '../../data/connect_services.dart';
import '../../data/connect_workspace_actions.dart';
import '../../domain/connect_account_models.dart';
import '../../domain/connect_crm_models.dart';
import '../../domain/connect_links.dart';
import '../../domain/connect_message_actions.dart';
import '../../domain/connect_models.dart';
import '../auth/connect_biometric_offer.dart';
import '../auth/customer_entry_screen.dart';
import '../auth/invite_start_screen.dart';
import '../chat/connect_chat_thread_backend.dart';
import '../chat/connect_direct_info_screen.dart';
import '../chat/connect_saved_messages.dart';
import '../connect_customer_theme.dart' show connectCompanyBlockedText;
import '../connect_list_tile.dart';
import '../crm/connect_erp_chat_binding.dart';
import '../crm/customer_orders_tab.dart';
import '../customer/cx_theme.dart';
import '../settings/customer_settings_tab.dart';
import '../settings/customer_terms_gate.dart';
import 'connect_device_approval.dart';
import 'customer_chat_tab.dart';
import 'customer_contacts_tab.dart';
import 'customer_inbox_controller.dart';
import 'customer_shell_slots.dart';
import 'package:power_quality_analysis/core/theme/web_theme/brand_slot_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/mobile_icon_slots.dart';

/// Nút gọi thoại/video trên đầu khung chat của KHÁCH (nối ở `features/connect/call`); null = chưa có gọi.
typedef CustomerCallActions = List<Widget> Function(BuildContext context, CustomerThread thread);

/// Vỏ app cho phiên KHÁCH kiểu ERP (màn 3): thanh tab dưới Chat / Đơn hàng / Danh bạ / Cài đặt, màu theo doanh nghiệp đang mở ([CxBrand]).
/// Phiên khách luôn vào đây, KHÔNG BAO GIỜ dựng `HomeScreen` ERP. Không dùng provider/dịch vụ ERP nào.
///
/// Chat: "Công việc | Cá nhân". Công việc: tài khoản ≥ 2 doanh nghiệp → mỗi dòng một doanh nghiệp (số chưa đọc), bấm để vào danh sách kênh
/// của doanh nghiệp đó; 1 doanh nghiệp → danh sách kênh luôn. Mỗi hội thoại mở bằng thẻ của đúng doanh nghiệp chứa nó, dữ liệu không lẫn.
/// Nhật ký cuộc gọi (trước là tab "Cuộc gọi") ở nút 📞 của tab Danh bạ.
class CustomerShell extends StatefulWidget {
  const CustomerShell({super.key, this.pushTokenProvider, this.pollInterval = const Duration(seconds: 45)});

  final Future<String?> Function()? pushTokenProvider;
  final Duration pollInterval;

  /// Số vỏ khách đang dựng (màn bắt đầu dùng để quay về vỏ có sẵn thay vì dựng vỏ mới).
  static int mounted = 0;

  /// Nút gọi thoại/video trên đầu khung chat (mặc định nút gọi Connect; ẩn khi máy chủ tắt gọi). Thay được khi test.
  static CustomerCallActions? callActions = customerCallActions;

  /// Mục menu "⋯" của khung chat khách (mặc định "Họp online" khi doanh nghiệp bật). Thay được khi test.
  static Future<List<ChatThreadMenuAction>> Function(CustomerThread thread)? menuActions = customerThreadMenuActions;

  @override
  State<CustomerShell> createState() => _CustomerShellState();
}

/// Bốn tab của vỏ khách (web `CONNECT_CUSTOMER_TABS`).
enum CustomerTab { chat, orders, contacts, settings }

class _CustomerShellState extends State<CustomerShell> {
  late final CustomerInboxController _inbox;
  late final AuthProvider _auth;
  late final ConnectMediaAutoSave _autoSave;
  String _walletKey = '';
  CustomerTab _tab = CustomerTab.chat;
  int _space = 0;
  String? _openTenant;
  String? _openingTenant;
  bool _handlingLink = false;
  bool _opening = false;
  ConnectAccountMe? _account;
  List<ConnectAccountCompany> _accountCompanies = const [];
  bool _termsGateOpen = false;

  ConnectAccountGateway get _gateway => ConnectAccountGateways.current;

  @override
  void initState() {
    super.initState();
    CustomerShell.mounted++;
    _auth = context.read<AuthProvider>();
    final services = ConnectServices.instance..ensureReady();
    _walletKey = _keyOf(_auth.customerWallet);
    _inbox = CustomerInboxController(wallet: () => _auth.customerWallet, repositoryFor: services.customerChatFor, pollInterval: widget.pollInterval);
    _inbox.start();
    _inbox.addListener(_onInbox);
    _autoSave = ConnectMediaAutoSave(wallet: () => _auth.customerWallet, repositoryFor: services.customerChatFor)..sync();
    _auth.addListener(_onAuth);
    ConnectBrandThemes.instance.addListener(_onBrand);
    _prefetchBrands();
    ConnectLinkInbox.pending.addListener(_onLink);
    // "Đổ chuông khi có cuộc gọi đến" (Cài đặt › Cuộc gọi & họp online) chỉ áp cho phiên khách.
    CallService.ringInAppAllowed = () => !CallService.instance.isCustomer || ConnectDevicePrefs.ringtone;
    unawaited(ConnectDevicePrefs.load());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _ensureActive();
      unawaited(_registerPush());
      unawaited(_loadAccount());
      // Gợi ý bật Face ID / vân tay một lần sau khi có tài khoản (mẫu màn 10); tự ẩn khi máy không hỗ trợ / đã bật / đã từ chối.
      unawaited(ConnectBiometricOffer.showIfPending(context));
      _onLink();
    });
  }

  @override
  void dispose() {
    CustomerShell.mounted--;
    _auth.removeListener(_onAuth);
    ConnectBrandThemes.instance.removeListener(_onBrand);
    ConnectLinkInbox.pending.removeListener(_onLink);
    _inbox.removeListener(_onInbox);
    _inbox.dispose();
    _autoSave.dispose();
    super.dispose();
  }

  void _onBrand() {
    if (mounted) setState(() {});
  }

  /// Màu của các doanh nghiệp trong ví (ô logo ở danh sách doanh nghiệp; mở doanh nghiệp không phải chờ).
  void _prefetchBrands() {
    for (final s in _auth.customerWallet) {
      unawaited(ConnectBrandThemes.instance.ensure(s.tenantCode));
    }
  }

  static String _keyOf(List<CustomerSession> wallet) => (wallet.map((s) => s.tenantCode).toList()..sort()).join(',');

  void _onAuth() {
    final key = _keyOf(_auth.customerWallet);
    if (key == _walletKey) return;
    _walletKey = key;
    _prefetchBrands();
    _inbox.walletChanged();
    _autoSave.sync();
    if (_openTenant != null && !_auth.customerWallet.any((s) => s.tenantCode == _openTenant)) _openTenant = null;
    _ensureActive();
    unawaited(_registerPush());
    unawaited(_loadAccount());
  }

  void _onInbox() {
    if (!mounted) return;
    setState(() {});
    // Số chưa đọc theo doanh nghiệp (thông báo, danh sách doanh nghiệp) lấy luôn từ danh sách, không gọi thêm máy chủ.
    if (!_inbox.loading) unawaited(_auth.updateCustomerWallet(unread: _inbox.unreadByTenant));
  }

  /// Luôn có MỘT doanh nghiệp "đang mở" (thẻ mặc định cho Danh bạ, Cài đặt, push, duyệt thiết bị).
  void _ensureActive() {
    if (_auth.customerSession == null && _auth.customerWallet.isNotEmpty) {
      unawaited(_auth.setActiveWorkspace(_auth.customerWallet.first.tenantCode));
    }
  }

  /// Phiên tài khoản (nếu có): hồ sơ cho Cài đặt + doanh nghiệp đã nối nhưng chưa mở trên máy này.
  Future<void> _loadAccount() async {
    if (!_gateway.hasAccount) {
      if (_account != null && mounted) {
        setState(() {
          _account = null;
          _accountCompanies = const [];
        });
      }
      return;
    }
    try {
      final me = await _gateway.me();
      var companies = me?.companies ?? const <ConnectAccountCompany>[];
      if (me != null && companies.isEmpty) companies = await _gateway.companies();
      if (!mounted) return;
      setState(() {
        _account = me;
        _accountCompanies = companies;
      });
      if (me != null && me.account.language != context.read<AppI18n>().locale.languageCode) {
        unawaited(context.read<AppI18n>().setLocale(Locale(me.account.language)));
      }
      final terms = me?.terms;
      if (me != null && me.termsOutdated && terms != null) unawaited(_termsGate(terms));
    } catch (_) {}
  }

  /// Thoả thuận đổi phiên bản / chưa từng đồng ý (Luật BVDLCN 2025): chặn bằng màn Thoả thuận; "Không đồng ý" = đăng xuất.
  Future<void> _termsGate(ConnectAccountTerms terms) async {
    if (_termsGateOpen || !mounted) return;
    _termsGateOpen = true;
    try {
      final agreed = await showConnectTermsGate(
        context,
        terms: terms,
        accept: (version) => ConnectSettingsApis.current.acceptTerms(version),
        decline: _logout,
      );
      if (agreed && mounted) await _loadAccount();
    } finally {
      _termsGateOpen = false;
    }
  }

  Future<void> _registerPush() async {
    // Token FCM thường đã có trước khi phiên khách được khôi phục: đăng ký ngay với MỌI doanh nghiệp; token đổi sau đó đi qua
    // PushNotificationService.registerDeviceToken (nhánh phiên khách -> ConnectPushRegistrar).
    try {
      final token = await (widget.pushTokenProvider ?? () async => PushNotificationService.instance.fcmToken)();
      if (token != null && token.isNotEmpty) await ConnectPushRegistrar.instance.register(token);
    } catch (_) {}
  }

  /// Link do vỏ khách xử lý: QR đăng nhập thiết bị mới, link mời (doanh nghiệp mới -> màn bắt đầu; đã kết nối -> mở chat),
  /// link hội thoại (push) của doanh nghiệp bất kỳ trong ví.
  Future<void> _onLink() async {
    final link = ConnectLinkInbox.pending.value;
    if (!mounted || link == null || _handlingLink) return;
    _handlingLink = true;
    try {
      ConnectLinkInbox.take();
      final inWallet = link.tenantCode.isNotEmpty && _auth.customerWallet.any((s) => s.tenantCode == link.tenantCode);
      if (link.isDeviceLogin) {
        await approveDeviceLogin(context, _auth, link.deviceCode!);
        return;
      }
      if (link.isInvite && !inWallet) {
        await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => InviteStartScreen(tenantCode: link.tenantCode, inviteCode: link.inviteCode)));
        return;
      }
      if (link.tenantCode.isNotEmpty && !inWallet) return;
      // Link phòng họp `/<mã-dn>/hop/<id>` (Sao chép link của cuộc họp): vào phòng họp luôn (mẫu màn 14).
      if (link.isMeeting) {
        await joinConnectCustomerMeeting(context, tenantCode: link.tenantCode, meetingId: link.meetingId!);
        return;
      }
      setState(() {
        _tab = CustomerTab.chat;
        _space = 0;
      });
      final id = link.conversationId;
      CustomerThread? t = id == null ? _inbox.latestOf(link.tenantCode) : _findAny(link.tenantCode, id);
      if (t == null) {
        await _inbox.reload(silent: true);
        t = id == null ? _inbox.latestOf(link.tenantCode) : _findAny(link.tenantCode, id);
      }
      if (t != null && mounted) {
        Navigator.of(context).popUntil((r) => r.isFirst);
        unawaited(_open(t));
      }
    } finally {
      _handlingLink = false;
      // Link đến trong lúc đang xử lý link trước (vd. "Bắt đầu" ở màn mời đặt link hội thoại mới): xử lý tiếp.
      if (mounted && ConnectLinkInbox.pending.value != null) WidgetsBinding.instance.addPostFrameCallback((_) => _onLink());
    }
  }

  CustomerThread? _findAny(String tenantCode, String id) {
    if (tenantCode.isNotEmpty) return _inbox.find(tenantCode, id);
    for (final t in _inbox.items) {
      if (t.conversation.id == id) return t;
    }
    return null;
  }

  Future<void> _addBusiness() async {
    final link = await scanConnectInvite(context);
    if (link == null || !mounted) return;
    ConnectLinkInbox.pending.value = link;
  }

  Future<void> _open(CustomerThread t) async {
    if (_opening) return;
    _opening = true;
    try {
      if (_auth.customerSession?.tenantCode != t.tenantCode) await _auth.setActiveWorkspace(t.tenantCode);
      // Mở từ thông báo / tìm kiếm: danh sách kênh của doanh nghiệp đó hiện khi quay lại.
      if (_companies.length >= 2 && mounted) setState(() => _openTenant = t.tenantCode);
      if (!mounted) return;
      await openCustomerThread(context, t);
    } finally {
      _opening = false;
      unawaited(_inbox.reload(silent: true));
    }
  }

  Future<void> _openConversation(String tenantCode, String conversationId) async {
    var t = _inbox.find(tenantCode, conversationId);
    if (t == null) {
      await _inbox.reload(silent: true);
      t = _inbox.find(tenantCode, conversationId);
    }
    if (t != null && mounted) await _open(t);
  }

  /// Vào một doanh nghiệp ở vùng Công việc: có thẻ trong ví thì mở luôn; chưa có (doanh nghiệp của tài khoản) thì đổi thẻ tài khoản lấy
  /// thẻ doanh nghiệp (`account/companies/:mã/token`) rồi cất vào ví.
  Future<void> _openCompany(String tenantCode) async {
    if (_openingTenant != null) return;
    final inWallet = _auth.customerWallet.any((s) => s.tenantCode == tenantCode);
    if (!inWallet) {
      setState(() => _openingTenant = tenantCode);
      try {
        final session = await _gateway.exchange(tenantCode);
        await _auth.addWalletSession(session, activate: true);
      } catch (e) {
        if (mounted) {
          // Bị doanh nghiệp khoá: "Tài khoản đã bị khoá" (câu máy chủ); lỗi khác: câu chung.
          final text = connectCompanyBlockedText(e) ?? 'connect.shell.open_company_failed'.tr();
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));
          setState(() => _openingTenant = null);
        }
        return;
      }
    } else if (_auth.customerSession?.tenantCode != tenantCode) {
      await _auth.setActiveWorkspace(tenantCode);
    }
    if (mounted) {
      setState(() {
        _openingTenant = null;
        _openTenant = tenantCode;
      });
    }
  }

  Future<void> _confirmLeave(String tenantCode) async {
    CustomerSession? s;
    for (final x in _auth.customerWallet) {
      if (x.tenantCode == tenantCode) s = x;
    }
    if (s == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => cxThemed(
        ctx,
        AlertDialog(
          backgroundColor: Cx.surface,
          title: Text('connect.workspaces.leave_title'.tr(args: {'name': s!.tenantName})),
          actions: [
            TextButton(style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: Cx.muted), onPressed: () => Navigator.pop(ctx, false), child: Text('connect.common.cancel'.tr())),
            TextButton(
              key: const Key('confirmLeaveWorkspace'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: Cx.danger),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('connect.workspaces.leave'.tr()),
            ),
          ],
        ),
      ),
    );
    if (ok == true) await ConnectWorkspaceActions(_auth).leave(s);
  }

  /// Dòng vùng Công việc: ví trên máy (số liệu trực tiếp) + doanh nghiệp của tài khoản chưa mở trên máy (số liệu máy chủ).
  List<CustomerCompanyRow> get _companies {
    final unread = _inbox.unreadByTenant;
    final latest = <String, CustomerThread>{};
    for (final t in _inbox.items) {
      final at = t.conversation.lastMessageAt ?? t.conversation.lastMessage?.createdAt;
      final cur = latest[t.tenantCode];
      final curAt = cur?.conversation.lastMessageAt ?? cur?.conversation.lastMessage?.createdAt;
      if (cur == null || (at != null && (curAt == null || at.isAfter(curAt)))) latest[t.tenantCode] = t;
    }
    final byCode = {for (final c in _accountCompanies) c.tenantCode: c};
    final rows = <CustomerCompanyRow>[
      for (final s in _auth.customerWallet)
        CustomerCompanyRow(
          tenantCode: s.tenantCode,
          name: s.tenantName,
          logoUrl: s.logoUrl ?? byCode[s.tenantCode]?.logoUrl,
          unread: unread[s.tenantCode] ?? byCode[s.tenantCode]?.unread ?? 0,
          // Doanh nghiệp đã khoá tài khoản khách (kiểm duyệt): báo ngắn thay cho tin cuối.
          preview: byCode[s.tenantCode]?.status == 'blocked'
              ? 'connect.account.auth.company_blocked'.tr()
              : latest[s.tenantCode] == null
                  ? (byCode[s.tenantCode]?.lastMessagePreview ?? '')
                  : connectPreviewText(latest[s.tenantCode]!.conversation, selfId: s.accountId, alwaysSender: true),
          at: latest[s.tenantCode]?.conversation.lastMessageAt ?? byCode[s.tenantCode]?.lastMessageAt,
          accent: _accentOf(s.tenantCode, byCode[s.tenantCode]?.accent),
        ),
      for (final c in _accountCompanies)
        if (c.status == 'active' && !_auth.customerWallet.any((s) => s.tenantCode == c.tenantCode))
          CustomerCompanyRow(
            tenantCode: c.tenantCode,
            name: c.tenantName,
            logoUrl: c.logoUrl,
            unread: c.unread,
            preview: c.lastMessagePreview ?? '',
            at: c.lastMessageAt,
            inWallet: false,
            accent: _accentOf(c.tenantCode, c.accent),
          ),
    ];
    rows.sort((a, b) {
      final x = a.at;
      final y = b.at;
      if (x == null && y == null) return 0;
      if (x == null) return 1;
      if (y == null) return -1;
      return y.compareTo(x);
    });
    return rows;
  }

  /// Màu nhấn của doanh nghiệp cho ô logo: `accent` của máy chủ, không có thì bảng màu đã lưu của doanh nghiệp đó; null = mặc định ERP.
  static Color? _accentOf(String tenantCode, String? accent) {
    final fromServer = CxPalette.parseCssHex(accent);
    if (fromServer != null) return fromServer;
    final cached = ConnectBrandThemes.instance.cached(tenantCode);
    return cached == null || cached.isDefault ? null : cached.accent;
  }

  /// Doanh nghiệp "đang làm việc" cho Danh bạ / Đơn hàng / Cài đặt: đang mở ở tab Chat, hoặc doanh nghiệp duy nhất.
  String? _currentTenant(List<CustomerCompanyRow> rows) {
    if (_openTenant != null) return _openTenant;
    if (rows.length == 1) return rows.single.tenantCode;
    return null;
  }

  Future<int> _readAll(String? tenant) async {
    if (tenant == null) return 0;
    final n = _inbox.items.where((t) => t.tenantCode == tenant && (t.conversation.unreadCount > 0 || t.conversation.markedUnread)).length;
    await _inbox.repositoryFor(tenant).markAllRead();
    await _inbox.reload(silent: true);
    return n;
  }

  Future<void> _logout() async {
    await _gateway.logout();
    await _auth.logout();
  }

  Future<void> _deleted() async {
    await _gateway.forget();
    await _auth.logout();
  }

  Widget _ordersTab(String? tenant) {
    final slot = CustomerShellSlots.instance.ordersTab;
    CustomerSession? s;
    for (final x in _auth.customerWallet) {
      if (x.tenantCode == tenant) s = x;
    }
    final body = slot != null
        ? slot(context, CustomerSlotContext(session: s, query: '', openConversation: _openConversation))
        : CxEmpty(key: const Key('cxOrdersPlaceholder'), icon: '📦', text: 'connect.shell.orders_empty'.tr());
    return Scaffold(
      backgroundColor: Cx.surface,
      appBar: CxTopBar(key: const Key('cxOrdersBar'), title: 'connect.shell.tab_orders'.tr(), subtitle: s?.tenantName, showBack: false),
      body: body,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _companies;
    final tenant = _currentTenant(rows);
    CustomerSession? session = _auth.customerSession;
    if (tenant != null) {
      for (final x in _auth.customerWallet) {
        if (x.tenantCode == tenant) session = x;
      }
    }
    final settings = CustomerSettingsContext(
      account: _account,
      session: session,
      threads: [for (final t in _inbox.items) if (t.tenantCode == session?.tenantCode) t],
      companies: rows,
      onAccountChanged: _loadAccount,
      onReadAll: () => _readAll(session?.tenantCode),
      onCleared: () => unawaited(_inbox.reload(silent: true)),
      onLogout: _logout,
      onDeleted: _deleted,
      onAddBusiness: _addBusiness,
      onLeave: _confirmLeave,
    );
    final tabs = <Widget>[
      CustomerChatTab(
        inbox: _inbox,
        companies: rows,
        openTenant: _openTenant,
        openingTenant: _openingTenant,
        onOpenCompany: _openCompany,
        onBackToCompanies: () => setState(() => _openTenant = null),
        onOpenThread: _open,
        onAddBusiness: _addBusiness,
        space: _space,
        onSpace: (i) => setState(() => _space = i),
        openConversation: _openConversation,
      ),
      _ordersTab(tenant),
      CustomerContactsTab(inbox: _inbox, companies: rows, tenant: tenant, onPickCompany: _openCompany, onOpenThread: _open, openConversation: _openConversation),
      CustomerSettingsTab(settings: settings),
    ];
    final unread = _inbox.unreadTotal;
    // Màu theo doanh nghiệp đang hiện: tab Chat đang ở trong một doanh nghiệp (vùng Công việc), hoặc doanh nghiệp đang làm việc của
    // Đơn hàng / Danh bạ / Cài đặt. Danh sách doanh nghiệp, vùng Cá nhân, chưa chọn doanh nghiệp = mặc định ERP.
    final brandTenant = _tab == CustomerTab.chat ? (_space == 1 ? null : _chatTenant(rows)) : tenant;
    return CxBrand(
      tenantCode: brandTenant,
      child: cxThemed(
        context,
        LayoutBuilder(
          builder: (context, c) {
            final wide = c.maxWidth >= 720;
            final body = IndexedStack(index: _tab.index, children: tabs);
            if (wide) {
              return Scaffold(
                backgroundColor: Cx.surface,
                body: Row(children: [_CxRail(tab: _tab, unread: unread, onTab: (t) => setState(() => _tab = t)), Expanded(child: body)]),
              );
            }
            return Scaffold(backgroundColor: Cx.surface, body: body, bottomNavigationBar: _CxTabBar(tab: _tab, unread: unread, onTab: (t) => setState(() => _tab = t)));
          },
        ),
      ),
    );
  }

  /// Doanh nghiệp có danh sách kênh đang hiện ở tab Chat (null = danh sách doanh nghiệp).
  String? _chatTenant(List<CustomerCompanyRow> rows) => _openTenant ?? (rows.length == 1 ? rows.single.tenantCode : null);
}

/// Vị trí icon web gán được của từng tab (cổng khách, nhóm ERP Connect).
const Map<CustomerTab, String> _tabSlot = {
  CustomerTab.chat: MobileIconSlots.connectPortalTabChat,
  CustomerTab.orders: MobileIconSlots.connectPortalTabOrders,
  CustomerTab.contacts: MobileIconSlots.connectPortalTabContacts,
  CustomerTab.settings: MobileIconSlots.connectPortalTabSettings,
};
const Map<CustomerTab, IconData> _tabIcon = {
  CustomerTab.chat: LucideIcons.messageCircle,
  CustomerTab.orders: LucideIcons.package,
  CustomerTab.contacts: LucideIcons.users,
  CustomerTab.settings: LucideIcons.settings,
};
const Map<CustomerTab, String> _tabLabel = {
  CustomerTab.chat: 'connect.shell.tab_chat',
  CustomerTab.orders: 'connect.shell.tab_orders',
  CustomerTab.contacts: 'connect.shell.tab_contacts',
  CustomerTab.settings: 'connect.shell.tab_settings',
};

/// Một nút tab kiểu ERP (mẫu `.navbtn`): biểu tượng trong "viên" 44×28, đang chọn nền màu nhấn chữ tối; nhãn dưới; số chưa đọc đỏ trên Chat.
class _CxNavButton extends StatelessWidget {
  const _CxNavButton({required this.tab, required this.selected, required this.unread, required this.onTap, this.fontSize = 11.5});
  final CustomerTab tab;
  final bool selected;
  final int unread;
  final VoidCallback onTap;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: InkWell(
      key: Key('customerTab_${tab.name}'),
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    key: selected ? Key('customerTabPill_${tab.name}') : null,
                    width: 44,
                    height: 28,
                    decoration: BoxDecoration(color: selected ? Cx.accent : null, borderRadius: BorderRadius.circular(14)),
                    alignment: Alignment.center,
                    child: BrandSlotIcon.lucide(_tabSlot[tab], _tabIcon[tab]!, size: 19, color: selected ? Cx.onAccent : Cx.textSub),
                  ),
                  if (tab == CustomerTab.chat && unread > 0) Positioned(right: -8, top: -5, child: CxBadge(unread)),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                _tabLabel[tab]!.tr(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: fontSize, color: selected ? Cx.text : Cx.textSub, fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Thanh tab dưới kiểu ERP (mẫu `.tabbar`): nền trắng, gạch trên mảnh, tab đang chọn có "viên" màu nhấn của công ty.
class _CxTabBar extends StatelessWidget {
  const _CxTabBar({required this.tab, required this.unread, required this.onTab});
  final CustomerTab tab;
  final int unread;
  final ValueChanged<CustomerTab> onTab;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('customerNav'),
    decoration: const BoxDecoration(color: Cx.surface, border: Border(top: BorderSide(color: Cx.borderStrong))),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
        child: Row(
          children: [
            for (final t in CustomerTab.values) Expanded(child: _CxNavButton(tab: t, selected: t == tab, unread: unread, onTap: () => onTab(t))),
          ],
        ),
      ),
    ),
  );
}

/// Máy tính bảng / màn rộng (mẫu `.rail`): cột trắng 72px gạch phải mảnh, nút tab như thanh dưới.
class _CxRail extends StatelessWidget {
  const _CxRail({required this.tab, required this.unread, required this.onTab});
  final CustomerTab tab;
  final int unread;
  final ValueChanged<CustomerTab> onTab;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('customerNav'),
    width: 72,
    decoration: const BoxDecoration(color: Cx.surface, border: Border(right: BorderSide(color: Cx.borderStrong))),
    child: SafeArea(
      right: false,
      child: Column(
        children: [
          const SizedBox(height: 12),
          for (final t in CustomerTab.values)
            Tooltip(
              message: _tabLabel[t]!.tr(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: _CxNavButton(tab: t, selected: t == tab, unread: unread, onTap: () => onTab(t), fontSize: 10.5),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Mở khung chat của KHÁCH cho [t]: đầu khung là ảnh + tên NHÂN VIÊN (chat 1-1, hoặc tên gợi nhớ mình đặt) kèm "(Doanh nghiệp) · đang
/// hoạt động", nút gọi (khi có), khung tin dùng chung với chat nội bộ (bong bóng, đã xem, tệp dạng thẻ, ảnh, trả lời, cảm xúc...).
/// Bấm tên: nhóm -> thông tin nhóm; 1-1 -> "Thông tin hội thoại" (tên gợi nhớ, tắt thông báo, ghim, Ảnh/Video - Tệp - Liên kết, ẩn, xoá).
Future<void> openCustomerThread(BuildContext context, CustomerThread t, {String? initialMessageId}) async {
  final c = t.conversation;
  final repo = (ConnectServices.instance..ensureReady()).customerChatFor(t.tenantCode);
  final staff = t.staff;
  final title = customerChannelName(t);
  final subtitle = c.isGroup
      ? 'connect.chat.members'.tr(args: {'n': c.participants.length})
      : (staff?.online == true ? 'connect.chat.online'.tr(args: {'tenant': t.session.tenantName}) : t.session.tenantName);
  final navigator = Navigator.of(context);
  final backend = ConnectChatThreadBackend(
    repository: repo,
    conversationId: c.id,
    title: c.isGroup ? title : t.realName,
    selfId: t.session.accountId,
    participants: c.participants,
    isGroup: c.isGroup,
    initialConversation: c,
    // Thẻ nghiệp vụ ERP (đơn hàng, hoá đơn...) + "gõ # để gắn đơn"; "Xem chi tiết · Theo dõi" mở chi tiết đơn của khách.
    erp: ConnectErpChatBinding(
      side: 'customer',
      cards: ConnectCrmServices.instance.customerCards(t.tenantCode),
      onOpenPath: (ctx, path) {
        final order = parseCustomerOrderPath(path);
        if (order != null) unawaited(openCustomerOrderDetail(ctx, tenantCode: t.tenantCode, orderId: order.orderId));
      },
    ),
    onLeftGroup: () => navigator.maybePop(),
    onDirectInfo: (ctx, b) async {
      final closed = await Navigator.of(ctx).push<bool>(
        cxRoute(
          (_) => ConnectDirectInfoScreen(
            repository: repo,
            conversation: b.state ?? c,
            personName: t.realName,
            subtitle: t.session.tenantName,
            reload: () async {
              for (final x in await repo.listConversations()) {
                if (x.id == c.id) return x;
              }
              return null;
            },
            onConversationChanged: b.applyConversation,
          ),
        ),
      );
      if (closed == true) await navigator.maybePop();
    },
    // "Tin nhắn đã lưu" của hội thoại khác (cùng doanh nghiệp): mở hội thoại đó tại đúng tin.
    onOpenMessage: (ctx, conversationId, messageId) => openCustomerConversationAt(ctx, t.tenantCode, conversationId, messageId: messageId),
  );
  await navigator.push<void>(
    cxRoute(
      tenantCode: t.tenantCode,
      (ctx) => ChatThreadScreen(
        conversation: connectConversationToChat(c.copyWith(title: title)),
        title: title,
        subtitle: subtitle,
        backend: backend,
        toolsInMenu: true,
        look: kCxThreadLook,
        initialMessageId: initialMessageId,
        trailingActions: CustomerShell.callActions?.call(ctx, t) ?? const [],
        menuActionsLoader: CustomerShell.menuActions == null ? null : () => CustomerShell.menuActions!(t),
      ),
    ),
  );
}

/// Mở hội thoại [conversationId] của doanh nghiệp [tenantCode] trong ví, cuộn tới tin [messageId] (tin đã lưu, kết quả tìm).
Future<void> openCustomerConversationAt(BuildContext context, String tenantCode, String conversationId, {String? messageId}) async {
  final auth = context.read<AuthProvider>();
  final messenger = ScaffoldMessenger.maybeOf(context);
  CustomerSession? session;
  for (final s in auth.customerWallet) {
    if (s.tenantCode.toLowerCase() == tenantCode.toLowerCase()) session = s;
  }
  if (session == null) return;
  ConnectConversation? conv;
  try {
    for (final c in await (ConnectServices.instance..ensureReady()).customerChatFor(session.tenantCode).listConversations()) {
      if (c.id == conversationId) conv = c;
    }
  } catch (_) {}
  if (conv == null) {
    messenger?.showSnackBar(SnackBar(content: Text('connect.chat.load_failed'.tr()), behavior: SnackBarBehavior.floating));
    return;
  }
  if (auth.customerSession?.tenantCode != session.tenantCode) await auth.setActiveWorkspace(session.tenantCode);
  if (!context.mounted) return;
  await openCustomerThread(context, CustomerThread(session: session, conversation: conv), initialMessageId: messageId);
}

/// Nguồn thao tác tin (lưu, tìm) của mọi doanh nghiệp trong ví khách.
List<({CustomerSession session, ConnectMessageActions actions})> customerMessageSources(List<CustomerSession> wallet) {
  final services = ConnectServices.instance..ensureReady();
  return [
    for (final s in wallet)
      if (services.customerChatFor(s.tenantCode) case final ConnectMessageActions a) (session: s, actions: a),
  ];
}

/// "Tin nhắn đã lưu" của KHÁCH (menu ⋮ của danh sách tin; điểm vào cho màn Cài đặt): tin đã lưu của mọi doanh nghiệp trong ví,
/// "Xem trong cuộc trò chuyện" mở đúng hội thoại và cuộn tới tin.
Future<void> openCustomerSavedMessages(BuildContext context) async {
  final wallet = context.read<AuthProvider>().customerWallet;
  final sources = [
    for (final x in customerMessageSources(wallet)) ConnectSavedSource(key: x.session.tenantCode, actions: x.actions, meId: x.session.accountId, label: x.session.tenantName),
  ];
  final pick = await Navigator.of(context).push<ConnectSavedPick>(MaterialPageRoute(builder: (_) => ConnectSavedMessagesScreen(sources: sources)));
  if (pick == null || !context.mounted) return;
  await openCustomerConversationAt(context, pick.sourceKey, pick.conversationId, messageId: pick.messageId);
}
