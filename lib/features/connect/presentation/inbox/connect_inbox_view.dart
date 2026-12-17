import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/lifecycle/polling_controller.dart';
import '../../../../core/i18n/app_i18n.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../chat/presentation/screens/chat_thread_screen.dart';
import '../../call/connect_call_buttons.dart';
import '../../data/connect_chat_mapper.dart';
import '../../data/connect_inbox_access.dart';
import '../../data/connect_services.dart';
import '../../domain/connect_models.dart';
import '../../domain/connect_repositories.dart';
import '../chat/connect_chat_thread_backend.dart';
import '../connect_list_tile.dart';
import '../connect_style.dart';
import 'connect_case_banner.dart';
import 'connect_customers_screen.dart';
import 'connect_inbox_detail_sheet.dart';
import 'connect_invite_sheet.dart';
import 'connect_settings_screen.dart';

String connectStatusLabel(ConnectInboxStatus s) => switch (s) {
  ConnectInboxStatus.open => 'connect.inbox.status.open'.tr(),
  ConnectInboxStatus.pending => 'connect.inbox.status.pending'.tr(),
  ConnectInboxStatus.resolved => 'connect.inbox.status.resolved'.tr(),
};

Color connectStatusColor(ConnectInboxStatus s) => switch (s) {
  ConnectInboxStatus.open => const Color(0xFF2563EB),
  ConnectInboxStatus.pending => const Color(0xFFD97706),
  ConnectInboxStatus.resolved => const Color(0xFF16A34A),
};

/// Điểm vào của khu Khách hàng (đồng bộ web `/customers?view=`): hộp thư (mặc định), danh bạ khách, mời khách, cài đặt.
enum ConnectStaffView { inbox, customers, invite, settings }

/// Ba nhóm xem của danh sách khách (như thiết kế): Của tôi / Chờ nhận / Tất cả.
enum ConnectInboxScope { mine, waiting, all }

/// Tab "Khách hàng" của NHÂN VIÊN trong màn Tin nhắn: chip Của tôi / Chờ nhận (số) / Tất cả, tìm, danh sách kiểu Zalo, nút nổi
/// "Mời khách". Mở chat qua cùng `ConnectChatThreadBackend`; đầu khung chat có dải trạng thái + nút Nhận / Xong và nút gọi thoại/video.
class ConnectInboxView extends StatefulWidget {
  const ConnectInboxView({super.key, this.initialConversationId, this.initialView = ConnectStaffView.inbox, this.inbox, this.chat, this.pollInterval = const Duration(seconds: 45)});

  final String? initialConversationId;

  /// Mở sẵn danh bạ / mời khách / cài đặt (mục Khách hàng ở màn hình chính, tìm nhanh).
  final ConnectStaffView initialView;

  /// Thay được khi test; mặc định lấy từ [ConnectServices].
  final ConnectInboxRepository? inbox;
  final ConnectChatRepository? chat;
  final Duration pollInterval;

  @override
  State<ConnectInboxView> createState() => _ConnectInboxViewState();
}

class _ConnectInboxViewState extends State<ConnectInboxView> {
  late final ConnectInboxRepository _inbox;
  late final ConnectChatRepository _chat;
  List<ConnectInboxItem> _items = const [];
  late ConnectInboxScope _scope = widget.initialConversationId != null ? ConnectInboxScope.all : ConnectInboxScope.mine;
  String _query = '';
  int _waitingCount = 0;
  bool _loading = true;
  bool _failed = false;
  StreamSubscription<ConnectEvent>? _sub;
  PollingController? _poll;
  Timer? _debounce;
  final _searchCtl = TextEditingController();
  bool _openedInitial = false;
  bool _canConfigure = false;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    final services = ConnectServices.instance..ensureReady();
    _inbox = widget.inbox ?? services.inbox;
    _chat = widget.chat ?? services.staffChat;
    _sub = _chat.events().listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 250), () => _load(silent: true));
    });
    _poll = PollingController(name: 'connect_inbox', interval: widget.pollInterval, onTick: () => _load(silent: true))..start();
    unawaited(_load());
    _loadConfigure();
    if (widget.initialView != ConnectStaffView.inbox) WidgetsBinding.instance.addPostFrameCallback((_) => _openInitialView());
  }

  Future<void> _loadConfigure() async {
    final auth = context.read<AuthProvider>();
    final ok = await ConnectInboxAccess.resolveConfigure(auth, directory: ConnectServices.instance.directory);
    if (mounted && ok != _canConfigure) setState(() => _canConfigure = ok);
  }

  String get _tenantLabel => connectTenantLabel(context.read<AuthProvider>().tenantSlug ?? '');

  /// Điểm vào `?view=`: chỉ mở khi đủ quyền tương ứng (không thì ở lại hộp thư).
  void _openInitialView() {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    switch (widget.initialView) {
      case ConnectStaffView.customers:
        _openCustomers();
      case ConnectStaffView.invite:
        if (ConnectInboxAccess.canInvite(auth)) showConnectInviteSheet(context, tenantName: _tenantLabel);
      case ConnectStaffView.settings:
        _openSettings();
      case ConnectStaffView.inbox:
        break;
    }
  }

  void _openCustomers() => showConnectCustomers(context, onOpenConversation: _openById, tenantName: _tenantLabel);

  Future<void> _openSettings() async {
    final ok = _canConfigure || await ConnectInboxAccess.resolveConfigure(context.read<AuthProvider>(), directory: ConnectServices.instance.directory);
    if (!mounted || !ok) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => ConnectSettingsScreen(inbox: _inbox)));
  }

  @override
  void dispose() {
    _sub?.cancel();
    _poll?.dispose();
    _debounce?.cancel();
    _searchCtl.dispose();
    super.dispose();
  }

  ConnectInboxFilter _filterFor(ConnectInboxScope scope) => ConnectInboxFilter(
    onlyMine: scope == ConnectInboxScope.mine,
    onlyUnassigned: scope == ConnectInboxScope.waiting,
    query: _query,
  );

  Future<void> _load({bool silent = false}) async {
    final seq = ++_loadSeq;
    if (!silent) setState(() { _loading = _items.isEmpty; _failed = false; });
    try {
      final scope = _scope;
      final results = await Future.wait([
        _inbox.listConversations(filter: _filterFor(scope)),
        // Số trên chip "Chờ nhận": hội thoại chưa ai phụ trách và chưa xong.
        if (scope != ConnectInboxScope.waiting) _inbox.listConversations(filter: const ConnectInboxFilter(onlyUnassigned: true)),
      ]);
      if (!mounted || seq != _loadSeq) return;
      var list = results[0];
      if (scope == ConnectInboxScope.waiting) list = [for (final i in list) if (connectCaseStateOf(i) == ConnectCaseState.waiting) i];
      final waiting = scope == ConnectInboxScope.waiting ? list : [for (final i in results[1]) if (connectCaseStateOf(i) == ConnectCaseState.waiting) i];
      setState(() { _items = list; _waitingCount = waiting.length; _failed = false; _loading = false; });
      unawaited(ConnectInboxAccess.refreshUnread(context.read<AuthProvider>(), repository: _inbox));
      _maybeOpenInitial();
    } catch (_) {
      if (mounted && seq == _loadSeq) setState(() { _loading = false; if (!silent || _items.isEmpty) _failed = true; });
    }
  }

  void _maybeOpenInitial() {
    final id = widget.initialConversationId;
    if (_openedInitial || id == null) return;
    for (final i in _items) {
      if (i.conversation.id == id) {
        _openedInitial = true;
        WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _open(i); });
        return;
      }
    }
  }

  void _setScope(ConnectInboxScope s) {
    if (s == _scope) return;
    setState(() { _scope = s; _items = const []; _loading = true; });
    _load();
  }

  /// Mở hội thoại theo mã (từ danh bạ khách): tải lại danh sách "Tất cả" rồi mở.
  Future<void> _openById(String id) async {
    if (_scope != ConnectInboxScope.all) setState(() => _scope = ConnectInboxScope.all);
    await _load(silent: true);
    for (final i in _items) {
      if (i.conversation.id == id) return _open(i);
    }
  }

  Future<void> _open(ConnectInboxItem item) async {
    final auth = context.read<AuthProvider>();
    final selfId = auth.userId ?? '';
    final c = item.conversation;
    final backend = ConnectChatThreadBackend(
      repository: _chat,
      conversationId: c.id,
      title: c.title,
      selfId: selfId,
      participants: c.participants,
      isGroup: c.isGroup,
    );
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ChatThreadScreen(
          conversation: connectConversationToChat(c),
          title: c.title,
          subtitle: c.isGroup ? 'connect.chat.members'.tr(args: {'n': c.participants.length}) : null,
          backend: backend,
          toolsInMenu: true,
          topBanner: ConnectCaseBanner(
            item: item,
            inbox: _inbox,
            selfId: selfId,
            onChanged: () => _load(silent: true),
            trailing: Builder(
              builder: (ctx) => IconButton(
                key: const Key('inboxDetailButton'),
                tooltip: 'connect.inbox.detail'.tr(),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: const Icon(Icons.info_outline_rounded, size: 22, color: Color(0xFF475569)),
                onPressed: () => showConnectInboxDetailSheet(ctx, item: item, inbox: _inbox, canManage: ConnectInboxAccess.canManage(auth), onChanged: () => _load(silent: true), directory: ConnectServices.instance.directory, onOpenConversation: _openById),
              ),
            ),
          ),
          trailingActions: [
            if (!c.isGroup) ConnectCallButtons(conversationId: c.id, title: c.title, staffSide: true),
          ],
        ),
      ),
    );
    if (mounted) unawaited(_load(silent: true));
  }

  @override
  Widget build(BuildContext context) {
    final p = ConnectPalette.of(context);
    final canInvite = ConnectInboxAccess.canInvite(context.read<AuthProvider>());
    return ColoredBox(
      color: p.bg,
      child: Stack(
        children: [
          Positioned.fill(
            child: ConnectMaxWidth(
              maxWidth: 760,
              child: Column(
                children: [
                  _header(p),
                  Divider(height: 1, color: p.line),
                  Expanded(child: _body(p)),
                ],
              ),
            ),
          ),
          if (canInvite)
            Positioned(
              right: 16,
              bottom: 16 + MediaQuery.paddingOf(context).bottom,
              child: FloatingActionButton.extended(
                key: const Key('inboxInvite'),
                heroTag: 'connectInvite',
                backgroundColor: p.brand,
                foregroundColor: p.onBrand,
                elevation: 2,
                focusElevation: 2,
                hoverElevation: 3,
                highlightElevation: 4,
                shape: const StadiumBorder(),
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: Text('connect.inbox.invite'.tr(), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                onPressed: () => showConnectInviteSheet(context, tenantName: _tenantLabel),
              ),
            ),
        ],
      ),
    );
  }

  Widget _header(ConnectPalette p) {
    Widget chip(ConnectInboxScope s, String label, {int count = 0, Key? key}) {
      final selected = _scope == s;
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(
          key: key,
          selected: selected,
          showCheckmark: false,
          onSelected: (_) => _setScope(s),
          selectedColor: p.brand,
          backgroundColor: p.field,
          side: BorderSide.none,
          shape: const StadiumBorder(),
          visualDensity: VisualDensity.compact,
          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
          materialTapTargetSize: MaterialTapTargetSize.padded,
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: selected ? p.onBrand : p.ink)),
              if (count > 0) ...[
                const SizedBox(width: 6),
                Container(
                  constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: selected ? p.onBrand : p.danger, borderRadius: BorderRadius.circular(10)),
                  child: Text('$count', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: selected ? p.brand : Colors.white)),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Container(
      color: p.card,
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('inboxSearch'),
                  controller: _searchCtl,
                  textInputAction: TextInputAction.search,
                  style: TextStyle(color: p.ink, fontSize: 15),
                  decoration: p.search('connect.inbox.search'.tr()).copyWith(
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            key: const Key('inboxSearchClear'),
                            tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
                            icon: Icon(Icons.close_rounded, color: p.muted, size: 20),
                            onPressed: () {
                              _searchCtl.clear();
                              _query = '';
                              _load();
                            },
                          ),
                  ),
                  onSubmitted: (v) {
                    _query = v.trim();
                    _load();
                  },
                ),
              ),
              PopupMenuButton<String>(
                key: const Key('inboxMore'),
                tooltip: '',
                icon: Icon(Icons.more_vert_rounded, color: p.muted),
                onSelected: (v) => v == 'customers' ? _openCustomers() : _openSettings(),
                itemBuilder: (_) => [
                  PopupMenuItem(key: const Key('inboxCustomers'), value: 'customers', child: Text('connect.customers.title'.tr())),
                  if (_canConfigure) PopupMenuItem(key: const Key('inboxSettings'), value: 'settings', child: Text('connect.settings.title'.tr())),
                ],
              ),
            ],
          ),
          const SizedBox(height: 4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                chip(ConnectInboxScope.mine, 'connect.inbox.filter.mine'.tr(), key: const Key('scopeMine')),
                chip(ConnectInboxScope.waiting, 'connect.case.waiting'.tr(), count: _waitingCount, key: const Key('scopeWaiting')),
                chip(ConnectInboxScope.all, 'connect.inbox.filter.all'.tr(), key: const Key('scopeAll')),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(ConnectPalette p) {
    if (_loading) return Center(child: CircularProgressIndicator(color: p.brand));
    if (_failed && _items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('connect.chat.load_failed'.tr(), style: TextStyle(color: p.muted, fontSize: 15)),
            TextButton(style: TextButton.styleFrom(minimumSize: const Size(48, 48)), onPressed: () => _load(), child: Text('connect.common.retry'.tr())),
          ],
        ),
      );
    }
    if (_items.isEmpty) {
      final key = switch (_scope) {
        ConnectInboxScope.mine => 'connect.inbox.empty_mine',
        ConnectInboxScope.waiting => 'connect.inbox.empty_waiting',
        ConnectInboxScope.all => 'connect.inbox.empty',
      };
      return RefreshIndicator(
        color: p.brand,
        onRefresh: () => _load(silent: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [Padding(padding: const EdgeInsets.fromLTRB(32, 48, 32, 32), child: Text(key.tr(), key: const Key('inboxEmpty'), textAlign: TextAlign.center, style: TextStyle(color: p.muted, fontSize: 15)))],
        ),
      );
    }
    final selfId = context.read<AuthProvider>().userId ?? '';
    return RefreshIndicator(
      color: p.brand,
      onRefresh: () => _load(silent: true),
      child: ListView.separated(
        key: const Key('inboxList'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 88),
        itemCount: _items.length,
        separatorBuilder: (_, _) => Divider(height: 1, indent: 76, color: p.line),
        itemBuilder: (context, i) {
          final item = _items[i];
          final c = item.conversation;
          final state = connectCaseStateOf(item);
          return ConnectThreadTile(
            key: Key('inbox_${c.id}'),
            avatar: ConnectAvatar(name: c.title, group: c.isGroup, size: 52),
            title: c.title,
            preview: connectPreviewText(c, selfId: selfId),
            time: c.lastMessageAt ?? c.lastMessage?.createdAt,
            unread: c.unreadCount,
            markedUnread: c.markedUnread,
            muted: c.muted,
            // "Đang xử lý" là bình thường: chỉ đánh dấu Chờ nhận / Đã xong (ít chữ).
            trailing: state == ConnectCaseState.handling ? null : ConnectCasePill(state),
            onTap: () => _open(item),
          );
        },
      ),
    );
  }
}
