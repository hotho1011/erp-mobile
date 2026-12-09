import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/config/app_environment.dart';
import '../../../dev_tools/data/dev_toolkit_controller.dart';
import '../../../dev_tools/presentation/screens/dev_toolkit_screen.dart';
import '../../data/models/hrm_attendance_models.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../notifications/presentation/providers/notification_provider.dart';
import '../../../notifications/presentation/screens/notification_center_screen.dart';
import '../../../requests/presentation/screens/my_requests_screen.dart';
import '../widgets/dialogs/attendance_day_modals.dart';
import '../widgets/dialogs/attendance_correction_dialog.dart';
import '../widgets/components/attendance_history_views.dart';
import '../../data/services/hrm_attendance_service.dart';
import '../../../../core/location/device_location_service.dart';
import '../../../../core/utils/error_handler.dart';
import '../../../../core/i18n/app_i18n.dart';
import '../../../../core/permissions/hrm_permissions.dart';
import '../../../../core/lifecycle/polling_controller.dart';

class _AttendanceScreenCache {
  static DateTime? loadedAt;
  static AttendanceContext? contextData;
  static AttendanceRecord? todayRecord;
  static List<AttendanceRecord>? history;
  static List<AttendanceCorrection>? corrections;
  static List<AttendanceCorrection>? drafts;
  static List<LeaveType>? leaveTypes;
  static HrmTimesheetBoard? monthBoard;
  static bool isInShift = false;

  static bool get hasAny => loadedAt != null;

  static void clear() {
    loadedAt = null;
    contextData = null;
    todayRecord = null;
    history = null;
    corrections = null;
    drafts = null;
    leaveTypes = null;
    monthBoard = null;
    isInShift = false;
  }
}

class AttendanceScreen extends StatefulWidget {
  static void clearCache() => _AttendanceScreenCache.clear();

  final int initialTabIndex;
  const AttendanceScreen({super.key, this.initialTabIndex = 0});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> with SingleTickerProviderStateMixin {
  final HrmAttendanceService _service = HrmAttendanceService();

  late TabController _tabController;
  late final PollingController _clockPoll;
  final ValueNotifier<DateTime> _clockNotifier = ValueNotifier<DateTime>(DateTime.now());
  DateTime get _currentTime => _clockNotifier.value;

  AttendanceContext? _context;
  bool _isLocating = false;
  HrmTimesheetBoard? _currentMonthBoard;
  AttendanceRecord? _todayRecord;
  List<AttendanceRecord> _history = [];
  List<AttendanceCorrection> _corrections = [];
  List<AttendanceCorrection> _drafts = [];
  List<LeaveType> _leaveTypes = [];
  final Set<String> _cancelledRequestIds = {};

  bool _isLoading = true;
  bool _isPunching = false;
  bool _isInShift = false;

  // Matrix View State
  late String _selectedMonth;
  late final List<String> _availableMonths;

  static String _monthLabel(DateTime d) => '${d.month.toString().padLeft(2, '0')}/${d.year}';
  HrmTimesheetBoard? _timesheetBoard;
  bool _isLoadingTimesheet = false;

  String _parseSelectedMonthKey(String displayMonth) {
    final parts = displayMonth.split('/');
    final year = int.tryParse(parts.length > 1 ? parts[1].trim() : '2026') ?? 2026;
    final monthStr = parts[0].replaceAll(RegExp(r'[^0-9]'), '');
    final month = int.tryParse(monthStr) ?? 10;
    return '$year-${month.toString().padLeft(2, '0')}';
  }

  Future<void> _loadTimesheetBoard([String? monthKey]) async {
    final key = monthKey ?? _parseSelectedMonthKey(_selectedMonth);
    setState(() => _isLoadingTimesheet = true);
    try {
      final board = await _service.getTimesheetBoard(month: key, self: true);
      if (mounted) {
        setState(() {
          _timesheetBoard = board;
          _isLoadingTimesheet = false;
        });
      }
    } catch (e) {
      debugPrint('[AttendanceScreen] _loadTimesheetBoard error: $e');
      if (mounted) {
        setState(() => _isLoadingTimesheet = false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _availableMonths = [for (var i = 0; i < 3; i++) _monthLabel(DateTime(now.year, now.month - i))];
    _selectedMonth = _availableMonths.first;
    _tabController = TabController(length: 2, vsync: this, initialIndex: widget.initialTabIndex.clamp(0, 1));
    if (_AttendanceScreenCache.hasAny) {
      _context = _AttendanceScreenCache.contextData;
      _todayRecord = _AttendanceScreenCache.todayRecord;
      _history = _AttendanceScreenCache.history ?? _history;
      _corrections = _AttendanceScreenCache.corrections ?? _corrections;
      _drafts = _AttendanceScreenCache.drafts ?? _drafts;
      _leaveTypes = _AttendanceScreenCache.leaveTypes ?? _leaveTypes;
      _currentMonthBoard = _AttendanceScreenCache.monthBoard;
      if (_selectedMonth == _monthLabel(DateTime.now())) _timesheetBoard = _currentMonthBoard;
      _isInShift = _AttendanceScreenCache.isInShift;
      _isLoading = false;
      _isLoadingTimesheet = false;
    }
    _startLiveClock();
    _loadAllAttendanceData(silent: _AttendanceScreenCache.hasAny);
  }

  @override
  void dispose() {
    _clockPoll.dispose();
    _clockNotifier.dispose();
    _tabController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncPollingVisibility(_clockPoll, context);
  }

  void _startLiveClock() {
    // Đồng hồ 1 giây chỉ chạy khi màn hình đang hiển thị và app ở foreground.
    _clockPoll = PollingController(
      name: 'attendance_clock',
      interval: const Duration(seconds: 1),
      onTick: () {
        if (mounted) _clockNotifier.value = DateTime.now();
      },
    )..start();
  }

  Future<List<AttendanceCorrection>> _loadLocalDrafts() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString('hrm_attendance_drafts');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          return decoded.map((e) => AttendanceCorrection.fromJson(e as Map<String, dynamic>)).toList();
        }
      }
    } catch (e) {
      debugPrint('[AttendanceScreen] _loadLocalDrafts error: $e');
    }
    return [];
  }

  Future<void> _saveLocalDrafts() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final encoded = jsonEncode(_drafts.map((d) => d.toJson()).toList());
      await sp.setString('hrm_attendance_drafts', encoded);
    } catch (e) {
      debugPrint('[AttendanceScreen] _saveLocalDrafts error: $e');
    }
  }

  Future<void> _loadAllAttendanceData({bool silent = false}) async {
    if (!silent && mounted) setState(() => _isLoading = true);
    _refreshLocation();
    final coreResults = await Future.wait([
      _service.getAttendanceContext(),
      _service.getTodayAttendance(),
      _service.getTimesheetBoard(month: _parseSelectedMonthKey(_monthLabel(DateTime.now())), self: true),
    ]);

    if (!mounted) return;
    final attContext = coreResults[0] as AttendanceContext?;
    var todayRec = coreResults[1] as AttendanceRecord?;
    final monthBoard = coreResults[2] as HrmTimesheetBoard?;
    final now = DateTime.now();
    final todayStr = attContext?.workDate ?? '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final currentEmpId = attContext?.employeeId;
    final boardEmp = (currentEmpId != null && currentEmpId.isNotEmpty)
        ? monthBoard?.findEmployee(currentEmpId)
        : monthBoard?.myEmployee;
    final boardDay = boardEmp?.days[todayStr];

    // Đảm bảo todayRec phải đúng là của nhân sự hiện tại
    if (todayRec != null && currentEmpId != null && currentEmpId.isNotEmpty && todayRec.employeeId != currentEmpId) {
      todayRec = null;
    }

    // Đồng bộ thông tin điểm danh hôm nay giữa AttendanceRecord và TimesheetBoard
    if (todayRec == null && boardDay != null && (boardDay.checkIn?.isNotEmpty == true || boardDay.checkOut?.isNotEmpty == true)) {
      todayRec = AttendanceRecord(
        id: 'board-$todayStr',
        employeeId: currentEmpId ?? '',
        workDate: todayStr,
        firstCheckInAt: boardDay.checkIn,
        lastCheckOutAt: boardDay.checkOut,
        workedMinutes: boardDay.workedMinutes,
        lateMinutes: boardDay.lateMinutes,
        earlyLeaveMinutes: boardDay.earlyLeaveMinutes,
        status: boardDay.status,
      );
    } else if (todayRec != null && (todayRec.firstCheckInAt == null || todayRec.firstCheckInAt!.isEmpty) && boardDay?.checkIn?.isNotEmpty == true) {
      todayRec = AttendanceRecord(
        id: todayRec.id,
        employeeId: todayRec.employeeId,
        workDate: todayRec.workDate,
        firstCheckInAt: boardDay!.checkIn,
        lastCheckOutAt: todayRec.lastCheckOutAt ?? boardDay.checkOut,
        workedMinutes: todayRec.workedMinutes > 0 ? todayRec.workedMinutes : boardDay.workedMinutes,
        lateMinutes: todayRec.lateMinutes > 0 ? todayRec.lateMinutes : boardDay.lateMinutes,
        earlyLeaveMinutes: todayRec.earlyLeaveMinutes > 0 ? todayRec.earlyLeaveMinutes : boardDay.earlyLeaveMinutes,
        status: todayRec.status,
        attendanceSource: todayRec.attendanceSource,
        matchedSiteName: todayRec.matchedSiteName,
        note: todayRec.note,
        punches: todayRec.punches,
      );
    }

    final hasCheckIn = (todayRec?.firstCheckInAt != null && todayRec!.firstCheckInAt!.isNotEmpty) ||
        (boardDay?.checkIn != null && boardDay!.checkIn!.isNotEmpty);
    final hasCheckOut = (todayRec?.lastCheckOutAt != null && todayRec!.lastCheckOutAt!.isNotEmpty) ||
        (boardDay?.checkOut != null && boardDay!.checkOut!.isNotEmpty);

    _AttendanceScreenCache.contextData = attContext;
    _AttendanceScreenCache.todayRecord = todayRec;
    _AttendanceScreenCache.monthBoard = monthBoard;
    _AttendanceScreenCache.isInShift = hasCheckIn && !hasCheckOut;
    _AttendanceScreenCache.loadedAt = DateTime.now();

    setState(() {
      _context = attContext;
      _todayRecord = todayRec;
      _currentMonthBoard = monthBoard;
      if (_selectedMonth == _monthLabel(DateTime.now())) _timesheetBoard = _currentMonthBoard;
      _isInShift = hasCheckIn && !hasCheckOut;
      _isLoading = false;
      _isLoadingTimesheet = false;
    });

    // Tải ngầm lịch sử, đơn giải trình, phép & bản nháp để không chặn màn hình chính
    unawaited(_loadSecondaryAttendanceData());
  }

  Future<void> _loadSecondaryAttendanceData() async {
    final localDrafts = await _loadLocalDrafts();
    final secResults = await Future.wait([
      _service.getAttendanceHistory(),
      _service.getCorrections(selfOnly: true),
      _service.getLeaveTypes(),
      _service.getDrafts(),
    ]);
    if (!mounted) return;
    final myEmpId = (_context?.employeeId ?? '').trim().toLowerCase();
    final allRemote = (secResults[1] as List<AttendanceCorrection>)
        .where((c) =>
            !_cancelledRequestIds.contains(c.id) &&
            (myEmpId.isEmpty ||
                c.employeeId.trim().toLowerCase() == myEmpId ||
                c.rawDetails?['employeeId']?.toString().trim().toLowerCase() == myEmpId ||
                c.rawDetails?['employee_id']?.toString().trim().toLowerCase() == myEmpId))
        .toList();
    final explicitDrafts = secResults[3] as List<AttendanceCorrection>;
    final combinedDrafts = <AttendanceCorrection>[
      ...explicitDrafts,
      ...allRemote.where((c) => c.status == 'DRAFT'),
      ...localDrafts.where((ld) => ld.id.startsWith('DFT-')),
    ];
    final uniqueDrafts = <AttendanceCorrection>[];
    for (final d in combinedDrafts) {
      if (!uniqueDrafts.any((x) => x.id == d.id)) {
        uniqueDrafts.add(d);
      }
    }
    _AttendanceScreenCache.history = secResults[0] as List<AttendanceRecord>;
    _AttendanceScreenCache.corrections = allRemote.where((c) => c.status != 'DRAFT').toList();
    _AttendanceScreenCache.drafts = uniqueDrafts;
    _AttendanceScreenCache.leaveTypes = secResults[2] as List<LeaveType>;
    _AttendanceScreenCache.loadedAt = DateTime.now();

    setState(() {
      _history = _AttendanceScreenCache.history!;
      _corrections = _AttendanceScreenCache.corrections!;
      _drafts = _AttendanceScreenCache.drafts!;
      _leaveTypes = _AttendanceScreenCache.leaveTypes!;
    });
    _saveLocalDrafts();
  }

  Future<void> _refreshLocation({bool requestPermission = true}) async {
    if (_isLocating) return;
    setState(() => _isLocating = true);
    await DeviceLocationService.getFix(requestPermission: requestPermission);
    if (mounted) {
      setState(() {
        _isLocating = false;
      });
    }
  }

  /// Gets a fresh position for a punch. Returns null (and tells the user) when the policy requires GPS but it is unavailable.
  Future<DeviceLocationFix?> _fixForPunch() async {
    final fix = await DeviceLocationService.getFix();
    if (!fix.isOk && (_context?.requireGps ?? true)) {
      if (mounted) {
        setState(() => _isPunching = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('attendance.geo.required_failed'.tr()),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
      }
      return null;
    }
    return fix;
  }

  bool get _isCurrentMonthClosed {
    final st = _currentMonthBoard?.month.state ?? '';
    return st == 'REQUESTS_CLOSED' || st == 'LOCKED';
  }

  bool _isMonthClosedForDate(String? workDate) {
    final prefix = (workDate != null && workDate.length >= 7) ? workDate.substring(0, 7) : null;
    final boards = [_timesheetBoard, _currentMonthBoard];
    for (final b in boards) {
      if (b == null) continue;
      final st = b.month.state;
      if (st != 'REQUESTS_CLOSED' && st != 'LOCKED') continue;
      if (prefix == null || b.month.month == prefix) return true;
    }
    return false;
  }

  Future<void> _handleCheckIn() async {
    if (_isCurrentMonthClosed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tháng này đã chốt đơn từ, không thể chấm công vào kỳ đã chốt.'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }
    setState(() => _isPunching = true);
    try {
      final fix = await _fixForPunch();
      if (fix == null) return;
      final record = await _service.checkIn(
        employeeId: _context?.employeeId,
        latitude: fix.latitude,
        longitude: fix.longitude,
        accuracy: fix.accuracy,
      );
      final monthKey = _parseSelectedMonthKey(_monthLabel(DateTime.now()));
      final results = await Future.wait([
        _service.getAttendanceHistory(),
        _service.getTimesheetBoard(month: monthKey, self: true),
      ]);
      final history = (results[0] as List<AttendanceRecord>?) ?? [];
      final board = results[1] as HrmTimesheetBoard?;

      if (mounted) {
        setState(() {
          _todayRecord = record;
          _history = history;
          if (board != null) {
            _currentMonthBoard = board;
            if (_selectedMonth == _monthLabel(DateTime.now())) {
              _timesheetBoard = board;
            }
          }
          _isInShift = true; // Chuyển sang hiển thị QUẸT RA
          _isPunching = false;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_outline, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'attendance.snack.checkin_success'.tr(args: {'time': _formatTime(record.firstCheckInAt)}),
                  ),
                ),
              ],
            ),
            backgroundColor: const Color(0xFF059669),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isPunching = false);
        final userMsg = ApiErrorHandler.parse(e, defaultMessage: 'attendance.snack.checkin_failed'.tr());
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(userMsg),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
      }
    }
  }

  /// Chấm công ra kết thúc ca nên hỏi lại cho chắc, tránh bấm nhầm với nút chấm công vào (chấm công vào không hỏi).
  Future<bool> _confirmCheckOut() async {
    final now = DateTime.now();
    final time = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('attendance.confirm_checkout.title'.tr()),
        content: Text('attendance.confirm_checkout.message'.tr(args: {'time': time})),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('attendance.confirm_checkout.cancel'.tr()),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('attendance.confirm_checkout.confirm'.tr()),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _handleCheckOut() async {
    if (_isCurrentMonthClosed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tháng này đã chốt đơn từ, không thể chấm công vào kỳ đã chốt.'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }
    if (!await _confirmCheckOut()) return;
    if (!mounted) return;
    setState(() => _isPunching = true);
    try {
      final fix = await _fixForPunch();
      if (fix == null) return;
      final record = await _service.checkOut(
        employeeId: _context?.employeeId,
        latitude: fix.latitude,
        longitude: fix.longitude,
        accuracy: fix.accuracy,
      );
      final monthKey = _parseSelectedMonthKey(_monthLabel(DateTime.now()));
      final results = await Future.wait([
        _service.getAttendanceHistory(),
        _service.getTimesheetBoard(month: monthKey, self: true),
      ]);
      final history = (results[0] as List<AttendanceRecord>?) ?? [];
      final board = results[1] as HrmTimesheetBoard?;

      if (mounted) {
        setState(() {
          _todayRecord = record;
          _history = history;
          if (board != null) {
            _currentMonthBoard = board;
            if (_selectedMonth == _monthLabel(DateTime.now())) {
              _timesheetBoard = board;
            }
          }
          _isInShift = false; // Quẹt ra xong lập tức chuyển lại hiển thị QUẸT VÀO cho ca/lượt tiếp theo
          _isPunching = false;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_outline, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'attendance.snack.checkout_success'.tr(args: {
                      'time': _formatTime(record.lastCheckOutAt),
                      'hours': (record.workedMinutes / 60).toStringAsFixed(1),
                    }),
                  ),
                ),
              ],
            ),
            backgroundColor: const Color(0xFF2563EB),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isPunching = false);
        final userMsg = ApiErrorHandler.parse(e, defaultMessage: 'attendance.snack.checkout_failed'.tr());
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(userMsg),
            backgroundColor: const Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        );
      }
    }
  }

  String _formatTime(String? isoString) {
    if (isoString == null || isoString.isEmpty) return '--:--';
    final dt = DateTime.tryParse(isoString);
    if (dt != null) {
      final local = (dt.isUtc || isoString.endsWith('Z')) ? dt.toLocal() : dt;
      return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    }
    final match = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(isoString);
    if (match != null) {
      final h = match.group(1)!.padLeft(2, '0');
      final m = match.group(2)!;
      return '$h:$m';
    }
    return '--:--';
  }

  Future<void> _openDevToolkit() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const DevToolkitScreen()),
    );
    if (mounted && DevToolkitController.instance.consumeAttendanceRefresh()) {
      _loadAllAttendanceData(silent: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canUseDevToolkit = DevToolkitAccess.canAccess(context.watch<AuthProvider>());
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A), // Slate 900
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'attendance.app_bar.title'.tr(),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            Text(
              'attendance.app_bar.subtitle'.tr(),
              style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
            ),
          ],
        ),
        actions: [
          if (canUseDevToolkit)
            IconButton(
              icon: const Icon(Icons.developer_mode_rounded, size: 20, color: Color(0xFF38BDF8)),
              tooltip: 'Developer Toolkit',
              onPressed: _openDevToolkit,
            ),
          Consumer<NotificationProvider>(
            builder: (context, noti, _) {
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    icon: const Icon(Icons.notifications_outlined, size: 21),
                    tooltip: 'attendance.app_bar.notifications'.tr(),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const NotificationCenterScreen()),
                    ),
                  ),
                  if (noti.unreadCount > 0)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.all(3.5),
                        decoration: const BoxDecoration(
                          color: Color(0xFFEF4444),
                          shape: BoxShape.circle,
                        ),
                        constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                        alignment: Alignment.center,
                        child: Text(
                          noti.unreadCount > 99 ? '99+' : '${noti.unreadCount}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.assignment_outlined, size: 20),
            tooltip: 'attendance.app_bar.my_requests'.tr(),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const MyRequestsScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh, size: 20),
            tooltip: 'common.refresh'.tr(),
            onPressed: _loadAllAttendanceData,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: const Color(0xFF38BDF8),
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: const Color(0xFF94A3B8),
          labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          tabs: [
            Tab(text: 'attendance.tabs.today'.tr()),
            Tab(text: 'attendance.tabs.history'.tr()),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (canUseDevToolkit)
                  ListenableBuilder(
                    listenable: DevToolkitController.instance,
                    builder: (context, _) {
                      final dev = DevToolkitController.instance;
                      if (!dev.devModeEnabled || !dev.mockGpsEnabled) return const SizedBox.shrink();
                      return InkWell(
                        onTap: _openDevToolkit,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          color: const Color(0xFFFEF3C7),
                          child: Row(
                            children: [
                              const Icon(Icons.gps_fixed_rounded, size: 14, color: Color(0xFFB45309)),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  AppEnvironment.allowsLiveMockGps
                                      ? 'DEV Mock GPS: ${dev.mockLat.toStringAsFixed(5)}, ${dev.mockLng.toStringAsFixed(5)}'
                                      : 'DEV Mock GPS (Dry-run): ${dev.mockLat.toStringAsFixed(5)}, ${dev.mockLng.toStringAsFixed(5)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF92400E)),
                                ),
                              ),
                              const Icon(Icons.chevron_right_rounded, size: 16, color: Color(0xFF92400E)),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildTodayTab(),
                      _buildHistoryTab(),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  // ==========================================
  // TAB 1: TODAY ATTENDANCE PUNCH PANEL
  // ==========================================
  String _shiftLabel(HrmShift? shift) {
    if (shift == null || shift.startTime.length < 5 || shift.endTime.length < 5) {
      return 'attendance.today.no_shift'.tr();
    }
    var name = shift.name;
    if (name.isEmpty) {
      final todayKey = '${_currentTime.year}-${_currentTime.month.toString().padLeft(2, '0')}-${_currentTime.day.toString().padLeft(2, '0')}';
      name = _currentMonthBoard?.myEmployee?.days[todayKey]?.shiftName ?? '';
    }
    if (name.isEmpty) name = 'attendance.today.shift_unnamed'.tr();
    final args = {'name': name, 'start': shift.startTime.substring(0, 5), 'end': shift.endTime.substring(0, 5), 'break': shift.breakMinutes};
    return shift.breakMinutes > 0 ? 'attendance.today.shift_line'.tr(args: args) : 'attendance.today.shift_line_no_break'.tr(args: args);
  }

  /// Như web `formatUnits`: làm tròn 2 số lẻ (công thực tế 0.49 hiện đúng 0.49).
  String _fmtDays(double v) {
    final r = (v * 100).round() / 100.0;
    if (r == r.truncateToDouble()) return r.toInt().toString();
    return r.toStringAsFixed(2).replaceAll(RegExp(r'0+$'), '');
  }

  HrmShift? get _effectiveTodayShift {
    if (_context?.shift != null && _context!.shift!.startTime.length >= 5) {
      return _context!.shift;
    }
    // Fallback: Lấy ca đã được xếp lịch cho ngày hôm nay từ Bảng công / Lịch phân ca Roster của nhân viên
    final now = _currentTime;
    final todayKey = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final empId = _context?.employeeId;
    final boardEmp = (empId != null && empId.isNotEmpty)
        ? _currentMonthBoard?.findEmployee(empId)
        : _currentMonthBoard?.myEmployee;
    final boardDay = boardEmp?.days[todayKey];
    if (boardDay != null && boardDay.shiftStart != null && boardDay.shiftStart!.length >= 5) {
      return HrmShift(
        id: boardDay.shiftCode ?? 's-assigned',
        code: boardDay.shiftCode ?? 'CA_HC',
        name: (boardDay.shiftName != null && boardDay.shiftName!.isNotEmpty)
            ? boardDay.shiftName!
            : 'models.shift.office_hours'.tr(),
        startTime: boardDay.shiftStart!,
        endTime: boardDay.shiftEnd ?? '17:00:00',
        breakMinutes: boardDay.shiftBreakMinutes,
      );
    }
    return null;
  }

  Widget _buildTodayTab() {
    final shift = _effectiveTodayShift;

    final weekdays = [
      'attendance.weekday.mon'.tr(),
      'attendance.weekday.tue'.tr(),
      'attendance.weekday.wed'.tr(),
      'attendance.weekday.thu'.tr(),
      'attendance.weekday.fri'.tr(),
      'attendance.weekday.sat'.tr(),
      'attendance.weekday.sun'.tr(),
    ];
    final weekdayStr = weekdays[_currentTime.weekday - 1];
    final dateStr = '$weekdayStr, ${_currentTime.day.toString().padLeft(2, '0')}/${_currentTime.month.toString().padLeft(2, '0')}/${_currentTime.year}';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Digital Clock & Shift Info Hero Card
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF0F172A), // Slate 900
                  Color(0xFF1E293B), // Slate 800
                ],
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              children: [
                // Top Tag: Mobile App Direct Check-in
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0284C7).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF0284C7)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.phone_android, size: 12, color: Color(0xFF38BDF8)),
                          const SizedBox(width: 4),
                          Text(
                            'attendance.today.mobile_direct'.tr(),
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF38BDF8)),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      dateStr,
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Real-time Clock (chỉ rebuild đồng hồ mỗi giây, không rebuild toàn màn hình)
                ValueListenableBuilder<DateTime>(
                  valueListenable: _clockNotifier,
                  builder: (_, now, _) {
                    final h = now.hour.toString().padLeft(2, '0');
                    final m = now.minute.toString().padLeft(2, '0');
                    final s = now.second.toString().padLeft(2, '0');
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '$h:$m',
                          style: const TextStyle(
                            fontSize: 48,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -1,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          ':$s',
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF38BDF8),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),

                // Shift Details Pill
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.schedule, size: 14, color: Color(0xFFFDE047)),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _shiftLabel(shift),
                          style: const TextStyle(fontSize: 11.5, color: Colors.white, fontWeight: FontWeight.w500),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 2. Dynamic Punch Action Hero Card (chỉ hiển thị khi tài khoản có quyền chấm công)
          if (HrmCapabilities.instance.canPunch) ...[
            _buildDynamicPunchCard(),
            const SizedBox(height: 20),
          ],

          // 4. Monthly KPI Summary Cards (real timesheet board of the current month)
          Text(
            'attendance.today.monthly_summary'.tr(args: {'month': _monthLabel(_currentTime)}),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.5, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 10),
          Builder(builder: (context) {
            final me = _currentMonthBoard?.myEmployee;
            final monthKey = _parseSelectedMonthKey(_monthLabel(_currentTime));
            String v(String Function() f) => me == null ? '--' : f();
            final onTime = me?.days.values.where((d) => d.status == 'PRESENT').length ?? 0;
            final explanations = _corrections.where((c) {
              final st = c.status.toUpperCase();
              if (st == 'CANCELLED' || st == 'REJECTED') return false;
              return (c.requestDate.isNotEmpty ? c.requestDate : c.createdAt).startsWith(monthKey);
            }).length;
            return Row(
              children: [
                Expanded(child: _buildKpiCard(label: 'attendance.kpi.total_days'.tr(), value: v(() => _fmtDays(me!.totals.workdayUnits)), unit: 'attendance.kpi.unit_days'.tr(), color: const Color(0xFF2563EB))),
                const SizedBox(width: 8),
                Expanded(child: _buildKpiCard(label: 'attendance.kpi.on_time'.tr(), value: v(() => '$onTime'), unit: 'attendance.kpi.unit_days'.tr(), color: const Color(0xFF059669))),
                const SizedBox(width: 8),
                Expanded(child: _buildKpiCard(label: 'attendance.kpi.late'.tr(), value: v(() => '${me!.totals.lateDays}'), unit: 'attendance.kpi.unit_days'.tr(), color: const Color(0xFFD97706))),
                const SizedBox(width: 8),
                Expanded(child: _buildKpiCard(label: 'attendance.kpi.explanation'.tr(), value: '$explanations', unit: 'attendance.kpi.unit_requests'.tr(), color: const Color(0xFF7C3AED))),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _buildDynamicPunchCard() {
    // TRƯỜNG HỢP 1: ĐANG TRONG CA -> CHỈ HIỂN THỊ NÚT QUẸT RA (CHECK-OUT)
    if (_isInShift) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFF2563EB).withValues(alpha: 0.35), width: 1.5),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF2563EB).withValues(alpha: 0.08),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            // Status Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: const BoxDecoration(
                        color: Color(0xFFEFF6FF),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.work_outline_rounded, size: 15, color: Color(0xFF2563EB)),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'attendance.punch.shift_status'.tr(),
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.check_circle, size: 12, color: Color(0xFF059669)),
                      const SizedBox(width: 4),
                      Text(
                        'attendance.punch.in_shift'.tr(),
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF059669)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Info Box: Giờ vào ca
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.schedule, size: 16, color: Color(0xFF64748B)),
                      const SizedBox(width: 6),
                      Text(
                        'attendance.punch.checkin_time'.tr(),
                        style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                  Text(
                    _formatTime(_todayRecord?.firstCheckInAt),
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF059669)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Large Hero Action Button: QUẸT RA CA (CHECK-OUT)
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _isPunching ? null : _handleCheckOut,
                borderRadius: BorderRadius.circular(16),
                child: Ink(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF2563EB), Color(0xFF1D4ED8)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF2563EB).withValues(alpha: 0.3),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: _isPunching
                      ? const Center(
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                          ),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.logout_rounded, color: Colors.white, size: 24),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                'attendance.punch.checkout_button'.tr(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                  letterSpacing: 0.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // TRƯỜNG HỢP 2: CHƯA VÀO CA HOẶC ĐÃ QUẸT RA -> CHỈ HIỂN THỊ NÚT QUẸT VÀO (CHECK-IN)
    final hasPreviousPunches = _todayRecord?.lastCheckOutAt != null;
    final workedHours = ((_todayRecord?.workedMinutes ?? 0) / 60).toStringAsFixed(1);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF10B981).withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          // Status Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: const BoxDecoration(
                      color: Color(0xFFECFDF5),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.login_rounded, size: 15, color: Color(0xFF059669)),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'attendance.punch.shift_status'.tr(),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B)),
                  ),
                ],
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: hasPreviousPunches ? const Color(0xFFEFF6FF) : const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  hasPreviousPunches ? 'attendance.punch.ready_new_shift'.tr() : 'attendance.punch.not_checked_in'.tr(),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: hasPreviousPunches ? const Color(0xFF2563EB) : const Color(0xFFD97706),
                  ),
                ),
              ),
            ],
          ),

          // Lượt quẹt gần nhất (nếu hôm nay đã quẹt ra trước đó)
          if (hasPreviousPunches) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.history_rounded, size: 15, color: Color(0xFF64748B)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'attendance.punch.previous_round'.tr(args: {'in': _formatTime(_todayRecord?.firstCheckInAt), 'out': _formatTime(_todayRecord?.lastCheckOutAt), 'hours': workedHours}),
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569), fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),

          // Large Hero Action Button: QUẸT VÀO CA (CHECK-IN)
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _isPunching ? null : _handleCheckIn,
              borderRadius: BorderRadius.circular(16),
              child: Ink(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF059669), Color(0xFF10B981)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF059669).withValues(alpha: 0.3),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: _isPunching
                    ? const Center(
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.fingerprint_rounded, color: Colors.white, size: 26),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              hasPreviousPunches ? 'attendance.punch.checkin_next_button'.tr() : 'attendance.punch.checkin_button'.tr(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiCard({required String label, required String value, required String unit, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)), textAlign: TextAlign.center, maxLines: 1),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
              const SizedBox(width: 2),
              Text(unit, style: const TextStyle(fontSize: 9, color: Color(0xFF94A3B8))),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================
  // TAB 2: ATTENDANCE HISTORY (Sá»” CHáº¤M CÃ”NG & MA TRáº¬N)
  // ==========================================
  Widget _buildHistoryTab() {
    return AttendanceHistoryView(
      history: _history,
      timesheetBoard: _timesheetBoard,
      isLoadingTimesheet: _isLoadingTimesheet,
      selectedMonth: _selectedMonth,
      availableMonths: _availableMonths,
      onMonthChanged: (m) {
        setState(() => _selectedMonth = m);
        _loadTimesheetBoard(_parseSelectedMonthKey(m));
      },
      onRefreshTimesheet: () => _loadTimesheetBoard(),
      onDaySelected: _showDayDetailModal,
      onExplainItem: (item) => _showCorrectionDialog(item),
    );
  }
  // Modal Bottom Sheet on Tapping Matrix Day Cell
  void _showDayDetailModal(int day, String dateStr, AttendanceRecord? record, TimesheetCell? boardCell, String weekdayStr) {
    showAttendanceDayDetailModal(
      context,
      day: day,
      dateStr: dateStr,
      record: record,
      boardCell: boardCell,
      weekdayStr: weekdayStr,
      history: _history,
      timesheetBoard: _timesheetBoard,
      onOpenCorrectionDialog: (rec) => _showCorrectionDialog(rec),
    );
  }
  // ==========================================
  // WEB-MATCHED CREATE REQUEST MODAL
  // ==========================================
  void _showCorrectionDialog(AttendanceRecord? item, {String? initialType, AttendanceCorrection? draftItem}) {
    if (draftItem == null && _isMonthClosedForDate(item?.workDate)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Kỳ công đã chốt đơn từ, không thể tạo đơn vào tháng đã chốt.'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }
    showAttendanceCorrectionDialog(
      context,
      item: item,
      initialType: initialType,
      draftItem: draftItem,
      leaveTypesList: _leaveTypes,
      attendanceContext: _context,
      service: _service,
      drafts: _drafts,
      onSubmitted: (newCorr) {
        setState(() {
          if (_corrections.isNotEmpty) {
            if (!_corrections.any((c) => c.id == newCorr.id)) {
              _corrections.insert(0, newCorr);
            }
          } else {
            _corrections = [newCorr];
          }
        });
      },
      onSaveDrafts: _saveLocalDrafts,
    );
  }
}
