import 'package:power_quality_analysis/shared/widgets/app_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../data/models/notification_models.dart';
import '../providers/notification_provider.dart';
import '../../../../core/i18n/app_i18n.dart';
import '../../../../core/theme/web_theme/brand_slot_icons.dart';
import '../../data/services/notification_router.dart';
import '../../../call/presentation/widgets/call_push_guide.dart';
import '../../../../core/theme/text_scale.dart';
import 'package:power_quality_analysis/core/theme/web_theme/web_palette.g.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/mobile_icon_slots.dart';

class NotificationCenterScreen extends StatefulWidget {
  const NotificationCenterScreen({super.key});

  @override
  State<NotificationCenterScreen> createState() => _NotificationCenterScreenState();
}

class _NotificationCenterScreenState extends State<NotificationCenterScreen> {
  bool _onlyUnread = false;
  String? _selectedGroupKey; // null = tất cả | 'mod:<module>' | 'cat:<module>:<category>'
  String _selectedGroupLabel = '';
  String _searchKeyword = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final p = context.read<NotificationProvider>();
      if (p.groups.isEmpty) {
        p.refresh();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<({String key, String label, int count, IconData icon, String slot, Color color})> _buildGroupOptions(
    List<NotificationGroup> serverGroups,
    List<NotificationRecord> notifications,
    List<NotificationPreference> prefs,
  ) {
    final Map<NotificationModule, Set<String>> catsByModule = {};
    final Map<String, int> countByKey = {};

    for (final g in serverGroups) {
      catsByModule.putIfAbsent(g.module, () => <String>{});
      if (g.category.isNotEmpty) catsByModule[g.module]!.add(g.category);
    }
    for (final n in notifications) {
      catsByModule.putIfAbsent(n.module, () => <String>{}).add(n.category);
      final modKey = 'mod:${n.module.name}';
      final catKey = 'cat:${n.module.name}:${n.category}';
      countByKey[modKey] = (countByKey[modKey] ?? 0) + 1;
      countByKey[catKey] = (countByKey[catKey] ?? 0) + 1;
    }
    for (final p in prefs) {
      catsByModule.putIfAbsent(p.module, () => <String>{});
      if (p.category.isNotEmpty) catsByModule[p.module]!.add(p.category);
    }

    final modules = catsByModule.keys.toList()
      ..sort((a, b) => a.displayName.compareTo(b.displayName));

    final result = <({String key, String label, int count, IconData icon, String slot, Color color})>[];
    for (final mod in modules) {
      final cats = catsByModule[mod]!.toList()
        ..sort((a, b) => NotificationRecord.formatCategoryLabel(a).compareTo(NotificationRecord.formatCategoryLabel(b)));
      final modKey = 'mod:${mod.name}';
      if (cats.length > 1) {
        result.add((
          key: modKey,
          label: '${mod.displayName} (tất cả)',
          count: countByKey[modKey] ?? 0,
          icon: mod.icon,
          slot: mod.slot,
          color: mod.color,
        ));
      }
      if (cats.isEmpty) {
        result.add((
          key: modKey,
          label: mod.displayName,
          count: countByKey[modKey] ?? 0,
          icon: mod.icon,
          slot: mod.slot,
          color: mod.color,
        ));
      } else {
        for (final cat in cats) {
          final catKey = 'cat:${mod.name}:$cat';
          result.add((
            key: catKey,
            label: '${mod.displayName} · ${NotificationRecord.formatCategoryLabel(cat)}',
            count: countByKey[catKey] ?? 0,
            icon: mod.icon,
            slot: mod.slot,
            color: mod.color,
          ));
        }
      }
    }
    return result;
  }

  void _applyProviderFilters(BuildContext context) {
    NotificationModule? mod;
    String? cat;
    if (_selectedGroupKey != null) {
      if (_selectedGroupKey!.startsWith('mod:')) {
        mod = NotificationModule.fromString(_selectedGroupKey!.substring(4));
      } else if (_selectedGroupKey!.startsWith('cat:')) {
        final rest = _selectedGroupKey!.substring(4);
        final sep = rest.indexOf(':');
        if (sep > 0) {
          mod = NotificationModule.fromString(rest.substring(0, sep));
          cat = rest.substring(sep + 1);
        }
      }
    }
    context.read<NotificationProvider>().setFilters(
          unread: _onlyUnread,
          module: mod,
          category: cat,
        );
  }

  Future<void> _openGroupPicker(
    List<NotificationGroup> serverGroups,
    List<NotificationRecord> notifications,
    List<NotificationPreference> prefs,
  ) async {
    final options = _buildGroupOptions(serverGroups, notifications, prefs);
    final chosen = await showAppModalBottomSheet<({String? key, String label})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _NotificationGroupPickerSheet(
        options: options,
        selectedKey: _selectedGroupKey,
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _selectedGroupKey = chosen.key;
      _selectedGroupLabel = chosen.label;
    });
    _applyProviderFilters(context);
  }

  void _handleDeepLink(BuildContext context, NotificationRecord notification) {
    NotificationRouter.navigateFromRecord(context, notification);
  }

  void _showPreferencesDialog(BuildContext context) {
    final provider = context.read<NotificationProvider>();
    final prefs = List<NotificationPreference>.from(provider.preferences);

    showAppModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            return Container(
              height: MediaQuery.of(ctx).size.height * 0.75,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: WebPalette.neutral300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'notif.settings.title'.tr(),
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: WebPalette.neutral900),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(LucideIcons.x, size: 20, color: WebPalette.neutral500),
                      ),
                    ],
                  ),
                  Text(
                    'notif.settings.subtitle'.tr(),
                    style: TextStyle(fontSize: 12, color: WebPalette.neutral500),
                  ),
                  // Hướng dẫn nhận cuộc gọi khi tắt app (chỉ Android, thu gọn).
                  const CallPushGuideCard(),
                  const SizedBox(height: 14),
                  const Divider(height: 1, color: WebPalette.neutral100),
                  const SizedBox(height: 10),
                  Expanded(
                    child: prefs.isEmpty
                        ? Center(
                            child: Text('notif.settings.using_default'.tr(),
                                style: TextStyle(color: WebPalette.neutral500, fontSize: 13)),
                          )
                        : ListView.separated(
                            itemCount: prefs.length,
                            separatorBuilder: (_, index) => const Divider(height: 16, color: WebPalette.neutral50),
                            itemBuilder: (c, i) {
                              final p = prefs[i];
                              return Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: p.module.color.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: BrandSlotIcon.lucide(p.module.slot, p.module.icon, size: 18, color: p.module.color),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          NotificationRecord.formatCategoryLabel(p.category),
                                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: WebPalette.neutral800),
                                        ),
                                        Text(
                                          'notif.module_label'.tr(args: {'module': p.module.displayName}),
                                          style: const TextStyle(fontSize: 11, color: WebPalette.neutral500),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Switch(
                                    value: p.feedEnabled,
                                    activeThumbColor: WebPalette.info500,
                                    onChanged: (val) {
                                      setModalState(() {
                                        prefs[i] = NotificationPreference(
                                          module: p.module,
                                          category: p.category,
                                          priority: p.priority,
                                          feedEnabled: val,
                                          toastEnabled: p.toastEnabled,
                                        );
                                      });
                                    },
                                  ),
                                ],
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {
                        provider.savePreferences(prefs);
                        Navigator.pop(ctx);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('notif.settings.saved'.tr()),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text('notif.settings.save'.tr(), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final notiProvider = context.watch<NotificationProvider>();
    final allNotifications = notiProvider.notifications;

    // Apply Filter (Tất cả / Chưa đọc + Lọc theo nhóm 1:1 Web)
    final filtered = allNotifications.where((n) {
      if (_onlyUnread && n.isRead) return false;
      if (_selectedGroupKey != null) {
        if (_selectedGroupKey!.startsWith('mod:')) {
          final targetMod = _selectedGroupKey!.substring(4);
          if (n.module.name != targetMod) return false;
        } else if (_selectedGroupKey!.startsWith('cat:')) {
          final rest = _selectedGroupKey!.substring(4);
          final sep = rest.indexOf(':');
          if (sep > 0) {
            final targetMod = rest.substring(0, sep);
            final targetCat = rest.substring(sep + 1);
            if (n.module.name != targetMod || n.category != targetCat) return false;
          }
        }
      }

      if (_searchKeyword.trim().isNotEmpty) {
        final kw = _searchKeyword.toLowerCase().trim();
        final match = n.title.toLowerCase().contains(kw) ||
            n.body.toLowerCase().contains(kw) ||
            n.categoryVietnamese.toLowerCase().contains(kw) ||
            n.moduleLabel.toLowerCase().contains(kw);
        if (!match) return false;
      }
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: WebPalette.neutral50,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                'notif.title'.tr(),
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.bold,
                  letterSpacing: -0.2,
                  color: WebPalette.neutral900,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (notiProvider.unreadCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: WebPalette.danger400Xef4444,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${notiProvider.unreadCount}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'notif.settings.tooltip'.tr(),
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(6),
            constraints: const BoxConstraints(),
            onPressed: () => _showPreferencesDialog(context),
            icon: BrandSlotIcon.lucide(MobileIconSlots.notificationCenterSettings, LucideIcons.slidersHorizontal, color: WebPalette.neutral600, size: 20),
          ),
          if (notiProvider.unreadCount > 0)
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: () => notiProvider.markAllAsRead(),
              child: Text(
                'notif.mark_all_read'.tr(),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: WebPalette.info500,
                ),
              ),
            ),
          const SizedBox(width: 6),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: WebPalette.neutral200, height: 1),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => notiProvider.refresh(),
        child: Column(
          children: [
            // 1. Search Bar
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: TextField(
                controller: _searchController,
                onChanged: (val) => setState(() => _searchKeyword = val),
                decoration: InputDecoration(
                  hintText: 'notif.search_hint'.tr(),
                  hintStyle: const TextStyle(fontSize: 12.5, color: WebPalette.neutral400),
                  prefixIcon: BrandSlotIcon.lucide(MobileIconSlots.notificationCenterSearch, LucideIcons.search, size: 18, color: WebPalette.neutral400),
                  suffixIcon: _searchKeyword.isNotEmpty
                      ? IconButton(
                          icon: const Icon(LucideIcons.x, size: 16, color: WebPalette.neutral400),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchKeyword = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: WebPalette.neutral100,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),

            // 2. Filter Bar 1:1 Web: [Tất cả | Chưa đọc] + [Tìm nhóm... ▾]
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      color: WebPalette.neutral100,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildReadModeTab(
                          label: 'Tất cả',
                          active: !_onlyUnread,
                          onTap: () {
                            setState(() => _onlyUnread = false);
                            _applyProviderFilters(context);
                          },
                        ),
                        _buildReadModeTab(
                          label: 'Chưa đọc',
                          active: _onlyUnread,
                          onTap: () {
                            setState(() => _onlyUnread = true);
                            _applyProviderFilters(context);
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _openGroupPicker(notiProvider.groups, allNotifications, notiProvider.preferences),
                      child: Container(
                        height: scaledExtent(context, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: _selectedGroupKey != null ? WebPalette.neutral100Xeff6ff : Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _selectedGroupKey != null ? WebPalette.info300X93c5fd : WebPalette.neutral200,
                          ),
                        ),
                        child: Row(
                          children: [
                            BrandSlotIcon.lucide(MobileIconSlots.notificationCenterGroupFilter,
                              LucideIcons.search,
                              size: 15,
                              color: _selectedGroupKey != null ? WebPalette.info500 : WebPalette.neutral400,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _selectedGroupKey != null ? _selectedGroupLabel : 'Tìm nhóm...',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: _selectedGroupKey != null ? FontWeight.w600 : FontWeight.w500,
                                  color: _selectedGroupKey != null ? WebPalette.info600X1d4ed8 : WebPalette.neutral500,
                                ),
                              ),
                            ),
                            if (_selectedGroupKey != null)
                              GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _selectedGroupKey = null;
                                    _selectedGroupLabel = '';
                                  });
                                  _applyProviderFilters(context);
                                },
                                child: const Padding(
                                  padding: EdgeInsets.only(left: 4),
                                  child: Icon(LucideIcons.x, size: 15, color: WebPalette.info500),
                                ),
                              )
                            else
                              const Icon(LucideIcons.chevronDown, size: 17, color: WebPalette.neutral500),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(color: WebPalette.neutral200, height: 1),

            // 3. Notification List Body
            Expanded(
              child: notiProvider.isLoading && allNotifications.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : filtered.isEmpty
                      ? _buildEmptyState()
                      : ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: filtered.length,
                          separatorBuilder: (_, index) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final noti = filtered[index];
                            return _buildNotificationCard(context, noti);
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReadModeTab({
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: active
              ? [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 3, offset: const Offset(0, 1))]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? WebPalette.neutral900 : WebPalette.neutral500,
          ),
        ),
      ),
    );
  }

  Widget _buildNotificationCard(BuildContext context, NotificationRecord n) {
    return InkWell(
      onTap: () => _handleDeepLink(context, n),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: n.isRead ? Colors.white : WebPalette.neutral100Xf0f9ff,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: n.isRead ? WebPalette.neutral200 : WebPalette.info200Xbae6fd,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Left module badge
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: n.module.color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: BrandSlotIcon.lucide(n.iconSlot, n.moduleIcon, size: 20, color: n.module.color),
            ),
            const SizedBox(width: 12),

            // Content
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: n.priority.badgeBg,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                n.priority.label,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  color: n.priority.badgeColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: WebPalette.neutral100,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  n.categoryVietnamese,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 9.5, color: WebPalette.neutral500, fontWeight: FontWeight.w500),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        n.timeAgo,
                        maxLines: 1,
                        style: const TextStyle(fontSize: 10.5, color: WebPalette.neutral400),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    n.title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: n.isRead ? FontWeight.w600 : FontWeight.bold,
                      color: WebPalette.neutral900,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    n.body,
                    style: const TextStyle(fontSize: 12, color: WebPalette.neutral600, height: 1.35),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'notif.module_label'.tr(args: {'module': n.moduleLabel}),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10.5, color: n.module.color, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'common.view_detail'.tr(),
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: n.module.color),
                          ),
                          const SizedBox(width: 2),
                          Icon(LucideIcons.chevronRight, size: 10, color: n.module.color),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: WebPalette.neutral100,
                shape: BoxShape.circle,
              ),
              child: const Icon(LucideIcons.bellOff, size: 44, color: WebPalette.neutral400),
            ),
            const SizedBox(height: 16),
            Text(
              'notif.empty.title'.tr(),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: WebPalette.neutral800),
            ),
            const SizedBox(height: 6),
            Text(
              'notif.empty.desc'.tr(),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: WebPalette.neutral500, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}

/// BottomSheet chọn nhóm thông báo có ô tìm kiếm tức thì (1:1 Web `Tìm nhóm...`).
class _NotificationGroupPickerSheet extends StatefulWidget {
  final List<({String key, String label, int count, IconData icon, String slot, Color color})> options;
  final String? selectedKey;

  const _NotificationGroupPickerSheet({
    required this.options,
    required this.selectedKey,
  });

  @override
  State<_NotificationGroupPickerSheet> createState() => _NotificationGroupPickerSheetState();
}

class _NotificationGroupPickerSheetState extends State<_NotificationGroupPickerSheet> {
  final TextEditingController _queryCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _queryCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.options
        : widget.options.where((o) => o.label.toLowerCase().contains(q)).toList();

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.72),
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(color: WebPalette.neutral300, borderRadius: BorderRadius.circular(2)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Lọc theo nhóm thông báo',
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold, color: WebPalette.neutral900),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x, size: 20, color: WebPalette.neutral500),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                controller: _queryCtrl,
                autofocus: false,
                onChanged: (v) => setState(() => _query = v),
                decoration: InputDecoration(
                  hintText: 'Tìm nhóm...',
                  hintStyle: const TextStyle(fontSize: 13, color: WebPalette.neutral400),
                  prefixIcon: BrandSlotIcon.lucide(MobileIconSlots.notificationCenterGroupFilter, LucideIcons.search, size: 18, color: WebPalette.neutral400),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(LucideIcons.x, size: 16),
                          onPressed: () {
                            _queryCtrl.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  isDense: true,
                  filled: true,
                  fillColor: WebPalette.neutral100,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const Divider(height: 1, color: WebPalette.neutral200),
            Flexible(
              child: Scrollbar(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  children: [
                    ListTile(
                      dense: true,
                      leading: BrandSlotIcon.lucide(MobileIconSlots.notificationCenterAllGroups, LucideIcons.inbox, size: 18, color: WebPalette.neutral600),
                      title: const Text('Tất cả nhóm', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                      trailing: widget.selectedKey == null
                          ? const Icon(LucideIcons.check, size: 18, color: WebPalette.info500)
                          : null,
                      onTap: () => Navigator.pop(context, (key: null, label: '')),
                    ),
                    const Divider(height: 1, indent: 16, endIndent: 16, color: WebPalette.neutral100),
                    if (filtered.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(
                          child: Text('Không tìm thấy nhóm phù hợp.', style: TextStyle(fontSize: 13, color: WebPalette.neutral400)),
                        ),
                      )
                    else
                      ...filtered.map((opt) {
                        final selected = widget.selectedKey == opt.key;
                        return ListTile(
                          dense: true,
                          leading: BrandSlotIcon.lucide(opt.slot, opt.icon, size: 18, color: opt.color),
                          title: Text(
                            opt.label,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                              color: selected ? WebPalette.info600X1d4ed8 : WebPalette.neutral900,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (opt.count > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: WebPalette.neutral100,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '${opt.count}',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: WebPalette.neutral600),
                                  ),
                                ),
                              if (selected) ...[
                                const SizedBox(width: 6),
                                const Icon(LucideIcons.check, size: 18, color: WebPalette.info500),
                              ],
                            ],
                          ),
                          onTap: () => Navigator.pop(context, (key: opt.key, label: opt.label)),
                        );
                      }),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
