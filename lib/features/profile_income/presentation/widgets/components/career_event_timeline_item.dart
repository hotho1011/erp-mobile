import 'package:flutter/material.dart';

import '../../../../../core/i18n/app_i18n.dart';
import '../../../../../core/utils/formatters.dart';
import '../../../data/models/self_service_models.dart';

/// Một mốc trong "Lịch sử bổ nhiệm và công tác" (web `career-timeline.tsx` `EventCard`): quyết định, hợp đồng hoặc mốc
/// thay đổi lương, kèm ngày ban hành, hiệu lực từ/đến và nhãn "Chờ hiệu lực" / "Đã hết hiệu lực" / "Đã áp dụng".
class CareerEventTimelineItem extends StatelessWidget {
  final CareerEventView event;
  final bool isFirst;
  final String Function(dynamic raw) formatDate;

  const CareerEventTimelineItem({
    super.key,
    required this.event,
    required this.isFirst,
    required this.formatDate,
  });

  String _heading() {
    final ev = event;
    if (ev.isSalary) {
      final title = ev.title ?? 'profile.work.salary_change_title'.tr();
      final amount = ev.baseSalary != null ? ': ${Formatters.formatCurrency(ev.baseSalary)}' : '';
      return '$title$amount';
    }
    final title = ev.title ?? 'profile.work.contract_labor'.tr();
    return ev.isDecision && ev.positionName != null ? '$title: ${ev.positionName}' : title;
  }

  String _dateRange() {
    final from = formatDate(event.effectiveDate);
    final to = event.rangeEnd;
    if (event.isDecision) {
      return to != null
          ? 'profile.work.effective_from_to'.tr(args: {'from': from, 'to': formatDate(to)})
          : 'profile.work.effective_from'.tr(args: {'from': from});
    }
    return '$from - ${to != null ? formatDate(to) : 'profile.work.present'.tr()}';
  }

  @override
  Widget build(BuildContext context) {
    final ev = event;
    final (tagText, tagFg, tagBg, tagBorder) = switch (ev.source) {
      CareerEventSource.decision => (
          'profile.work.tag_decision'.tr(),
          const Color(0xFF1E40AF),
          const Color(0xFFEFF6FF),
          const Color(0xFF93C5FD),
        ),
      CareerEventSource.salary => (
          'profile.work.tag_salary'.tr(),
          const Color(0xFF5B21B6),
          const Color(0xFFF5F3FF),
          const Color(0xFFC4B5FD),
        ),
      CareerEventSource.contract => (
          'profile.work.tag_contract'.tr(),
          const Color(0xFF475569),
          const Color(0xFFF1F5F9),
          const Color(0xFFCBD5E1),
        ),
    };
    final dotColor = isFirst ? const Color(0xFF021E73) : const Color(0xFF94A3B8);
    final note = ev.note;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 4),
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: dotColor,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: [BoxShadow(color: dotColor.withValues(alpha: 0.35), spreadRadius: 2)],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: ev.pending ? const Color(0xFFFFFBEB) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: ev.pending ? const Color(0xFFFDE68A) : const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        ev.isSalary ? Icons.payments_outlined : Icons.work_outline_rounded,
                        size: 14,
                        color: ev.isSalary ? const Color(0xFF6D28D9) : const Color(0xFF021E73),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            _heading(),
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                          ),
                          _Chip(text: tagText, fg: tagFg, bg: tagBg, border: tagBorder),
                          for (final badge in ev.badges) _badgeChip(badge),
                          if (ev.reference != null)
                            Text(
                              ev.reference!,
                              style: const TextStyle(fontSize: 10.5, fontFamily: 'monospace', color: Color(0xFF64748B)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.calendar_today_outlined, size: 11, color: Color(0xFF94A3B8)),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        _dateRange(),
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF1D4ED8)),
                      ),
                    ),
                  ],
                ),
                if (ev.isDecision && ev.issueDate != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'profile.work.issue_date'.tr(args: {'date': formatDate(ev.issueDate)}),
                    style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                  ),
                ],
                if (ev.unitName != null) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.apartment_rounded, size: 11, color: Color(0xFF94A3B8)),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          'profile.work.unit_label'.tr(args: {'unit': ev.unitName}),
                          style: const TextStyle(fontSize: 10.5, color: Color(0xFF475569), fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ],
                if (note != null && note.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Text(note, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _badgeChip(CareerEventBadge badge) => switch (badge) {
        CareerEventBadge.pending => _Chip(
            text: 'profile.work.badge_pending'.tr(),
            fg: const Color(0xFF92400E),
            bg: const Color(0xFFFFFBEB),
            border: const Color(0xFFFCD34D),
          ),
        CareerEventBadge.expired => _Chip(
            text: 'profile.work.badge_expired'.tr(),
            fg: const Color(0xFF475569),
            bg: const Color(0xFFF1F5F9),
            border: const Color(0xFFCBD5E1),
          ),
        CareerEventBadge.applied => _Chip(
            text: 'profile.work.badge_applied'.tr(),
            fg: const Color(0xFF166534),
            bg: const Color(0xFFF0FDF4),
            border: const Color(0xFF86EFAC),
          ),
      };
}

class _Chip extends StatelessWidget {
  final String text;
  final Color fg;
  final Color bg;
  final Color border;

  const _Chip({required this.text, required this.fg, required this.bg, required this.border});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: border),
        ),
        child: Text(text, style: TextStyle(fontSize: 9.5, color: fg, fontWeight: FontWeight.w600)),
      );
}
