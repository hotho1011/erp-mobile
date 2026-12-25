import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/web_palette.g.dart';
import 'package:power_quality_analysis/shared/widgets/app_bottom_sheet.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../sync/calendar_sync_mapping.dart';
import '../../sync/calendar_sync_service.dart';

/// Cài đặt "Đồng bộ lịch điện thoại" (mở từ thanh đầu màn Lịch biểu): công tắc, phạm vi (khi xem được lịch người khác),
/// lịch ghi (khi máy có nhiều lịch ghi được), trạng thái + đồng bộ ngay. Thiếu quyền Lịch: một dòng + nút mở Cài đặt.
class CalendarSyncSheet extends StatelessWidget {
  final CalendarSyncService service;
  final bool canChooseScope;

  const CalendarSyncSheet({super.key, required this.service, required this.canChooseScope});

  static Future<void> show(BuildContext context, {required bool canChooseScope, CalendarSyncService? service}) {
    final s = service ?? CalendarSyncService.instance;
    return showAppModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (_) => CalendarSyncSheet(service: s, canChooseScope: canChooseScope),
    );
  }

  Future<void> _toggle(bool on) async {
    if (on) {
      await service.enable();
    } else {
      await service.disable();
    }
  }

  Future<void> _pickCalendar(BuildContext context) async {
    final current = service.targetCalendar?.id;
    final picked = await showAppModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            for (final c in service.calendars)
              ListTile(
                title: Text(c.label, maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: c.id == current ? const Icon(LucideIcons.check, size: 18, color: WebPalette.info500) : null,
                onTap: () => Navigator.of(ctx).pop(c.id),
              ),
          ],
        ),
      ),
    );
    if (picked != null) await service.setCalendar(picked);
  }

  String _statusText() {
    switch (service.status) {
      case CalendarSyncStatus.syncing:
        return 'calendar.sync.status_syncing'.tr();
      case CalendarSyncStatus.error:
        return 'calendar.sync.status_error'.tr();
      case CalendarSyncStatus.noCalendar:
        return 'calendar.sync.no_calendar'.tr();
      default:
        final at = service.lastSyncAt;
        if (at == null) return '';
        return 'calendar.sync.status_done'.tr(args: {'time': DateFormat('HH:mm dd/MM').format(at)});
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final enabled = service.settings.enabled;
        final needsPermission = service.status == CalendarSyncStatus.needsPermission;
        final target = service.targetCalendar;
        final status = _statusText();
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'calendar.sync.title'.tr(),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: WebPalette.neutral900),
                      ),
                    ),
                    Switch(
                      key: const ValueKey('calendar-sync-switch'),
                      value: enabled,
                      activeThumbColor: WebPalette.info500,
                      onChanged: service.hasSession ? _toggle : null,
                    ),
                  ],
                ),
                if (needsPermission)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'calendar.sync.no_permission'.tr(),
                          style: const TextStyle(fontSize: 13, color: WebPalette.danger600Xb91c1c),
                        ),
                      ),
                      TextButton(
                        onPressed: service.openSettings,
                        child: Text('calendar.sync.open_settings'.tr()),
                      ),
                    ],
                  ),
                if (enabled && !needsPermission) ...[
                  if (canChooseScope)
                    Padding(
                      padding: const EdgeInsets.only(top: 8, right: 8),
                      child: SegmentedButton<CalendarSyncScope>(
                        showSelectedIcon: false,
                        style: const ButtonStyle(visualDensity: VisualDensity.compact),
                        segments: [
                          ButtonSegment(value: CalendarSyncScope.mine, label: Text('calendar.sync.scope_mine'.tr())),
                          ButtonSegment(value: CalendarSyncScope.all, label: Text('calendar.sync.scope_all'.tr())),
                        ],
                        selected: {service.settings.scope},
                        onSelectionChanged: (s) => service.setScope(s.first),
                      ),
                    ),
                  if (target != null && service.calendars.length > 1)
                    InkWell(
                      onTap: () => _pickCalendar(context),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 12, 8, 4),
                        child: Row(
                          children: [
                            Text('calendar.sync.calendar'.tr(), style: const TextStyle(fontSize: 13, color: WebPalette.neutral500)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                target.label,
                                textAlign: TextAlign.end,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: WebPalette.neutral900),
                              ),
                            ),
                            const Icon(LucideIcons.chevronRight, size: 16, color: WebPalette.neutral500),
                          ],
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          status,
                          style: TextStyle(
                            fontSize: 12,
                            color: service.status == CalendarSyncStatus.error ? WebPalette.danger600Xb91c1c : WebPalette.neutral500,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: service.status == CalendarSyncStatus.syncing ? null : () => service.sync(force: true),
                        child: Text('calendar.sync.now'.tr()),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

