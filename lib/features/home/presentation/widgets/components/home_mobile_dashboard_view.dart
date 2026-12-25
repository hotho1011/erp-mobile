import 'package:power_quality_analysis/features/home/presentation/widgets/components/pending_request_heading.dart';
import 'package:power_quality_analysis/shared/widgets/app_bottom_sheet.dart';
import 'package:flutter/material.dart';
import '../../../../assistant/presentation/widgets/assistant_insight_widgets.dart';
import '../../../../../core/i18n/app_i18n.dart';
import 'package:provider/provider.dart';
import '../../../../auth/data/models/platform_models.dart';
import '../../../../hrm/data/models/hrm_models.dart';
import '../../../../hrm/data/services/hrm_service.dart';
import '../../../../auth/presentation/providers/auth_provider.dart';
import '../../../../../core/permissions/hrm_permissions.dart';
import '../../../../procedure/data/models/procedure_models.dart';
import '../../../../notifications/presentation/providers/notification_provider.dart';
import '../../../../../core/theme/colors.dart';
import '../../../../assistant/presentation/screens/assistant_chat_screen.dart';
import '../../../../assistant/presentation/widgets/assistant_identity_builder.dart';
import '../../../../assistant/presentation/widgets/assistant_message_view.dart' show AssistantAvatar;
import '../../../../notifications/presentation/screens/notification_center_screen.dart';
import '../../../../attendance/presentation/screens/attendance_screen.dart';
import '../../../../hrm/presentation/screens/hrm_hub_screen.dart';
import '../../../../requests/presentation/screens/my_requests_screen.dart';
import '../../../../user_management/presentation/screens/user_management_screen.dart';
import '../../../../role_permission/presentation/screens/role_permission_screen.dart';
import '../../../../hrm/requests/presentation/widgets/hrm_request_detail_bottom_sheet.dart';
import '../../../../../core/services/module_business_service.dart';
import '../../../../procedure/presentation/widgets/dialogs/procedure_modals.dart';
import 'home_module_stats.dart';
import '../../../data/models/home_hero_settings.dart';
import '../../providers/home_hero_controller.dart';
import '../home_hero_decoration.dart';
import 'package:power_quality_analysis/core/theme/web_theme/web_palette.g.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../../core/theme/web_theme/brand_slot_icons.dart';
import '../../../../../core/theme/web_theme/mobile_icon_slots.dart';

class HomeMobileDashboardView extends StatelessWidget {
  final String userName;
  final String userInitials;
  final String tenantDisplay;
  final List<TenantUser> users;
  final List<ModuleCatalogItem> modules;
  final OrganizationSnapshot? orgSnapshot;
  final bool isLoadingData;
  final HomeModuleStats? moduleStats;
  final List<HrmRequestItem> pendingRequests;
  final ScrollController attentionScrollController;
  final ScrollController? requestsScrollController;
  final ScrollController homeOrgScrollController;
  final Function(String key) onOpenModule;
  final Function(int index) onNavigateTab;
  final VoidCallback? onRefreshRequests;

  const HomeMobileDashboardView({
    super.key,
    required this.userName,
    required this.userInitials,
    required this.tenantDisplay,
    required this.users,
    required this.modules,
    required this.orgSnapshot,
    required this.isLoadingData,
    this.moduleStats,
    this.pendingRequests = const [],
    required this.attentionScrollController,
    this.requestsScrollController,
    required this.homeOrgScrollController,
    required this.onOpenModule,
    required this.onNavigateTab,
    this.onRefreshRequests,
  });

  bool _has(String key) {
    if (modules.isEmpty) return true;
    final k = key.toLowerCase();
    return modules.any((m) {
      final mk = m.key.toLowerCase();
      if (k == 'hrm') {
        return (mk == 'hrm' ||
                mk == 'human-resource' ||
                mk == 'human_resource' ||
                mk.contains('hrm')) &&
            m.isActive;
      }
      return (mk == k || mk.replaceAll('-', '_') == k.replaceAll('-', '_')) &&
          m.isActive;
    });
  }

  bool get _hasProcedure => _has('procedure-engine') || _has('procedure');
  bool get _hasMaintenance => _has('maintenance');
  bool get _hasHrm => _has('hrm');

  bool _canAttend(BuildContext context) {
    if (!_hasHrm) return false;
    final auth = context.watch<AuthProvider>();
    if (auth.isAdmin || auth.isTenantAdmin || auth.isPlatformAdmin) return true;
    final hrmCaps = context.watch<HrmCapabilities>();
    if (!hrmCaps.loaded || hrmCaps.actions.isEmpty) return true;
    return hrmCaps.pageAllowed('/my-work') ||
        hrmCaps.can('hrm.self.read') ||
        hrmCaps.can('hrm.self.attendance') ||
        hrmCaps.can('hrm.attendance.read');
  }

  bool _canRequests(BuildContext context) {
    if (!_hasHrm) return false;
    final auth = context.watch<AuthProvider>();
    if (auth.isAdmin || auth.isTenantAdmin || auth.isPlatformAdmin) return true;
    final hrmCaps = context.watch<HrmCapabilities>();
    if (!hrmCaps.loaded || hrmCaps.actions.isEmpty) return true;
    return hrmCaps.pageAllowed('/requests') || hrmCaps.can('hrm.self.read');
  }

  int get _activeUsersCount => users.where((u) => u.isActive).length;
  int get _activeModulesCount => modules.where((m) => m.isActive).length;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Breadcrumb & Main Page Title
          _buildMobilePageHeader(context, tenantDisplay),
          const SizedBox(height: 16),

          // 2. Welcome Card with Action Buttons
          _buildMobileWelcomeCard(context, userName),
          const SizedBox(height: 16),

          // 2b. Trợ lý báo việc đang chờ (web `AssistantReport`): chỉ hiện khi có việc chưa từng báo.
          const AssistantReportCard(onlyNews: true),

          // 3. 4 Metric Cards Grid
          _buildMobileMetricsGrid(),
          const SizedBox(height: 20),

          // 4. Attention Items (Điểm cần chú ý)
          if (_hasProcedure) ...[
            _buildMobileAttentionSection(context),
            const SizedBox(height: 20),
          ],

          // 5. Đơn từ cần xử lý (HRM Pending Requests)
          if (_hasHrm) ...[
            _buildMobilePendingRequestsSection(context),
            const SizedBox(height: 20),
          ],
        ],
      ),
    );
  }

  // 1. Breadcrumb & Title
  Widget _buildMobilePageHeader(BuildContext context, [String? _]) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Builder(
              builder: (ctx) => InkWell(
                onTap: () => Scaffold.of(ctx).openDrawer(),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: WebPalette.neutral200),
                  ),
                  child: BrandSlotIcon.lucide(MobileIconSlots.homeMenu, LucideIcons.menu, size: 20, color: WebPalette.neutral800),
                ),
              ),
            ),
            const Spacer(),
            // Nút Trợ lý AI: tên + ảnh do công ty đặt (chưa có ảnh thì icon chung).
            AssistantIdentityBuilder(
              builder: (context, assistant) => IconButton(
                icon: assistant.avatarUrl != null
                    ? const AssistantAvatar(size: 24)
                    : Container(
                        padding: const EdgeInsets.all(5),
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [WebPalette.info400X6366f1, WebPalette.info500],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: BrandSlotIcon.lucide(MobileIconSlots.headerAssistant, LucideIcons.sparkles, size: 14, color: Colors.white),
                      ),
                tooltip: assistant.name,
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AssistantChatScreen()),
                ),
                visualDensity: VisualDensity.compact,
              ),
            ),
            Consumer<NotificationProvider>(
              builder: (context, noti, _) {
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    IconButton(
                      icon: BrandSlotIcon.lucide(MobileIconSlots.headerNotifications, LucideIcons.bell, size: 21, color: WebPalette.neutral700),
                      tooltip: 'home.mobile.notification_center'.tr(),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const NotificationCenterScreen()),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    if (noti.unreadCount > 0)
                      Positioned(
                        right: 4,
                        top: 4,
                        child: Container(
                          padding: const EdgeInsets.all(3.5),
                          decoration: const BoxDecoration(
                            color: WebPalette.danger400Xef4444,
                            shape: BoxShape.circle,
                          ),
                          constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                          child: Text(
                            '${noti.unreadCount > 99 ? '99+' : noti.unreadCount}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          'home.mobile.system_overview'.tr(),
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: WebPalette.neutral900,
            letterSpacing: -0.5,
          ),
        ),
      ],
    );
  }

  // 2. Welcome Card (Xin chào)
  Widget _buildMobileWelcomeCard(BuildContext context, String userName) {
    // Tuỳ chỉnh theo người dùng (web "Giao diện > Khối chào Trang chủ"); chưa ai chỉnh thì giữ giao diện cũ.
    return ListenableBuilder(
      listenable: HomeHeroController.instance,
      builder: (context, _) {
        final prefs = HomeHeroController.instance.prefs;
        return _buildWelcomeCardBody(context, userName, prefs.customized ? prefs.effective : null);
      },
    );
  }

  Widget _buildWelcomeCardBody(BuildContext context, String userName, HomeHeroSettings? hero) {
    final fontFamily = hero?.platformFontFamily;
    final primary = hero == null ? WebPalette.neutral900 : colorFromHex(hero.textPrimary);
    final muted = hero == null ? AppColors.slate600 : colorFromHex(hero.textSecondary);
    final accent = hero == null ? WebPalette.neutral900 : colorFromHex(hero.accent);
    // Cỡ chữ trên mobile nhỏ hơn web một chút (màn hẹp): lời chào 75%, mô tả và nút trừ vài px.
    final titleSize = hero == null ? 18.0 : hero.titleSize * 0.75;
    final bodySize = hero == null ? 12.5 : hero.bodySize - 1.5;
    final decoration = hero == null
        ? BoxDecoration(
            color: WebPalette.neutral100Xeff6ff,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: WebPalette.info100Xdbeafe),
          )
        : homeHeroDecoration(hero);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: decoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'home.mobile.hello'.tr(),
            style: TextStyle(
              fontSize: 12,
              color: hero == null ? AppColors.slate500 : muted,
              fontWeight: FontWeight.w500,
              fontFamily: fontFamily,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            userName,
            style: TextStyle(
              fontSize: titleSize,
              fontWeight: FontWeight.bold,
              color: hero == null ? primary : accent,
              fontFamily: fontFamily,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'home.mobile.welcome_wish'.tr(),
            style: TextStyle(fontSize: bodySize, color: muted, fontFamily: fontFamily),
          ),
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                AssistantIdentityBuilder(
                  builder: (context, assistant) => _buildWelcomeActionButton(
                    hero: hero,
                    slot: MobileIconSlots.headerAssistant,
                    icon: LucideIcons.sparkles,
                    label: assistant.name,
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AssistantChatScreen())),
                  ),
                ),
                const SizedBox(width: 8),
                if (_canAttend(context)) ...[
                  _buildWelcomeActionButton(
                    hero: hero,
                    slot: MobileIconSlots.hrmPunch,
                    icon: LucideIcons.fingerprint,
                    label: 'home.mobile.gps_attendance'.tr(),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AttendanceScreen())),
                  ),
                  const SizedBox(width: 8),
                ],
                if (_canRequests(context)) ...[
                  _buildWelcomeActionButton(
                    hero: hero,
                    slot: MobileIconSlots.sidebarHrmRequests,
                    icon: LucideIcons.clipboardList,
                    label: 'home.mobile.my_requests'.tr(),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyRequestsScreen())),
                  ),
                  const SizedBox(width: 8),
                ],
                if (context.watch<AuthProvider>().canViewUsers)
                  _buildWelcomeActionButton(
                    hero: hero,
                    slot: MobileIconSlots.navUsers,
                    icon: LucideIcons.userCog,
                    label: 'home.mobile.user_management'.tr(),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const UserManagementScreen())),
                  ),
                const SizedBox(width: 8),
                _buildWelcomeActionButton(
                  hero: hero,
                  slot: MobileIconSlots.navAuthorization,
                  icon: LucideIcons.shieldCheck,
                  label: 'home.mobile.roles_permissions'.tr(),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RolePermissionScreen())),
                ),
                const SizedBox(width: 8),
                _buildWelcomeActionButton(
                  hero: hero,
                  slot: MobileIconSlots.navOrganization,
                  icon: LucideIcons.network,
                  label: 'home.mobile.org_setup'.tr(),
                  onTap: () => onNavigateTab(2),
                ),
                const SizedBox(width: 8),
                _buildWelcomeActionButton(
                  hero: hero,
                  slot: MobileIconSlots.navApplications,
                  icon: LucideIcons.layoutGrid,
                  label: 'home.mobile.app_management'.tr(),
                  onTap: () => onNavigateTab(1),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWelcomeActionButton({
    HomeHeroSettings? hero,
    required String slot,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    if (hero != null) {
      final fg = colorFromHex(hero.textPrimary);
      final size = (hero.buttonSize - 2).toDouble();
      return OutlinedButton.icon(
        onPressed: onTap,
        icon: BrandSlotIcon.lucide(slot, icon, size: 15, color: fg),
        label: Text(
          label,
          style: TextStyle(fontSize: size, fontWeight: FontWeight.w600, color: fg, fontFamily: hero.platformFontFamily),
        ),
        style: OutlinedButton.styleFrom(
          backgroundColor: fg.withValues(alpha: 0.12),
          side: BorderSide(color: fg.withValues(alpha: 0.28)),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          minimumSize: const Size(0, 34),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      );
    }
    return ElevatedButton.icon(
      onPressed: onTap,
      icon: BrandSlotIcon.lucide(slot, icon, size: 15),
      label: Text(
        label,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
      style: ElevatedButton.styleFrom(
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        minimumSize: const Size(0, 34),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }

  // 3. 4 Top Metric Cards (Grid 2x2)
  Widget _buildMobileMetricsGrid() {
    final loading = isLoadingData && users.isEmpty && modules.isEmpty;
    final userCount = loading ? '—' : '$_activeUsersCount';
    final moduleCount = loading ? '—' : '$_activeModulesCount';
    final st = moduleStats;
    final pendingCount = st == null || !_hasProcedure ? '—' : '${st.needAction.length}';
    final incidentCount = st == null || !_hasMaintenance ? '—' : '${st.openIncidents}';

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                label: 'home.mobile.active_users'.tr(),
                value: userCount,
                note: 'home.mobile.active_accounts'.tr(),
                slot: MobileIconSlots.homeMetricUsers,
                icon: LucideIcons.users,
                tone: 'blue',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildMetricCard(
                label: 'home.mobile.enabled_apps'.tr(),
                value: moduleCount,
                note: 'home.mobile.per_entitlement'.tr(),
                slot: MobileIconSlots.homeMetricApps,
                icon: LucideIcons.layers,
                tone: 'blue',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                label: 'home.mobile.pending_records'.tr(),
                value: pendingCount,
                note: 'home.mobile.procedures_need_action'.tr(),
                slot: MobileIconSlots.dashboardProcedureTasks,
                icon: LucideIcons.clipboardList,
                tone: 'amber',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildMetricCard(
                label: 'home.mobile.incidents_in_progress'.tr(),
                value: incidentCount,
                note: 'home.mobile.incidents_open'.tr(),
                slot: MobileIconSlots.dashboardMaintenanceIncidents,
                icon: LucideIcons.shield,
                tone: 'red',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMetricCard({
    required String label,
    required String value,
    required String note,
    required String slot,
    required IconData icon,
    required String tone,
  }) {
    Color badgeBg = WebPalette.neutral100Xeff6ff;
    Color iconColor = WebPalette.info600X1d4ed8;

    if (tone == 'amber') {
      badgeBg = WebPalette.primary50;
      iconColor = WebPalette.warning700Xb45309;
    } else if (tone == 'red') {
      badgeBg = WebPalette.danger50Xfef2f2;
      iconColor = WebPalette.danger600Xb91c1c;
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: WebPalette.neutral200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: AppColors.slate500),
                ),
              ),
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: BrandSlotIcon.lucide(slot, icon, size: 16, color: iconColor),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: WebPalette.neutral900,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, color: AppColors.slate400),
          ),
        ],
      ),
    );
  }

  // 4. Điểm cần chú ý (Attention Section)
  Widget _buildMobileAttentionSection(BuildContext context) {
    final instances = (moduleStats?.needAction ?? const <ProcedureInstance>[]).take(20).toList();

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: WebPalette.neutral200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'home.mobile.attention_points'.tr(),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: WebPalette.neutral900,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: WebPalette.primary100Xfef3c7,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${instances.length}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: WebPalette.warning800X92400e,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                BrandSlotIcon.lucide(MobileIconSlots.homeAttention, LucideIcons.shield, color: WebPalette.warning500, size: 20),
              ],
            ),
          ),
          const Divider(height: 1, color: WebPalette.neutral100),

          if (instances.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              child: Center(
                child: Text(
                  moduleStats == null ? '—' : 'home.mobile.no_attention'.tr(),
                  style: const TextStyle(fontSize: 12, color: AppColors.slate400),
                ),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 255),
              child: Scrollbar(
                controller: attentionScrollController,
                thumbVisibility: instances.length > 2,
                child: ListView.separated(
                  controller: attentionScrollController,
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  physics: const BouncingScrollPhysics(),
                  itemCount: instances.length,
                  separatorBuilder: (context, idx) => const Divider(height: 1, color: WebPalette.neutral100),
                  itemBuilder: (context, index) {
                    final inst = instances[index];
                    return _buildAttentionItem(context, inst);
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAttentionItem(BuildContext context, ProcedureInstance inst) {
    return InkWell(
      onTap: () {
        showProcedureDetailSheet(
          context: context,
          initialItem: inst,
          service: ModuleBusinessService(),
          onDataChanged: () {
            onRefreshRequests?.call();
          },
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 2),
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: WebPalette.neutral100,
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(LucideIcons.arrowRight, size: 14, color: AppColors.slate600),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    inst.title,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: WebPalette.neutral900,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _buildChipTag('home.mobile.procedure'.tr(), WebPalette.neutral100Xeff6ff, WebPalette.info600X1d4ed8),
                      _buildChipTag(inst.code, WebPalette.neutral100, AppColors.slate700),
                      if (inst.definitionName.isNotEmpty)
                        _buildChipTag(inst.definitionName, WebPalette.neutral50, AppColors.slate600),
                      if (inst.currentStep?.name != null && inst.currentStep!.name.isNotEmpty)
                        _buildChipTag('home.mobile.step_label'.tr(args: {'step': inst.currentStep!.name}), WebPalette.neutral50, AppColors.slate600),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: WebPalette.primary100Xfef3c7,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'home.mobile.need_action'.tr(),
                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: WebPalette.warning700Xb45309),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChipTag(String text, Color bg, Color textCol) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: WebPalette.neutral200),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10, color: textCol, fontWeight: FontWeight.w500),
      ),
    );
  }

  // 5. Đơn từ cần xử lý (HRM Pending Requests - Pixel-perfect match with Web & Attention Section)
  Widget _buildMobilePendingRequestsSection(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: WebPalette.neutral200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  margin: const EdgeInsets.only(top: 2),
                  decoration: BoxDecoration(
                    color: WebPalette.success50Xecfdf5,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: WebPalette.success200Xa7f3d0),
                  ),
                  child: BrandSlotIcon.lucide(
                    MobileIconSlots.dashboardApprovals,
                    LucideIcons.clipboardCheck,
                    color: WebPalette.success600X059669,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'Đơn từ',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: WebPalette.neutral900,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: WebPalette.success50Xdcfce7,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${pendingRequests.length}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: WebPalette.success600X15803d,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const HrmHubScreen(initialTabIndex: 2)),
                    );
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(
                      color: WebPalette.neutral50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: WebPalette.neutral200),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Text(
                          'Xem tất cả',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: WebPalette.info700X0284c7),
                        ),
                        SizedBox(width: 2),
                        Icon(LucideIcons.chevronRight, size: 14, color: WebPalette.info700X0284c7),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: WebPalette.neutral100),

          if (pendingRequests.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
              child: Center(
                child: Column(
                  children: [
                    Icon(LucideIcons.circleCheck, size: 28, color: WebPalette.success500X10b981.withValues(alpha: 0.7)),
                    const SizedBox(height: 8),
                    const Text(
                      'Không có đơn từ nào cần xử lý',
                      style: TextStyle(fontSize: 12.5, color: AppColors.slate500, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: Scrollbar(
                controller: requestsScrollController,
                thumbVisibility: pendingRequests.length > 2,
                child: ListView.separated(
                  controller: requestsScrollController,
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  physics: const BouncingScrollPhysics(),
                  itemCount: pendingRequests.length,
                  separatorBuilder: (context, idx) => const Divider(height: 1, color: WebPalette.neutral100),
                  itemBuilder: (context, index) {
                    final req = pendingRequests[index];
                    return _buildPendingRequestItem(context, req);
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPendingRequestItem(BuildContext context, HrmRequestItem req) {
    final typeName = req.typeLabel;
    Color typeBg = WebPalette.neutral100Xeff6ff;
    Color typeFg = WebPalette.info600X1d4ed8;
    switch (req.type) {
      case HrmRequestType.leave:
        typeBg = WebPalette.neutral100Xeff6ff;
        typeFg = WebPalette.info600X1d4ed8;
        break;
      case HrmRequestType.overtime:
        typeBg = WebPalette.primary100Xfef3c7;
        typeFg = WebPalette.warning700Xb45309;
        break;
      case HrmRequestType.businessTrip:
        typeBg = const Color(0xFFF3E8FF);
        typeFg = const Color(0xFF7E22CE);
        break;
      case HrmRequestType.attendanceCorrection:
        typeBg = WebPalette.success50Xecfdf5;
        typeFg = WebPalette.success700X047857;
        break;
      case HrmRequestType.advance:
        typeBg = WebPalette.danger50Xfff1f2;
        typeFg = WebPalette.danger600Xbe123c;
        break;
      case HrmRequestType.shiftChange:
        typeBg = WebPalette.neutral100Xf0fdf4;
        typeFg = WebPalette.success600X15803d;
        break;
      case HrmRequestType.absence:
        typeBg = WebPalette.danger50Xfff1f2;
        typeFg = WebPalette.danger600Xbe123c;
        break;
    }

    final empName = req.employeeName.isNotEmpty ? req.employeeName : 'Nhân sự';
    final initials = _getInitials(empName);
    final dateStr = _formatDate(req.startDate ?? req.requestDate);
    final reasonText = req.reason.isNotEmpty ? req.reason : req.title;

    return InkWell(
      onTap: () => _openRequestDetailModal(context, req),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 2),
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: WebPalette.neutral100,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: WebPalette.neutral200),
              ),
              child: Center(
                child: Text(
                  initials,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: WebPalette.neutral600),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PendingRequestHeading(name: empName, department: req.department),
                  const SizedBox(height: 3),
                  Text(
                    reasonText,
                    style: const TextStyle(fontSize: 12, color: AppColors.slate600, height: 1.3),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _buildChipTag(typeName, typeBg, typeFg),
                      if (dateStr.isNotEmpty)
                        _buildChipTag(dateStr, WebPalette.neutral50, AppColors.slate600),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: WebPalette.warning50Xfff7ed,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: WebPalette.warning100Xffedd5),
              ),
              child: const Text(
                'Chờ duyệt',
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: WebPalette.warning500Xea580c),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openRequestDetailModal(BuildContext context, HrmRequestItem req) {
    showAppModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => HrmRequestDetailBottomSheet(
        request: req,
        hrmService: HrmService(),
        onRefreshData: () {
          onRefreshRequests?.call();
        },
        formatDate: (dt) {
          final local = dt.isUtc ? dt.toLocal() : dt;
          return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year}';
        },
        formatTime: (dt) {
          final local = dt.isUtc ? dt.toLocal() : dt;
          return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
        },
        formatCurrency: (val) {
          if (val == null) return '0 ₫';
          final s = val.toStringAsFixed(0);
          final reg = RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))');
          return '${s.replaceAllMapped(reg, (Match m) => '${m[1]}.')} ₫';
        },
        getEmployeeInitials: (name) => _getInitials(name),
      ),
    );
  }

  String _getInitials(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'NV';
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length == 1) {
      return parts[0].substring(0, parts[0].length.clamp(1, 2)).toUpperCase();
    }
    return '${parts[0][0]}${parts[parts.length - 1][0]}'.toUpperCase();
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '';
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
  }
}
