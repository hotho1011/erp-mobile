import '../sheets/chat_settings_sheet.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:provider/provider.dart';
import '../../../data/models/chat_models.dart';
import '../../../../auth/presentation/providers/auth_provider.dart';
import '../../providers/chat_provider.dart';
import '../../chat_call_hooks.dart';
import '../../../data/services/chat_service.dart';
import '../../../data/services/chat_draft_store.dart';
import '../../../data/services/chat_draft_logic.dart';
import '../../../../../core/i18n/app_i18n.dart';
import '../../../../../core/utils/user_resolver.dart';
import '../../../../../core/theme/colors.dart';
import '../../../../assistant/presentation/screens/assistant_chat_screen.dart';
import '../../../../assistant/presentation/widgets/assistant_identity_builder.dart';
import '../../../../assistant/presentation/widgets/assistant_message_view.dart' show AssistantAvatar;
import '../../thread/chat_names.dart';
import '../../thread/chat_conversation_order.dart';
import '../../thread/chat_search_rank.dart';
import '../sheets/chat_add_to_group_sheet.dart';
import 'chat_search_clear_button.dart';
import 'chat_attachment_widgets.dart';
import 'chat_conversation_actions.dart';
import '../../screens/chat_thread_screen.dart';
import '../dialogs/create_group_dialog.dart';
import '../../../../../shared/widgets/user_avatar.dart';
import '../../../../connect/data/connect_inbox_access.dart';
import '../../../../connect/data/connect_services.dart';
import '../../../../connect/domain/connect_models.dart';
import '../../../../connect/presentation/chat_list/connect_chat_list.dart';
import '../../../../connect/presentation/inbox/connect_inbox_detail_sheet.dart';
import '../../../../connect/presentation/chat_list/connect_customer_tools.dart';
import '../../../../connect/presentation/inbox/connect_inbox_view.dart' show ConnectInboxScope;
import '../../../../connect/presentation/inbox/connect_invite_sheet.dart';
import '../../../../connect/presentation/inbox/connect_staff_conversation_menu.dart';
import '../../../../connect/presentation/inbox/connect_staff_thread.dart';
import '../../../data/services/chat_list_tab_memory.dart';
import 'package:power_quality_analysis/core/theme/web_theme/web_palette.g.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/brand_slot_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/mobile_icon_slots.dart';

/// Danh sách chat của khung Tin nhắn cho MỘT tab: [ChatListTab.internal] (hội thoại nội bộ, mặc định) hoặc [ChatListTab.customers]
/// (hội thoại với khách của mình, ERP Connect). Hàng tab "Nội bộ | Khách hàng | Công việc" nằm ở [CommunicationHubScreen]; ở đây không
/// còn tab con.
class ChatInternalView extends StatefulWidget {
  const ChatInternalView({super.key, this.tab = ChatListTab.internal, this.customers});

  final ChatListTab tab;

  /// Danh sách khách dùng chung do khung Tin nhắn tạo và khởi chạy; vắng thì tab Khách hàng tự tạo và tự khởi chạy.
  final ConnectChatListController? customers;

  @override
  State<ChatInternalView> createState() => _ChatInternalViewState();
}

class _ChatInternalViewState extends State<ChatInternalView> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _searchQuery = '';
  String? _swipedConversationId;

  /// Khách CỦA MÌNH (ERP Connect) của tab Khách hàng; chỉ chạy khi đủ quyền và công ty bật tính năng.
  late final ConnectChatListController _customers = widget.customers ?? ConnectChatListController();
  bool get _ownsCustomers => widget.customers == null;
  bool get _onCustomers => widget.tab == ChatListTab.customers;

  void _onCustomersChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _drafts.addListener(_onDraftsChanged);
    _customers.addListener(_onCustomersChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final auth = context.read<AuthProvider>();
        if (_ownsCustomers && _onCustomers) unawaited(_customers.start(auth));
        _drafts.bind(userId: auth.userId, tenantId: auth.tenantId);
        unawaited(_drafts.ensureLoaded());
        final chat = context.read<ChatProvider>();
        chat.loadPeople();
        chat.loadAliases();
        chat.loadConversations(silent: true);
        chat.loadPresence(silent: true);
      }
    });
  }

  final ChatDraftStore _drafts = ChatDraftStore.instance;

  void _onDraftsChanged() {
    if (!mounted) return;
    // Màn chat mở đè lên (nhất là chat với khách: kho nháp đổi sang phạm vi của kênh khách) có thể báo đổi ngay trong lúc dựng khung: vẽ lại ở khung sau.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  /// Sau khi đóng khung chat với khách: kho nháp về lại phạm vi chat nội bộ của mình (khung khách gắn kho vào phạm vi kênh khách).
  void _rebindDrafts() {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    _drafts.bind(userId: auth.userId, tenantId: auth.tenantId);
    unawaited(_drafts.ensureLoaded());
  }

  /// Nháp chưa gửi của hội thoại (dòng xem trước một dòng), null nếu không có.
  String? _draftOf(ChatConversation c) => _drafts.preview(chatDraftScope('chat', c.id));

  @override
  void dispose() {
    _customers.removeListener(_onCustomersChanged);
    if (_ownsCustomers) _customers.dispose();
    _drafts.removeListener(_onDraftsChanged);
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _openConversation(ChatConversation conversation, String title, {String? subtitle}) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatThreadScreen(conversation: conversation, title: title, subtitle: subtitle),
      ),
    );
  }

  /// Mở trò chuyện với khách (khung chat Connect phía nhân viên); đóng màn thì danh sách tải lại.
  Future<void> _openCustomer(ConnectInboxItem item) async {
    await openConnectStaffThread(context, item, inbox: _customers.inbox, chat: _customers.chat, onChanged: () => unawaited(_customers.reload()));
    _rebindDrafts();
  }

  /// Nhấn giữ dòng khách: CÙNG menu nhấn giữ với chat nội bộ (đọc, ghim, tắt thông báo có hạn, tên gợi nhớ, thêm vào nhóm, ẩn, xoá)
  /// gộp nhóm "Phụ trách & chia sẻ" (giao trao đổi, chuyển phụ trách, tạo nhóm, cấp lại link vào, thông tin khách).
  Future<void> _customerActions(ConnectInboxItem item) async {
    if (_swipedConversationId != null) setState(() => _swipedConversationId = null);
    final auth = context.read<AuthProvider>();
    final canManage = ConnectInboxAccess.canManage(auth);
    Future<void> openById(String id) async {
      await _customers.reload();
      if (!mounted) return;
      await openConnectStaffThreadById(context, id, inbox: _customers.inbox, chat: _customers.chat, onChanged: () => unawaited(_customers.reload()));
      _rebindDrafts();
    }

    final changed = await showConnectStaffConversationMenu(
      context,
      item: item,
      all: _customers.items,
      chat: _customers.chat,
      canManage: canManage,
      inbox: _customers.inbox,
      onOpenConversation: openById,
      onInfo: () => showConnectInboxDetailSheet(
        context,
        item: item,
        inbox: _customers.inbox,
        canManage: canManage,
        onChanged: () => unawaited(_customers.reload()),
        directory: (ConnectServices.instance..ensureReady()).directory,
        onOpenConversation: openById,
        chat: _customers.chat,
        selfId: auth.userId,
      ),
    );
    if (changed) unawaited(_customers.reload());
  }

  /// Vuốt "Xóa" dòng khách: hỏi lại rồi xoá hội thoại phía mình (như chat nội bộ).
  Future<void> _deleteCustomerConversation(ConnectInboxItem item) async {
    setState(() => _swipedConversationId = null);
    if (await confirmDeleteConnectConversation(context, chat: _customers.chat, conversation: item.conversation)) unawaited(_customers.reload());
  }

  /// "Mời khách": nhập SĐT -> link/QR (Zalo OA tự gửi khi đã cấu hình); khách vào là hiện trong danh sách này.
  Future<void> _inviteCustomer() async {
    final tenant = context.read<AuthProvider>().tenantSlug ?? '';
    await showConnectInviteSheet(
      context,
      tenantName: tenant,
      onOpenConversation: (id) async {
        await _customers.reload();
        if (!mounted) return;
        await openConnectStaffThreadById(context, id, inbox: _customers.inbox, chat: _customers.chat, onChanged: () => unawaited(_customers.reload()));
        _rebindDrafts();
      },
    );
    await _customers.reload();
  }

  Future<void> _startDirectChat(ChatPerson person) async {
    final chatService = ChatService();
    final conv = await chatService.createDirectChat(person.id);
    if (conv != null && mounted) {
      _openConversation(conv, person.fullName, subtitle: person.email);
      context.read<ChatProvider>().loadConversations(silent: true);
    }
  }

  void _openCreateGroup(List<ChatPerson> people, {List<String> initialMemberIds = const []}) {
    showDialog(
      context: context,
      builder: (_) => CreateGroupDialog(
        people: people,
        initialMemberIds: initialMemberIds,
        onCreated: (conv) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Đã tạo nhóm "${conv.title ?? 'Nhóm mới'}" thành công'),
              backgroundColor: AppColors.emerald,
              behavior: SnackBarBehavior.floating,
            ),
          );
          _openConversation(conv, conv.title ?? 'Nhóm mới');
          context.read<ChatProvider>().loadConversations(silent: true);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = context.watch<AuthProvider>();
    final chatProvider = context.watch<ChatProvider>();
    final myUserId = authProvider.userId ?? '';
    final conversations = chatProvider.conversations;
    final people = chatProvider.people;

    // Lọc + xếp hạng theo tên gọi (từ cuối của họ tên) rồi tới các chỗ khác; biệt danh cũng được tìm.
    final q = _searchQuery;
    final filteredConversations = rankedSearch<ChatConversation>(
      conversations,
      q,
      names: (c) {
        final names = <String>[c.title ?? ''];
        if (c.kind == 'direct') {
          final peerId = (c.peerUserId != null && c.peerUserId!.isNotEmpty)
              ? c.peerUserId!
              : c.memberIds.firstWhere((id) => id.toLowerCase() != myUserId.toLowerCase(), orElse: () => '');
          final peer = chatProvider.personById(peerId);
          names.add(ChatNames.searchText(peerId, peer?.fullName));
          if (peer != null) names.add(peer.email);
        }
        return names;
      },
      others: (c) => [c.lastMessage?.excerpt ?? ''],
    );

    final filteredPeople = q.isEmpty
        ? const <ChatPerson>[]
        : rankedSearch<ChatPerson>(
            people,
            q,
            names: (p) => [ChatNames.searchText(p.id, p.fullName), p.email],
          );

    // Cuộc chung toàn công ty ghim đầu: nhóm chung (`companyWide`) hoặc cuộc 'company' cũ. Máy chủ không còn tự tạo cuộc chung và nhân
    // viên mới không tự vào nhóm chung: không có thì không hiện thẻ (trước đây dựng thẻ giả id 'company' mở ra lỗi).
    ChatConversation? companyConv;
    for (final c in conversations) {
      if (c.isCompanyWide) {
        companyConv = c;
        break;
      }
    }
    final recentConversations = sortConversationsByLatest(
      filteredConversations.where(
        (c) =>
            !c.isCompanyWide &&
            (c.kind == 'group' ||
                c.isPinned ||
                c.markedUnread ||
                _draftOf(c) != null ||
                c.lastMessage != null ||
                (c.lastMessageAt != null && c.lastMessageAt!.isNotEmpty) ||
                c.unreadCount > 0),
      ),
      // Đang tìm: giữ thứ tự xếp hạng khớp tên; không tìm: cuộc có tin mới nhất lên trước.
      byTime: q.isEmpty,
    );
    final onCustomers = _onCustomers;
    // Tab Khách hàng: ô tìm chung chỉ lọc khách (tên, nhóm, số điện thoại).
    final customerItems = sortConnectChatItemsByLatest([
      for (final i in _customers.visibleItems)
        if (connectChatListMatches(i, q)) i,
    ]);

    // Thanh tìm kiếm (và nút tạo nhóm) GHIM ở trên: lướt danh sách xuống vẫn tìm được ngay, như tab Nội bộ / Công việc phía trên.
    final searchBar = Padding(
      key: const Key('chatInternalSearchBar'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 40,
              decoration: BoxDecoration(
                color: WebPalette.neutral100,
                borderRadius: BorderRadius.circular(12),
              ),
              child: TextField(
                controller: _searchController,
                focusNode: _searchFocus,
                onChanged: (val) => setState(() => _searchQuery = val.trim()),
                decoration: InputDecoration(
                  prefixIcon: BrandSlotIcon.lucide(MobileIconSlots.chatListSearch, LucideIcons.search, size: 20, color: WebPalette.neutral400),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? ChatSearchClearButton(
                          controller: _searchController,
                          focusNode: _searchFocus,
                          onCleared: () => setState(() => _searchQuery = ''),
                        )
                      : null,
                  hintText: onCustomers ? 'connect.chat.list_search'.tr() : 'Tìm người hoặc nhóm...',
                  hintStyle: const TextStyle(fontSize: 13, color: WebPalette.neutral400),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 9),
                ),
              ),
            ),
          ),
          if (!onCustomers && chatProvider.unreadTotal > 0) ...[
            const SizedBox(width: 6),
            Container(
              height: 40,
              decoration: BoxDecoration(
                color: WebPalette.neutral100,
                borderRadius: BorderRadius.circular(12),
              ),
              child: IconButton(
                icon: BrandSlotIcon.lucide(MobileIconSlots.chatListMarkAllRead, LucideIcons.checkCheck, color: WebPalette.neutral900, size: 20),
                tooltip: 'Đánh dấu đã đọc tất cả',
                onPressed: () async {
                  final count = await chatProvider.markAllRead();
                  if (!context.mounted) return;
                  if (count != null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          count > 0 ? 'Đã đánh dấu đọc $count hội thoại' : 'Tất cả hội thoại đã được đọc',
                        ),
                        behavior: SnackBarBehavior.floating,
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  }
                },
              ),
            ),
          ],
          if (onCustomers && _customers.canInvite) ...[
            const SizedBox(width: 8),
            Container(
              height: 40,
              decoration: BoxDecoration(color: WebPalette.neutral100, borderRadius: BorderRadius.circular(12)),
              child: IconButton(
                key: const Key('chatInviteCustomerButton'),
                // Mã vị trí chung web / mobile / trợ lý của nút Mời khách.
                icon: BrandSlotIcon.lucide(MobileIconSlots.connectActionInvite, LucideIcons.userPlus, color: WebPalette.neutral900, size: 20),
                tooltip: 'connect.chat.list_invite'.tr(),
                onPressed: _inviteCustomer,
              ),
            ),
          ],
          // Công cụ của màn Khách hàng cũ (danh bạ, tin đã lưu, mẫu trả lời, cài đặt…).
          if (onCustomers) ...[
            const SizedBox(width: 8),
            Container(
              height: 40,
              decoration: BoxDecoration(color: WebPalette.neutral100, borderRadius: BorderRadius.circular(12)),
              child: ConnectCustomerToolsButton(onChanged: () => unawaited(_customers.reload())),
            ),
          ],
          const SizedBox(width: 8),
          Container(
            height: 40,
            decoration: BoxDecoration(color: WebPalette.neutral100, borderRadius: BorderRadius.circular(12)),
            child: IconButton(
              key: const Key('chatSettingsButton'),
              icon: BrandSlotIcon.lucide(MobileIconSlots.chatListSettings, LucideIcons.settings, color: WebPalette.neutral900, size: 20),
              tooltip: 'Cài đặt chat',
              onPressed: () => showChatSettingsSheet(context),
            ),
          ),
          if (!onCustomers) ...[
            const SizedBox(width: 8),
            Container(
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.emerald.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: IconButton(
                icon: BrandSlotIcon.lucide(MobileIconSlots.chatGroupCreate, LucideIcons.usersRound, color: AppColors.emerald, size: 20),
                tooltip: 'Tạo nhóm',
                onPressed: () => _openCreateGroup(people),
              ),
            ),
          ],
        ],
      ),
    );

    return Column(
      children: [
        searchBar,
        Expanded(
          child: onCustomers
              ? _buildCustomersList(customerItems, myUserId)
              : RefreshIndicator(
      onRefresh: () async {
        await Future.wait([
          chatProvider.loadConversations(),
          chatProvider.loadUnreadCount(),
          chatProvider.loadAliases(),
          chatProvider.loadPeople(force: true),
          chatProvider.loadPresence(),
        ]);
      },
      color: AppColors.emerald,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 2. Pinned AI Assistant conversation card (above "Tất cả nội bộ")
                  if (q.isEmpty || 'trợ lý ai savina'.contains(q) || 'tro ly ai savina'.contains(q)) ...[
                    _buildAssistantChatCard(),
                    const SizedBox(height: 10),
                  ],

                  // 3. Cuộc chung toàn công ty ghim đầu (nhóm chung hoặc cuộc 'company' cũ), chỉ khi mình là thành viên.
                  if (companyConv != null) ...[
                    _buildCompanyChannelCard(companyConv),
                    const SizedBox(height: 16),
                  ] else
                    const SizedBox(height: 6),
                ],
              ),
            ),
          ),

          // 3. Section: Conversations List (virtualized)
          if (recentConversations.isNotEmpty) ...[
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              sliver: SliverToBoxAdapter(
                child: Text(
                  'Gần đây',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: WebPalette.neutral500,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              sliver: SliverList.builder(
                itemCount: recentConversations.length,
                itemBuilder: (context, index) => _buildConversationRow(recentConversations[index], myUserId, chatProvider),
              ),
            ),
          ] else if (_searchQuery.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              sliver: SliverToBoxAdapter(
                child: Container(
                  padding: const EdgeInsets.all(20),
                  alignment: Alignment.center,
                  child: const Text(
                    'Chưa có cuộc trò chuyện nào. Nhập tên đồng nghiệp ở trên để bắt đầu nhắn tin.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: WebPalette.neutral400, fontSize: 13),
                  ),
                ),
              ),
            ),

          // 4. Section: People Directory (chỉ hiển thị khi đang tìm kiếm để bắt đầu chat mới)
          if (_searchQuery.isNotEmpty) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              sliver: SliverToBoxAdapter(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Flexible(
                      child: Text(
                        'Mọi người trong công ty',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: WebPalette.neutral500,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${filteredPeople.length} nhân sự',
                      style: const TextStyle(fontSize: 11.5, color: WebPalette.neutral400),
                    ),
                  ],
                ),
              ),
            ),

            if (filteredPeople.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    alignment: Alignment.center,
                    child: const Text(
                      'Không tìm thấy nhân sự phù hợp',
                      style: TextStyle(color: WebPalette.neutral400, fontSize: 13),
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                sliver: SliverList.builder(
                  itemCount: filteredPeople.length,
                  itemBuilder: (context, index) => _buildPersonRow(filteredPeople[index], chatProvider),
                ),
              ),
          ],
        ],
      ),
          ),
        ),
      ],
    );
  }

  /// Tab con "Khách hàng": hội thoại với khách của mình (mới nhất lên đầu); bấm mở khung chat khách, nhấn giữ là menu thao tác
  /// (phụ trách, giao trao đổi, tạo nhóm...) như trước.
  Widget _buildCustomersList(List<ConnectInboxItem> items, String myUserId) {
    // Bộ lọc Của tôi | Chờ nhận | Tất cả | Đã xong nằm ngay đầu danh sách (ô tìm lọc tiếp trong bộ lọc đang chọn).
    return Column(
      children: [
        ConnectCustomerScopeBar(controller: _customers),
        Expanded(child: _buildCustomersRows(items, myUserId)),
      ],
    );
  }

  Widget _buildCustomersRows(List<ConnectInboxItem> items, String myUserId) {
    final searching = _searchQuery.isNotEmpty;
    if (_customers.scopeLoading) return const Center(child: CircularProgressIndicator(color: AppColors.emerald));
    return RefreshIndicator(
      onRefresh: _customers.reload,
      color: AppColors.emerald,
      child: items.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                Padding(
                  key: const Key('chatCustomersEmpty'),
                  padding: const EdgeInsets.fromLTRB(32, 48, 32, 24),
                  child: Column(
                    children: [
                      searching
                          ? const Icon(LucideIcons.searchX, size: 30, color: WebPalette.neutral400)
                          : BrandSlotIcon.lucide(MobileIconSlots.connectInbox, LucideIcons.headset, size: 30, color: WebPalette.neutral400),
                      const SizedBox(height: 10),
                      Text(
                        searching ? 'connect.chat.list_no_match'.tr() : connectInboxScopeEmpty(_customers.scope),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: WebPalette.neutral500, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            )
          : ListView.builder(
              key: const Key('chatCustomersList'),
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                final id = item.conversation.id;
                // Như dòng chat nội bộ: vuốt trái lộ nút Xóa, nhấn giữ mở menu.
                return SwipeableConversationRow(
                  conversationId: id,
                  isOpen: _swipedConversationId == id,
                  onOpenChanged: () => setState(() => _swipedConversationId = id),
                  onDeleteTap: () => _deleteCustomerConversation(item),
                  onLongPress: () => _customerActions(item),
                  child: ConnectChatListRow(
                    item: item,
                    selfId: myUserId,
                    showCase: _customers.scope == ConnectInboxScope.all,
                    repository: _customers.chat,
                    timeText: item.conversation.lastMessageAt == null ? null : _formatTime(item.conversation.lastMessageAt!.toIso8601String()),
                    onTap: () {
                      if (_swipedConversationId != null) {
                        setState(() => _swipedConversationId = null);
                        return;
                      }
                      _openCustomer(item);
                    },
                  ),
                );
              },
            ),
    );
  }

  Widget _buildAssistantChatCard() {
    return InkWell(
      onTap: () {
        Navigator.push(context, MaterialPageRoute(builder: (_) => const AssistantChatScreen()));
      },
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: WebPalette.neutral100Xeef2ff.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: WebPalette.info200Xc7d2fe, width: 1.2),
        ),
        child: Row(
          children: [
            // Ảnh do công ty tải lên (web Giao diện → Trợ lý AI); chưa có thì icon chung.
            AssistantIdentityBuilder(
              builder: (context, assistant) => assistant.avatarUrl != null
                  ? const AssistantAvatar(size: 44)
                  : Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [WebPalette.info400X6366f1, WebPalette.info500X4f46e5],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: BrandSlotIcon.lucide(MobileIconSlots.moduleAssistant, LucideIcons.sparkles, color: Colors.white, size: 22),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: AssistantIdentityBuilder(
                          builder: (context, assistant) => Text(
                            assistant.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: WebPalette.neutral900),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: WebPalette.info100Xe0e7ff,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'AI',
                          style: TextStyle(fontSize: 10, color: WebPalette.info500X4338ca, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Hỏi đáp nhanh về công việc, nhân sự, quy trình...',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: WebPalette.info700X3730a3.withValues(alpha: 0.8)),
                  ),
                ],
              ),
            ),
            const Icon(LucideIcons.chevronRight, color: WebPalette.info300X818cf8, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildCompanyChannelCard(ChatConversation companyConv) {
    final companyTitle = (companyConv.title ?? '').trim().isNotEmpty ? companyConv.title!.trim() : 'Tất cả nội bộ';
    // Nhóm chung: là nhóm có danh sách thành viên (thêm/xoá/duyệt trong thông tin nhóm), không còn "toàn bộ nhân sự".
    final isGroup = companyConv.companyWide;
    return InkWell(
      onTap: () => _openConversation(
        companyConv,
        companyTitle,
        subtitle: isGroup ? '${ChatConversation.companyGroupLabel} · ${companyConv.memberCount} thành viên' : 'Kênh chat toàn thể công ty',
      ),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.amber.shade50.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.amber.shade300, width: 1.2),
        ),
        child: Row(
          children: [
            if (companyConv.avatarVersion != null)
              ChatConversationAvatar(conversation: companyConv, displayName: companyTitle, size: 44)
            else
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: Colors.amber.shade600, borderRadius: BorderRadius.circular(12)),
                child: BrandSlotIcon.lucide(MobileIconSlots.connectGroupCompany, LucideIcons.building2, color: Colors.white, size: 24),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          companyTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: WebPalette.neutral900),
                        ),
                      ),
                      const SizedBox(width: 6),
                      // Nhãn dài hơn ("Nhóm chung công ty"): co lại cùng tên khi màn hẹp hoặc chữ to, không tràn.
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: Colors.amber.shade100, borderRadius: BorderRadius.circular(6)),
                          child: Text(
                            isGroup ? ChatConversation.companyGroupLabel : 'Công ty',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10, color: Colors.amber.shade900, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _draftOf(companyConv) ??
                        companyConv.lastMessage?.excerpt ??
                        (isGroup ? '${companyConv.memberCount} thành viên' : 'Tin nhắn gửi đến toàn bộ nhân sự trong công ty'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: Colors.amber.shade900.withValues(alpha: 0.8)),
                  ),
                ],
              ),
            ),
            if (companyConv.unreadCount > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: Colors.redAccent, borderRadius: BorderRadius.circular(12)),
                child: Text(
                  '${companyConv.unreadCount}',
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildConversationRow(ChatConversation conv, String myUserId, ChatProvider chatProvider) {
    // Determine title
    String title = conv.title ?? '';
    String? peerUserId = conv.peerUserId;
    if (conv.kind == 'direct' && (peerUserId == null || peerUserId.isEmpty)) {
      peerUserId = conv.memberIds.firstWhere((id) => id.toLowerCase() != myUserId.toLowerCase(), orElse: () => '');
    }
    if (title.isEmpty && peerUserId != null && peerUserId.isNotEmpty) {
      final peer = chatProvider.personById(peerUserId);
      if (peer != null && peer.fullName.isNotEmpty && peer.fullName != 'Người dùng') {
        title = peer.fullName;
      } else {
        final resolved = UserResolver.resolveName(peerUserId, fallback: '');
        if (resolved.isNotEmpty && resolved != '—' && !UserResolver.isUuid(resolved)) {
          title = resolved;
        } else if (conv.lastMessage != null && conv.lastMessage!.senderId.toLowerCase() != myUserId.toLowerCase()) {
          final senderPerson = chatProvider.personById(conv.lastMessage!.senderId);
          if (senderPerson != null && senderPerson.fullName.isNotEmpty && senderPerson.fullName != 'Người dùng') {
            title = senderPerson.fullName;
          } else {
            final senderResolved = UserResolver.resolveName(conv.lastMessage!.senderId, fallback: '');
            if (senderResolved.isNotEmpty && senderResolved != '—' && !UserResolver.isUuid(senderResolved)) {
              title = senderResolved;
            }
          }
        }
        if (title.isEmpty) {
          if (peerUserId.contains('@')) {
            title = peerUserId.split('@').first;
          } else {
            title = 'Người dùng';
          }
        }
      }
    }
    if (title.isEmpty) title = conv.kind == 'group' ? 'Nhóm thảo luận' : 'Người dùng';

    final bool isDirect = conv.kind == 'direct';
    final rawName = title;
    final currentAlias = isDirect ? chatProvider.aliasOf(peerUserId) : null;
    if (currentAlias != null && currentAlias.isNotEmpty) {
      title = currentAlias;
    }
    final bool isOnline =
        isDirect && peerUserId != null && peerUserId.isNotEmpty && chatProvider.isUserOnline(peerUserId);
    final lastMsg = conv.lastMessage;
    final draftPreview = _draftOf(conv);
    final hasUnread = conv.markedUnread || conv.unreadCount > 0;
    final isPinned = conv.isPinned;
    final isMuted = conv.muted;

    Future<void> handleDeleteConversation() async {
      setState(() => _swipedConversationId = null);
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Xóa hội thoại phía mình?'),
          content: Text('Ẩn và xóa toàn bộ lịch sử "$title" phía bạn? Người khác vẫn xem được bình thường.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
              child: const Text('Xóa hội thoại'),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
      final ok = await chatProvider.deleteConversation(conv.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ok ? 'Đã xóa hội thoại "$title"' : 'Không thể xóa hội thoại'),
          backgroundColor: ok ? null : Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }

    Future<void> handleLongPress() async {
      if (_swipedConversationId != null) {
        setState(() => _swipedConversationId = null);
      }
      final action = await showMessengerConversationMenu(
        context: context,
        title: title,
        isUnread: hasUnread,
        isPinned: isPinned,
        isMuted: isMuted,
        canSetAlias: isDirect && peerUserId != null && peerUserId.isNotEmpty,
        hasAlias: (currentAlias ?? '').isNotEmpty,
        canRenameGroup: conv.kind == 'group',
        canAddToGroup: isDirect && peerUserId != null && peerUserId.isNotEmpty,
        muteNote: isMuted ? chatMuteNote(conv.mutedUntil) : null,
      );
      if (!mounted || action == null) return;
      switch (action) {
        case ConversationMenuAction.viewDetail:
          break; // chỉ có ở chat công việc
        case ConversationMenuAction.toggleRead:
          if (hasUnread) {
            if (conv.unreadCount > 0 && conv.lastMessage != null) {
              await ChatService().markRead(conv.id, conv.lastMessage!.id);
            }
            await chatProvider.updateConversationPrefs(conv.id, markedUnread: false);
          } else {
            await chatProvider.updateConversationPrefs(conv.id, markedUnread: true);
          }
          break;
        case ConversationMenuAction.togglePin:
          final ok = await chatProvider.updateConversationPrefs(conv.id, pinned: !isPinned);
          if (mounted && !ok) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Không thể cập nhật ghim hội thoại'), behavior: SnackBarBehavior.floating),
            );
          }
          break;
        case ConversationMenuAction.toggleMute:
          if (isMuted) {
            final ok = await chatProvider.setMuted(conv.id, false);
            if (mounted && !ok) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Không thể bật thông báo'), behavior: SnackBarBehavior.floating),
              );
            }
          } else {
            final pick = await showMuteDurationSheet(context);
            if (!mounted || !pick.selected) return;
            final ok = await chatProvider.setMuted(conv.id, true, mutedUntil: pick.mutedUntil);
            if (mounted && !ok) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Không thể tắt thông báo'), behavior: SnackBarBehavior.floating),
              );
            }
          }
          break;
        case ConversationMenuAction.setAlias:
          final aliasTarget = peerUserId;
          if (aliasTarget == null || aliasTarget.isEmpty) break;
          final res = await showChatAliasDialog(context, personName: rawName, currentAlias: currentAlias);
          if (!mounted || !res.saved) return;
          final ok = await chatProvider.setAlias(aliasTarget, res.alias);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  ok
                      ? (res.alias == null ? 'Đã xoá tên gợi nhớ' : 'Đã lưu tên gợi nhớ "${res.alias}"')
                      : 'Không thể lưu tên gợi nhớ',
                ),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
          break;
        case ConversationMenuAction.renameGroup:
          final newTitle = await showChatGroupRenameDialog(context, currentTitle: rawName);
          if (!mounted || newTitle == null || newTitle.isEmpty || newTitle == rawName) return;
          final renamed = await ChatService().renameGroup(conv.id, newTitle);
          if (!mounted) return;
          if (renamed) unawaited(chatProvider.loadConversations(silent: true));
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(renamed ? 'Đã đổi tên nhóm thành "$newTitle"' : 'Không thể đổi tên nhóm'),
              backgroundColor: renamed ? null : Colors.redAccent,
              behavior: SnackBarBehavior.floating,
            ),
          );
          break;
        case ConversationMenuAction.addToGroup:
          final peerUserIdValue = peerUserId;
          if (peerUserIdValue == null || peerUserIdValue.isEmpty) break;
          final peerId = peerUserIdValue.toLowerCase();
          final groups = chatProvider.conversations
              .where((c) => c.kind == 'group' && !c.memberIds.any((id) => id.toLowerCase() == peerId))
              .toList();
          await showChatAddToGroupSheet(
            context,
            personName: title,
            groups: groups,
            onPick: (group) async {
              final ok = await ChatService().addGroupMembers(group.id, [peerUserIdValue]);
              if (!ok) return 'Không thêm được vào nhóm.';
              unawaited(chatProvider.loadConversations(silent: true));
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Đã thêm $title vào nhóm ${group.title ?? ''}'.trim()),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
              return null;
            },
            onCreateNew: () {
              if (mounted) _openCreateGroup(chatProvider.people, initialMemberIds: [peerUserIdValue]);
            },
          );
          break;
        case ConversationMenuAction.hide:
          final ok = await chatProvider.updateConversationPrefs(conv.id, hidden: true);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(ok ? 'Đã ẩn hội thoại "$title"' : 'Không thể ẩn hội thoại'),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
          break;
        case ConversationMenuAction.delete:
          await handleDeleteConversation();
          break;
      }
    }

    return SwipeableConversationRow(
      conversationId: conv.id,
      isOpen: _swipedConversationId == conv.id,
      onOpenChanged: () => setState(() => _swipedConversationId = conv.id),
      onDeleteTap: handleDeleteConversation,
      onLongPress: handleLongPress,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: isPinned ? AppColors.emerald.withValues(alpha: 0.35) : WebPalette.neutral100),
        ),
        child: ListTile(
          onTap: () {
            if (_swipedConversationId != null) {
              setState(() => _swipedConversationId = null);
              return;
            }
            if (conv.markedUnread) {
              chatProvider.updateConversationPrefs(conv.id, markedUnread: false);
            }
            _openConversation(conv, title);
          },
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          leading: ChatConversationAvatar(conversation: conv, displayName: title, size: 40, isOnline: isOnline),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: hasUnread ? FontWeight.w800 : FontWeight.w600,
                    color: WebPalette.neutral900,
                  ),
                ),
              ),
              if (isPinned)
                Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: BrandSlotIcon.lucide(MobileIconSlots.chatConversationPin, LucideIcons.pin, size: 13.5, color: AppColors.emerald),
                ),
              if (isMuted)
                Padding(
                  padding: EdgeInsets.only(left: 4),
                  child: BrandSlotIcon.lucide(MobileIconSlots.chatConversationMute, LucideIcons.bellOff, size: 13.5, color: WebPalette.neutral400),
                ),
            ],
          ),
          subtitle: Text(
            () {
              if (draftPreview != null) return draftPreview;
              if (lastMsg == null) return isOnline ? 'Đang trực tuyến' : 'Bắt đầu cuộc trò chuyện';
              if (lastMsg.isDeleted) return 'Tin nhắn đã được thu hồi';
              if (lastMsg.kind == 'system' && lastMsg.systemEvent != null) {
                final actor = lastMsg.senderId.toLowerCase() == myUserId.toLowerCase()
                    ? 'Bạn'
                    : (chatProvider.personById(lastMsg.senderId)?.fullName ??
                          UserResolver.resolveName(lastMsg.senderId, fallback: 'Thành viên'));
                final formatted = formatChatSystemEvent(
                  lastMsg.systemEvent,
                  actor,
                  (uid) => uid.toLowerCase() == myUserId.toLowerCase()
                      ? 'Bạn'
                      : (chatProvider.personById(uid)?.fullName ??
                            UserResolver.resolveName(uid, fallback: 'Thành viên')),
                );
                if (formatted != null) return formatted;
              }
              final callPreview = ChatCallHooks.previewText?.call(lastMsg, conv, myUserId);
              if (callPreview != null && callPreview.isNotEmpty) return callPreview;
              if (lastMsg.excerpt.isNotEmpty) return lastMsg.excerpt;
              if (lastMsg.attachmentCount > 0) {
                return lastMsg.hasImage
                    ? (lastMsg.attachmentCount > 1 ? '${lastMsg.attachmentCount} ảnh' : 'Ảnh')
                    : '${lastMsg.attachmentCount} tệp đính kèm';
              }
              return isOnline ? 'Đang trực tuyến' : 'Bắt đầu cuộc trò chuyện';
            }(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontStyle: lastMsg?.isDeleted == true ? FontStyle.italic : FontStyle.normal,
              color: draftPreview != null
                  ? WebPalette.neutral500
                  : (lastMsg == null && isOnline)
                  ? WebPalette.success500X10b981
                  : (hasUnread ? WebPalette.neutral900 : WebPalette.neutral500),
              fontWeight: draftPreview == null && ((lastMsg == null && isOnline) || hasUnread)
                  ? FontWeight.w600
                  : FontWeight.normal,
            ),
          ),
          trailing: draftPreview != null
              ? Text(
                  'chat.draft.unsent'.tr(),
                  style: const TextStyle(fontSize: 11, color: AppColors.rose, fontWeight: FontWeight.w600),
                )
              : hasUnread
              ? Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(color: Colors.redAccent, borderRadius: BorderRadius.circular(10)),
                  child: Text(
                    '${conv.unreadCount > 0 ? conv.unreadCount : 1}',
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                )
              : (conv.lastMessageAt != null
                    ? Text(
                        _formatTime(conv.lastMessageAt!),
                        style: const TextStyle(fontSize: 11, color: WebPalette.neutral400),
                      )
                    : null),
        ),
      ),
    );
  }

  Widget _buildPersonRow(ChatPerson person, ChatProvider chatProvider) {
    final isOnline = chatProvider.isUserOnline(person.id);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: WebPalette.neutral100),
      ),
      child: ListTile(
        onTap: () => _startDirectChat(person),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        leading: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [WebPalette.primary500, WebPalette.primary600Xe8b400],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: UserAvatar(
                userId: person.id,
                name: person.fullName,
                size: 38,
                background: Colors.transparent,
                foreground: Color(0xFF18181B),
                fontSize: 13.5,
              ),
            ),
            if (isOnline)
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: WebPalette.success500X10b981,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                ),
              ),
          ],
        ),
        title: Text(
          ChatNames.name(person.id, personName: person.fullName),
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: WebPalette.neutral900),
        ),
        subtitle: Row(
          children: [
            if (isOnline) ...[
              Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.only(right: 5),
                decoration: const BoxDecoration(color: WebPalette.success500X10b981, shape: BoxShape.circle),
              ),
              const Text(
                'Đang trực tuyến • ',
                style: TextStyle(fontSize: 11.5, color: WebPalette.success500X10b981, fontWeight: FontWeight.w600),
              ),
            ],
            Expanded(
              child: Text(
                person.email,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, color: WebPalette.neutral500),
              ),
            ),
          ],
        ),
        trailing: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(color: WebPalette.neutral100, borderRadius: BorderRadius.circular(8)),
          child: BrandSlotIcon.lucide(MobileIconSlots.chatListStartDirect, LucideIcons.messageCircle, size: 16, color: WebPalette.neutral500),
        ),
      ),
    );
  }

  String _formatTime(String raw) {
    try {
      final parsed = DateTime.parse(raw);
      final dt = (parsed.isUtc || raw.endsWith('Z')) ? parsed.toLocal() : parsed;
      final now = DateTime.now();
      if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
        return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      }
      return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}';
    } catch (_) {
      return '';
    }
  }
}
