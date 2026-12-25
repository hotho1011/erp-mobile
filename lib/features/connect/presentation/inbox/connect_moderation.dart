import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:power_quality_analysis/core/theme/web_theme/web_palette.g.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../domain/connect_repositories.dart';

/// KIỂM DUYỆT phía nhân viên (quyền `connect.moderate`, NĐ 147/2024; cùng hợp đồng web `connect-compliance.ts`): hộp nhập lý do bắt buộc cho
/// "Gỡ tin" / "Khoá tài khoản" / "Mở khoá", và màn "Nhật ký truy cập" của một khách.

/// Lý do tối thiểu (máy chủ cũng kiểm).
const int kConnectModerationReasonMin = 3;
const int kConnectModerationReasonMax = 500;

/// Lý do đã làm gọn; thiếu hoặc quá ngắn thì null (như web `moderationReason`).
String? connectModerationReason(String? value) {
  final text = (value ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.length < kConnectModerationReasonMin) return null;
  return text.length > kConnectModerationReasonMax ? text.substring(0, kConnectModerationReasonMax) : text;
}

/// Hộp nhập lý do: trả lý do đã làm gọn, hoặc null nếu huỷ (bấm ra ngoài cũng đóng).
Future<String?> showConnectReasonDialog(BuildContext context, {required String title, required String confirm, bool danger = true, Widget? icon}) =>
    showDialog<String>(context: context, builder: (_) => _ReasonDialog(title: title, confirm: confirm, danger: danger, icon: icon));

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.title, required this.confirm, required this.danger, this.icon});
  final Widget? icon;
  final String title;
  final String confirm;
  final bool danger;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _ctl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _submit() {
    final reason = connectModerationReason(_ctl.text);
    if (reason == null) {
      setState(() => _error = 'connect.inbox.moderate.reason_short'.tr());
      return;
    }
    Navigator.pop(context, reason);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    icon: widget.icon,
    title: Text(widget.title),
    content: TextField(
      key: const Key('moderationReason'),
      controller: _ctl,
      autofocus: true,
      minLines: 2,
      maxLines: 4,
      maxLength: kConnectModerationReasonMax,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _submit(),
      decoration: InputDecoration(labelText: 'connect.inbox.moderate.reason'.tr(), errorText: _error, counterText: ''),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text('connect.common.cancel'.tr())),
      ElevatedButton(
        key: const Key('moderationConfirm'),
        style: widget.danger ? ElevatedButton.styleFrom(backgroundColor: WebPalette.danger500, foregroundColor: Colors.white) : null,
        onPressed: _submit,
        child: Text(widget.confirm),
      ),
    ],
  );
}

/// Nhãn sự kiện của nhật ký truy cập.
String connectAccessEventLabel(String event) => switch (event) {
  'login' => 'connect.inbox.moderate.event.login'.tr(),
  'logout' => 'connect.inbox.moderate.event.logout'.tr(),
  'expired' => 'connect.inbox.moderate.event.expired'.tr(),
  'revoked' => 'connect.inbox.moderate.event.revoked'.tr(),
  _ => event,
};

String _two(int n) => n.toString().padLeft(2, '0');

/// "25/12 09:30" (năm khác năm nay thì thêm năm).
String connectAccessTime(DateTime at, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final base = '${_two(at.day)}/${_two(at.month)}';
  final day = at.year == today.year ? base : '$base/${at.year}';
  return '$day ${_two(at.hour)}:${_two(at.minute)}';
}

/// "Nhật ký truy cập" của một khách ở doanh nghiệp (mới trước): thời gian, sự kiện, thiết bị, IP.
class ConnectAccessLogScreen extends StatefulWidget {
  const ConnectAccessLogScreen({super.key, required this.directory, required this.customerId, required this.customerName});
  final ConnectCustomerDirectoryRepository directory;
  final String customerId;
  final String customerName;

  @override
  State<ConnectAccessLogScreen> createState() => _ConnectAccessLogScreenState();
}

class _ConnectAccessLogScreenState extends State<ConnectAccessLogScreen> {
  List<ConnectAccessLogEntry>? _entries;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final entries = await widget.directory.accessLog(widget.customerId);
      if (mounted) setState(() => _entries = entries);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    return Scaffold(
      appBar: AppBar(title: Text('connect.inbox.moderate.access_log'.tr()), bottom: PreferredSize(preferredSize: const Size.fromHeight(20), child: Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(widget.customerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: WebPalette.neutral500))))),
      body: _failed
          ? Center(child: TextButton(key: const Key('accessLogRetry'), onPressed: _load, child: Text('connect.inbox.error'.tr())))
          : entries == null
              ? const Center(child: CircularProgressIndicator())
              : entries.isEmpty
                  ? Center(child: Text('connect.inbox.moderate.access_empty'.tr(), style: const TextStyle(color: WebPalette.neutral500)))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.separated(
                        key: const Key('accessLogList'),
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) => _AccessRow(entry: entries[i]),
                      ),
                    ),
    );
  }
}

class _AccessRow extends StatelessWidget {
  const _AccessRow({required this.entry});
  final ConnectAccessLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final login = entry.event == 'login';
    final detail = [if (entry.device.isNotEmpty) entry.device, if (entry.ip != null) entry.ip!].join(' · ');
    return Padding(
      key: Key('accessLog-${entry.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(login ? LucideIcons.logIn : LucideIcons.logOut, size: 18, color: login ? WebPalette.success500 : WebPalette.neutral500),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    Text(connectAccessEventLabel(entry.event), style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(connectAccessTime(entry.at), style: const TextStyle(color: WebPalette.neutral500)),
                  ],
                ),
                if (detail.isNotEmpty) Text(detail, style: const TextStyle(fontSize: 13, color: WebPalette.neutral600)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
