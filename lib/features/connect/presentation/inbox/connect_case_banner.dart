import 'package:flutter/material.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../data/api/connect_http.dart';
import '../../domain/connect_models.dart';
import '../../domain/connect_repositories.dart';
import '../connect_style.dart';

/// Trạng thái một cuộc trò chuyện với khách theo cách nhân viên làm việc: Chờ nhận -> Đang xử lý -> Đã xong.
/// Suy từ dữ liệu hộp thư hiện có: chưa có người phụ trách = Chờ nhận; `resolved` = Đã xong; còn lại = Đang xử lý.
enum ConnectCaseState { waiting, handling, done }

ConnectCaseState connectCaseStateOf(ConnectInboxItem i) {
  if (i.status == ConnectInboxStatus.resolved) return ConnectCaseState.done;
  return (i.assigneeId ?? '').isEmpty ? ConnectCaseState.waiting : ConnectCaseState.handling;
}

String connectCaseLabel(ConnectCaseState s) => switch (s) {
  ConnectCaseState.waiting => 'connect.case.waiting'.tr(),
  ConnectCaseState.handling => 'connect.case.handling'.tr(),
  ConnectCaseState.done => 'connect.case.done'.tr(),
};

Color connectCaseColor(BuildContext context, ConnectCaseState s) {
  final p = ConnectPalette.of(context);
  return switch (s) {
    ConnectCaseState.waiting => p.warn,
    ConnectCaseState.handling => const Color(0xFF2563EB),
    ConnectCaseState.done => p.ok,
  };
}

/// Nhãn nhỏ trạng thái (dòng danh sách).
class ConnectCasePill extends StatelessWidget {
  const ConnectCasePill(this.state, {super.key});
  final ConnectCaseState state;

  @override
  Widget build(BuildContext context) {
    final color = connectCaseColor(context, state);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
      child: Text(connectCaseLabel(state), maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
    );
  }
}

/// Dải dưới thanh tiêu đề khung chat khách (NHÂN VIÊN): trạng thái + người phụ trách + một nút việc tiếp theo
/// (Chờ nhận -> "Nhận" = mình phụ trách và mở lại; Đang xử lý -> "Xong"; Đã xong -> "Mở lại"). Máy chủ chưa có route (404) thì ẩn nút.
class ConnectCaseBanner extends StatefulWidget {
  const ConnectCaseBanner({super.key, required this.item, required this.inbox, required this.selfId, this.onChanged, this.trailing});

  /// Nút thêm ở cuối dải (vd. ⓘ thông tin khách), để thanh tiêu đề còn chỗ cho tên ở màn hẹp.
  final Widget? trailing;

  final ConnectInboxItem item;
  final ConnectInboxRepository inbox;
  final String selfId;
  final VoidCallback? onChanged;

  /// Máy chủ trả 404 cho route trạng thái/phân công: ẩn nút trong cả lần chạy app.
  static bool actionsUnsupported = false;

  @override
  State<ConnectCaseBanner> createState() => _ConnectCaseBannerState();
}

class _ConnectCaseBannerState extends State<ConnectCaseBanner> {
  late ConnectInboxItem _item = widget.item;
  bool _busy = false;

  Future<void> _run(Future<void> Function() call, ConnectInboxItem next) async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await call();
      if (!mounted) return;
      setState(() => _item = next);
      widget.onChanged?.call();
    } on ConnectApiException catch (e) {
      if (e.status == 404) {
        ConnectCaseBanner.actionsUnsupported = true;
      } else {
        messenger?.showSnackBar(SnackBar(content: Text((e.status == 403 ? 'connect.group.not_allowed' : 'connect.inbox.error').tr())));
      }
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text('connect.inbox.error'.tr())));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _take() {
    final id = _item.conversation.id;
    _run(() async {
      await widget.inbox.assign(id, widget.selfId);
      if (_item.status != ConnectInboxStatus.open) await widget.inbox.setStatus(id, ConnectInboxStatus.open);
    }, _item.copyWith(assigneeId: widget.selfId, assigneeName: 'connect.case.me'.tr(), status: ConnectInboxStatus.open));
  }

  void _finish() => _run(() => widget.inbox.setStatus(_item.conversation.id, ConnectInboxStatus.resolved), _item.copyWith(status: ConnectInboxStatus.resolved));

  void _reopen() => _run(() => widget.inbox.setStatus(_item.conversation.id, ConnectInboxStatus.open), _item.copyWith(status: ConnectInboxStatus.open));

  @override
  Widget build(BuildContext context) {
    final p = ConnectPalette.of(context);
    final state = connectCaseStateOf(_item);
    final color = connectCaseColor(context, state);
    final owner = (_item.assigneeName ?? '').trim();
    final showActions = !ConnectCaseBanner.actionsUnsupported;
    final (String label, VoidCallback action, Key key, bool primary) = switch (state) {
      ConnectCaseState.waiting => ('connect.case.take'.tr(), _take, const Key('caseTake'), true),
      ConnectCaseState.handling => ('connect.case.finish'.tr(), _finish, const Key('caseFinish'), false),
      ConnectCaseState.done => ('connect.case.reopen'.tr(), _reopen, const Key('caseReopen'), false),
    };
    return Material(
      key: const Key('caseBanner'),
      color: p.card,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: EdgeInsets.fromLTRB(16, 6, widget.trailing == null ? 10 : 0, 6),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
        child: Row(
          children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: connectCaseLabel(state), style: TextStyle(fontWeight: FontWeight.w700, color: p.ink)),
                    if (owner.isNotEmpty && state != ConnectCaseState.waiting) TextSpan(text: ' · $owner', style: TextStyle(color: p.muted)),
                  ],
                ),
                key: const Key('caseLabel'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14.5),
              ),
            ),
            if (showActions) ...[
              const SizedBox(width: 8),
              if (primary)
                FilledButton(
                  key: key,
                  style: p.primary(height: 40).copyWith(minimumSize: const WidgetStatePropertyAll(Size(76, 40)), padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 18))),
                  onPressed: _busy ? null : action,
                  child: Text(label),
                )
              else
                OutlinedButton(
                  key: key,
                  style: p.secondary(height: 40).copyWith(minimumSize: const WidgetStatePropertyAll(Size(76, 40)), padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 18))),
                  onPressed: _busy ? null : action,
                  child: Text(label),
                ),
            ],
            ?widget.trailing,
          ],
        ),
      ),
    );
  }
}
