import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../../../shared/widgets/user_avatar.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../chat/presentation/providers/chat_provider.dart';
import '../../domain/call_controller.dart';
import '../../domain/call_models.dart';
import '../../domain/call_room.dart';
import '../call_service.dart';
import 'call_record_button.dart';
import '../../../../core/lifecycle/polling_controller.dart';

/// Lớp nổi của cuộc gọi, bọc quanh toàn bộ app (`MaterialApp.builder`): **màn cuộc gọi đến toàn màn hình** (Nghe / Từ chối /
/// Xem trước rồi nghe) và **thanh nổi** khi cuộc gọi đang thu nhỏ. Cũng gắn [CallService] với phiên đăng nhập hiện tại.
class CallOverlayHost extends StatefulWidget {
  const CallOverlayHost({super.key, required this.navigatorKey, required this.child});

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<CallOverlayHost> createState() => _CallOverlayHostState();
}

class _CallOverlayHostState extends State<CallOverlayHost> {
  String? _attachedKey;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    // Phiên KHÁCH (SVN Connect): gắn cuộc gọi theo doanh nghiệp đang mở (đổi doanh nghiệp thì gắn lại).
    final customer = auth.isCustomerSession ? auth.customerSession : null;
    final key = customer != null
        ? 'customer|${customer.tenantCode}|${customer.accountId}|${auth.customerWallet.length}'
        : '${auth.isLoggedIn}|${auth.userId}|${auth.tenantId ?? auth.tenantSlug ?? ''}';
    if (key != _attachedKey) {
      _attachedKey = key;
      final chat = context.read<ChatProvider>();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (customer != null) {
          CallService.instance.attachCustomer(CallService.customerBindingFactory?.call(), navigatorKey: widget.navigatorKey);
          return;
        }
        CallService.instance.attach(
          loggedIn: auth.isLoggedIn,
          userId: auth.userId,
          tenant: auth.tenantId ?? auth.tenantSlug,
          navigatorKey: widget.navigatorKey,
          chat: chat,
        );
      });
    }
    return Stack(
      children: [
        widget.child,
        ValueListenableBuilder<CallController?>(
          valueListenable: CallService.instance.controller,
          builder: (context, controller, _) {
            if (controller == null) return const SizedBox.shrink();
            return ListenableBuilder(
              listenable: Listenable.merge([controller, CallService.instance.minimized]),
              builder: (context, _) {
                final incoming = controller.incoming;
                final showBar = CallService.instance.minimized.value &&
                    (controller.phase == CallPhase.inCall || controller.phase == CallPhase.joining);
                return Stack(
                  children: [
                    if (showBar) _MinimizedCallBar(controller: controller),
                    if (incoming != null) Positioned.fill(child: _IncomingCallCard(controller: controller, incoming: incoming)),
                  ],
                );
              },
            );
          },
        ),
      ],
    );
  }
}

class _IncomingCallCard extends StatelessWidget {
  const _IncomingCallCard({required this.controller, required this.incoming});

  final CallController controller;
  final CallIncomingView incoming;

  @override
  Widget build(BuildContext context) {
    final call = incoming.call;
    final caller = controller.nameOf(call.initiatorId);
    final video = call.media == CallMedia.video;
    final others = call.participants.where((p) => p.userId.toLowerCase() != controller.me.toLowerCase()).length;
    final subtitle = call.isMeeting
        ? 'meeting.invite.subtitle'.tr(args: {'title': call.meetingTitle ?? ''})
        : (video ? 'Cuộc gọi video đến' : 'Cuộc gọi thoại đến');
    final kindLabel = call.isMeeting ? 'Lời mời họp' : (video ? 'Cuộc gọi video đến' : 'Cuộc gọi thoại đến');
    // Toàn màn hình như màn cuộc gọi đến của điện thoại (che hết app phía dưới, kể cả khi mở trên màn hình khoá).
    return Material(
      color: const Color(0xFF0B1220),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0F172A), Color(0xFF064E3B)],
          ),
        ),
        child: SafeArea(
          child: Semantics(
            label: call.isMeeting ? '$caller mời bạn vào cuộc họp. $subtitle' : '$caller đang gọi. $subtitle',
            liveRegion: true,
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 32, 24, 28),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(video ? Icons.videocam_rounded : Icons.call_rounded, color: const Color(0xFF6EE7B7), size: 18),
                                const SizedBox(width: 6),
                                Text(kindLabel, style: const TextStyle(color: Color(0xFFA7F3D0), fontSize: 15, fontWeight: FontWeight.w600)),
                              ],
                            ),
                            const SizedBox(height: 36),
                            _PulsingAvatar(userId: call.initiatorId, name: caller),
                            const SizedBox(height: 24),
                            Text(
                              caller,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              !call.isMeeting && others > 1 ? '$subtitle · nhóm $others người' : subtitle,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 15),
                            ),
                          ],
                        ),
                        const SizedBox(height: 40),
                        Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                _RoundAction(
                                  icon: Icons.call_end_rounded,
                                  label: 'Từ chối',
                                  color: const Color(0xFFEF4444),
                                  onTap: () => unawaited(controller.decline()),
                                ),
                                _RoundAction(
                                  icon: video ? Icons.videocam_rounded : Icons.call_rounded,
                                  label: 'Nghe',
                                  color: const Color(0xFF10B981),
                                  onTap: () => unawaited(controller.beginAccept()),
                                ),
                              ],
                            ),
                            const SizedBox(height: 22),
                            TextButton.icon(
                              onPressed: () => unawaited(controller.beginAccept(withPreview: true)),
                              icon: const Icon(Icons.tune_rounded, size: 18, color: Color(0xFF93C5FD)),
                              label: const Text(
                                'Xem trước micro/camera rồi nghe',
                                style: TextStyle(color: Color(0xFF93C5FD), fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PulsingAvatar extends StatefulWidget {
  const _PulsingAvatar({required this.userId, required this.name});

  final String userId;
  final String name;

  @override
  State<_PulsingAvatar> createState() => _PulsingAvatarState();
}

class _PulsingAvatarState extends State<_PulsingAvatar> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 170,
      height: 170,
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, child) {
          final t = _pulse.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 112 + 58 * t,
                height: 112 + 58 * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF10B981).withValues(alpha: 0.35 * (1 - t)),
                ),
              ),
              child!,
            ],
          );
        },
        child: UserAvatar(userId: widget.userId, name: widget.name, size: 112),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon, required this.label, required this.color, required this.onTap});

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: color,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(width: 76, height: 76, child: Icon(icon, color: Colors.white, size: 36)),
            ),
          ),
          const SizedBox(height: 8),
          ExcludeSemantics(
            child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

/// Thanh nổi khi cuộc gọi đang thu nhỏ: tên, đồng hồ, tắt/bật mic, quay lại, rời.
class _MinimizedCallBar extends StatefulWidget {
  const _MinimizedCallBar({required this.controller});

  final CallController controller;

  @override
  State<_MinimizedCallBar> createState() => _MinimizedCallBarState();
}

class _MinimizedCallBarState extends State<_MinimizedCallBar> {
  late final PollingController _tick;

  @override
  void initState() {
    super.initState();
    // Đồng hồ 1 giây: chỉ chạy khi đang nhìn thấy và app ở foreground (ở nền không đánh thức CPU).
    _tick = PollingController(
      name: 'call_minimized_bar_tick',
      interval: const Duration(seconds: 1),
      onTick: () {
        if (mounted) setState(() {});
      },
    )..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncPollingVisibility(_tick, context);
  }

  @override
  void dispose() {
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final answered = c.call?.answeredAt != null ? DateTime.tryParse(c.call!.answeredAt!) : null;
    final status = c.phase == CallPhase.joining
        ? 'Đang kết nối...'
        : c.connection == CallConnection.reconnecting
            ? 'Đang nối lại...'
            : answered != null
                ? formatCallDuration(DateTime.now().difference(answered))
                : 'Đang gọi...';
    final media = MediaQuery.of(context);
    return Positioned(
      left: 12,
      right: 12,
      bottom: media.padding.bottom + media.viewInsets.bottom + 76,
      child: Material(
        color: const Color(0xFF065F46),
        elevation: 8,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: CallService.instance.openCallScreen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(
              children: [
                const Icon(Icons.call_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        CallService.instance.titleFor(c),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14),
                      ),
                      Text('$status · chạm để quay lại cuộc gọi',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFD1FAE5), fontSize: 12)),
                    ],
                  ),
                ),
                const CallRecordingBadge(),
                Semantics(
                  button: true,
                  label: c.micOn ? 'Tắt micro' : 'Bật micro',
                  child: IconButton(
                    onPressed: c.phase == CallPhase.inCall ? () => unawaited(c.toggleMic()) : null,
                    icon: Icon(c.micOn ? Icons.mic_rounded : Icons.mic_off_rounded, color: Colors.white),
                  ),
                ),
                Semantics(
                  button: true,
                  label: 'Rời cuộc gọi',
                  child: IconButton(
                    style: IconButton.styleFrom(backgroundColor: const Color(0xFFEF4444)),
                    onPressed: () => unawaited(c.hangup()),
                    icon: const Icon(Icons.call_end_rounded, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
