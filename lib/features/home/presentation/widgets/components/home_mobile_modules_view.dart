import 'package:flutter/material.dart';
import '../../../../workspace/presentation/screens/workspace_screen.dart';
import '../../../../shared_docs/data/shared_repository.dart';
import '../../../../shared_docs/presentation/shared_documents_screen.dart';
import '../../../../shared_docs/presentation/shared_nas_screen.dart';
import '../../../../procedure/presentation/screens/procedure_screen.dart';
import '../../../../procedure/rcsi/presentation/screens/rcsi_screen.dart';
import '../../../../hrm/presentation/screens/hrm_hub_screen.dart';
import '../../../../attendance_monitor/presentation/screens/attendance_monitor_screen.dart';
import '../../../../attendance/presentation/screens/attendance_screen.dart';
import '../../../../requests/presentation/screens/my_requests_screen.dart';
import '../../../../profile_income/presentation/screens/profile_income_screen.dart';
import '../../../../account/presentation/screens/account_screen.dart';
import '../../../../account/presentation/screens/personalization_screen.dart';
import '../../../../leave_balances/presentation/screens/leave_balances_screen.dart';
import '../../../../maintenance/presentation/screens/maintenance_screen.dart';
import '../../../../inventory/presentation/screens/inventory_overview_screen.dart';
import '../../../../inventory/presentation/screens/inventory_items_screen.dart';
import '../../../../inventory/presentation/screens/inventory_assets_screen.dart';
import '../../../../inventory/presentation/screens/inventory_reports_screen.dart';
import '../../../../inventory/presentation/screens/inventory_settings_screen.dart';
import '../../../../role_permission/presentation/screens/role_permission_screen.dart';
import '../../../../user_management/presentation/screens/user_management_screen.dart';
import '../../../../assistant/presentation/screens/assistant_chat_screen.dart';
import '../../screens/enterprise_applications_screen.dart';
import '../../../../calendar/presentation/screens/calendar_screen.dart';
import '../../../../report/presentation/report_scope.dart';
import '../../../../mail/presentation/mail_scope.dart';
import '../../../../mail/presentation/screens/mail_screen.dart';
import '../../../../report/presentation/screens/report_list_screen.dart';
import '../../../../hrm/my_leave/presentation/screens/my_leave_screen.dart';
import '../../../../correspondence/presentation/screens/correspondence_overview_screen.dart';
import '../../../../correspondence/presentation/screens/correspondence_mine_screen.dart';
import '../../../../correspondence/presentation/screens/correspondence_tracking_screen.dart';
import '../../../../correspondence/presentation/screens/correspondence_incoming_screen.dart';
import '../../../../correspondence/presentation/screens/correspondence_outgoing_screen.dart';
import '../../../../correspondence/presentation/screens/correspondence_archive_screen.dart';
import '../../../../correspondence/presentation/screens/correspondence_report_screen.dart';
import '../../../../crm/presentation/crm_nav.dart';
import '../../../../crm/presentation/crm_routes.dart';
import '../../../../crm/presentation/utils/crm_scope.dart';
import '../../../../finance/presentation/finance_routes.dart';
import '../../../../finance/presentation/utils/finance_scope.dart';
import '../../../../finance/presentation/widgets/common/finance_page_guard.dart';
import 'package:provider/provider.dart';
import '../../../../../core/i18n/app_i18n.dart';
import '../../../../../core/permissions/hrm_permissions.dart';
import '../../../../auth/data/models/platform_models.dart';
import '../../../../auth/presentation/providers/auth_provider.dart';
import '../../../../../core/theme/web_theme/brand_slot_icons.dart';
import '../../../../../core/theme/web_theme/mobile_icon_slots.dart';
import 'package:power_quality_analysis/core/theme/web_theme/web_palette.g.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../assistant/data/services/assistant_identity.dart';

class HomeMobileModulesView extends StatefulWidget {
  /// Modules of the signed-in user (the server filters the catalog by the user's roles).
  final List<ModuleCatalogItem> modules;
  final bool modulesLoaded;
  final VoidCallback onSelectOrgChart;
  final VoidCallback? onOpenDashboard;
  final Function(String key) onOpenModule;

  const HomeMobileModulesView({
    super.key,
    this.modules = const [],
    this.modulesLoaded = true,
    required this.onSelectOrgChart,
    this.onOpenDashboard,
    required this.onOpenModule,
  });

  @override
  State<HomeMobileModulesView> createState() => _HomeMobileModulesViewState();
}

class _HomeMobileModulesViewState extends State<HomeMobileModulesView> {
  String _moduleSearchQuery = '';
  final TextEditingController _moduleSearchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  String _selectedCategory = 'APPS'; // 'APPS' (Grid), 'LIST'

  @override
  void initState() {
    super.initState();
    // Tên Trợ lý AI của công ty (ô ở mục Tiện ích).
    AssistantIdentity.instance.addListener(_onAssistantChanged);
    AssistantIdentity.instance.ensure();
    // Ô Tài chính hiện theo quyền (web `canOpenPage`): tải quyền một lần, đổi thì dựng lại.
    FinanceScope.instance.capabilities.addListener(_onFinanceCapsChanged);
    if (_modFinance) FinanceScope.instance.ensureCapabilities();
    // Ô CRM hiện theo quyền `GET /api/crm/v1/status` (web: menu chỉ hiện khi đã biết quyền).
    CrmScope.instance.status.addListener(_onCrmStatusChanged);
    if (_modCrm) CrmScope.instance.ensureStatus();
    // Ô Báo cáo (ứng dụng lõi như Lịch biểu) chỉ hiện khi `/reports/capabilities` trả 200 (có quyền `report.access`).
    ReportScope.instance.capabilities.addListener(_onReportCapsChanged);
    ReportScope.instance.ensureCapabilities();
    // Ô Mail (ứng dụng lõi) chỉ hiện khi `/mail/status` trả 200 (có quyền `mail.use`).
    MailScope.instance.status.addListener(_onReportCapsChanged);
    MailScope.instance.ensureStatus();
    _loadNasEnabled();
  }

  void _onReportCapsChanged() {
    if (mounted) setState(() {});
  }

  /// Kho NAS bật cho công ty (web: `status.nasEnabled`). Chỉ hỏi khi người dùng có phân hệ Hồ sơ & Tài liệu.
  bool _nasEnabled = false;
  bool _nasAsked = false;

  Future<void> _loadNasEnabled() async {
    if (_nasAsked || !_mod('shared')) return;
    _nasAsked = true;
    final on = await SharedRepository.instance.nasEnabled();
    if (mounted && on != _nasEnabled) setState(() => _nasEnabled = on);
  }

  @override
  void didUpdateWidget(covariant HomeMobileModulesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_modCrm && CrmScope.instance.status.value == null) CrmScope.instance.ensureStatus();
    _loadNasEnabled();
  }

  void _onFinanceCapsChanged() {
    if (mounted) setState(() {});
  }

  void _onCrmStatusChanged() {
    if (mounted) setState(() {});
  }

  void _onAssistantChanged() {
    if (mounted) setState(() {});
  }

  /// Mục Tài chính theo quyền (web `canOpenPage`); chưa tải được quyền thì ẩn cả Dashboard.
  bool _financeVisible(FinancePage page) {
    if (!_modFinance) return false;
    return page.canOpen(FinanceScope.instance.capabilities.value);
  }

  @override
  void dispose() {
    AssistantIdentity.instance.removeListener(_onAssistantChanged);
    FinanceScope.instance.capabilities.removeListener(_onFinanceCapsChanged);
    CrmScope.instance.status.removeListener(_onCrmStatusChanged);
    ReportScope.instance.capabilities.removeListener(_onReportCapsChanged);
    MailScope.instance.status.removeListener(_onReportCapsChanged);
    _moduleSearchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Sections not shown on mobile.
  static const _hiddenSections = {
    'BẢO TRÌ & THIẾT BỊ',
    'CHẤT LƯỢNG ĐIỆN & CSKH',
  };

  bool _mod(String key) {
    if (widget.modules.isEmpty) return true;
    final k = key.toLowerCase();
    return widget.modules.any((m) {
      final mk = m.key.toLowerCase();
      if (k == 'hrm') {
        return (mk == 'hrm' ||
                mk == 'human-resource' ||
                mk == 'human_resource' ||
                mk.contains('hrm')) &&
            (m.isActive == true);
      }
      return (mk == k || mk.replaceAll('-', '_') == k.replaceAll('-', '_')) &&
          (m.isActive == true);
    });
  }

  bool get _modProcedure => _mod('procedure-engine') || _mod('procedure');
  bool get _modFinance =>
      _mod('finance') ||
      _mod('financial') ||
      _mod('tai-chinh') ||
      _mod('taichinh') ||
      widget.modules.isEmpty;
  bool get _modInventory =>
      _mod('inventory') ||
      _mod('warehouse') ||
      _mod('kho') ||
      _mod('supply-chain') ||
      widget.modules.isEmpty;

  bool get _modCrm => _mod('crm') || _mod('sales');

  /// Ô CRM (web `visibleCrmPages` + menu ẩn tới khi biết quyền): module CRM có, đã tải được trạng thái, trang được
  /// thấy theo quyền và màn mobile đã dựng ([CrmRoutes.isReady]).
  bool _crmVisible(CrmView view) {
    if (!_modCrm || !CrmRoutes.isReady(view)) return false;
    final status = CrmScope.instance.status.value;
    return status != null && isCrmViewVisible(view, status.capabilities);
  }

  Map<String, dynamic> _crmItem(CrmView view) {
    final page = crmPageOf(view);
    return {
      'title': page.label,
      'slot': page.slot,
      'visible': _crmVisible(view),
      'icon': page.icon,
      'imageAsset': page.imageAsset,
      'bg': page.tint,
      'iconColor': page.iconColor,
      'onTap': () => CrmRoutes.open(context, view),
    };
  }

  /// HRM menu item: the HRM module is available AND the user holds a permission of that web page.
  bool _hrm(String path) => _mod('hrm') && HrmCapabilities.instance.pageAllowed(path);
  bool _hrmTab(String path, String tab) => _mod('hrm') && HrmCapabilities.instance.tabAllowed(path, tab);

  bool _canPunch(AuthProvider auth, HrmCapabilities hrmCaps) {
    if (!_mod('hrm')) return false;
    return hrmCaps.loaded && hrmCaps.canPunch;
  }

  bool get _showOrg => false;
  bool get _showAdmin => false;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    context.watch<HrmCapabilities>();
    final canShowInventory = (auth.isTenantAdmin == true) || (auth.isPlatformAdmin == true) || _modInventory;
    final showApps = true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Bar with Drawer button
              Padding(
                padding: const EdgeInsets.only(left: 2, right: 2, bottom: 12, top: 2),
                child: Row(
                  children: [
                    Builder(
                      builder: (ctx) => InkWell(
                        onTap: () => Scaffold.of(ctx).openDrawer(),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          margin: const EdgeInsets.only(right: 10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: WebPalette.neutral200),
                          ),
                          child: BrandSlotIcon.lucide(MobileIconSlots.homeMenu, LucideIcons.menu, size: 20, color: WebPalette.neutral800),
                        ),
                      ),
                    ),
                    const Text(
                      'Menu Phân hệ',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                        color: WebPalette.neutral900,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ],
                ),
              ),

              // Search Bar
              Container(
                margin: const EdgeInsets.only(bottom: 12),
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
                child: TextField(
                  controller: _moduleSearchController,
                  onChanged: (val) => setState(() => _moduleSearchQuery = val),
                  onTapOutside: (_) => FocusScope.of(context).unfocus(),
                  style: const TextStyle(fontSize: 14, color: WebPalette.neutral900),
                  decoration: InputDecoration(
                    hintText: 'Tìm kiếm phân hệ, chức năng...',
                    hintStyle: const TextStyle(fontSize: 13.5, color: WebPalette.neutral400),
                    prefixIcon: const Icon(LucideIcons.search, color: WebPalette.neutral500, size: 21),
                    suffixIcon: _moduleSearchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(LucideIcons.x, color: WebPalette.neutral400, size: 18),
                            onPressed: () {
                              _moduleSearchController.clear();
                              setState(() => _moduleSearchQuery = '');
                            },
                          )
                        : null,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  ),
                ),
              ),

              // View Mode Switcher: [Ứng dụng] [Danh sách]
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildCategoryPill(
                      id: 'APPS',
                      label: 'modules_menu.apps'.tr(),
                      icon: LucideIcons.layoutGrid,
                      slot: MobileIconSlots.modulesViewGrid,
                    ),
                    const SizedBox(width: 8),
                    _buildCategoryPill(
                      id: 'LIST',
                      label: 'modules_menu.list'.tr(),
                      icon: LucideIcons.layoutList,
                      slot: MobileIconSlots.modulesViewList,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            key: const PageStorageKey<String>('home_mobile_modules_scroll'),
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [

          // ==========================================
          // MỤC LỚN 1: ỨNG DỤNG / DANH SÁCH
          // ==========================================
          if (showApps) ...[
            // 1. CÔNG VIỆC
            _buildMenuSection(
              title: 'home.modules.sec_workplace'.tr(),
              items: [
                {
                  'title': 'Công việc của tôi',
                  'slot': MobileIconSlots.sidebarWorkspaceMyWork,
                  'visible': _mod('workspace'),
                  'icon': LucideIcons.list,
                  'imageAsset': 'assets/images/icons/sidebar_workspace_tasks.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WorkspaceScreen(initialTab: 0))),
                },
                {
                  'title': 'Công việc khác',
                  'slot': MobileIconSlots.sidebarWorkspaceTasks,
                  'visible': _mod('workspace'),
                  'icon': LucideIcons.clipboardList,
                  'imageAsset': 'assets/images/icons/dashboard_work_todo.png',
                  'bg': WebPalette.success50Xecfdf5, // Emerald 50
                  'iconColor': WebPalette.success600X059669,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WorkspaceScreen(initialTab: 1))),
                },
                {
                  'title': 'Dự án',
                  'slot': MobileIconSlots.sidebarWorkspaceProjects,
                  'visible': _mod('workspace'),
                  'icon': LucideIcons.briefcase,
                  'imageAsset': 'assets/images/icons/sidebar_workspace_projects.png',
                  'bg': WebPalette.primary50, // Amber 50
                  'iconColor': WebPalette.warning600Xd97706,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WorkspaceScreen(initialTab: 2))),
                },
                {
                  'title': 'Tài liệu',
                  'slot': MobileIconSlots.sidebarWorkspaceDocuments,
                  'visible': _mod('workspace'),
                  'icon': LucideIcons.fileText,
                  'imageAsset': 'assets/images/icons/sidebar_shared_library.png',
                  'bg': WebPalette.neutral100Xf0fdf4, // Green 50
                  'iconColor': WebPalette.success500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WorkspaceScreen(initialTab: 4))),
                },
                {
                  'title': 'Báo cáo',
                  'slot': MobileIconSlots.workspaceReports,
                  'visible': _mod('workspace'),
                  'icon': LucideIcons.chartColumn,
                  'imageAsset': 'assets/images/icons/nav_reports.png',
                  'bg': WebPalette.neutral50Xfaf5ff, // Purple 50
                  'iconColor': const Color(0xFF9333EA),
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WorkspaceScreen(initialTab: 5))),
                },
                {
                  'title': 'Khách hàng & HĐ',
                  'slot': MobileIconSlots.workspaceCustomers,
                  'visible': _mod('workspace'),
                  'icon': LucideIcons.handshake,
                  'imageAsset': 'assets/images/icons/sidebar_crm_leads.png',
                  'bg': WebPalette.neutral100Xeef2ff, // Indigo 50
                  'iconColor': WebPalette.info500X4f46e5,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WorkspaceScreen(initialTab: 3))),
                },
              ],
            ),

            // 2. QUẢN TRỊ NHÂN SỰ (Nhân sự & Công)
            _buildMenuSection(
              title: 'home.modules.sec_hrm'.tr(),
              items: [
                // Tổng quan & Chấm công nhanh
                {
                  'title': 'Bàn làm việc',
                  'slot': MobileIconSlots.hrmDashboard,
                  'visible': _hrm('/'),
                  'icon': LucideIcons.layoutGrid,
                  'imageAsset': 'assets/images/icons/nav_dashboard.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'dashboard'))),
                },
                {
                  'title': 'Chấm công GPS',
                  'slot': MobileIconSlots.hrmPunch,
                  'visible': _canPunch(auth, context.watch<HrmCapabilities>()),
                  'icon': LucideIcons.fingerprint,
                  'imageAsset': 'assets/images/icons/sidebar_hrm_gps.png',
                  'bg': WebPalette.success50Xecfdf5, // Emerald 50
                  'iconColor': WebPalette.success600X059669,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AttendanceScreen(initialTabIndex: 0))),
                },
                {
                  'title': 'Giám sát chấm công',
                  'slot': MobileIconSlots.sidebarHrmAttendanceMonitor,
                  'visible': _hrm('/attendance-monitor'),
                  'icon': LucideIcons.activity,
                  'imageAsset': 'assets/images/icons/sidebar_hrm_attendance_monitor.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info700X0284c7,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AttendanceMonitorScreen())),
                },
                {
                  'title': 'Đơn từ cần xử lý',
                  'slot': MobileIconSlots.sidebarHrmApprovals,
                  'visible': _hrm('/approvals'),
                  'icon': LucideIcons.clipboardCheck,
                  'imageAsset': 'assets/images/icons/sidebar_hrm_approvals.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'requests'))),
                },

                // Cá nhân
                {
                  'title': 'Bảng công của tôi',
                  'slot': MobileIconSlots.sidebarHrmMyWork,
                  'visible': _hrm('/my-work'),
                  'icon': LucideIcons.clock,
                  'imageAsset': 'assets/images/icons/sidebar_hrm_my_work.png',
                  'bg': WebPalette.neutral100Xf0fdf4, // Emerald 50
                  'iconColor': WebPalette.success600X059669,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AttendanceScreen(initialTabIndex: 1))),
                },
                {
                  'title': 'Phép của tôi',
                  'slot': MobileIconSlots.hrmMyLeave,
                  'visible': context.watch<HrmCapabilities>().can('hrm.self.leave'),
                  'icon': LucideIcons.calendarCheck,
                  'imageAsset': 'assets/images/icons/sidebar_hrm_leave.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info700X0284c7,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyLeaveScreen())),
                },
                {
                  'title': 'Đơn từ của tôi',
                  'slot': MobileIconSlots.sidebarHrmRequests,
                  'visible': _hrm('/requests'),
                  'icon': LucideIcons.fileText,
                  'imageAsset': 'assets/images/icons/sidebar_hrm_requests.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MyRequestsScreen())),
                },
                {
                  'title': 'Hồ sơ & Thu nhập',
                  'slot': MobileIconSlots.sidebarHrmProfile,
                  'visible': _hrm('/profile'),
                  'icon': LucideIcons.circleUser,
                  'imageAsset': 'assets/images/icons/sidebar_hrm_profile.png',
                  'bg': WebPalette.neutral100Xeef2ff, // Indigo 50
                  'iconColor': WebPalette.info500X4f46e5,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileIncomeScreen())),
                },
                {
                  'title': 'Tài khoản & Mật khẩu',
                  'slot': MobileIconSlots.navAccount,
                  'visible': _mod('hrm'),
                  'icon': LucideIcons.userCog,
                  'imageAsset': 'assets/images/icons/sidebar_hrm_account.png',
                  'bg': WebPalette.neutral100Xf0fdf4, // Green 50
                  'iconColor': WebPalette.success500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AccountScreen())),
                },

                // Quản lý
                {
                  'title': 'Nhân sự',
                  'slot': MobileIconSlots.hrmEmployees,
                  'visible': _hrm('/employees'),
                  'icon': LucideIcons.users,
                  'imageAsset': 'assets/images/icons/nav_users.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'employees'))),
                },
                {
                  'title': 'Bảng công tổng hợp',
                  'slot': MobileIconSlots.sidebarHrmTimekeeping,
                  'visible': _hrm('/timekeeping'),
                  'icon': LucideIcons.calendarCog,
                  'imageAsset': 'assets/images/icons/sidebar_hrm_timekeeping.png',
                  'bg': WebPalette.neutral100Xf0fdf4, // Green 50
                  'iconColor': WebPalette.success500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'timesheet'))),
                },
                {
                  'title': 'Quỹ phép năm',
                  'slot': MobileIconSlots.sidebarHrmLeave,
                  'visible': _hrm('/leave'),
                  'icon': LucideIcons.calendarRange,
                  'imageAsset': 'assets/images/icons/sidebar_hrm_leave.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LeaveBalancesScreen())),
                },
                {
                  'title': 'Lương và chi trả',
                  'slot': MobileIconSlots.sidebarHrmPayroll,
                  'visible': _hrm('/payroll'),
                  'icon': LucideIcons.trendingUp,
                  'imageAsset': 'assets/images/icons/sidebar_hrm_payroll.png',
                  'bg': WebPalette.primary50, // Amber 50
                  'iconColor': WebPalette.warning600Xd97706,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'payroll'))),
                },
              ],
            ),

            // 3. QUY TRÌNH (PROCEDURE ENGINE)
            _buildMenuSection(
              title: 'QUY TRÌNH',
              items: [
                {
                  'title': 'Tổng quan',
                  'slot': MobileIconSlots.procedureOverview,
                  'visible': _modProcedure,
                  'icon': LucideIcons.layoutDashboard,
                  'imageAsset': 'assets/images/icons/sidebar_procedure_workspace.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProcedureScreen(initialTab: 0))),
                },
                {
                  'title': 'Hồ sơ xử lý',
                  'slot': MobileIconSlots.sidebarProcedureWorkspace,
                  'visible': _modProcedure,
                  'icon': LucideIcons.clipboardList,
                  'imageAsset': 'assets/images/icons/dashboard_procedure_tasks.png',
                  'bg': WebPalette.success50Xecfdf5, // Emerald 50
                  'iconColor': WebPalette.success600X059669,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProcedureScreen(initialTab: 1))),
                },
                {
                  'title': 'procedure.rcsi.title'.tr(),
                  'slot': MobileIconSlots.sidebarProcedureRaci,
                  'visible': _modProcedure,
                  'icon': LucideIcons.table2,
                  'imageAsset': 'assets/images/icons/sidebar_procedure_raci.png',
                  'bg': WebPalette.neutral100Xf5f3ff, // Violet 50
                  'iconColor': const Color(0xFF7C3AED),
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RcsiScreen())),
                },
              ],
            ),

            // 4. TÀI CHÍNH (FINANCE)
            _buildMenuSection(
              title: 'TÀI CHÍNH',
              items: [
                {
                  'title': 'finance.nav.dashboard'.tr(),
                  'slot': MobileIconSlots.financeOverview,
                  'visible': _financeVisible(FinancePage.dashboard),
                  'icon': LucideIcons.layoutDashboard,
                  'imageAsset': 'assets/images/icons/sidebar_finance_overview.png',
                  'bg': WebPalette.neutral100Xf5f3ff, // Violet 50
                  'iconColor': const Color(0xFF7C3AED), // Violet 600
                  'onTap': () => FinanceRoutes.openPage(context, FinancePage.dashboard),
                },
                {
                  'title': 'finance.nav.receipts'.tr(),
                  'slot': MobileIconSlots.sidebarFinanceReceipts,
                  'visible': _financeVisible(FinancePage.receipts),
                  'icon': LucideIcons.arrowDown,
                  'imageAsset': 'assets/images/icons/sidebar_finance_receipts.png',
                  'bg': WebPalette.success50Xecfdf5, // Emerald 50
                  'iconColor': WebPalette.success600X059669, // Emerald 600
                  'onTap': () => FinanceRoutes.openPage(context, FinancePage.receipts),
                },
                {
                  'title': 'finance.nav.payments'.tr(),
                  'slot': MobileIconSlots.sidebarFinancePayments,
                  'visible': _financeVisible(FinancePage.payments),
                  'icon': LucideIcons.arrowUp,
                  'imageAsset': 'assets/images/icons/sidebar_finance_payments.png',
                  'bg': WebPalette.danger50Xfff1f2, // Rose 50
                  'iconColor': WebPalette.danger500Xe11d48, // Rose 600
                  'onTap': () => FinanceRoutes.openPage(context, FinancePage.payments),
                },
                {
                  'title': 'finance.nav.transfers'.tr(),
                  'slot': MobileIconSlots.sidebarFinanceTransfers,
                  'visible': _financeVisible(FinancePage.transfers),
                  'icon': LucideIcons.arrowLeftRight,
                  'imageAsset': 'assets/images/icons/sidebar_finance_transfers.png',
                  'bg': WebPalette.neutral100Xf0f9ff, // Sky 50
                  'iconColor': WebPalette.info700X0284c7, // Sky 600
                  'onTap': () => FinanceRoutes.openPage(context, FinancePage.transfers),
                },
                {
                  'title': 'finance.nav.accounts'.tr(),
                  'slot': MobileIconSlots.sidebarFinanceAccounts,
                  'visible': _financeVisible(FinancePage.accounts),
                  'icon': LucideIcons.wallet,
                  'imageAsset': 'assets/images/icons/sidebar_finance_accounts.png',
                  'bg': WebPalette.neutral100Xeef2ff, // Indigo 50
                  'iconColor': WebPalette.info500X4f46e5, // Indigo 600
                  'onTap': () => FinanceRoutes.openPage(context, FinancePage.accounts),
                },
                {
                  'title': 'finance.nav.reports'.tr(),
                  'slot': MobileIconSlots.financeReports,
                  'visible': _financeVisible(FinancePage.reports),
                  'icon': LucideIcons.chartPie,
                  'imageAsset': 'assets/images/icons/sidebar_finance_reports.png',
                  'bg': WebPalette.primary50, // Amber 50
                  'iconColor': WebPalette.warning600Xd97706, // Amber 600
                  'onTap': () => FinanceRoutes.openPage(context, FinancePage.reports),
                },
              ],
            ),

            // 5. VĂN THƯ
            _buildMenuSection(
              title: 'VĂN THƯ',
              items: [
                {
                  'title': 'Tổng quan',
                  'slot': MobileIconSlots.correspondenceOverview,
                  'visible': true,
                  'icon': LucideIcons.layoutDashboard,
                  'imageAsset': 'assets/images/icons/sidebar_correspondence_overview.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CorrespondenceOverviewScreen())),
                },
                {
                  'title': 'Cần tôi xử lý',
                  'slot': MobileIconSlots.sidebarCorrespondenceMine,
                  'visible': true,
                  'icon': LucideIcons.squareUser,
                  'imageAsset': 'assets/images/icons/sidebar_correspondence_mine.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Sky 50
                  'iconColor': WebPalette.info700X0284c7,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CorrespondenceMineScreen())),
                },
                {
                  'title': 'Theo dõi đôn đốc',
                  'slot': MobileIconSlots.sidebarCorrespondenceTracking,
                  'visible': true,
                  'icon': LucideIcons.bellRing,
                  'imageAsset': 'assets/images/icons/sidebar_correspondence_tracking.png',
                  'bg': WebPalette.primary50, // Amber 50
                  'iconColor': WebPalette.warning600Xd97706,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CorrespondenceTrackingScreen())),
                },
                {
                  'title': 'Công văn đến',
                  'slot': MobileIconSlots.sidebarCorrespondenceIncoming,
                  'visible': true,
                  'icon': LucideIcons.inbox,
                  'imageAsset': 'assets/images/icons/sidebar_correspondence_incoming.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CorrespondenceIncomingScreen())),
                },
                {
                  'title': 'Công văn đi',
                  'slot': MobileIconSlots.sidebarCorrespondenceOutgoing,
                  'visible': true,
                  'icon': LucideIcons.send,
                  'imageAsset': 'assets/images/icons/sidebar_correspondence_outgoing.png',
                  'bg': WebPalette.success50Xecfdf5, // Emerald 50
                  'iconColor': WebPalette.success600X059669,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CorrespondenceOutgoingScreen())),
                },
                {
                  'title': 'Kho lưu trữ',
                  'slot': MobileIconSlots.sidebarCorrespondenceArchive,
                  'visible': true,
                  'icon': LucideIcons.archive,
                  'imageAsset': 'assets/images/icons/sidebar_correspondence_archive.png',
                  'bg': WebPalette.neutral50Xfaf5ff, // Purple 50
                  'iconColor': const Color(0xFF9333EA),
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CorrespondenceArchiveScreen())),
                },
                {
                  'title': 'Báo cáo',
                  'slot': MobileIconSlots.correspondenceReports,
                  'visible': true,
                  'icon': LucideIcons.chartColumn,
                  'imageAsset': 'assets/images/icons/sidebar_correspondence_reports.png',
                  'bg': WebPalette.neutral100Xf0fdf4, // Green 50
                  'iconColor': WebPalette.success500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CorrespondenceReportScreen())),
                },
              ],
            ),

            // 6. KHO & TÀI SẢN
            _buildMenuSection(
              title: 'home.modules.sec_inventory'.tr(),
              items: [
                {
                  'title': 'Tổng quan',
                  'slot': MobileIconSlots.inventoryOverview,
                  'visible': canShowInventory,
                  'icon': LucideIcons.layoutDashboard,
                  'imageAsset': 'assets/images/icons/module_inventory.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InventoryOverviewScreen())),
                },
                {
                  'title': 'Kho hàng',
                  'slot': MobileIconSlots.sidebarInventoryStock,
                  'visible': canShowInventory,
                  'icon': LucideIcons.warehouse,
                  'imageAsset': 'assets/images/icons/sidebar_inventory_stock.png',
                  'bg': WebPalette.success50Xecfdf5, // Emerald 50
                  'iconColor': WebPalette.success600X059669,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InventoryItemsScreen())),
                },
                {
                  'title': 'Cây tài sản',
                  'slot': MobileIconSlots.sidebarInventoryAssetsTree,
                  'visible': canShowInventory,
                  'icon': LucideIcons.network,
                  'imageAsset': 'assets/images/icons/sidebar_inventory_assets_tree.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InventoryAssetsScreen(initialTab: 1))),
                },
                {
                  'title': 'Tài sản',
                  'slot': MobileIconSlots.sidebarInventoryCustody,
                  'visible': canShowInventory,
                  'icon': LucideIcons.hardDrive,
                  'imageAsset': 'assets/images/icons/sidebar_inventory_custody.png',
                  'bg': WebPalette.neutral100Xeef2ff, // Indigo 50
                  'iconColor': WebPalette.info500X4f46e5,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InventoryAssetsScreen(initialTab: 0))),
                },
                {
                  'title': 'Báo cáo kho',
                  'slot': MobileIconSlots.inventoryReports,
                  'visible': canShowInventory,
                  'icon': LucideIcons.chartColumn,
                  'imageAsset': 'assets/images/icons/nav_reports.png',
                  'bg': WebPalette.neutral100Xf0fdf4, // Green 50
                  'iconColor': WebPalette.success500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InventoryReportsScreen())),
                },
                {
                  'title': 'Cài đặt',
                  'visible': false,
                  'icon': LucideIcons.slidersHorizontal,
                  'imageAsset': 'assets/images/icons/nav_settings.png',
                  'bg': WebPalette.neutral100, // Slate 50
                  'iconColor': WebPalette.neutral600,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InventorySettingsScreen())),
                },
              ],
            ),

            // 7. KINH DOANH (KHÁCH HÀNG & BÁN HÀNG — 2 card theo kCrmSections)
            for (final section in kCrmSections)
              _buildMenuSection(
                title: section.id == CrmSectionId.care
                    ? 'home.modules.sec_crm_care'.tr()
                    : 'home.modules.sec_crm_sales'.tr(),
                items: [
                  for (final view in section.views) _crmItem(view),
                ],
              ),

            // 8. BẢO TRÌ (BẢO TRÌ PHÒNG NGỪA)
            _buildMenuSection(
              title: 'home.modules.sec_maintenance'.tr(),
              items: [
                {
                  'title': 'Tổng quan',
                  'slot': MobileIconSlots.maintenanceOverview,
                  'visible': true,
                  'icon': LucideIcons.layoutDashboard,
                  'imageAsset': 'assets/images/icons/module_maintenance.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MaintenanceScreen(view: 'dashboard'))),
                },
                {
                  'title': 'Ma trận bảo trì',
                  'slot': MobileIconSlots.sidebarMaintenanceMatrix,
                  'visible': true,
                  'icon': LucideIcons.layoutGrid,
                  'imageAsset': 'assets/images/icons/sidebar_maintenance_matrix.png',
                  'bg': WebPalette.success50Xecfdf5, // Emerald 50
                  'iconColor': WebPalette.success600X059669,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MaintenanceScreen(view: 'matrix'))),
                },
                {
                  'title': 'Lịch bảo trì',
                  'slot': MobileIconSlots.sidebarMaintenanceSchedules,
                  'visible': true,
                  'icon': LucideIcons.calendarDays,
                  'imageAsset': 'assets/images/icons/sidebar_maintenance_schedules.png',
                  'bg': WebPalette.primary50, // Amber 50
                  'iconColor': WebPalette.warning600Xd97706,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MaintenanceScreen(view: 'schedules'))),
                },
                {
                  'title': 'Phiếu phát sinh',
                  'slot': MobileIconSlots.sidebarMaintenanceOccurrences,
                  'visible': true,
                  'icon': LucideIcons.triangleAlert,
                  'imageAsset': 'assets/images/icons/sidebar_maintenance_occurrences.png',
                  'bg': WebPalette.danger50Xfff1f2, // Rose 50
                  'iconColor': WebPalette.danger500Xe11d48,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MaintenanceScreen(view: 'occurrences'))),
                },
                {
                  'title': 'Lịch sử',
                  'slot': MobileIconSlots.sidebarMaintenanceHistory,
                  'visible': true,
                  'icon': LucideIcons.history,
                  'imageAsset': 'assets/images/icons/sidebar_maintenance_history.png',
                  'bg': WebPalette.neutral50Xfaf5ff, // Purple 50
                  'iconColor': const Color(0xFF9333EA),
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MaintenanceScreen(view: 'history'))),
                },
              ],
            ),

            // (Mục KHÁCH HÀNG — ERP Connect — đã bỏ 24/12: chat với khách, bộ lọc Của tôi / Chờ nhận / Tất cả / Đã xong và công cụ (danh bạ,
            // cài đặt…) nằm ở tab Khách hàng của khung Chat. Định nghĩa ô biểu tượng `MobileIconSlots.connect*` vẫn giữ vì cấu hình
            // biểu tượng của công ty có thể đã lưu theo mã ô.)

            // 9. TIỆN ÍCH (Gồm các mục của Tiện ích & Tính năng khác và Quản trị danh tính & truy cập)
            _buildMenuSection(
              title: 'TIỆN ÍCH',
              items: [
                {
                  'title': AssistantIdentity.instance.name,
                  'slot': MobileIconSlots.moduleAssistant,
                  'icon': LucideIcons.sparkles,
                  'imageAsset': 'assets/images/icons/module_assistant.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Sky 50
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AssistantChatScreen())),
                },
                {
                  'title': 'Ứng dụng phân hệ',
                  'slot': MobileIconSlots.navApplications,
                  'icon': LucideIcons.package,
                  'imageAsset': 'assets/images/icons/nav_applications.png',
                  'bg': WebPalette.neutral100Xf0fdf4, // Green 50
                  'iconColor': WebPalette.success500,
                  'onTap': () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const EnterpriseApplicationsScreen(),
                    ),
                  ),
                },
                {
                  // Phân hệ Hồ sơ & Tài liệu (web: tab Tài liệu công ty). Quyền trong từng thư mục do máy chủ quyết định.
                  'title': 'Tài liệu công ty',
                  'slot': MobileIconSlots.sidebarSharedLibrary,
                  'visible': _mod('shared'),
                  'icon': LucideIcons.folderOpen,
                  'imageAsset': 'assets/images/icons/sidebar_shared_library.png',
                  'bg': WebPalette.neutral100, // Slate 50
                  'iconColor': WebPalette.neutral700,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SharedDocumentsScreen())),
                },
                {
                  // Như web: tab Kho NAS chỉ hiện khi NAS được bật cho công ty; tài khoản NAS và thư mục được vào do máy chủ trả.
                  'title': 'Kho NAS',
                  'slot': MobileIconSlots.sidebarSharedNas,
                  'visible': _mod('shared') && _nasEnabled,
                  'icon': LucideIcons.server,
                  'bg': WebPalette.neutral100Xf0f9ff,
                  'iconColor': WebPalette.info700X0284c7,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SharedNasScreen())),
                },
                {
                  // Cỡ chữ + font chữ của riêng mình (mọi tài khoản đều có), tìm được bằng "cá nhân".
                  'title': 'personal.title'.tr(),
                  'slot': MobileIconSlots.navAppearance,
                  'icon': LucideIcons.type,
                  'bg': WebPalette.neutral100Xf0f9ff,
                  'iconColor': WebPalette.info700X0284c7,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PersonalizationScreen())),
                },
                {
                  'title': 'Tài khoản người dùng',
                  'slot': MobileIconSlots.navUsers,
                  'visible': auth.canViewUsers,
                  'icon': LucideIcons.users,
                  'imageAsset': 'assets/images/icons/nav_users.png',
                  'bg': WebPalette.neutral100, // Slate 50
                  'iconColor': WebPalette.neutral900,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const UserManagementScreen())),
                },
                {
                  'title': 'Vai trò & phân quyền',
                  'slot': MobileIconSlots.navAuthorization,
                  'visible': auth.canViewRoles,
                  'icon': LucideIcons.shieldCheck,
                  'imageAsset': 'assets/images/icons/nav_authorization.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RolePermissionScreen())),
                },
                {
                  'title': 'Lịch biểu',
                  'slot': MobileIconSlots.moduleCalendar,
                  'visible': auth.canViewCalendar,
                  'icon': LucideIcons.calendarDays,
                  'imageAsset': 'assets/images/icons/sidebar_maintenance_schedules.png',
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info700X0284c7,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CalendarScreen())),
                },
                {
                  // Ứng dụng lõi Mail (web `/mail`): đọc, gửi thư công ty qua IMAP/SMTP; cấu hình máy chủ chỉ ở web.
                  'title': 'Mail',
                  'slot': MobileIconSlots.moduleMail,
                  'visible': MailScope.instance.status.value != null,
                  'icon': LucideIcons.mail,
                  'bg': WebPalette.neutral100Xf0f9ff,
                  'iconColor': WebPalette.info700X0284c7,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MailScreen())),
                },
                {
                  // Ứng dụng lõi Báo cáo tuỳ biến (web `/reports`): chỉ xem trên mobile.
                  'title': 'Báo cáo',
                  'slot': MobileIconSlots.moduleReport,
                  'visible': ReportScope.instance.capabilities.value != null,
                  'icon': LucideIcons.chartColumn,
                  'bg': WebPalette.neutral100Xf0f9ff,
                  'iconColor': WebPalette.info700X0284c7,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReportListScreen())),
                },
                {
                  'title': 'Lịch & Thông báo',
                  'visible': false,
                  'icon': LucideIcons.calendarClock,
                  'bg': WebPalette.neutral100Xeff6ff,
                  'iconColor': WebPalette.info700X0284c7,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'schedule'))),
                },
                {
                  'title': 'Người phụ thuộc',
                  'visible': false,
                  'icon': LucideIcons.users,
                  'bg': WebPalette.primary50,
                  'iconColor': WebPalette.warning600Xd97706,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'dependents'))),
                },
                {
                  'title': 'Quản lý Ca làm',
                  'visible': false,
                  'icon': LucideIcons.clock,
                  'bg': WebPalette.primary50,
                  'iconColor': WebPalette.warning600Xd97706,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'shifts'))),
                },
                {
                  'title': 'Xử lý Đơn từ',
                  'visible': false,
                  'icon': LucideIcons.clipboardCheck,
                  'bg': WebPalette.neutral100Xf5f3ff,
                  'iconColor': const Color(0xFF7C3AED),
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'approvals'))),
                },
                {
                  'title': 'Tiền lương & Chi trả',
                  'visible': false,
                  'icon': LucideIcons.wallet,
                  'bg': WebPalette.neutral100Xeff6ff,
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'payroll'))),
                },
                {
                  'title': 'Ứng & Thu hồi lương',
                  'visible': false,
                  'icon': LucideIcons.receiptText,
                  'bg': WebPalette.warning50Xfff7ed,
                  'iconColor': WebPalette.warning500Xea580c,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'advances'))),
                },
                {
                  'title': 'Chính sách & Cấu hình',
                  'visible': false,
                  'icon': LucideIcons.slidersHorizontal,
                  'bg': WebPalette.neutral50,
                  'iconColor': WebPalette.neutral600,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'config'))),
                },
                {
                  'title': 'Hệ thống & Tích hợp',
                  'visible': false,
                  'icon': LucideIcons.network,
                  'bg': WebPalette.neutral100Xeef2ff,
                  'iconColor': WebPalette.info500X4f46e5,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'integrations'))),
                },
              ],
            ),
          ],

          // ==========================================
          // MỤC LỚN 2: TỔ CHỨC & BỘ MÁY
          // ==========================================
          if (_showOrg) ...[
            _buildMenuSection(
              title: 'TỔ CHỨC & BỘ MÁY',
              items: [
                {
                  'title': 'Sơ đồ tổ chức',
                  'visible': auth.canViewOrganization,
                  'icon': LucideIcons.workflow,
                  'bg': WebPalette.success50Xecfdf5, // Emerald 50
                  'iconColor': WebPalette.success600X059669,
                  'onTap': widget.onSelectOrgChart,
                },
                {
                  'title': 'Cây cơ cấu phòng ban',
                  'visible': auth.canViewOrganization,
                  'icon': LucideIcons.network,
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info500,
                  'onTap': widget.onSelectOrgChart,
                },
                {
                  'title': 'Bổ nhiệm nhân sự',
                  'visible': _hrmTab('/employees', 'decisions'),
                  'icon': LucideIcons.users,
                  'bg': WebPalette.neutral100Xeef2ff, // Indigo 50
                  'iconColor': WebPalette.info500X4f46e5,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'employees'))),
                },
              ],
            ),
          ],

          // ==========================================
          // MỤC LỚN 3: QUẢN TRỊ
          // ==========================================
          if (_showAdmin) ...[
            _buildMenuSection(
              title: 'QUẢN TRỊ DANH TÍNH & TRUY CẬP',
              items: [
                {
                  'title': 'Tài khoản người dùng',
                  'visible': auth.canViewUsers,
                  'icon': LucideIcons.users,
                  'bg': WebPalette.neutral100, // Slate 50
                  'iconColor': WebPalette.neutral900,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const UserManagementScreen())),
                },
                {
                  'title': 'Vai trò & phân quyền',
                  'visible': auth.canViewRoles,
                  'icon': LucideIcons.shieldCheck,
                  'bg': WebPalette.neutral100Xeff6ff, // Blue 50
                  'iconColor': WebPalette.info500,
                  'onTap': () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RolePermissionScreen())),
                },
              ],
            ),
          ],

          const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCategoryPill({
    required String id,
    required String label,
    required IconData icon,
    String? slot,
  }) {
    final isSelected = _selectedCategory == id;
    return InkWell(
      onTap: () => setState(() => _selectedCategory = id),
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? WebPalette.neutral900 : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? WebPalette.neutral900 : WebPalette.neutral200,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            BrandSlotIcon.lucide(
              slot,
              icon,
              size: 14,
              color: isSelected ? Colors.white : WebPalette.neutral500,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? Colors.white : WebPalette.neutral700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Chiều cao nhãn 2 dòng (cỡ 12, giãn dòng 1.25) theo cỡ chữ đang dùng; 32 ở cỡ thường.
  static double _gridLabelHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(12) * 1.25 * 2 + 2;

  Widget _buildMenuSection({
    required String title,
    required List<Map<String, dynamic>> items,
  }) {
    if (_hiddenSections.contains(title)) return const SizedBox.shrink();
    items = items.where((it) => it['visible'] != false).toList();
    final query = _moduleSearchQuery.trim().toLowerCase();
    final isSectionMatch = query.isNotEmpty && title.toLowerCase().contains(query);
    final filteredItems = query.isEmpty
        ? items
        : items.where((it) {
            if (isSectionMatch) return true;
            final label = (it['title'] as String).toLowerCase();
            return label.contains(query);
          }).toList();

    if (filteredItems.isEmpty) {
      return const SizedBox.shrink();
    }

    final isListView = _selectedCategory == 'LIST';

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: isListView
          ? const EdgeInsets.fromLTRB(16, 16, 16, 8)
          : const EdgeInsets.fromLTRB(16, 18, 16, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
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
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: WebPalette.neutral900,
                ),
              ),
              if (isListView)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: WebPalette.neutral100,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${filteredItems.length}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: WebPalette.neutral500,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (!isListView)
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filteredItems.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 18,
                crossAxisSpacing: 10,
                // Ô = đệm 4 + biểu tượng 54 + cách 8 + nhãn 2 dòng (nở theo cỡ chữ) + dư.
                mainAxisExtent: 4 + 54 + 8 + _gridLabelHeight(context) + 4,
              ),
              itemBuilder: (context, index) {
                final item = filteredItems[index];
                final label = item['title'] as String;
                final icon = item['icon'] as IconData;
                final iconColor = item['iconColor'] as Color;
                final onTap = item['onTap'] as VoidCallback;

                return InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Stack(clipBehavior: Clip.none, children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: WebPalette.neutral200, width: 0.8),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.04),
                              blurRadius: 4,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: item['imageAsset'] != null
                              // Ô ảnh đóng gói; web gán icon cho vị trí của ô (Vị trí sử dụng icon) thì vẽ icon web.
                              ? BrandAssetTile(
                                  slot: item['slot'] as String?,
                                  asset: item['imageAsset'] as String,
                                  size: 54,
                                  color: iconColor,
                                  fallback: Center(child: Icon(icon, color: iconColor, size: 26)),
                                )
                              : Center(
                                  child: BrandSlotIcon.lucide(item['slot'] as String?, icon, color: iconColor, size: 26),
                                ),
                        ),
                      ),
                      if (item['dot'] == true) Positioned(right: -2, top: -2, child: Container(key: const Key('moduleDot'), width: 12, height: 12, decoration: BoxDecoration(color: Colors.redAccent, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5)))),
                      ]),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: _gridLabelHeight(context),
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: WebPalette.neutral700,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filteredItems.length,
              separatorBuilder: (_, index) => const Divider(
                height: 1,
                thickness: 1,
                color: WebPalette.neutral100,
              ),
              itemBuilder: (context, index) {
                final item = filteredItems[index];
                final label = item['title'] as String;
                final icon = item['icon'] as IconData;
                final iconColor = item['iconColor'] as Color;
                final onTap = item['onTap'] as VoidCallback;

                return InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: WebPalette.neutral200, width: 0.8),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.03),
                                blurRadius: 3,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: item['imageAsset'] != null
                                ? BrandAssetTile(
                                    slot: item['slot'] as String?,
                                    asset: item['imageAsset'] as String,
                                    size: 38,
                                    color: iconColor,
                                    fallback: Center(child: Icon(icon, color: iconColor, size: 20)),
                                  )
                                : Center(
                                    child: BrandSlotIcon.lucide(item['slot'] as String?, icon, color: iconColor, size: 20),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            label,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: WebPalette.neutral800,
                            ),
                          ),
                        ),
                        if (item['dot'] == true) Container(key: const Key('moduleDot'), margin: const EdgeInsets.only(right: 6), width: 10, height: 10, decoration: const BoxDecoration(color: Colors.redAccent, shape: BoxShape.circle)),
                        const Icon(
                          LucideIcons.chevronRight,
                          size: 20,
                          color: WebPalette.neutral400,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
