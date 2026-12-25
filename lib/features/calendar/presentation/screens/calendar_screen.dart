import 'package:power_quality_analysis/shared/widgets/app_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../../shared/widgets/no_access_view.dart';
import '../../../hrm/presentation/screens/hrm_hub_screen.dart';
import '../../../requests/presentation/screens/my_requests_screen.dart';
import '../../data/calendar_service.dart';
import '../../domain/calendar_models.dart';
import '../../domain/calendar_pending.dart';
import '../widgets/calendar_event_detail_sheet.dart';
import '../widgets/calendar_event_form_sheet.dart';
import '../widgets/calendar_fleet_tab.dart';
import '../widgets/calendar_sync_sheet.dart';
import '../../../../core/theme/text_scale.dart';
import 'package:power_quality_analysis/core/theme/web_theme/web_palette.g.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/brand_slot_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/mobile_icon_slots.dart';

class CalendarScreen extends StatefulWidget {
  final String? initialEventId;

  /// `at` của liên kết: lần lặp của lịch (`event`), hoặc giờ bắt đầu của lịch điều xe (`dispatch`).
  final String? initialAt;
  final int initialTabIndex;

  /// Mở ngay lịch điều xe này (thông báo `/calendar?dispatch=<id>&at=<giờ bắt đầu>`): sang tab Điều xe đúng tháng
  /// của [initialAt] và mở chi tiết; không còn (đã huỷ/dời xa) thì báo một dòng. Xem `CalendarLink.parse`.
  final String? initialDispatchId;

  /// Mở ngay đăng ký xe này (thông báo `/calendar?fleetRequest=<id>`): sang tab Điều xe và mở màn Đăng ký xe tại đăng ký đó.
  final String? initialFleetRequestId;

  const CalendarScreen({
    super.key,
    this.initialEventId,
    this.initialAt,
    this.initialTabIndex = 0,
    this.initialDispatchId,
    this.initialFleetRequestId,
  });

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> with SingleTickerProviderStateMixin {
  final CalendarService _service = CalendarService();
  late final TabController _tabController;

  DateTime _focusedMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _selectedDate = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);

  CalendarScope? _scope;
  CalendarSettings? _settings;
  List<CalendarItem> _items = const [];
  List<CalendarPendingItem> _pending = const [];
  List<CalendarRoom> _rooms = const [];
  List<CalendarRoomBooking> _roomBookings = const [];

  final Set<String> _selectedUserIds = {};
  final Set<String> _selectedSources = {'EVENT', 'LEAVE', 'TRIP', 'BIRTHDAY', 'HOLIDAY', 'DISPATCH'};

  bool _loading = true;
  bool _loadingRooms = false;
  bool _showWholeMonthList = false;
  // Ngày có cả lịch đã duyệt lẫn đơn chờ duyệt: 0 = Đã duyệt, 1 = Chờ duyệt (hai phân đoạn, không xếp dọc dài).
  int _dayTab = 0;
  String? _error;

  bool get _opensDispatch => (widget.initialDispatchId ?? '').isNotEmpty || (widget.initialFleetRequestId ?? '').isNotEmpty;

  @override
  void initState() {
    super.initState();
    // Liên kết có `at` (lần lặp hoặc giờ bắt đầu điều xe): mở đúng tháng/ngày đó.
    final at = DateTime.tryParse(widget.initialAt ?? '')?.toLocal();
    if (at != null) {
      _focusedMonth = DateTime(at.year, at.month, 1);
      _selectedDate = DateTime(at.year, at.month, at.day);
    }
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: _opensDispatch ? 2 : widget.initialTabIndex.clamp(0, 2),
    );
    _tabController.addListener(() {
      if (_tabController.index == 1 && _roomBookings.isEmpty && !_loadingRooms) {
        _loadRoomBookings();
      }
    });
    _bootstrap();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    if (!context.read<AuthProvider>().canViewCalendar) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _service.getScope().catchError(
              (_) => const CalendarScope(selfUserId: '', canViewAll: false, canManage: false, canBookRooms: false, people: []),
            ),
        _service.getSettings().catchError((_) => const CalendarSettings(eventTypes: [], rooms: [])),
      ]);
      if (!mounted) return;
      _scope = results[0] as CalendarScope;
      _settings = results[1] as CalendarSettings;
      if (_settings != null && _settings!.rooms.isNotEmpty) {
        _rooms = _settings!.rooms;
      }
      await _loadItems();
      if (widget.initialEventId != null && widget.initialEventId!.isNotEmpty) {
        _openEventById(widget.initialEventId!, occurrenceStart: widget.initialAt);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _loadItems() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final from = DateTime(_focusedMonth.year, _focusedMonth.month, 1).subtract(const Duration(days: 7));
      final to = DateTime(_focusedMonth.year, _focusedMonth.month + 1, 0, 23, 59, 59).add(const Duration(days: 7));
      // Mục 1.4: Mặc định chưa chọn ai thì xem mọi người trong `scope.people` (tối đa 200).
      final effectiveUserIds = _selectedUserIds.isNotEmpty
          ? _selectedUserIds.toList()
          : (_scope?.people.map((p) => p.userId).where((id) => id.isNotEmpty).take(200).toList() ?? const <String>[]);
      final userIdsParam = effectiveUserIds.isNotEmpty ? effectiveUserIds : null;
      final sourcesParam = _selectedSources.length < 6 ? _selectedSources.toList() : null;
      // Khối "Chờ duyệt" chỉ là thông tin phụ: lỗi (máy chủ cũ chưa có route) thì để trống, lịch vẫn dùng được.
      final pendingFuture = _service
          .getPending(from: from, to: to, userIds: userIdsParam, sources: sourcesParam)
          .catchError((_) => const <CalendarPendingItem>[]);
      final items = await _service.getItems(from: from, to: to, userIds: userIdsParam, sources: sourcesParam);
      final pending = await pendingFuture;
      if (!mounted) return;
      setState(() {
        _items = items;
        _pending = pending;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _loadRoomBookings() async {
    setState(() => _loadingRooms = true);
    try {
      final startOfWeek = _selectedDate.subtract(Duration(days: _selectedDate.weekday - 1));
      final from = DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day);
      final to = from.add(const Duration(days: 6, hours: 23, minutes: 59));
      final futures = await Future.wait([
        _service.getRoomBookings(from: from, to: to),
        if (_rooms.isEmpty)
          _service.getSettings().catchError((_) => const CalendarSettings(eventTypes: [], rooms: [])),
      ]);
      if (!mounted) return;
      final res = futures[0] as ({List<CalendarRoom> rooms, List<CalendarRoomBooking> bookings});
      if (futures.length > 1) {
        final s = futures[1] as CalendarSettings;
        if (s.rooms.isNotEmpty || (_settings?.eventTypes.isEmpty ?? true)) {
          _settings = s;
        }
      }
      final resolvedRooms = res.rooms.isNotEmpty
          ? res.rooms
          : ((_settings?.rooms.isNotEmpty ?? false) ? _settings!.rooms : _rooms);
      setState(() {
        _rooms = resolvedRooms;
        _roomBookings = res.bookings;
        _loadingRooms = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingRooms = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), behavior: SnackBarBehavior.floating),
      );
    }
  }

  Future<void> _openEventById(String eventId, {String? occurrenceStart}) async {
    try {
      final ev = await _service.getEvent(eventId);
      if (!mounted) return;
      final auth = context.read<AuthProvider>();
      final canEdit = ev.canEdit || auth.canManageCalendarEvents || (auth.canCreateCalendar && ev.createdByUserId == _scope?.selfUserId);
      final canDelete = ev.canDelete || auth.canManageCalendarEvents || (auth.canCreateCalendar && ev.createdByUserId == _scope?.selfUserId);
      await showAppModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => CalendarEventDetailSheet(
          event: ev,
          occurrenceStart: occurrenceStart,
          canEdit: canEdit,
          canDelete: canDelete,
          service: _service,
          onEdit: () {
            Navigator.pop(ctx);
            _openEventForm(existing: ev);
          },
          onChanged: () {
            _loadItems();
            if (_tabController.index == 1) _loadRoomBookings();
          },
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', '')), behavior: SnackBarBehavior.floating),
      );
    }
  }

  void _openEventForm({CalendarEvent? existing, String? initialRoomId}) {
    final auth = context.read<AuthProvider>();
    final canBook = (_scope?.canBookRooms ?? false) ||
        auth.canBookCalendarRooms ||
        (auth.canCreateCalendar && (_settings?.everyoneCanBookRooms ?? false));
    showAppModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CalendarEventFormSheet(
        service: _service,
        settings: _settings,
        scope: _scope,
        existing: existing,
        initialDate: _selectedDate,
        initialRoomId: initialRoomId,
        canBookRooms: canBook,
        onSaved: () {
          _loadItems();
          if (_tabController.index == 1) _loadRoomBookings();
        },
      ),
    );
  }

  void _handleItemTap(CalendarItem item) {
    if (item.masked) return;
    if (item.source == 'EVENT') {
      final targetId = (item.eventId != null && item.eventId!.isNotEmpty) ? item.eventId! : item.id;
      if (targetId.isNotEmpty) {
        _openEventById(targetId, occurrenceStart: item.occurrenceStart);
      }
      return;
    }
    if (item.source == 'LEAVE' || item.source == 'TRIP') {
      final isOwn = item.ownerUserId == _scope?.selfUserId || (item.link?.contains('/modules/hrm/requests') == true);
      if (isOwn) {
        Navigator.push(context, MaterialPageRoute(builder: (_) => const MyRequestsScreen()));
      } else {
        Navigator.push(context, MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'approvals')));
      }
    }
  }

  Future<void> _openPeopleFilterSheet() async {
    final people = _scope?.people ?? const [];
    if (people.isEmpty) return;
    final temp = Set<String>.from(_selectedUserIds);
    final searchCtrl = TextEditingController();
    await showAppModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final q = searchCtrl.text.trim().toLowerCase();
          final filtered = people.where((p) => q.isEmpty || p.fullName.toLowerCase().contains(q) || (p.departmentName?.toLowerCase().contains(q) ?? false)).toList();
          return Container(
            height: MediaQuery.of(ctx).size.height * 0.72,
            decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(width: 40, height: 4, decoration: BoxDecoration(color: WebPalette.neutral300, borderRadius: BorderRadius.circular(2))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                  child: Row(
                    children: [
                      const Expanded(child: Text('Lọc theo người xem lịch', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                      TextButton(
                        onPressed: () => setModalState(() => temp.clear()),
                        child: const Text('Mặc định'),
                      ),
                      ElevatedButton(
                        onPressed: () {
                          setState(() {
                            _selectedUserIds
                              ..clear()
                              ..addAll(temp);
                          });
                          Navigator.pop(ctx);
                          _loadItems();
                        },
                        style: ElevatedButton.styleFrom(backgroundColor: WebPalette.info500, foregroundColor: Colors.white, elevation: 0),
                        child: const Text('Áp dụng'),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: TextField(
                    controller: searchCtrl,
                    onChanged: (_) => setModalState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Tìm tên nhân sự hoặc đơn vị...',
                      prefixIcon: const Icon(LucideIcons.search, size: 18),
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final p = filtered[i];
                      return CheckboxListTile(
                        dense: true,
                        value: temp.contains(p.userId),
                        title: Text(p.fullName, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          [if (p.jobTitle != null) p.jobTitle!, if (p.departmentName != null) p.departmentName!].join(' • '),
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        onChanged: (v) => setModalState(() {
                          if (v == true) {
                            temp.add(p.userId);
                          } else {
                            temp.remove(p.userId);
                          }
                        }),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    searchCtrl.dispose();
  }

  bool get _isViewingMultiplePeople {
    if (_selectedUserIds.isNotEmpty) return _selectedUserIds.length > 1;
    return (_scope?.people.length ?? 0) > 1;
  }

  List<CalendarItem> get _monthItems {
    final monthStart = DateTime(_focusedMonth.year, _focusedMonth.month, 1);
    final monthEnd = DateTime(_focusedMonth.year, _focusedMonth.month + 1, 0, 23, 59, 59);
    final list = _items.where((it) {
      final s = it.startAt.toLocal();
      final e = it.effectiveEndLocal;
      return !e.isBefore(monthStart) && !s.isAfter(monthEnd);
    }).toList()
      ..sort((a, b) => a.startAt.compareTo(b.startAt));
    return list;
  }

  String _formatVietnameseFullDate(DateTime d) {
    const weekdays = {
      1: 'Thứ 2',
      2: 'Thứ 3',
      3: 'Thứ 4',
      4: 'Thứ 5',
      5: 'Thứ 6',
      6: 'Thứ 7',
      7: 'Chủ nhật',
    };
    final dd = d.day.toString().padLeft(2, '0');
    final mm = d.month.toString().padLeft(2, '0');
    return '${weekdays[d.weekday] ?? ''}, $dd/$mm/${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    if (!auth.canViewCalendar) {
      return Scaffold(
        backgroundColor: WebPalette.neutral50,
        appBar: AppBar(
          backgroundColor: WebPalette.neutral900,
          foregroundColor: Colors.white,
          elevation: 0,
          title: const Text('Lịch biểu', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
        body: const NoAccessView(
          message: 'Bạn chưa được cấp quyền xem Lịch biểu (core.calendar.read).',
        ),
      );
    }
    final dayItems = _items.where((it) => it.occursOnDate(_selectedDate)).toList()
      ..sort((a, b) => a.startAt.compareTo(b.startAt));

    return Scaffold(
      backgroundColor: WebPalette.neutral50,
      appBar: AppBar(
        backgroundColor: WebPalette.neutral900,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('Lịch biểu', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        actions: [
          TextButton(
            onPressed: () {
              final now = DateTime.now();
              setState(() {
                _selectedDate = DateTime(now.year, now.month, now.day);
                _focusedMonth = DateTime(now.year, now.month, 1);
              });
              _loadItems();
              if (_tabController.index == 1) _loadRoomBookings();
            },
            child: const Text('Hôm nay', style: TextStyle(color: WebPalette.info400X38bdf8, fontWeight: FontWeight.w600)),
          ),
          IconButton(
            icon: BrandSlotIcon.lucide(MobileIconSlots.calendarSync, LucideIcons.calendarSync, size: 20),
            visualDensity: VisualDensity.compact,
            onPressed: () => CalendarSyncSheet.show(context, canChooseScope: auth.canViewCalendarTeam),
          ),
          IconButton(
            icon: BrandSlotIcon.lucide(MobileIconSlots.calendarRefresh, LucideIcons.refreshCw, size: 20),
            onPressed: () {
              _loadItems();
              if (_tabController.index == 1) _loadRoomBookings();
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: WebPalette.info400X38bdf8,
          labelColor: Colors.white,
          unselectedLabelColor: WebPalette.neutral400,
          tabs: const [
            Tab(text: 'Lịch công tác & Họp'),
            Tab(text: 'Phòng họp'),
            Tab(text: 'Điều xe'),
          ],
        ),
      ),
      floatingActionButton: auth.canCreateCalendar
          ? FloatingActionButton.extended(
              onPressed: () => _openEventForm(),
              backgroundColor: WebPalette.info500,
              foregroundColor: Colors.white,
              icon: BrandSlotIcon.lucide(MobileIconSlots.calendarEventCreate, LucideIcons.plus),
              label: const Text('Tạo lịch', style: TextStyle(fontWeight: FontWeight.w700)),
            )
          : null,
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildCalendarTab(dayItems),
          _buildRoomsTab(),
          CalendarFleetTab(
            service: _service,
            focusedMonth: _focusedMonth,
            // Điều chỉnh, duyệt, đăng ký xe do máy chủ tính theo cấu hình của Lịch biểu (Cài đặt, Duyệt xe, chỉ làm trên web), không theo vai trò: chỉ dùng cờ trong `scope`.
            canDispatch: _scope?.canDispatch ?? false,
            // Đăng ký xe: nút hiện theo quyền VÀ theo máy chủ báo luồng bật (máy chủ cũ chưa có tính năng thì không hiện gì).
            requestsAvailable: _scope?.fleetRequestsAvailable ?? false,
            requestsEnabled: (_scope?.fleetRequestsEnabled ?? false),
            canRequest: _scope?.canRequestFleet ?? false,
            canApprove: _scope?.canApproveFleet ?? false,
            dayStart: _settings?.dayStart ?? '07:30',
            dayEnd: _settings?.dayEnd ?? '17:00',
            focusFleetRequestId: widget.initialFleetRequestId,
            focusDispatchId: widget.initialDispatchId,
            onChanged: _loadItems,
            onMonthChanged: (month) {
              setState(() => _focusedMonth = month);
              _loadItems();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCalendarTab(List<CalendarItem> dayItems) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(LucideIcons.circleAlert, size: 42, color: WebPalette.danger500),
              const SizedBox(height: 10),
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: WebPalette.neutral700)),
              const SizedBox(height: 12),
              ElevatedButton(onPressed: _bootstrap, child: const Text('Thử lại')),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        // Filter chips (People + Sources)
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if ((_scope?.people.length ?? 0) > 1) ...[
                  ActionChip(
                    avatar: BrandSlotIcon.lucide(MobileIconSlots.calendarFilterPeople, LucideIcons.users, size: 16),
                    label: Text(
                      _selectedUserIds.isEmpty ? 'Tất cả (${_scope!.people.length})' : 'Đã chọn ${_selectedUserIds.length}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    onPressed: _openPeopleFilterSheet,
                  ),
                  const SizedBox(width: 6),
                ],
                ...const ['EVENT', 'LEAVE', 'TRIP', 'BIRTHDAY', 'HOLIDAY', 'DISPATCH'].map((src) {
                  final active = _selectedSources.contains(src);
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      selected: active,
                      label: Text(calendarSourceLabel(src), style: const TextStyle(fontSize: 11.5)),
                      selectedColor: parseCalendarColor(null, source: src).withValues(alpha: 0.18),
                      onSelected: (v) {
                        setState(() {
                          if (v) {
                            _selectedSources.add(src);
                          } else if (_selectedSources.length > 1) {
                            _selectedSources.remove(src);
                          }
                        });
                        _loadItems();
                      },
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
        // Compact Month Calendar Grid
        _buildCompactMonthGrid(),
        const Divider(height: 1),
        // Selected Day / Month Agenda Header
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _showWholeMonthList
                      ? 'Tất cả lịch tháng ${_focusedMonth.month}/${_focusedMonth.year}'
                      : _formatVietnameseFullDate(_selectedDate),
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: WebPalette.neutral900),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => setState(() => _showWholeMonthList = !_showWholeMonthList),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _showWholeMonthList ? WebPalette.info500 : WebPalette.neutral100Xeff6ff,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    _showWholeMonthList ? 'Xem theo ngày' : 'Cả tháng (${_monthItems.length})',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: _showWholeMonthList ? Colors.white : WebPalette.info500,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Builder(builder: (context) {
            final list = _showWholeMonthList ? _monthItems : dayItems;
            // Đơn chờ duyệt của ngày đang chọn (xem cả tháng thì dùng khối "Chờ duyệt" phía trên).
            final dayPending = _showWholeMonthList ? const <CalendarPendingItem>[] : pendingOnDay(_pending, _selectedDate);
            if (_loading) return const Center(child: CircularProgressIndicator());
            if (list.isEmpty && dayPending.isEmpty) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _showWholeMonthList ? 'Không có lịch trong tháng này' : 'Không có lịch trong ngày này',
                      style: const TextStyle(color: WebPalette.neutral500, fontSize: 13.5),
                    ),
                    if (!_showWholeMonthList && _monthItems.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: () => setState(() => _showWholeMonthList = true),
                        child: Text('Xem ${_monthItems.length} lịch trong tháng ${_focusedMonth.month}/${_focusedMonth.year}'),
                      ),
                    ],
                  ],
                ),
              );
            }
            final both = list.isNotEmpty && dayPending.isNotEmpty;
            final showPendingOnly = dayPending.isNotEmpty && (list.isEmpty || (both && _dayTab == 1));
            final rows = showPendingOnly ? dayPending.length : list.length;
            return Column(
              children: [
                if (both)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
                    child: SegmentedButton<int>(
                      showSelectedIcon: false,
                      style: const ButtonStyle(visualDensity: VisualDensity.compact),
                      segments: [
                        ButtonSegment(value: 0, label: Text('Đã duyệt (${list.length})', style: const TextStyle(fontSize: 12.5))),
                        ButtonSegment(value: 1, label: Text('Chờ duyệt (${dayPending.length})', style: const TextStyle(fontSize: 12.5))),
                      ],
                      selected: {_dayTab},
                      onSelectionChanged: (v) => setState(() => _dayTab = v.first),
                    ),
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _loadItems,
                    child: ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 84),
                      itemCount: rows,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, i) => showPendingOnly ? _buildPendingAgendaCard(dayPending[i]) : _buildAgendaCard(list[i]),
                    ),
                  ),
                ),
              ],
            );
          }),
        ),
      ],
    );
  }

  /// Mở đơn chờ duyệt: đơn của mình ở "Đơn từ của tôi", đơn của người khác ở màn Duyệt đơn (như đơn đã duyệt trên lịch).
  void _openPendingItem(CalendarPendingItem item) {
    final nav = Navigator.of(context);
    if (item.isOwn(_scope?.selfUserId)) {
      nav.push(MaterialPageRoute(builder: (_) => const MyRequestsScreen()));
    } else {
      nav.push(MaterialPageRoute(builder: (_) => const HrmHubScreen(initialView: 'approvals')));
    }
  }

  Widget _buildCompactMonthGrid() {
    final firstDay = DateTime(_focusedMonth.year, _focusedMonth.month, 1);
    final daysInMonth = DateTime(_focusedMonth.year, _focusedMonth.month + 1, 0).day;
    final leadingBlanks = firstDay.weekday - 1; // Mon = 1 -> 0 blanks
    final totalCells = leadingBlanks + daysInMonth;
    final rows = (totalCells / 7).ceil();
    final today = DateTime.now();

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                icon: const Icon(LucideIcons.chevronLeft),
                onPressed: () {
                  setState(() => _focusedMonth = DateTime(_focusedMonth.year, _focusedMonth.month - 1, 1));
                  _loadItems();
                },
              ),
              Expanded(
                child: Text(
                  'Tháng ${_focusedMonth.month}/${_focusedMonth.year}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: WebPalette.neutral900),
                ),
              ),
              IconButton(
                icon: const Icon(LucideIcons.chevronRight),
                onPressed: () {
                  setState(() => _focusedMonth = DateTime(_focusedMonth.year, _focusedMonth.month + 1, 1));
                  _loadItems();
                },
              ),
            ],
          ),
          Row(
            children: const ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN']
                .map((d) => Expanded(
                      child: Center(
                        child: Text(d, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: WebPalette.neutral500)),
                      ),
                    ))
                .toList(),
          ),
          const SizedBox(height: 4),
          ...List.generate(rows, (row) {
            return Row(
              children: List.generate(7, (col) {
                final idx = row * 7 + col;
                final dayNum = idx - leadingBlanks + 1;
                if (dayNum < 1 || dayNum > daysInMonth) {
                  return const Expanded(child: SizedBox(height: 36));
                }
                final cellDate = DateTime(_focusedMonth.year, _focusedMonth.month, dayNum);
                final isSelected = cellDate.year == _selectedDate.year &&
                    cellDate.month == _selectedDate.month &&
                    cellDate.day == _selectedDate.day;
                final isToday = cellDate.year == today.year && cellDate.month == today.month && cellDate.day == today.day;
                final dots = _items.where((it) => it.occursOnDate(cellDate)).take(3).toList();
                final hasPending = pendingOnDay(_pending, cellDate).isNotEmpty;

                return Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() {
                      _selectedDate = cellDate;
                      _dayTab = 0;
                    }),
                    child: Container(
                      height: scaledExtent(context, 36),
                      margin: const EdgeInsets.all(1.5),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? WebPalette.info500
                            : (isToday ? WebPalette.neutral100Xeff6ff : Colors.transparent),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '$dayNum',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: isSelected || isToday ? FontWeight.w700 : FontWeight.w500,
                              color: isSelected
                                  ? Colors.white
                                  : (isToday ? WebPalette.info500 : WebPalette.neutral900),
                            ),
                          ),
                          if (dots.isNotEmpty || hasPending)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: dots
                                  .map((d) => Container(
                                        width: 4,
                                        height: 4,
                                        margin: const EdgeInsets.symmetric(horizontal: 1),
                                        decoration: BoxDecoration(
                                          color: isSelected ? Colors.white : d.color,
                                          shape: BoxShape.circle,
                                        ),
                                      ))
                                  .toList()
                                ..addAll([
                                  // Vòng rỗng màu hổ phách: ngày có đơn chờ duyệt.
                                  if (hasPending)
                                    Container(
                                      width: 5,
                                      height: 5,
                                      margin: const EdgeInsets.symmetric(horizontal: 1),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(color: isSelected ? Colors.white : WebPalette.warning600Xd97706, width: 1),
                                      ),
                                    ),
                                ]),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            );
          }),
        ],
      ),
    );
  }

  /// Đơn chờ duyệt cùng định dạng với thẻ lịch đã duyệt (vạch màu, nhãn loại, giờ, tiêu đề); thêm "Chờ (người duyệt)" màu cam.
  Widget _buildPendingAgendaCard(CalendarPendingItem item) {
    final range = pendingRangeLabel(item);
    final waiting = pendingApproverLabel(item.approverNames);
    final name = (item.subjectName ?? '').trim();
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _openPendingItem(item),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: item.color.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: item.color.withValues(alpha: 0.55)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(width: 4, height: 44, decoration: BoxDecoration(color: item.color, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: item.color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(6)),
                        child: Text(calendarSourceLabel(item.kind), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: item.color)),
                      ),
                      const SizedBox(width: 8),
                      Text(range.isEmpty ? 'Cả ngày' : range, style: const TextStyle(fontSize: 11.5, color: WebPalette.neutral500, fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(name.isEmpty ? 'Không rõ tên' : name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF18181B))),
                  const SizedBox(height: 2),
                  Text(pendingSubtitle(item), style: const TextStyle(fontSize: 12.5, color: WebPalette.neutral600)),
                  const SizedBox(height: 3),
                  Text(waiting.isEmpty ? 'Chờ duyệt' : waiting, style: const TextStyle(fontSize: 11.5, color: WebPalette.warning700Xb45309)),
                ],
              ),
            ),
            const Icon(LucideIcons.chevronRight, size: 18, color: WebPalette.neutral400),
          ],
        ),
      ),
    );
  }

  Widget _buildAgendaCard(CalendarItem item) {
    final tFmt = DateFormat('HH:mm');
    final dFmt = DateFormat('dd/MM');
    final datePrefix = _showWholeMonthList ? '${dFmt.format(item.startAt.toLocal())} • ' : '';
    final timeLabel = item.allDay
        ? '${datePrefix}Cả ngày'
        : '$datePrefix${tFmt.format(item.startAt.toLocal())} - ${tFmt.format(item.effectiveEndLocal)}';
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: item.masked ? null : () => _handleItemTap(item),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: WebPalette.neutral200),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 4,
              height: 44,
              decoration: BoxDecoration(color: item.color, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: item.color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          calendarSourceLabel(item.source),
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: item.color),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(timeLabel, style: const TextStyle(fontSize: 11.5, color: WebPalette.neutral500, fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  // Nghỉ phép/công tác: tên người là dòng chính, loại và nơi đến là dòng phụ nhỏ ("Công tác · Bình Phước").
                  if (!item.masked && (item.source == 'LEAVE' || item.source == 'TRIP') && (item.ownerName ?? '').trim().isNotEmpty) ...[
                    Text(item.ownerName!.trim(), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF18181B))),
                    const SizedBox(height: 2),
                    Text(
                      item.title.replaceFirstMapped(RegExp(r'^([^:]{1,40}):\s+'), (m) => '${m[1]} · '),
                      style: const TextStyle(fontSize: 12.5, color: WebPalette.neutral600),
                    ),
                  ] else
                    Text(
                      item.displayTitle(showOwnerPrefix: _isViewingMultiplePeople),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: item.masked ? WebPalette.neutral500 : WebPalette.neutral900,
                      ),
                    ),
                  if (!item.masked && item.roomName != null && item.roomName!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        BrandSlotIcon.lucide(MobileIconSlots.calendarEventRoom, LucideIcons.doorOpen, size: 13, color: WebPalette.neutral500),
                        const SizedBox(width: 4),
                        Text(item.roomName!, style: const TextStyle(fontSize: 12, color: WebPalette.neutral600)),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (!item.masked) const Icon(LucideIcons.chevronRight, size: 18, color: WebPalette.neutral400),
          ],
        ),
      ),
    );
  }

  Widget _buildRoomsTab() {
    final startOfWeek = _selectedDate.subtract(Duration(days: _selectedDate.weekday - 1));
    final weekStart = DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day);
    final weekEnd = weekStart.add(const Duration(days: 6));
    final dFmt = DateFormat('dd/MM/yyyy');
    final dtFmt = DateFormat('dd/MM HH:mm');
    final tFmt = DateFormat('HH:mm');
    final rooms = _rooms.isNotEmpty ? _rooms : (_settings?.rooms ?? const <CalendarRoom>[]);
    final auth = context.watch<AuthProvider>();
    final canBook = (_scope?.canBookRooms ?? false) ||
        auth.canBookCalendarRooms ||
        (auth.canCreateCalendar && (_settings?.everyoneCanBookRooms ?? false));

    return Column(
      children: [
        // Week Navigation Bar (giống Web: < 30/11/2026 - 06/12/2026 >)
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(LucideIcons.chevronLeft),
                onPressed: () {
                  setState(() => _selectedDate = _selectedDate.subtract(const Duration(days: 7)));
                  _loadRoomBookings();
                },
              ),
              Expanded(
                child: Text(
                  '${dFmt.format(weekStart)} - ${dFmt.format(weekEnd)}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: WebPalette.neutral900),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(LucideIcons.chevronRight),
                onPressed: () {
                  setState(() => _selectedDate = _selectedDate.add(const Duration(days: 7)));
                  _loadRoomBookings();
                },
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _loadingRooms
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: () async {
                    final s = await _service.getSettings().catchError((_) => _settings ?? const CalendarSettings(eventTypes: [], rooms: []));
                    if (mounted) setState(() => _settings = s);
                    await _loadRoomBookings();
                  },
                  child: rooms.isEmpty && _roomBookings.isEmpty
                      ? ListView(
                          children: const [
                            SizedBox(height: 120),
                            Center(
                              child: Text('Chưa có phòng họp nào được cấu hình', style: TextStyle(color: WebPalette.neutral500)),
                            ),
                          ],
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                          children: [
                            ...rooms.map((room) {
                              final roomBookings = _roomBookings.where((b) => b.roomId == room.id).toList()
                                ..sort((a, b) => a.startAt.compareTo(b.startAt));
                              final metaParts = <String>[
                                if (room.location != null && room.location!.trim().isNotEmpty) room.location!.trim(),
                                if (room.capacity != null && room.capacity! > 0) '${room.capacity} chỗ',
                              ];
                              return Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: WebPalette.neutral200),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        border: Border(left: BorderSide(color: room.color, width: 4)),
                                      ),
                                      child: Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  room.name,
                                                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: WebPalette.neutral900),
                                                ),
                                                if (metaParts.isNotEmpty) ...[
                                                  const SizedBox(height: 2),
                                                  Text(metaParts.join(' - '), style: const TextStyle(fontSize: 12, color: WebPalette.neutral600)),
                                                ],
                                                if (room.tools.isNotEmpty) ...[
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    room.tools.join(', '),
                                                    style: const TextStyle(fontSize: 11.5, color: WebPalette.neutral500),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          if (canBook)
                                            OutlinedButton.icon(
                                              onPressed: () => _openEventForm(initialRoomId: room.id),
                                              icon: BrandSlotIcon.lucide(MobileIconSlots.calendarRoomBook, LucideIcons.plus, size: 15),
                                              label: const Text('Đặt phòng', style: TextStyle(fontSize: 12)),
                                              style: OutlinedButton.styleFrom(
                                                visualDensity: VisualDensity.compact,
                                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const Divider(height: 1, color: WebPalette.neutral100),
                                    if (roomBookings.isEmpty)
                                      const Padding(
                                        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                        child: Text('Chưa có lịch đặt phòng trong tuần này', style: TextStyle(fontSize: 12, color: WebPalette.neutral400)),
                                      )
                                    else
                                      ...roomBookings.map((b) => InkWell(
                                            onTap: (!b.masked && b.eventId != null && b.eventId!.isNotEmpty)
                                                ? () => _openEventById(b.eventId!)
                                                : null,
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                              child: Row(
                                                children: [
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        Text(
                                                          b.masked ? 'Bận' : b.title,
                                                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: WebPalette.neutral800),
                                                        ),
                                                        const SizedBox(height: 2),
                                                        Text(
                                                          '${dtFmt.format(b.startAt.toLocal())} - ${tFmt.format(b.endAt.toLocal())}'
                                                          '${(!b.masked && b.hostName != null && b.hostName!.isNotEmpty) ? ' • ${b.hostName}' : ''}',
                                                          style: const TextStyle(fontSize: 11.5, color: WebPalette.neutral500),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  if (!b.masked) const Icon(LucideIcons.chevronRight, size: 18, color: WebPalette.neutral400),
                                                ],
                                              ),
                                            ),
                                          )),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ),
                ),
        ),
      ],
    );
  }
}
