import 'package:flutter/material.dart';
import '../../../requests/presentation/widgets/hrm_request_formatters.dart';
import '../../data/my_leave_service.dart';
import '../../domain/my_leave_models.dart';

/// Mục 3.10: Màn hình "Phép của tôi" — xem phép năm và quỹ nghỉ bù của chính mình (`hrm.self.leave`).
class MyLeaveScreen extends StatefulWidget {
  const MyLeaveScreen({super.key});

  @override
  State<MyLeaveScreen> createState() => _MyLeaveScreenState();
}

class _MyLeaveScreenState extends State<MyLeaveScreen> with SingleTickerProviderStateMixin {
  final MyLeaveService _service = MyLeaveService();
  late final TabController _tabController;

  int _selectedYear = DateTime.now().year;
  int _compOffPage = 1;

  HrmMyLeaveBalances? _leaveData;
  HrmMyCompOff? _compOffData;
  bool _loadingLeave = true;
  bool _loadingCompOff = true;
  String? _leaveError;
  String? _compOffError;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadLeave();
    _loadCompOff();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadLeave() async {
    setState(() {
      _loadingLeave = true;
      _leaveError = null;
    });
    try {
      final data = await _service.getMyLeaveBalances(year: _selectedYear);
      if (!mounted) return;
      setState(() {
        _leaveData = data;
        _loadingLeave = false;
      });
    } on MyLeaveForbiddenException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingLeave = false;
        _leaveError = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingLeave = false;
        _leaveError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _loadCompOff({int? page}) async {
    final targetPage = page ?? _compOffPage;
    setState(() {
      _loadingCompOff = true;
      _compOffError = null;
    });
    try {
      final data = await _service.getMyCompOff(page: targetPage, pageSize: 20);
      if (!mounted) return;
      setState(() {
        _compOffPage = targetPage;
        _compOffData = data;
        _loadingCompOff = false;
      });
    } on MyLeaveForbiddenException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingCompOff = false;
        _compOffError = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingCompOff = false;
        _compOffError = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  String _entryKindLabel(String kind) {
    switch (kind) {
      case 'ACCRUAL':
        return 'Cộng nghỉ bù';
      case 'RESERVE':
        return 'Giữ chỗ (chờ duyệt)';
      case 'USAGE':
        return 'Đã sử dụng';
      case 'RELEASE':
        return 'Hoàn lại giữ chỗ';
      case 'ADJUST':
        return 'Điều chỉnh';
      case 'EXPIRE':
        return 'Hết hạn';
      default:
        return kind;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('Phép của tôi', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, size: 20),
            onPressed: () {
              _loadLeave();
              _loadCompOff();
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: const Color(0xFF38BDF8),
          labelColor: Colors.white,
          unselectedLabelColor: const Color(0xFF94A3B8),
          tabs: const [
            Tab(text: 'Phép năm'),
            Tab(text: 'Quỹ nghỉ bù'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildLeaveTab(),
          _buildCompOffTab(),
        ],
      ),
    );
  }

  Widget _buildLeaveTab() {
    if (_loadingLeave) return const Center(child: CircularProgressIndicator());
    if (_leaveError != null) {
      return _errorBox(_leaveError!, _loadLeave);
    }

    final summary = _leaveData?.summary;
    final balances = _leaveData?.balances ?? const [];

    return RefreshIndicator(
      onRefresh: _loadLeave,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Year selector bar
          Row(
            children: [
              const Text('Năm tính phép', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: _selectedYear > 2000
                    ? () {
                        setState(() => _selectedYear--);
                        _loadLeave();
                      }
                    : null,
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                child: Text('$_selectedYear', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right_rounded),
                onPressed: _selectedYear < 2100
                    ? () {
                        setState(() => _selectedYear++);
                        _loadLeave();
                      }
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (summary != null) ...[
            const Text('Phép năm', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
            const SizedBox(height: 2),
            const Text(
              'Số ngày phép của riêng bạn theo năm: tồn từ năm trước, phát sinh trong năm, đã dùng và còn lại.',
              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 12),
            // Tổng phép năm cả năm theo chính sách, GỒM phép thâm niên (như web): người có thâm niên thấy 13, không phải 12.
            _kpiCard(
              'Tổng phép năm',
              formatViDecimal(_leaveData!.annualTotalEntitlement),
              const Color(0xFF2563EB),
              subtitle: _leaveData!.annualSeniority > 0
                  ? 'Định mức ${formatViDecimal(_leaveData!.annualBase)} + thâm niên ${formatViDecimal(_leaveData!.annualSeniority)}'
                  : 'Theo chính sách của công ty',
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _kpiCard(
                    'Tồn đầu năm',
                    formatViDecimal(summary.openingBalance),
                    const Color(0xFF0F172A),
                    subtitle: 'Phép chuyển từ năm trước',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _kpiCard(
                    'Phát sinh trong năm',
                    formatViDecimal(summary.accrued),
                    const Color(0xFF0F172A),
                    subtitle: 'Điều chỉnh: ${formatViDecimal(summary.adjusted)}',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _kpiCard(
                    'Đã dùng',
                    formatViDecimal(summary.used),
                    const Color(0xFF0F172A),
                    subtitle: 'Tổng phép năm: ${formatViDecimal(_leaveData!.annualTotalEntitlement)}',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _kpiCard(
                    'Đang chờ duyệt',
                    formatViDecimal(summary.pending),
                    const Color(0xFF0F172A),
                    subtitle: 'Đơn nghỉ đã gửi, chưa duyệt',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _kpiCard(
                    'Còn lại',
                    formatViDecimal(summary.remaining < 0 ? 0 : summary.remaining),
                    summary.remaining > 0 ? const Color(0xFF059669) : const Color(0xFF64748B),
                    subtitle: 'Dùng ngay được ${formatViDecimal(summary.available < 0 ? 0 : summary.available)} ngày',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _kpiCard(
                    'Phép bảo lưu',
                    formatViDecimal(summary.carryoverRemaining ?? 0),
                    const Color(0xFF0F172A),
                    subtitle: (summary.carryoverRemaining ?? 0) > 0 && summary.carryoverExpiryDate != null
                        ? 'Hạn: ${formatYmdToDmy(summary.carryoverExpiryDate)}'
                        : 'Không có phép bảo lưu',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          const Text('Chi tiết quỹ từng loại phép', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
          const SizedBox(height: 8),
          if (balances.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text('Chưa có quỹ phép nào trong năm này', style: TextStyle(color: Color(0xFF64748B)))),
            )
          else
            ...balances.map((b) => Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(b.leaveTypeName, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                          ),
                          if (b.isAnnual)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(10)),
                              child: const Text('Phép năm', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF2563EB))),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(child: _miniMetric('Tồn đầu năm', formatViDecimal(b.openingBalance))),
                          Expanded(child: _miniMetric('Phát sinh', formatViDecimal(b.accrued))),
                          Expanded(child: _miniMetric('Điều chỉnh', formatViDecimal(b.adjusted))),
                        ],
                      ),
                      if (b.isAnnual) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(child: _miniMetric('Tổng phép năm', formatViDecimal(b.totalEntitlement))),
                            Expanded(
                              child: _miniMetric(
                                'Trong đó thâm niên',
                                b.seniorityTotal > 0 ? '+${formatViDecimal(b.seniorityTotal)}' : '0',
                                valueColor: b.seniorityTotal > 0 ? const Color(0xFF059669) : const Color(0xFF0F172A),
                              ),
                            ),
                            const Expanded(child: SizedBox.shrink()),
                          ],
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(child: _miniMetric('Đã dùng', formatViDecimal(b.used))),
                          Expanded(child: _miniMetric('Đang chờ', formatViDecimal(b.pending))),
                          Expanded(
                            child: _miniMetric(
                              'Còn lại',
                              formatLeaveDuration(b.remaining < 0 ? 0 : b.remaining, b.unit),
                              valueColor: b.remaining > 0 ? const Color(0xFF059669) : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                )),
        ],
      ),
    );
  }

  Widget _buildCompOffTab() {
    if (_loadingCompOff) return const Center(child: CircularProgressIndicator());
    if (_compOffError != null) {
      return _errorBox(_compOffError!, _loadCompOff);
    }
    final data = _compOffData;
    if (data == null || !data.enabled) {
      return RefreshIndicator(
        onRefresh: _loadCompOff,
        child: ListView(
          children: const [
            SizedBox(height: 120),
            Icon(Icons.hourglass_disabled_outlined, size: 44, color: Color(0xFF94A3B8)),
            SizedBox(height: 10),
            Center(
              child: Text(
                'Công ty chưa bật quỹ nghỉ bù',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
              ),
            ),
          ],
        ),
      );
    }

    final totalPages = (data.total / data.pageSize).ceil().clamp(1, 9999);

    return RefreshIndicator(
      onRefresh: _loadCompOff,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Quỹ nghỉ bù', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
          const SizedBox(height: 2),
          const Text(
            'Số ngày nghỉ bù bạn đang có, hạn dùng từng lô và lịch sử cộng, dùng quỹ của riêng bạn.',
            style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _kpiCard(
                  'Còn dùng được',
                  formatViDecimal(data.available),
                  const Color(0xFF059669),
                  subtitle: 'Ngày nghỉ bù có thể xin nghỉ ngay',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _kpiCard(
                  'Đang giữ chỗ',
                  formatViDecimal(data.reserved),
                  const Color(0xFF0F172A),
                  subtitle: 'Đơn nghỉ bù chờ duyệt',
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _kpiCard(
            'Sắp hết hạn',
            data.nextExpiry != null && data.nextExpiry!.isNotEmpty ? formatYmdToDmy(data.nextExpiry) : '—',
            const Color(0xFF0F172A),
            subtitle: data.nextExpiry != null && data.nextExpiry!.isNotEmpty
                ? 'Hạn dùng gần nhất của lô nghỉ bù'
                : 'Không có lô nào có hạn',
          ),
          const SizedBox(height: 16),
          const Text('Các lô nghỉ bù còn số dư', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
          const SizedBox(height: 8),
          if (data.lots.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Center(
                child: Text('Bạn chưa có lô nghỉ bù nào còn số dư.', style: TextStyle(fontSize: 13, color: Color(0xFF64748B))),
              ),
            )
          else
            ...data.lots.map((l) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Ngày nhận: ${formatYmdToDmy(l.openedOn)}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                          Text(
                            l.expiresOn != null ? 'Hạn dùng: ${formatYmdToDmy(l.expiresOn)}' : 'Không có hạn dùng',
                            style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${formatViDecimal(l.remaining)} / ${formatViDecimal(l.granted)} ngày',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: l.expired ? const Color(0xFFDC2626) : const Color(0xFF059669),
                            ),
                          ),
                          Text(
                            l.expired ? 'Đã hết hạn' : 'Còn hiệu lực',
                            style: TextStyle(fontSize: 11, color: l.expired ? const Color(0xFFDC2626) : const Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ],
                  ),
                )),
          const SizedBox(height: 16),
          Row(
            children: [
              const Text('Lịch sử giao dịch', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
              const Spacer(),
              Text('${data.total} giao dịch', style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
            ],
          ),
          const SizedBox(height: 8),
          if (data.entries.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Center(
                child: Text('Chưa có giao dịch nghỉ bù nào.', style: TextStyle(fontSize: 13, color: Color(0xFF64748B))),
              ),
            )
          else
            ...data.entries.map((e) {
              final isPositive = e.days >= 0;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_entryKindLabel(e.kind), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                          const SizedBox(height: 2),
                          Text(
                            'Ngày: ${formatYmdToDmy(e.occurredOn)}'
                            '${e.expiresOn != null && e.expiresOn!.isNotEmpty ? ' • Hạn lô: ${formatYmdToDmy(e.expiresOn)}' : ''}'
                            '${e.reason != null && e.reason!.isNotEmpty ? ' • ${e.reason}' : ''}',
                            style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${isPositive ? '+' : ''}${formatViDecimal(e.days)} ngày',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: isPositive ? const Color(0xFF059669) : const Color(0xFFDC2626),
                      ),
                    ),
                  ],
                ),
              );
            }),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OutlinedButton(
                onPressed: _compOffPage > 1 ? () => _loadCompOff(page: _compOffPage - 1) : null,
                child: const Text('Trước'),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Text('Trang $_compOffPage/$totalPages', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              ),
              OutlinedButton(
                onPressed: _compOffPage < totalPages ? () => _loadCompOff(page: _compOffPage + 1) : null,
                child: const Text('Sau'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _kpiCard(String label, String value, Color valueColor, {String? subtitle}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w500)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: valueColor)),
          if (subtitle != null && subtitle.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(subtitle, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
          ],
        ],
      ),
    );
  }

  Widget _miniMetric(String label, String value, {Color valueColor = const Color(0xFF0F172A)}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
        const SizedBox(height: 2),
        Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: valueColor)),
      ],
    );
  }

  Widget _errorBox(String message, VoidCallback onRetry) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.info_outline_rounded, size: 40, color: Color(0xFF64748B)),
            const SizedBox(height: 10),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF334155))),
            const SizedBox(height: 12),
            ElevatedButton(onPressed: onRetry, child: const Text('Thử lại')),
          ],
        ),
      ),
    );
  }
}
