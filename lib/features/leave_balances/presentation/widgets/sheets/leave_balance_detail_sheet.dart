import 'package:power_quality_analysis/shared/widgets/app_bottom_sheet.dart';
import 'package:flutter/material.dart';
import '../../../../../core/i18n/app_i18n.dart';
import '../../../../../core/permissions/hrm_permissions.dart';
import '../../../data/models/hrm_leave_balance_models.dart';
import '../../../../hrm/data/services/hrm_service.dart';

void showLeaveBalanceDetailSheet(
  BuildContext context, {
  required HrmLeaveBalanceItem balance,
  required HrmService hrmService,
}) {
  showAppModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => LeaveBalanceDetailSheet(
      balance: balance,
      hrmService: hrmService,
    ),
  );
}

class LeaveBalanceDetailSheet extends StatefulWidget {
  final HrmLeaveBalanceItem balance;
  final HrmService hrmService;

  const LeaveBalanceDetailSheet({
    super.key,
    required this.balance,
    required this.hrmService,
  });

  @override
  State<LeaveBalanceDetailSheet> createState() => _LeaveBalanceDetailSheetState();
}

class _LeaveBalanceDetailSheetState extends State<LeaveBalanceDetailSheet> {
  bool _isLoading = true;
  List<HrmLeaveTransactionItem> _transactions = [];

  @override
  void initState() {
    super.initState();
    _loadTransactions();
  }

  Future<void> _loadTransactions() async {
    try {
      final raw = await widget.hrmService.getLeaveTransactions(
        employeeId: widget.balance.employeeId,
        year: widget.balance.year,
        leaveTypeId: widget.balance.leaveTypeId,
      );
      if (mounted) {
        setState(() {
          _transactions = raw.map((e) => HrmLeaveTransactionItem.fromJson(e)).toList();
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _formatNumber(double val) {
    if (val == val.roundToDouble()) return val.toInt().toString();
    return val.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.balance;
    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          // Drag handle
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 8),
            width: 40,
            height: 4,
            decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(2)),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        b.employeeName,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                      ),
                      Text(
                        'leave.detail.subtitle'.tr(args: {'code': b.employeeCode, 'dept': b.department ?? 'leave.detail.no_department'.tr(), 'year': b.year}),
                        style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: Color(0xFFE2E8F0)),

          // Balance Overview Strip
          Container(
            padding: const EdgeInsets.all(14),
            color: const Color(0xFFF8FAFC),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildHeaderMetric('leave.card.entitlement'.tr(), _formatNumber(b.totalEntitlement)),
                _buildHeaderMetric('leave.card.seniority'.tr(), '+${_formatNumber(b.seniority)}', color: const Color(0xFF059669)),
                _buildHeaderMetric('leave.detail.carryover'.tr(), _formatNumber(b.carryover)),
                _buildHeaderMetric('leave.card.used'.tr(), _formatNumber(b.used), color: const Color(0xFFDC2626)),
                _buildHeaderMetric('leave.card.remaining'.tr(), 'leave.days_changed'.tr(args: {'days': _formatNumber(b.remaining)}),
                    color: b.remaining > 0 ? const Color(0xFF059669) : const Color(0xFFDC2626), isBold: true),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: Color(0xFFE2E8F0)),

          // Transactions title
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Row(
              children: [
                const Icon(Icons.receipt_long_outlined, size: 16, color: Color(0xFF0F172A)),
                const SizedBox(width: 6),
                Text(
                  'leave.detail.history_title'.tr(),
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                ),
                const Spacer(),
                Text(
                  'leave.detail.tx_count'.tr(args: {'count': _transactions.length}),
                  style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                ),
              ],
            ),
          ),

          // Transaction list
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: Color(0xFFD9AB00)))
                : _transactions.isEmpty
                    ? Center(
                        child: Text('leave.detail.history_empty'.tr(), style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5)),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(14),
                        itemCount: _transactions.length,
                        separatorBuilder: (_, _) => const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
                        itemBuilder: (ctx, idx) {
                          final tx = _transactions[idx];
                          final isPositive = tx.isPositive;
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                CircleAvatar(
                                  radius: 14,
                                  backgroundColor: isPositive ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
                                  child: Icon(
                                    isPositive ? Icons.add : Icons.remove,
                                    size: 14,
                                    color: isPositive ? const Color(0xFF059669) : const Color(0xFFDC2626),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        tx.typeLabel,
                                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                                      ),
                                      if (tx.reason != null && tx.reason!.isNotEmpty)
                                        Text(
                                          tx.reason!,
                                          style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569)),
                                        ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${tx.safeCreatedAt.day.toString().padLeft(2, '0')}/${tx.safeCreatedAt.month.toString().padLeft(2, '0')}/${tx.safeCreatedAt.year}'
                                        '${tx.createdByName != null ? ' · ${tx.createdByName}' : ''}',
                                        style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8)),
                                      ),
                                    ],
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      '${isPositive ? '+' : ''}${_formatNumber(tx.safeAmount)}',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color: isPositive ? const Color(0xFF059669) : const Color(0xFFDC2626),
                                      ),
                                    ),
                                    Text(
                                      'leave.detail.balance'.tr(args: {'value': _formatNumber(tx.safeBalanceAfter)}),
                                      style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
          if (HrmCapabilities.instance.can('hrm.leave.manage'))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _openAnnualLeaveAdjustDialog,
                  icon: const Icon(Icons.tune_rounded, size: 17),
                  label: const Text('Điều chỉnh quỹ phép năm', style: TextStyle(fontWeight: FontWeight.w700)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openAnnualLeaveAdjustDialog() async {
    final daysCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    bool submitting = false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Điều chỉnh quỹ phép năm', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${widget.balance.employeeName} (${widget.balance.employeeCode}) · Năm ${widget.balance.year}',
                style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: daysCtrl,
                keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
                decoration: InputDecoration(
                  labelText: 'Số ngày điều chỉnh (ví dụ: +1 hoặc -0.5)',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Lý do điều chỉnh',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  isDense: true,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: submitting ? null : () => Navigator.pop(ctx, false), child: const Text('Hủy')),
            ElevatedButton(
              onPressed: submitting
                  ? null
                  : () async {
                      final delta = double.tryParse(daysCtrl.text.trim().replaceAll(',', '.'));
                      final reason = reasonCtrl.text.trim();
                      if (delta == null || delta == 0 || reason.isEmpty) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(content: Text('Vui lòng nhập số ngày khác 0 và lý do điều chỉnh')),
                        );
                        return;
                      }
                      setDialogState(() => submitting = true);
                      final success = await widget.hrmService.adjustAnnualLeave(
                        employeeId: widget.balance.employeeId,
                        year: widget.balance.year,
                        deltaDays: delta,
                        reason: reason,
                        leaveTypeId: widget.balance.leaveTypeId,
                      );
                      if (ctx.mounted) Navigator.pop(ctx, success);
                    },
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
              child: submitting
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Text('Xác nhận'),
            ),
          ],
        ),
      ),
    );
    daysCtrl.dispose();
    reasonCtrl.dispose();

    if (ok == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đã điều chỉnh quỹ phép năm thành công'),
          backgroundColor: Color(0xFF059669),
          behavior: SnackBarBehavior.floating,
        ),
      );
      _loadTransactions();
    } else if (ok == false && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Không thể điều chỉnh quỹ phép năm. Vui lòng kiểm tra lại.'),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Widget _buildHeaderMetric(String label, String value, {Color? color, bool isBold = false}) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: isBold ? 13 : 11.5,
            fontWeight: isBold ? FontWeight.w900 : FontWeight.bold,
            color: color ?? const Color(0xFF0F172A),
          ),
        ),
      ],
    );
  }
}
