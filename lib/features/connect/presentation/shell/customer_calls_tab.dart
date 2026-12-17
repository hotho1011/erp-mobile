import 'package:flutter/material.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../call/connect_call_log.dart';
import '../../domain/connect_links.dart';
import '../connect_list_tile.dart';
import '../connect_style.dart';

/// Tab "Cuộc gọi" của khách: nhật ký cuộc gọi với nhân viên (đến / đi / nhỡ, thoại / video, thời lượng). Bấm một dòng để mở lại
/// hội thoại (gọi lại bằng nút ở đầu khung chat). Nhật ký lưu trên máy.
class CustomerCallsTab extends StatefulWidget {
  const CustomerCallsTab({super.key});

  @override
  State<CustomerCallsTab> createState() => _CustomerCallsTabState();
}

class _CustomerCallsTabState extends State<CustomerCallsTab> {
  @override
  void initState() {
    super.initState();
    ConnectCallLog.instance.load();
  }

  void _open(ConnectCallLogEntry e) {
    if (e.conversationId.isEmpty) return;
    ConnectLinkInbox.pending.value = ConnectLink(tenantCode: e.tenantCode, conversationId: e.conversationId);
  }

  @override
  Widget build(BuildContext context) {
    final p = ConnectPalette.of(context);
    return SafeArea(
      bottom: false,
      child: ConnectMaxWidth(
        maxWidth: 760,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(children: [Expanded(child: Text('connect.shell.calls'.tr(), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: p.ink)))]),
            ),
            Expanded(
              child: ValueListenableBuilder<List<ConnectCallLogEntry>>(
                valueListenable: ConnectCallLog.instance.entries,
                builder: (context, list, _) {
                  if (list.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.call_outlined, size: 52, color: p.muted),
                            const SizedBox(height: 12),
                            Text('connect.calls.empty'.tr(), key: const Key('callsEmpty'), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: p.muted, height: 1.4)),
                          ],
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    key: const Key('callsList'),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => Divider(height: 1, indent: 76, color: p.line),
                    itemBuilder: (context, i) {
                      final e = list[i];
                      final color = e.missed ? p.danger : p.muted;
                      final icon = e.missed ? Icons.call_missed_rounded : (e.outgoing ? Icons.call_made_rounded : Icons.call_received_rounded);
                      final kind = (e.video ? 'connect.calls.video' : 'connect.calls.audio').tr();
                      final status = e.missed
                          ? 'connect.calls.missed'.tr()
                          : !e.answered
                          ? 'connect.calls.no_answer'.tr()
                          : connectCallDuration(e.durationSeconds);
                      return ConnectThreadTile(
                        key: Key('call_${e.callId}'),
                        avatar: ConnectTenantLogo(name: e.businessName.isNotEmpty ? e.businessName : e.name, size: 52),
                        title: e.businessName.isNotEmpty && e.name != e.businessName ? '${e.name} · ${e.businessName}' : e.name,
                        preview: '$kind · $status',
                        time: e.at,
                        trailing: Icon(icon, size: 18, color: color),
                        onTap: () => _open(e),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Thời lượng "mm:ss" (hoặc "h:mm:ss").
String connectCallDuration(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  String two(int v) => v.toString().padLeft(2, '0');
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  return h > 0 ? '$h:${two(m)}:${two(s % 60)}' : '${two(m)}:${two(s % 60)}';
}
