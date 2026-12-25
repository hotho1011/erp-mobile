import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../../chat/presentation/widgets/components/chat_info_kit.dart';
import '../../call/connect_goi_hop_api.dart';
import '../../call/connect_staff_goi_hop.dart';
import '../../domain/connect_models.dart';
import '../../data/api/connect_http.dart';
import '../../domain/connect_repositories.dart';
import '../chat/connect_conversation_info_parts.dart';
import '../chat/connect_conversation_menu.dart';
import '../chat/connect_group_avatar.dart';
import '../chat/connect_group_info_screen.dart';
import '../chat/connect_shared_media.dart';
import '../connect_style.dart';
import '../crm/connect_erp_profile_section.dart';
import '../work/connect_work_ticket_section.dart';
import 'connect_inbox_view.dart' show connectStatusLabel;
import 'connect_moderation.dart';
import 'connect_staff_actions.dart';
import 'connect_staff_widgets.dart';
import 'package:power_quality_analysis/core/theme/web_theme/web_palette.g.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/brand_slot_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/mobile_icon_slots.dart';
import '../../data/api/connect_w3_api.dart';
import '../w3/connect_staff_w3.dart';

/// Mở màn "Thông tin khách" (CHỈ nhân viên) toàn màn hình như "Thông tin hội thoại" của chat nội bộ. [chat] (kênh khách phía nhân viên)
/// có thì thêm mục Ảnh/Video, Tệp, Liên kết và (nhóm) Thành viên nhóm.
Future<void> showConnectInboxDetailSheet(
  BuildContext context, {
  required ConnectInboxItem item,
  required ConnectInboxRepository inbox,
  required bool canManage,
  VoidCallback? onChanged,
  ConnectCustomerDirectoryRepository? directory,
  Future<void> Function(String conversationId)? onOpenConversation,
  ConnectChatRepository? chat,
  String? selfId,
  VoidCallback? onHidden,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => ConnectInboxDetail(
        item: item,
        inbox: inbox,
        canManage: canManage,
        onChanged: onChanged,
        directory: directory,
        onOpenConversation: onOpenConversation,
        chat: chat,
        selfId: selfId,
        onHidden: onHidden,
      ),
    ),
  );
}

/// Che số điện thoại như web (`0901 ••• 567`); số quá ngắn thì giữ nguyên.
String maskConnectPhone(String phone) {
  final local = phone.replaceFirst(RegExp(r'^\+?84'), '0').replaceAll(RegExp(r'\D'), '');
  if (local.length < 7) return phone;
  return '${local.substring(0, 4)} ••• ${local.substring(local.length - 3)}';
}

/// Màn thông tin hội thoại khách cho NHÂN VIÊN, dựng bằng khối giao diện của "Thông tin hội thoại" chat nội bộ (`chat_info_kit.dart`):
/// phần đầu (ảnh, tên, kênh liên lạc) + nút nhanh (Giao trao đổi, Chuyển phụ trách, Tạo nhóm, Cấp lại link vào / Gửi lại link — bộ dùng chung
/// `connect_staff_actions.dart`), mục "Thông tin khách" (có "Cùng xem": thêm/bớt đồng nghiệp, thu hồi lượt giao)
/// (điện thoại che/hiện/sao chép, liên lạc, trạng thái, phụ trách, chia sẻ, nhãn), "Ghi chú nội bộ", nhóm (thành viên, khách trong nhóm),
/// Ảnh/Video, Tệp, Liên kết và "Chặn khách" ở cuối. Ghi chú nội bộ CHỈ có ở màn này (không bao giờ nằm trong DTO tin nhắn của khách).
class ConnectInboxDetail extends StatefulWidget {
  const ConnectInboxDetail({
    super.key,
    required this.item,
    required this.inbox,
    required this.canManage,
    this.onChanged,
    this.directory,
    this.onOpenConversation,
    this.chat,
    this.selfId,
    this.onHidden,
    this.w3Api,
  });

  /// API phần W3 phía nhân viên (lưu vết người mời, duyệt đồng nghiệp); mặc định phiên ERP.
  final ConnectStaffW3Api? w3Api;
  final ConnectCustomerDirectoryRepository? directory;

  /// Đã ẩn / xoá hội thoại phía mình: màn thông tin đóng, người gọi đóng tiếp khung chat (như chat nội bộ).
  final VoidCallback? onHidden;
  final Future<void> Function(String conversationId)? onOpenConversation;
  final ConnectInboxItem item;
  final ConnectInboxRepository inbox;
  final bool canManage;
  final VoidCallback? onChanged;

  /// Kênh khách phía nhân viên: mục chia sẻ và màn thành viên nhóm. Bỏ trống thì ẩn hai mục đó.
  final ConnectChatRepository? chat;
  final String? selfId;

  @override
  State<ConnectInboxDetail> createState() => _ConnectInboxDetailState();
}

class _ConnectInboxDetailState extends State<ConnectInboxDetail> {
  late final ConnectStaffW3Api _w3 = widget.w3Api ?? ConnectStaffW3Api.standard();
  late ConnectInboxItem _item = widget.item;
  List<ConnectStaffMember> _staff = const [];
  List<String> _labels = const [];
  List<ConnectInternalNote> _notes = const [];
  final _noteCtl = TextEditingController();
  bool _busy = false;
  String? _error;
  bool _showPhone = false;
  late ConnectShareLevel? _shareLevel = widget.item.customer?.shareLevel;
  late bool _blocked = widget.item.customer?.blocked ?? false;

  /// Phạm vi xem khách 1-1 (`GET customers/:id/access`): ai cùng xem, các lượt giao, có được đổi không. Null khi chưa tải/không có API.
  ConnectCustomerAccess? _access;

  String get _id => _item.conversation.id;

  /// Khách 1-1 (nhóm khách không có phụ trách/cùng xem theo khách).
  ConnectCustomerInfo? get _directCustomer => _item.conversation.isGroup ? null : _item.customer;

  /// Được đổi phụ trách / giao / bớt người: theo máy chủ (access) nếu đã tải, không thì theo dòng danh sách.
  bool get _canShare => _access?.canShare ?? _item.customer?.canShare ?? false;

  @override
  void initState() {
    super.initState();
    _load();
    _loadAccess();
    widget.directory?.refreshCaps().then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _loadAccess() async {
    final customer = _directCustomer;
    final dir = widget.directory;
    if (customer == null || dir == null) return;
    try {
      final a = await dir.access(customer.id);
      if (mounted) setState(() => _access = a);
    } catch (_) {
      // Máy chủ cũ chưa có route: giữ mục "Cùng xem" ẩn, các nút vẫn theo dòng danh sách.
    }
  }

  ConnectStaffActionRunner get _runner => ConnectStaffActionRunner(
    item: _item,
    inbox: widget.inbox,
    directory: widget.directory,
    onOpenConversation: _openConversation,
    colleagueIds: {for (final c in _access?.colleagues ?? const <ConnectColleague>[]) c.userId},
    selfId: widget.selfId,
  );

  /// Mở hội thoại khác (nhóm vừa tạo): đóng màn thông tin rồi mở.
  Future<void> _openConversation(String id) async {
    final open = widget.onOpenConversation;
    if (open == null) return;
    if (mounted) Navigator.of(context).pop();
    await open(id);
  }

  /// Chạy một thao tác dùng chung; có đổi thì tải lại phụ trách/cùng xem và báo danh sách.
  Future<void> _runAction(ConnectStaffAction a) async {
    final changed = await _runner.run(context, a);
    if (!changed || !mounted) return;
    widget.onChanged?.call();
    if (a == ConnectStaffAction.assign) await _refreshItem();
    await _loadAccess();
  }

  /// Tải lại hội thoại (người phụ trách mới) sau khi đổi phụ trách.
  Future<void> _refreshItem() async {
    try {
      final fresh = await widget.inbox.conversation(_id);
      if (mounted) setState(() => _item = fresh);
    } catch (_) {}
  }

  @override
  void dispose() {
    _noteCtl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([widget.inbox.listAssignableStaff(), widget.inbox.listLabels(), widget.inbox.listNotes(_id)]);
      if (!mounted) return;
      setState(() {
        _staff = r[0] as List<ConnectStaffMember>;
        _labels = r[1] as List<String>;
        _notes = r[2] as List<ConnectInternalNote>;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'connect.inbox.error'.tr());
    }
  }

  Future<void> _run(Future<void> Function() action, ConnectInboxItem Function() next) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await action();
      if (!mounted) return;
      setState(() => _item = next());
      widget.onChanged?.call();
    } catch (_) {
      if (mounted) setState(() => _error = 'connect.inbox.error'.tr());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Tắt thông báo / ghim / tên gợi nhớ / ẩn / xoá (cùng thao tác với menu nhấn giữ): thành công thì tải lại hội thoại và báo danh sách.
  Future<void> _pref(Future<bool> Function(ConnectConversationActions a, ConnectConversation c) action, {bool close = false}) async {
    final chat = widget.chat;
    if (chat == null || _busy) return;
    setState(() => _busy = true);
    final changed = await action(ConnectConversationActions(chat), _item.conversation);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!changed) return;
    widget.onChanged?.call();
    if (close) {
      Navigator.of(context).pop();
      widget.onHidden?.call();
      return;
    }
    await _refreshItem();
  }

  void _snack(String text) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));

  /// Nút nhanh CHỈ nhân viên (cùng bộ thao tác với đầu khung chat và menu nhấn giữ): giao trao đổi, mời đồng nghiệp, chuyển phụ trách,
  /// tạo nhóm, cấp lại link vào / gửi lại link. Ẩn khi thiếu quyền / backend chưa hỗ trợ.
  List<Widget> _quickActions() {
    final dir = widget.directory;
    if (dir == null) return const [];
    final actions = connectStaffActionsFor(_item, dir.caps, canManage: widget.canManage, selfId: widget.selfId, canShare: _canShare, blocked: _blocked);
    const keys = {
      ConnectStaffAction.share: Key('actShare'),
      ConnectStaffAction.assign: Key('actTransfer'),
      ConnectStaffAction.createGroup: Key('actCreateGroup'),
      ConnectStaffAction.reentry: Key('reentryLink'),
      ConnectStaffAction.resend: Key('resendLink'),
    };
    return [
      for (final a in actions)
        if (keys[a] != null) ChatInfoQuickAction(key: keys[a], icon: connectStaffActionIcon(a), slot: connectStaffActionSlot(a), label: connectStaffActionLabel(a), onTap: () => _runAction(a)),
    ];
  }

  /// Bớt một đồng nghiệp cùng xem / thu hồi một lượt giao.
  Future<void> _removeAccess(Future<void> Function() call) async {
    try {
      await call();
      widget.onChanged?.call();
      if (mounted) setState(() => _error = null);
      await _loadAccess();
    } catch (e) {
      if (mounted) setState(() => _error = connectActionError(e));
    }
  }

  Future<void> _privateMessage(ConnectParticipant p) async {
    try {
      final id = await widget.directory!.messagePrivately(p.id);
      if (!mounted) return;
      Navigator.of(context).pop();
      await widget.onOpenConversation?.call(id);
    } catch (_) {
      if (mounted) setState(() => _error = 'connect.inbox.error'.tr());
    }
  }

  Future<void> _addNote() async {
    final text = _noteCtl.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final n = await widget.inbox.addNote(_id, text);
      if (!mounted) return;
      _noteCtl.clear();
      setState(() => _notes = [..._notes, n]);
    } catch (_) {
      if (mounted) setState(() => _error = 'connect.inbox.error'.tr());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setShareLevel(ConnectCustomerInfo customer, ConnectShareLevel level) async {
    final before = _shareLevel;
    setState(() { _shareLevel = level; _error = null; });
    try {
      await widget.directory!.setShareLevel(customer.id, level);
      widget.onChanged?.call();
    } catch (_) {
      if (mounted) setState(() { _shareLevel = before; _error = 'connect.inbox.error'.tr(); });
    }
  }

  /// Khoá / mở khoá tài khoản khách (kiểm duyệt): cả hai bắt nhập lý do; khoá thì máy chủ thu hồi mọi phiên của khách ở doanh nghiệp.
  Future<void> _toggleBlock(ConnectCustomerInfo customer) async {
    final block = !_blocked;
    final reason = await showConnectReasonDialog(
      context,
      title: block ? 'connect.inbox.moderate.lock'.tr() : 'connect.inbox.moderate.unlock'.tr(),
      confirm: block ? 'connect.inbox.moderate.lock_btn'.tr() : 'connect.inbox.moderate.unlock'.tr(),
      danger: block,
      icon: block ? BrandSlotIcon.lucide(MobileIconSlots.connectProfileBlock, LucideIcons.ban, size: 26, color: WebPalette.danger500) : null,
    );
    if (reason == null || !mounted) return;
    try {
      await widget.directory!.setCustomerBlocked(customer.id, block, reason: reason);
      if (!mounted) return;
      setState(() { _blocked = block; _error = null; });
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) setState(() => _error = e is ConnectApiException && (e.message ?? '').isNotEmpty ? e.message : 'connect.inbox.error'.tr());
    }
  }

  Future<void> _openAccessLog(ConnectCustomerInfo customer) => Navigator.of(context).push<void>(
    MaterialPageRoute(builder: (_) => ConnectAccessLogScreen(directory: widget.directory!, customerId: customer.id, customerName: customer.displayName)),
  );

  Future<void> _openGroupMembers() async {
    final chat = widget.chat;
    if (chat == null) return;
    final left = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ConnectGroupInfoScreen(repository: chat, conversationId: _id, selfId: widget.selfId ?? '')),
    );
    widget.onChanged?.call();
    if (left == true && mounted) Navigator.of(context).pop();
  }

  /// Dòng phụ dưới tên: kênh khách đang dùng (như web), hoặc số thành viên của nhóm.
  String _subtitle(ConnectCustomerInfo? customer) {
    final c = _item.conversation;
    if (customer == null) return 'connect.inbox.info.group_sub'.tr(args: {'n': c.participants.length});
    if (_blocked) return 'connect.inbox.info.via_blocked'.tr();
    if (customer.pending) return 'connect.inbox.info.via_pending'.tr();
    if (customer.reach.app) return 'connect.inbox.info.via_app'.tr();
    if (customer.reach.browser) return 'connect.inbox.info.via_browser'.tr();
    return 'connect.inbox.info.via_none'.tr();
  }

  @override
  Widget build(BuildContext context) {
    final customer = _item.customer;
    final c = _item.conversation;
    final enabled = widget.canManage && !_busy;
    final dir = widget.directory;
    final chat = widget.chat;
    final actions = [
      if (chat != null)
        ...connectPrefsQuickActions(
          c,
          onMute: _busy ? null : () => _pref((a, x) => a.toggleMute(context, x)),
          onPin: _busy ? null : () => _pref((a, x) => a.togglePin(context, x)),
        ),
      ..._quickActions(),
    ];
    final muteNote = chat == null ? null : connectMuteNote(c);
    final canAlias = chat != null && !c.isGroup;
    final groupCustomers = c.isGroup && (dir?.caps.message ?? false) ? c.participants.where((p) => !p.isStaff).toList() : const <ConnectParticipant>[];
    return ChatInfoScaffold(
      title: 'connect.inbox.info.title'.tr(),
      children: [
        ChatInfoHero(
          avatar: ConnectConversationAvatar(name: c.displayTitle, conversationId: c.id, group: c.isGroup, avatarVersion: c.avatarVersion, repository: chat, size: 84),
          title: c.displayTitle,
          titleTextKey: const Key('detailTitle'),
          titleEditable: canAlias,
          titleEditSlot: MobileIconSlots.connectConversationAlias,
          onTitleTap: canAlias && !_busy ? () => _pref((a, x) async => (await a.editAlias(context, x, personName: customer?.displayName ?? x.title)).saved) : null,
          subtitle: c.hasAlias && customer != null ? '${customer.displayName} · ${_subtitle(customer)}' : _subtitle(customer),
        ),
        if (actions.isNotEmpty) ...[const SizedBox(height: 18), ChatInfoQuickActions(children: actions)],
        ?muteNote,
        const SizedBox(height: 22),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(_error!, key: const Key('detailError'), style: const TextStyle(color: ConnectStyle.danger, fontSize: 13)),
          ),

        // Thông tin khách (1-1) / hội thoại (nhóm): liên lạc, trạng thái, phụ trách, chia sẻ, nhãn.
        ChatInfoCollapsible(
          toggleKey: const Key('infoCustomer-toggle'),
          title: customer != null ? 'connect.inbox.info.title'.tr() : 'connect.inbox.detail'.tr(),
          children: [
            if (customer != null) ...[
              ChatInfoField(label: 'connect.inbox.customer.phone'.tr(), child: _phone(customer)),
              ChatInfoField(label: 'connect.inbox.info.reach'.tr(), child: ConnectReachRow(reach: customer.reach, pending: customer.pending)),
              if (customer.groupTitles.isNotEmpty) ChatInfoField(label: 'connect.inbox.customer.groups'.tr(), child: Text(customer.groupTitles.join(', '))),
            ] else
              ChatInfoField(label: 'connect.inbox.members'.tr(), child: Text(c.participants.map((p) => p.displayName).join(', '))),
            ChatInfoField(
              label: 'connect.inbox.status.title'.tr(),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final s in ConnectInboxStatus.values)
                    ChoiceChip(
                      key: Key('status_${s.name}'),
                      label: Text(connectStatusLabel(s)),
                      selected: _item.status == s,
                      selectedColor: WebPalette.info100Xdbeafe,
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      onSelected: enabled && _item.status != s ? (_) => _run(() => widget.inbox.setStatus(_id, s), () => _item.copyWith(status: s)) : null,
                    ),
                ],
              ),
            ),
            // Người phụ trách: người quản lý hộp thư hoặc người được chia sẻ khách này đổi được (như web).
            ChatInfoField(label: 'connect.inbox.info.owner'.tr(), child: _assignee((_canShare || (widget.canManage && (_item.assigneeId ?? '').isEmpty) || (widget.canManage && _directCustomer == null)) && !_busy)),
            if (_directCustomer != null && _access != null) ChatInfoField(label: 'connect.actions.watchers'.tr(), child: _watchers(_directCustomer!, _access!)),
            if (customer != null) ChatInfoField(label: 'connect.inbox.info.share'.tr(), child: _share(customer)),
            if (_labels.isNotEmpty)
              ChatInfoField(
                label: 'connect.inbox.labels'.tr(),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final l in _labels)
                      FilterChip(
                        label: Text(l),
                        selected: _item.labels.contains(l),
                        selectedColor: WebPalette.info100Xdbeafe,
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                        onSelected: enabled
                            ? (on) {
                                final next = [..._item.labels.where((x) => x != l), if (on) l];
                                _run(() => widget.inbox.setLabels(_id, next), () => _item.copyWith(labels: next));
                              }
                            : null,
                      ),
                  ],
                ),
              ),
            // Phần W3 "Ai mời ai": người mời khách này, khách đã mời ai, đồng nghiệp của khách chờ duyệt (tự ẩn khi không có gì).
            if (customer != null)
              ConnectStaffInviteTrace(api: _w3, customerId: customer.id, onChanged: widget.onChanged, frame: (c) => ChatInfoField(label: 'Người mời', child: c)),
          ],
        ),
        const SizedBox(height: 14),

        // Hồ sơ ERP (mẫu màn 7): khách hàng CRM đã gắn, công nợ, đơn mở, Bảng đơn hàng, quyền khách; chưa gắn thì "Gắn khách hàng CRM".
        if (_directCustomer != null)
          ErpProfileSection(customerId: _directCustomer!.id, conversationId: _id, onOpenConversation: widget.onOpenConversation, onChanged: widget.onChanged),
        // Hồ sơ ERP: bản ghi tạo từ chat này + nút "Tạo ticket từ chat" (mẫu màn 7); tự ẩn khi không có quyền.
        ConnectWorkTicketSection(conversationId: c.id, onOpenConversation: widget.onOpenConversation),

        // Ghi chú nội bộ: chỉ nhân viên thấy.
        ChatInfoCollapsible(
          toggleKey: const Key('infoNotes-toggle'),
          title: 'connect.inbox.notes'.tr(),
          children: [
            for (final n in _notes)
              ChatInfoTile(slot: MobileIconSlots.connectProfileNotes, icon: LucideIcons.stickyNote, title: n.body, subtitle: n.authorName, showChevron: false),
            if (widget.canManage)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('noteField'),
                        controller: _noteCtl,
                        minLines: 1,
                        maxLines: 4,
                        decoration: InputDecoration(
                          hintText: 'connect.inbox.note_hint'.tr(),
                          hintMaxLines: 1,
                          hintStyle: const TextStyle(fontSize: 13.5, color: WebPalette.neutral400),
                          filled: true,
                          fillColor: WebPalette.neutral100,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      key: const Key('noteAdd'),
                      tooltip: 'connect.inbox.note_add'.tr(),
                      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                      onPressed: _busy ? null : _addNote,
                      icon: BrandSlotIcon.lucide(MobileIconSlots.connectProfileNoteAdd, LucideIcons.send, size: 20, color: WebPalette.info500),
                    ),
                  ],
                ),
              ),
          ],
        ),

        // Lịch sử gọi (mẫu màn 13 "Lịch sử gọi được lưu vào hồ sơ khách hàng ERP"): 1-1 theo khách (mọi hội thoại), nhóm theo hội thoại.
        if (ConnectGoiHop.staff() != null) ...[
          const SizedBox(height: 14),
          ChatInfoCollapsible(
            toggleKey: const Key('infoCalls-toggle'),
            title: 'Lịch sử gọi',
            children: [ConnectCallHistorySection(customerId: c.isGroup ? null : customer?.id, conversationId: c.isGroup || customer == null ? _id : null)],
          ),
        ],

        // Nhóm: thành viên (màn thông tin nhóm) và khách trong nhóm (nhắn riêng).
        if (c.isGroup && widget.chat != null) ...[
          const SizedBox(height: 14),
          ChatInfoCard(
            children: [
              ChatInfoTile(
                key: const Key('infoGroupMembers'),
                slot: MobileIconSlots.connectGroupMembers,
                icon: LucideIcons.users,
                title: 'connect.inbox.info.group_members'.tr(),
                trailingText: '${c.participants.length}',
                onTap: _openGroupMembers,
              ),
            ],
          ),
        ],
        if (groupCustomers.isNotEmpty) ...[
          const SizedBox(height: 14),
          ChatInfoCollapsible(
            toggleKey: const Key('infoGroupCustomers-toggle'),
            title: 'connect.inbox.info.group_customers'.tr(),
            children: [
              for (final p in groupCustomers)
                ChatInfoTile(
                  key: Key('dm_${p.id}'),
                  leading: ConnectAvatar(name: p.displayName, size: 36),
                  title: p.displayName,
                  showChevron: false,
                  trailing: Tooltip(
                    message: 'connect.customers.dm'.tr(args: {'name': p.displayName}),
                    child: BrandSlotIcon.lucide(MobileIconSlots.connectMemberDm, LucideIcons.messageCirclePlus, size: 20, color: WebPalette.neutral500),
                  ),
                  onTap: () => _privateMessage(p),
                ),
            ],
          ),
        ],

        // Ảnh/Video, Tệp, Liên kết
        if (widget.chat != null) ...[
          const SizedBox(height: 14),
          ConnectSharedMediaCard(repository: widget.chat!, conversationId: _id, isGroup: c.isGroup, people: c.participants),
        ],

        // Thiết lập của riêng mình (như chat nội bộ): tên gợi nhớ (1-1), ẩn, xoá lịch sử, xoá hội thoại phía mình.
        if (chat != null) ...[
          const SizedBox(height: 18),
          ChatInfoSectionLabel('connect.chat.settings_section'.tr()),
          ChatInfoCard(
            children: [
              if (canAlias)
                ChatInfoTile(
                  key: const Key('infoAlias'),
                  slot: MobileIconSlots.connectConversationAlias,
                  icon: LucideIcons.idCard,
                  title: c.hasAlias ? 'connect.chat.alias_edit'.tr() : 'connect.chat.alias_set'.tr(),
                  onTap: _busy ? null : () => _pref((a, x) async => (await a.editAlias(context, x, personName: customer?.displayName ?? x.title)).saved),
                ),
              ...connectPrefsTiles(
                onHide: _busy ? null : () => _pref((a, x) => a.hide(context, x, confirm: true), close: true),
                onClear: _busy ? null : () => _pref((a, x) => a.clearHistory(context, x)),
                onDelete: _busy ? null : () => _pref((a, x) => a.delete(context, x), close: true),
              ),
            ],
          ),
        ],

        // Kiểm duyệt (1-1, quyền `connect.moderate`): nhật ký truy cập, khoá / mở khoá tài khoản khách (bắt nhập lý do).
        if (customer != null && dir != null && dir.caps.moderate) ...[
          const SizedBox(height: 18),
          ChatInfoCard(
            children: [
              ChatInfoTile(
                key: const Key('accessLog'),
                slot: MobileIconSlots.connectAccessLog,
                icon: LucideIcons.history,
                title: 'connect.inbox.moderate.access_log'.tr(),
                onTap: () => _openAccessLog(customer),
              ),
              ChatInfoTile(
                key: const Key('blockCustomer'),
                slot: _blocked ? MobileIconSlots.connectModerateUnlock : MobileIconSlots.connectModerateLock,
                icon: _blocked ? LucideIcons.lockOpen : LucideIcons.lock,
                title: _blocked ? 'connect.inbox.moderate.unlock'.tr() : 'connect.inbox.moderate.lock'.tr(),
                isDanger: !_blocked,
                showChevron: false,
                onTap: () => _toggleBlock(customer),
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// Điện thoại che sẵn; bấm mắt để hiện, hiện rồi thì sao chép được.
  Widget _phone(ConnectCustomerInfo customer) {
    final phone = customer.phone;
    if (phone == null || phone.isEmpty) return Text('connect.inbox.info.none'.tr(), style: const TextStyle(color: WebPalette.neutral500));
    const compact = BoxConstraints(minWidth: 36, minHeight: 36);
    return Row(
      children: [
        Flexible(child: Text(_showPhone ? phone : maskConnectPhone(phone), key: const Key('customerPhone'), maxLines: 1, overflow: TextOverflow.ellipsis)),
        if (!_showPhone)
          IconButton(
            key: const Key('phoneReveal'),
            tooltip: 'connect.inbox.info.phone_show'.tr(),
            constraints: compact,
            visualDensity: VisualDensity.compact,
            icon: BrandSlotIcon.lucide(MobileIconSlots.connectProfilePhoneShow, LucideIcons.eye, size: 17, color: WebPalette.neutral500),
            onPressed: () => setState(() => _showPhone = true),
          )
        else
          IconButton(
            key: const Key('phoneCopy'),
            tooltip: 'connect.inbox.info.phone_copy'.tr(),
            constraints: compact,
            visualDensity: VisualDensity.compact,
            icon: BrandSlotIcon.lucide(MobileIconSlots.connectProfilePhoneCopy, LucideIcons.copy, size: 17, color: WebPalette.neutral500),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: phone));
              if (mounted) _snack('connect.inbox.info.copied'.tr());
            },
          ),
      ],
    );
  }

  /// "Cùng xem": đồng nghiệp cùng xem và trả lời khách (khách chỉ thấy người đã nhắn) + các lượt giao trao đổi. Người được chia sẻ khách
  /// bớt được bất kỳ ai và thêm người; mỗi người tự rời được (bớt chính mình).
  Widget _watchers(ConnectCustomerInfo customer, ConnectCustomerAccess access) {
    final ownerId = _item.assigneeId ?? access.ownerUserId;
    final self = widget.selfId ?? '';
    final colleagues = [for (final c in access.colleagues) if (c.userId != ownerId) c];
    final canAdd = _canShare;
    Widget chip({required Key key, required String label, String? tooltip, VoidCallback? onDeleted}) => Chip(
      key: key,
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      labelStyle: const TextStyle(fontSize: 13, color: WebPalette.neutral900),
      backgroundColor: WebPalette.neutral100,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      deleteIcon: onDeleted == null ? null : const Icon(LucideIcons.x, size: 15),
      deleteButtonTooltipMessage: tooltip,
      onDeleted: onDeleted,
    );
    final chips = <Widget>[
      for (final c in colleagues)
        chip(
          key: Key('watcher_${c.userId}'),
          label: c.name,
          tooltip: 'connect.actions.remove_watcher'.tr(args: {'name': c.name}),
          onDeleted: _canShare || c.userId == self ? () => _removeAccess(() => widget.directory!.removeColleague(_id, c.userId)) : null,
        ),
      for (final s in access.shares)
        chip(
          key: Key('share_${s.id}'),
          label: s.unit ? 'connect.actions.unit_share'.tr(args: {'name': s.granteeName}) : s.granteeName,
          tooltip: 'connect.actions.revoke_share'.tr(args: {'name': s.granteeName}),
          onDeleted: _canShare ? () => _removeAccess(() => widget.directory!.unshare(customer.id, s.id)) : null,
        ),
    ];
    return Wrap(
      spacing: 6,
      runSpacing: 0,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (chips.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('connect.actions.watchers_none'.tr(), key: const Key('watchersNone'), style: const TextStyle(color: WebPalette.neutral500)),
          ),
        ...chips,
        if (canAdd)
          IconButton(
            key: const Key('watcherAdd'),
            tooltip: 'connect.actions.add_watcher'.tr(),
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: BrandSlotIcon.lucide(MobileIconSlots.connectActionHandover, LucideIcons.plus, size: 18, color: WebPalette.info500),
            onPressed: () => _runAction(ConnectStaffAction.share),
          ),
      ],
    );
  }

  /// Chữ của ô chọn: theo font của theme (`style` của DropdownButton thay hẳn kiểu chữ xung quanh, không đặt thì mất font của app).
  static TextStyle _dropdownText(BuildContext context) =>
      (Theme.of(context).textTheme.bodyMedium ?? const TextStyle()).copyWith(fontSize: 14, color: WebPalette.neutral900);

  Widget _assignee(bool enabled) {
    return DropdownButtonHideUnderline(
      child: DropdownButton<String?>(
        key: const Key('assigneeDropdown'),
        value: _staff.any((s) => s.id == _item.assigneeId) ? _item.assigneeId : null,
        isExpanded: true,
        isDense: true,
        style: _dropdownText(context),
        icon: const Icon(LucideIcons.chevronDown, size: 18, color: WebPalette.neutral400),
        items: [
          DropdownMenuItem<String?>(value: null, child: Text('connect.inbox.unassigned'.tr(), maxLines: 1, overflow: TextOverflow.ellipsis)),
          for (final s in _staff) DropdownMenuItem<String?>(value: s.id, child: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: enabled
            ? (v) => _run(
                () => widget.inbox.assign(_id, v),
                () => v == null ? _item.copyWith(clearAssignee: true) : _item.copyWith(assigneeId: v, assigneeName: _staff.firstWhere((s) => s.id == v).name),
              ).then((_) => _loadAccess())
            : null,
      ),
    );
  }

  /// Mức chia sẻ nội bộ: đổi được khi có quyền chia sẻ khách, không thì chỉ hiện.
  Widget _share(ConnectCustomerInfo customer) {
    final level = _shareLevel ?? customer.shareLevel;
    final dir = widget.directory;
    Widget label(ConnectShareLevel l) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        BrandSlotIcon.lucide(shareLevelSlot(l), shareLevelIcon(l), key: Key('shareIcon_${l.name}'), size: 15, color: WebPalette.neutral500),
        const SizedBox(width: 6),
        Flexible(child: Text(shareLevelLabel(l), maxLines: 1, overflow: TextOverflow.ellipsis)),
      ],
    );
    if (dir == null || !dir.caps.share || !customer.canShare) return label(level);
    return DropdownButtonHideUnderline(
      child: DropdownButton<ConnectShareLevel>(
        key: const Key('shareLevelDropdown'),
        value: level,
        isExpanded: true,
        isDense: true,
        style: _dropdownText(context),
        icon: const Icon(LucideIcons.chevronDown, size: 18, color: WebPalette.neutral400),
        items: [for (final l in ConnectShareLevel.values) DropdownMenuItem(value: l, child: label(l))],
        onChanged: (v) {
          if (v != null && v != level) _setShareLevel(customer, v);
        },
      ),
    );
  }
}
