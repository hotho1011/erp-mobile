import 'package:flutter/material.dart';

import '../../../../../core/i18n/app_i18n.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../data/models/self_service_models.dart';

/// Tab "Mức lương" (web `my-salary-screen.tsx`): mức đang áp dụng hôm nay, thay đổi sắp tới và lịch sử lương của mình.
/// Chỉ xem; dữ liệu từ `GET /hrm/v1/my-salary` (quyền `hrm.self.salary`).
class ProfileSalaryTabContent extends StatelessWidget {
  final MySalary? salary;
  final bool loading;
  final String? error;
  final Future<void> Function() onRefresh;

  const ProfileSalaryTabContent({
    super.key,
    required this.salary,
    required this.loading,
    required this.error,
    required this.onRefresh,
  });

  static String formatDate(String? raw) => Formatters.formatDate(raw);

  /// Số tiền kiểu web `formatMoneyVnd`: trống thì "----".
  static String money(num? value) => value == null ? '----' : Formatters.formatCurrency(value);

  @override
  Widget build(BuildContext context) {
    final current = salary?.current;
    final upcoming = salary?.upcoming;
    final history = salary?.history ?? const <SalaryEntry>[];

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'profile.salary.title'.tr(),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
            ),
            const SizedBox(height: 2),
            Text(
              'profile.salary.subtitle'.tr(),
              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), height: 1.3),
            ),
            const SizedBox(height: 12),
            if (error != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Text(
                  error!.isNotEmpty ? error! : 'profile.salary.load_error'.tr(),
                  style: const TextStyle(fontSize: 12, color: Color(0xFFB91C1C)),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // 1. Mức lương đang áp dụng
            _SummaryCard(
              icon: Icons.account_balance_wallet_outlined,
              iconColor: const Color(0xFF2563EB),
              label: 'profile.salary.current_title'.tr(),
              background: const Color(0xFFEFF6FF),
              border: const Color(0xFFDBEAFE),
              amountColor: const Color(0xFF1D4ED8),
              amount: current != null ? money(current.baseSalary) : null,
              detail: current == null
                  ? null
                  : 'profile.salary.applied_from'.tr(args: {'date': formatDate(current.effectiveFrom)}),
              empty: loading ? 'profile.salary.loading'.tr() : 'profile.salary.current_empty'.tr(),
            ),
            const SizedBox(height: 10),

            // 2. Thay đổi sắp tới
            _SummaryCard(
              icon: Icons.event_repeat_rounded,
              iconColor: const Color(0xFFD97706),
              label: 'profile.salary.upcoming_title'.tr(),
              background: upcoming != null ? const Color(0xFFFFFBEB) : Colors.white,
              border: upcoming != null ? const Color(0xFFFDE68A) : const Color(0xFFE2E8F0),
              amountColor: const Color(0xFF92400E),
              amount: upcoming != null ? money(upcoming.baseSalary) : null,
              detail: upcoming == null
                  ? null
                  : 'profile.salary.applied_from'.tr(args: {'date': formatDate(upcoming.effectiveFrom)}),
              empty: loading ? 'profile.salary.loading'.tr() : 'profile.salary.upcoming_empty'.tr(),
            ),
            const SizedBox(height: 16),

            // 3. Lịch sử lương
            Text(
              'profile.salary.history_title'.tr(args: {'count': history.length}),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF475569), letterSpacing: 0.3),
            ),
            const SizedBox(height: 8),
            if (history.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Center(
                  child: Text(
                    loading ? 'profile.salary.loading'.tr() : 'profile.salary.history_empty'.tr(),
                    style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                  ),
                ),
              )
            else
              for (final e in history) ...[
                _HistoryRow(entry: e),
                const SizedBox(height: 8),
              ],
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final Color background;
  final Color border;
  final Color amountColor;
  final String? amount;
  final String? detail;
  final String empty;

  const _SummaryCard({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.background,
    required this.border,
    required this.amountColor,
    required this.amount,
    required this.detail,
    required this.empty,
  });

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: iconColor),
                const SizedBox(width: 6),
                Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF475569))),
              ],
            ),
            if (amount != null) ...[
              const SizedBox(height: 6),
              Text(amount!, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: amountColor)),
              if (detail != null) ...[
                const SizedBox(height: 2),
                Text(detail!, style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
              ],
            ] else ...[
              const SizedBox(height: 8),
              Text(empty, style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B))),
            ],
          ],
        ),
      );
}

class _HistoryRow extends StatelessWidget {
  final SalaryEntry entry;

  const _HistoryRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final to = entry.effectiveTo != null
        ? ProfileSalaryTabContent.formatDate(entry.effectiveTo)
        : 'profile.salary.until_now'.tr();
    final reason = entry.changeReason;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  '${ProfileSalaryTabContent.formatDate(entry.effectiveFrom)} - $to',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                ProfileSalaryTabContent.money(entry.baseSalary),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF1D4ED8)),
              ),
            ],
          ),
          if (reason != null) ...[
            const SizedBox(height: 4),
            Text(
              'profile.salary.reason'.tr(args: {'reason': reason}),
              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
            ),
          ],
        ],
      ),
    );
  }
}
