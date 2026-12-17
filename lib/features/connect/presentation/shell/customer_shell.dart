import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../chat/presentation/screens/chat_thread_screen.dart';
import '../../../notifications/data/services/push_notification_service.dart';
import '../../call/connect_call_buttons.dart';
import '../../data/connect_chat_mapper.dart';
import '../../data/connect_push_registrar.dart';
import '../../data/connect_services.dart';
import '../../data/connect_workspace_actions.dart';
import '../../domain/connect_links.dart';
import '../../domain/connect_models.dart';
import '../auth/customer_entry_screen.dart';
import '../auth/invite_start_screen.dart';
import '../chat/connect_chat_thread_backend.dart';
import '../connect_list_tile.dart';
import '../connect_style.dart';
import 'connect_device_approval.dart';
import 'connect_notify_prompt.dart';
import 'customer_account_tab.dart';
import 'customer_calls_tab.dart';
import 'customer_inbox_controller.dart';

/// Nút gọi thoại/video trên đầu khung chat của KHÁCH (nối ở `features/connect/call`); null = chưa có gọi.
typedef CustomerCallActions = List<Widget> Function(BuildContext context, CustomerThread thread);

/// Vỏ app cho phiên KHÁCH. Phiên khách luôn vào đây, KHÔNG BAO GIỜ dựng `HomeScreen` ERP. Không dùng provider/dịch vụ ERP nào.
///
/// Ba tab: Tin nhắn (mọi doanh nghiệp/nhóm đã kết nối chung MỘT danh sách) · Cuộc gọi · Tôi. Mỗi hội thoại mở bằng thẻ của đúng doanh
/// nghiệp chứa nó, nên dữ liệu các doanh nghiệp không lẫn dù nằm chung danh sách.
class CustomerShell extends StatefulWidget {
  const CustomerShell({super.key, this.pushTokenProvider, this.pollInterval = const Duration(seconds: 45)});

  final Future<String?> Function()? pushTokenProvider;
  final Duration pollInterval;

  /// Số vỏ khách đang dựng (màn bắt đầu dùng để quay về vỏ có sẵn thay vì dựng vỏ mới).
  static int mounted = 0;

  /// Nút gọi thoại/video trên đầu khung chat (mặc định nút gọi Connect; ẩn khi máy chủ tắt gọi). Thay được khi test.
  static CustomerCallActions? callActions = customerCallActions;

  @override
  State<CustomerShell> createState() => _CustomerShellState();
}

class _CustomerShellState extends State<CustomerShell> {
  late final CustomerInboxController _inbox;
  late final AuthProvider _auth;
  String _walletKey = '';
  int _index = 0;
  bool _handlingLink = false;
  bool _opening = false;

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
    _auth.addListener(_onAuth);
    ConnectLinkInbox.pending.addListener(_onLink);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _ensureActive();
      unawaited(_registerPush());
      _onLink();
    });
  }

  @override
  void dispose() {
    CustomerShell.mounted--;
    _auth.removeListener(_onAuth);
    ConnectLinkInbox.pending.removeListener(_onLink);
    _inbox.removeListener(_onInbox);
    _inbox.dispose();
    super.dispose();
  }

  static String _keyOf(List<CustomerSession> wallet) => (wallet.map((s) => s.tenantCode).toList()..sort()).join(',');

  void _onAuth() {
    final key = _keyOf(_auth.customerWallet);
    if (key == _walletKey) return;
    _walletKey = key;
    _inbox.walletChanged();
    _ensureActive();
    unawaited(_registerPush());
  }

  void _onInbox() {
    if (!mounted) return;
    setState(() {});
    // Số chưa đọc theo doanh nghiệp (đọc ở tab Tôi, thông báo) lấy luôn từ danh sách, không gọi thêm máy chủ.
    if (!_inbox.loading) unawaited(_auth.updateCustomerWallet(unread: _inbox.unreadByTenant));
  }

  /// Luôn có MỘT doanh nghiệp "đang mở" (thẻ mặc định cho tab Tôi, push, duyệt thiết bị).
  void _ensureActive() {
    if (_auth.customerSession == null && _auth.customerWallet.isNotEmpty) {
      unawaited(_auth.setActiveWorkspace(_auth.customerWallet.first.tenantCode));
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
      setState(() => _index = 0);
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
      if (!mounted) return;
      await openCustomerThread(context, t);
    } finally {
      _opening = false;
      unawaited(_inbox.reload(silent: true));
    }
  }

  Future<void> _confirmLeave(CustomerSession s) async {
    final p = ConnectPalette.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('connect.workspaces.leave_title'.tr(args: {'name': s.tenantName})),
        actions: [
          TextButton(style: TextButton.styleFrom(minimumSize: const Size(48, 48)), onPressed: () => Navigator.pop(ctx, false), child: Text('connect.common.cancel'.tr())),
          TextButton(
            key: const Key('confirmLeaveWorkspace'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: p.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('connect.workspaces.leave'.tr()),
          ),
        ],
      ),
    );
    if (ok == true) await ConnectWorkspaceActions(_auth).leave(s);
  }

  @override
  Widget build(BuildContext context) {
    final p = ConnectPalette.of(context);
    final unread = _inbox.unreadTotal;
    final tabs = [
      _MessagesTab(inbox: _inbox, onOpen: _open, onAdd: _addBusiness),
      const CustomerCallsTab(),
      _MeTab(onAdd: _addBusiness, onLeave: _confirmLeave, unread: _inbox.unreadByTenant),
    ];
    final labels = ['connect.shell.chats'.tr(), 'connect.shell.calls'.tr(), 'connect.shell.me'.tr()];
    final icons = [
      (Icons.chat_bubble_outline_rounded, Icons.chat_bubble_rounded),
      (Icons.call_outlined, Icons.call_rounded),
      (Icons.person_outline_rounded, Icons.person_rounded),
    ];
    Widget badge(int i, Widget icon) => i == 0 ? Badge(isLabelVisible: unread > 0, label: Text(unread > 99 ? '99+' : '$unread'), child: icon) : icon;
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 720;
        final body = IndexedStack(index: _index, children: tabs);
        if (wide) {
          return Scaffold(
            backgroundColor: p.bg,
            body: Row(
              children: [
                SafeArea(
                  right: false,
                  child: NavigationRail(
                    key: const Key('customerNav'),
                    backgroundColor: p.card,
                    indicatorColor: p.brandSoft,
                    selectedIndex: _index,
                    labelType: NavigationRailLabelType.all,
                    onDestinationSelected: (i) => setState(() => _index = i),
                    destinations: [
                      for (var i = 0; i < 3; i++)
                        NavigationRailDestination(icon: badge(i, Icon(icons[i].$1)), selectedIcon: badge(i, Icon(icons[i].$2, color: p.brand)), label: Text(labels[i])),
                    ],
                  ),
                ),
                VerticalDivider(width: 1, color: p.line),
                Expanded(child: body),
              ],
            ),
          );
        }
        return Scaffold(
          backgroundColor: p.bg,
          body: body,
          bottomNavigationBar: NavigationBar(
            key: const Key('customerNav'),
            selectedIndex: _index,
            backgroundColor: p.card,
            surfaceTintColor: Colors.transparent,
            indicatorColor: p.brandSoft,
            height: 64,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: [
              for (var i = 0; i < 3; i++)
                NavigationDestination(icon: badge(i, Icon(icons[i].$1)), selectedIcon: badge(i, Icon(icons[i].$2, color: p.brand)), label: labels[i]),
            ],
          ),
        );
      },
    );
  }
}

/// Mở khung chat của KHÁCH cho [t]: đầu khung là ảnh + tên NHÂN VIÊN (chat 1-1) kèm "(Doanh nghiệp) · đang hoạt động", nút gọi
/// (khi có), khung tin dùng chung với chat nội bộ (bong bóng, đã xem, tệp dạng thẻ, ảnh, trả lời, cảm xúc...).
Future<void> openCustomerThread(BuildContext context, CustomerThread t) async {
  final c = t.conversation;
  final repo = (ConnectServices.instance..ensureReady()).customerChatFor(t.tenantCode);
  final staff = t.staff;
  final title = c.isGroup ? c.title : (staff?.displayName ?? c.title);
  final subtitle = c.isGroup
      ? 'connect.chat.members'.tr(args: {'n': c.participants.length})
      : (staff?.online == true ? 'connect.chat.online'.tr(args: {'tenant': t.session.tenantName}) : t.session.tenantName);
  final navigator = Navigator.of(context);
  final backend = ConnectChatThreadBackend(
    repository: repo,
    conversationId: c.id,
    title: title,
    selfId: t.session.accountId,
    participants: c.participants,
    isGroup: c.isGroup,
    onLeftGroup: () => navigator.maybePop(),
  );
  await navigator.push<void>(
    MaterialPageRoute(
      builder: (ctx) => ChatThreadScreen(
        conversation: connectConversationToChat(c.copyWith(title: title)),
        title: title,
        subtitle: subtitle,
        backend: backend,
        toolsInMenu: true,
        trailingActions: CustomerShell.callActions?.call(ctx, t) ?? const [],
      ),
    ),
  );
}

// ------------------------------------------------------------------ Tin nhắn

class _MessagesTab extends StatefulWidget {
  const _MessagesTab({required this.inbox, required this.onOpen, required this.onAdd});
  final CustomerInboxController inbox;
  final Future<void> Function(CustomerThread) onOpen;
  final VoidCallback onAdd;

  @override
  State<_MessagesTab> createState() => _MessagesTabState();
}

class _MessagesTabState extends State<_MessagesTab> {
  final _searchCtl = TextEditingController();

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  /// Giữ lâu: ghim, tắt tiếng, đánh dấu chưa đọc, ẩn (như danh sách chat nội bộ).
  Future<void> _menu(CustomerThread t) {
    final c = widget.inbox;
    final conv = t.conversation;
    final p = ConnectPalette.of(context);
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: p.card,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _item(ctx, 'convPin', conv.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, conv.pinned ? 'connect.chat.unpin' : 'connect.chat.pin', () => c.setPinned(t, !conv.pinned)),
            _item(ctx, 'convMute', conv.muted ? Icons.notifications_active_outlined : Icons.notifications_off_outlined, conv.muted ? 'connect.chat.unmute' : 'connect.chat.mute', () => c.setMuted(t, !conv.muted)),
            _item(ctx, 'convUnread', Icons.mark_chat_unread_outlined, conv.markedUnread ? 'connect.chat.mark_read' : 'connect.chat.mark_unread', () => c.setMarkedUnread(t, !conv.markedUnread)),
            _item(ctx, 'convHide', Icons.visibility_off_outlined, 'connect.chat.hide', () => c.hide(t)),
          ],
        ),
      ),
    );
  }

  Widget _item(BuildContext ctx, String key, IconData icon, String label, Future<void> Function() action) => ListTile(
    key: Key(key),
    minTileHeight: 52,
    leading: Icon(icon),
    title: Text(label.tr()),
    onTap: () {
      Navigator.pop(ctx);
      action();
    },
  );

  @override
  Widget build(BuildContext context) {
    final p = ConnectPalette.of(context);
    final c = widget.inbox;
    final list = c.visible;
    final tenantDirects = <String, int>{};
    for (final t in c.items) {
      if (!t.conversation.isGroup) tenantDirects[t.tenantCode] = (tenantDirects[t.tenantCode] ?? 0) + 1;
    }
    Widget content;
    if (c.loading) {
      content = Center(child: CircularProgressIndicator(color: p.brand));
    } else if (c.failed && c.items.isEmpty) {
      content = _Empty(icon: Icons.wifi_off_rounded, text: 'connect.chat.load_failed'.tr(), action: 'connect.common.retry'.tr(), actionIcon: Icons.refresh_rounded, onAction: () => c.reload());
    } else if (c.items.isEmpty) {
      content = _Empty(icon: Icons.chat_bubble_outline_rounded, text: 'connect.chat.empty'.tr(), action: 'connect.workspaces.add'.tr(), onAction: widget.onAdd, actionKey: const Key('emptyAddWorkspace'));
    } else {
      content = RefreshIndicator(
        color: p.brand,
        onRefresh: () => c.reload(silent: true),
        child: list.isEmpty
            ? ListView(physics: const AlwaysScrollableScrollPhysics(), children: [Padding(padding: const EdgeInsets.all(32), child: Text('connect.chat.no_match'.tr(), textAlign: TextAlign.center, style: TextStyle(color: p.muted, fontSize: 15)))])
            : ListView.separated(
                key: const Key('customerThreads'),
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: list.length,
                separatorBuilder: (_, _) => Divider(height: 1, indent: 76, color: p.line),
                itemBuilder: (context, i) {
                  final t = list[i];
                  final conv = t.conversation;
                  final staff = t.staff;
                  final title = conv.isGroup
                      ? conv.title
                      : ((tenantDirects[t.tenantCode] ?? 0) > 1 && staff != null ? '${t.session.tenantName} · ${staff.displayName}' : t.session.tenantName);
                  return ConnectThreadTile(
                    key: Key('thread_${t.key}'),
                    avatar: conv.isGroup ? ConnectAvatar(name: conv.title, group: true, size: 52) : ConnectTenantLogo(name: t.session.tenantName, logoUrl: t.session.logoUrl, size: 52),
                    title: title,
                    preview: connectPreviewText(conv, selfId: t.session.accountId, alwaysSender: true),
                    time: conv.lastMessageAt ?? conv.lastMessage?.createdAt,
                    unread: conv.unreadCount,
                    markedUnread: conv.markedUnread,
                    pinned: conv.pinned,
                    muted: conv.muted,
                    onTap: () => widget.onOpen(t),
                    onLongPress: () => _menu(t),
                  );
                },
              ),
      );
    }
    return SafeArea(
      bottom: false,
      child: ConnectMaxWidth(
        maxWidth: 760,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 4, 4),
              child: Row(
                children: [
                  Expanded(child: Text('connect.shell.chats'.tr(), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: p.ink))),
                  IconButton(
                    key: const Key('customerAddWorkspace'),
                    tooltip: 'connect.workspaces.add'.tr(),
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    icon: Icon(Icons.qr_code_scanner_rounded, color: p.ink, size: 26),
                    onPressed: widget.onAdd,
                  ),
                ],
              ),
            ),
            if (c.items.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  key: const Key('convSearch'),
                  controller: _searchCtl,
                  textInputAction: TextInputAction.search,
                  style: TextStyle(color: p.ink, fontSize: 15),
                  decoration: p.search('connect.chat.search'.tr()),
                  onChanged: c.search,
                ),
              ),
            const ConnectNotifyBanner(),
            Expanded(child: content),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Tôi

class _MeTab extends StatelessWidget {
  const _MeTab({required this.onAdd, required this.onLeave, required this.unread});
  final VoidCallback onAdd;
  final Future<void> Function(CustomerSession) onLeave;
  final Map<String, int> unread;

  @override
  Widget build(BuildContext context) {
    final p = ConnectPalette.of(context);
    final wallet = context.watch<AuthProvider>().customerWallet;
    final businesses = Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(color: p.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: p.line)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(14, 14, 14, 6), child: Text('connect.workspaces.title'.tr(), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: p.ink))),
          for (final s in wallet)
            InkWell(
              key: Key('workspace_${s.tenantCode}'),
              onLongPress: () => onLeave(s),
              onTap: () => _showBusiness(context, s),
              child: Container(
                constraints: const BoxConstraints(minHeight: 60),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Row(
                  children: [
                    ConnectTenantLogo(name: s.tenantName, logoUrl: s.logoUrl, size: 40),
                    const SizedBox(width: 12),
                    Expanded(child: Text(s.tenantName, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.ink))),
                    ConnectCountBadge(unread[s.tenantCode] ?? 0),
                    Icon(Icons.chevron_right_rounded, color: p.muted),
                  ],
                ),
              ),
            ),
          InkWell(
            key: const Key('workspaceAdd'),
            onTap: onAdd,
            child: Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Container(width: 40, height: 40, decoration: BoxDecoration(color: p.brandSoft, borderRadius: BorderRadius.circular(12)), child: Icon(Icons.qr_code_scanner_rounded, color: p.brand)),
                  const SizedBox(width: 12),
                  Expanded(child: Text('connect.workspaces.add'.tr(), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: p.brand))),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return SafeArea(
      bottom: false,
      child: ConnectMaxWidth(
        maxWidth: 640,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(children: [Expanded(child: Text('connect.shell.me'.tr(), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: p.ink)))]),
            ),
            Expanded(child: CustomerAccountTab(businesses: businesses)),
          ],
        ),
      ),
    );
  }

  Future<void> _showBusiness(BuildContext context, CustomerSession s) {
    final p = ConnectPalette.of(context);
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: p.card,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Row(
                children: [
                  ConnectTenantLogo(name: s.tenantName, logoUrl: s.logoUrl, size: 44),
                  const SizedBox(width: 12),
                  Expanded(child: Text(s.tenantName, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.ink))),
                ],
              ),
            ),
            ListTile(
              key: const Key('workspaceLeave'),
              minTileHeight: 52,
              leading: Icon(Icons.logout_rounded, color: p.danger),
              title: Text('connect.workspaces.leave'.tr(), style: TextStyle(color: p.danger, fontWeight: FontWeight.w600)),
              onTap: () {
                Navigator.pop(ctx);
                onLeave(s);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.text, this.action, this.onAction, this.actionKey, this.actionIcon = Icons.qr_code_scanner_rounded});
  final IconData icon;
  final IconData actionIcon;
  final String text;
  final String? action;
  final VoidCallback? onAction;
  final Key? actionKey;

  @override
  Widget build(BuildContext context) {
    final p = ConnectPalette.of(context);
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 52, color: p.muted),
                  const SizedBox(height: 12),
                  Text(text, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: p.muted, height: 1.4)),
                  if (action != null) ...[
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      key: actionKey,
                      style: p.primary().copyWith(minimumSize: const WidgetStatePropertyAll(Size(48, 48))),
                      icon: Icon(actionIcon),
                      onPressed: onAction,
                      label: Text(action!),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
