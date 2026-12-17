import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/utils/app_toast.dart';
import '../../chat/data/models/chat_models.dart';
import '../../chat/presentation/providers/chat_provider.dart';
import '../../chat/presentation/thread/chat_thread_parts.dart' show chatSenderName;
import '../../notifications/data/services/push_notification_service.dart';
import '../data/call_api_client.dart';
import '../data/call_push_store.dart';
import '../data/staff_call_binding.dart';
import '../data/meeting_api_client.dart';
import '../domain/meeting_api.dart';
import '../data/livekit_call_room.dart';
import '../domain/call_accept_logic.dart';
import '../domain/call_api.dart';
import '../domain/call_audio_logic.dart';
import '../domain/call_binding.dart';
import '../domain/call_controller.dart';
import '../domain/call_keep_awake.dart';
import '../domain/call_incoming_logic.dart';
import '../domain/call_ringing_logic.dart';
import '../domain/call_launch_inbox.dart';
import '../domain/call_models.dart';
import '../domain/call_push_coordinator.dart';
import '../domain/call_push_logic.dart';
import 'call_native.dart';
import 'widgets/call_push_guide.dart';
import 'call_notifications.dart';
import 'call_headset_watcher.dart';
import 'call_ringer.dart';
import 'call_voip_ios.dart';
import 'screens/call_screen.dart';

/// Điều phối cuộc gọi của cả app (một người chỉ ở một cuộc gọi): giữ [CallController] của người đang đăng nhập, nghe
/// `call.incoming` / `call.state` trên socket realtime dùng chung, đổ chuông (trong app: hộp Nhận/Từ chối + nhạc chuông + rung;
/// ở nền: thông báo cục bộ có nút Nhận/Từ chối), mở màn cuộc gọi, thu nhỏ thành thanh nổi, giữ socket khi đang gọi.
///
/// Cuộc gọi đến khi app ĐÃ TẮT HẲN / ở nền: máy chủ gửi push FCM data-only `call.incoming`; isolate FCM nền hiện thông báo
/// toàn màn hình có nút Nhận/Từ chối (xem `call_push_background.dart`). Ở đây lo phần isolate chính: nhận ý định mở từ thông
/// báo ([CallLaunchInbox]), nhận cuộc gọi chưa có `call.incoming` trên socket ([CallController.beginAcceptRemote]), gói push
/// khi app đang mở, và chống đổ chuông hai lần giữa socket với push ([CallPushCoordinator]).
class CallService with WidgetsBindingObserver {
  CallService._();

  static final CallService instance = CallService._();

  static const String _prefsKey = 'ep_call_prefs_v1';

  /// Bộ điều khiển của người đang đăng nhập (`null` khi chưa đăng nhập).
  final ValueNotifier<CallController?> controller = ValueNotifier<CallController?>(null);

  /// Cuộc gọi đang thu nhỏ thành thanh nổi (màn cuộc gọi đã đóng nhưng vẫn đang gọi).
  final ValueNotifier<bool> minimized = ValueNotifier<bool>(false);

  GlobalKey<NavigatorState>? _navigatorKey;
  ChatProvider? _chat;
  String? _sessionKey;
  final List<VoidCallback> _subscriptions = [];
  VoidCallback? _releaseSocket;
  final CallRinger _ringer = CallRinger();
  final CallRingback _ringback = CallRingback();
  final CallNotifications _notifications = CallNotifications();
  late final CallPushCoordinator _coordinator =
      CallPushCoordinator(store: SharedPrefsCallPushStore.instance, presenter: CallNotificationPresenter(_notifications));
  String? _activeMarked;
  String? _lastLaunchCallId;
  DateTime? _lastLaunchAt;

  /// Tên người gọi lấy từ gói push (khi danh bạ chat chưa tải xong), theo userId.
  final Map<String, String> _pushNames = {};
  String? _ringingCallId;
  String? _ongoingCallId;
  bool _ongoingWithMic = false;
  bool _routeOpen = false;
  bool _observing = false;
  AppLifecycleState _lifecycle = AppLifecycleState.resumed;
  CallPhase _lastPhase = CallPhase.idle;
  String? _lastError;
  String? _lastNotice;
  Timer? _endedTimer;
  DateTime? _configLoadedAt;
  bool _pickupBusy = false;
  DateTime? _pickupAt;

  /// Cuộc nhỡ đã báo trong app (toast "Cuộc gọi ... nhỡ"): gói FCM `call.missed` của đúng cuộc này đến sau thì không hiện lại.
  final List<String> _missedShown = [];

  /// Tiêu đề hội thoại theo id (người gọi bấm từ đầu hội thoại) để hiện ở màn cuộc gọi.
  final Map<String, String> _titles = {};

  bool get isRouteOpen => _routeOpen;

  /// Navigator gốc của app (để hộp lưu bản ghi âm hiện được cả khi màn cuộc gọi đã đóng).
  GlobalKey<NavigatorState>? get navigatorKey => _navigatorKey;

  /// Gắn với phiên đăng nhập hiện tại. Gọi lại mỗi khi trạng thái đăng nhập đổi; cùng phiên thì không làm gì.
  void attach({
    required bool loggedIn,
    required String? userId,
    required String? tenant,
    required GlobalKey<NavigatorState> navigatorKey,
    required ChatProvider chat,
  }) {
    _navigatorKey = navigatorKey;
    _chat = chat;
    final key = loggedIn && userId != null && userId.isNotEmpty ? '$userId|${tenant ?? ''}' : null;
    if (key == _sessionKey) return;
    _sessionKey = key;
    _stop();
    if (key != null) _start(StaffCallBinding(userId!, key));
  }

  /// Gắn với phiên KHÁCH (SVN Connect) của doanh nghiệp đang mở; [binding] null = không còn phiên khách. Cùng khoá thì không làm gì.
  /// Không gắn khi đang có phiên nhân viên.
  void attachCustomer(CallBinding? binding, {required GlobalKey<NavigatorState> navigatorKey}) {
    _navigatorKey = navigatorKey;
    _chat = null;
    final key = binding == null ? null : 'customer|${binding.key}';
    if (key == _sessionKey) {
      binding?.dispose();
      return;
    }
    // Đang gọi thì không đổi doanh nghiệp giữa chừng (đổi sau khi xong).
    final c = controller.value;
    if (key != null && _binding?.isCustomer == true && c != null && c.phase != CallPhase.idle && c.phase != CallPhase.ended) {
      binding?.dispose();
      return;
    }
    _sessionKey = key;
    _stop();
    if (binding != null) _start(binding);
  }

  /// Dựng phiên khách cho doanh nghiệp đang mở (gắn ở `main.dart`, tránh phân hệ call phụ thuộc phân hệ connect).
  static CallBinding? Function()? customerBindingFactory;

  CallBinding? _binding;

  /// Phiên đang gắn là của KHÁCH.
  bool get isCustomer => _debugCustomer ?? (_binding?.isCustomer == true);

  bool? _debugCustomer;

  /// Test / ảnh chụp: gắn sẵn một bộ điều khiển (không socket, không push) cho phía khách hoặc nhân viên. `null` để gỡ.
  @visibleForTesting
  void debugUseController(CallController? c, {bool customer = false}) {
    controller.value = c;
    _debugCustomer = c == null ? null : customer;
  }

  CallApi get _api => _binding?.api ?? CallApiClient();

  /// Ý định mở từ thông báo / CallKit của doanh nghiệp khác: giữ lại, làm sau khi phiên khách của doanh nghiệp đó sẵn sàng.
  CallLaunchIntent? _afterRebind;

  /// Giữ màn hình sáng suốt cuộc gọi/họp (đếm tham chiếu, an toàn khi đổi pha nhanh).
  final ScreenAwakeHolder _awake = ScreenAwakeHolder(CallNative.setKeepScreenOn);

  void _syncKeepAwake(CallController c) {
    if (callNeedsScreenOn(c.phase, hasIncoming: c.incoming != null)) {
      _awake.acquire(this);
    } else {
      _awake.release(this);
    }
  }

  void _start(CallBinding binding) {
    _binding = binding;
    final userId = binding.me;
    if (!_observing) {
      _observing = true;
      WidgetsBinding.instance.addObserver(this);
      // iOS: engine chạy từ lúc khởi động có thể chưa có màn hình (app được đánh thức ở nền bằng push VoIP) → chưa biết trạng
      // thái thì coi là ở nền, để khỏi đổ chuông trong app chồng lên CallKit.
      _lifecycle = WidgetsBinding.instance.lifecycleState ??
          (CallVoipIos.supported ? AppLifecycleState.hidden : AppLifecycleState.resumed);
    }
    PushNotificationService.localResponseHandler = _onNotificationResponse;
    PushNotificationService.callPushForegroundHandler = _onForegroundPush;
    PushNotificationService.callMissedForegroundHandler = _onMissedPush;
    CallVoipIos.onPending = () => unawaited(_drainVoip());
    final c = CallController(
      me: userId,
      api: binding.api,
      createRoom: LiveKitCallRoom.new,
      nameOf: _nameOf,
      savePrefs: _savePrefs,
    );
    c.addListener(_onControllerChanged);
    c.onMissedCall = _onMissedCall;
    controller.value = c;
    _lastPhase = CallPhase.idle;
    unawaited(_loadPrefs(c));
    final realtime = binding;
    _subscriptions
      ..add(realtime.listen(kCallIncomingEvent, (data) {
        final incoming = CallIncoming.tryParse(data);
        if (incoming != null) {
          // Điện thoại không phải "web": luôn đổ chuông, kể cả khi máy chủ báo `ringOn: desktop`.
          _chat?.loadPeople();
          // Ghi nhớ đã xử lý để gói push của cùng cuộc gọi (đến sau) không đổ chuông lần hai.
          unawaited(_coordinator.markSeen(incoming.call.callId));
          _rememberConnectNames(incoming.call);
          controller.value?.onIncoming(incoming);
        }
      }, onReconnected: () {
        unawaited(refreshConfig(force: true));
        // Socket vừa nối lại: có thể đã lỡ `call.incoming` trong lúc đứt.
        unawaited(pickupRinging());
      }))
      ..add(realtime.listen(kCallStateEvent, (data) {
        final state = CallState.tryParse(data);
        if (state != null) _rememberConnectNames(state);
        if (state != null) controller.value?.onState(state);
        if (state != null) _endCallKitIfSettled(state);
        // Thẻ cuộc gọi do máy chủ ghi chậm một nhịp: làm mới danh sách hội thoại để dòng cuối hiện "Cuộc gọi nhỡ"/"Cuộc gọi video".
        if (state != null && state.isEnded) {
          Future<void>.delayed(const Duration(milliseconds: 1500), () => _chat?.loadConversations(silent: true));
          Future<void>.delayed(const Duration(milliseconds: 4000), () => _chat?.loadConversations(silent: true));
        }
      }));
    // Socket vừa nối (lần đầu hoặc nối lại): nhặt cuộc đang đổ chuông NGAY, không chờ nhịp rải 0–2 giây của onReconnected.
    realtime.connection.addListener(_onSocketConnection);
    _subscriptions.add(() => realtime.connection.removeListener(_onSocketConnection));
    CallHeadsetWatcher.headset.addListener(_onHeadsetChanged);
    _subscriptions.add(() => CallHeadsetWatcher.headset.removeListener(_onHeadsetChanged));
    unawaited(refreshConfig(force: true));
    unawaited(_afterStart(c));
  }

  void _onSocketConnection() {
    if (_binding?.connection.value != true) return;
    // Đang trong cuộc gọi: nhịp tim ngay để máy chủ gắn cuộc gọi vào socket mới (không thì sau 30 giây bị cho rời).
    unawaited(controller.value?.heartbeatNow());
    unawaited(pickupRinging());
  }

  void _onHeadsetChanged() {
    final c = controller.value;
    if (c != null) _syncProximity(c);
  }

  /* ------------------------------------------------------------ cảm biến tiệm cận */

  bool _proximityOn = false;

  /// Gọi thoại nghe bằng loa trong: áp tai thì tắt màn hình (không bấm nhầm bằng má), như điện thoại / Zalo.
  void _syncProximity(CallController c) {
    final want = callWantsProximity(
      inCall: c.phase == CallPhase.inCall,
      cameraOn: c.cameraOn,
      speakerOn: c.prefs.audioPick == CallAudioRoute.speaker || (c.prefs.audioPick == null && c.prefs.speakerOn),
      headset: CallHeadsetWatcher.headset.value != CallHeadsetKind.none ||
          c.prefs.audioPick == CallAudioRoute.bluetooth ||
          c.prefs.audioPick == CallAudioRoute.wiredHeadset,
      meeting: c.isMeeting,
      foreground: _lifecycle == AppLifecycleState.resumed,
    );
    if (want == _proximityOn) return;
    _proximityOn = want;
    unawaited(CallNative.setProximity(want));
  }

  /// Kéo socket nối lại ngay (bỏ nhịp lùi dần) khi người dùng thao tác với cuộc gọi đến từ thông báo / CallKit.
  void _kickRealtime() => _binding?.reconnectNow();

  /// Việc sau khi có bộ điều khiển: dọn cờ cũ, gửi bù từ chối chưa gửi được, mở cuộc gọi từ thông báo đang chờ, nhặt cuộc gọi
  /// đang đổ chuông do push.
  Future<void> _afterStart(CallController c) async {
    try {
      // Tiến trình mới: không còn cuộc gọi nào đang diễn ra từ lần chạy trước.
      _activeMarked = null;
      await _coordinator.setActiveCall(null);
    } catch (e) {
      debugPrint('[Call] afterStart failed: $e');
    }
    // Gửi bù từ chối chạy nền: không bắt cú bấm Nghe đang chờ (CallKit / thông báo) phải đợi các request này.
    unawaited(_flushPendingDeclines().catchError((Object e) => debugPrint('[Call] flush declines failed: $e')));
    if (controller.value != c) return;
    unawaited(_promptFullScreenOnce());
    final redirected = _afterRebind;
    _afterRebind = null;
    if (redirected != null) CallLaunchInbox.put(redirected);
    CallLaunchInbox.listen(_onLaunchIntent);
    CallLaunchInbox.listenMeeting((code) => unawaited(openMeeting(code)));
    // Nghe / Từ chối bấm trên màn hình CallKit lúc app còn tắt hoặc chưa đăng nhập xong.
    await _drainVoip();
    if (controller.value != c) return;
    final pendingMeeting = CallLaunchInbox.takeMeeting();
    if (pendingMeeting != null) {
      // Link họp bấm lúc app còn tắt / chưa đăng nhập: vào đúng cuộc họp sau khi đăng nhập.
      unawaited(openMeeting(pendingMeeting));
    }
    final pending = CallLaunchInbox.take();
    if (pending != null) {
      // Ý định quá cũ (đã hết hạn hơn 10 phút trước): bỏ. Còn lại cứ hỏi máy chủ để báo đúng "đã kết thúc / nhận ở nơi khác".
      if (!pending.isExpired(DateTime.now().subtract(const Duration(minutes: 10)))) _onLaunchIntent(pending);
    } else {
      // Vừa đăng nhập / khởi động: cuộc gọi có thể đang đổ chuông mà socket chưa kịp báo.
      unawaited(_adoptRingingFromPush().whenComplete(pickupRinging));
    }
  }

  /// Hỏi máy chủ cuộc gọi nào đang đổ chuông cho mình (`calls/ringing`) và dựng hộp Nhận/Từ chối cho cuộc đó, như khi nhận
  /// `call.incoming`. Gọi khi: vừa đăng nhập/khởi động, app trở lại phía trước, socket nối lại. Chỉ khi đang rảnh; chống trùng
  /// với socket/FCM theo `callId` (hộp đang hiện, cuộc đã xử lý, từ chối đang chờ gửi bù). Máy chủ chưa có endpoint thì im lặng.
  Future<void> pickupRinging() async {
    final c = controller.value;
    if (c == null) return;
    final now = DateTime.now();
    if (!shouldPollRinging(
      idle: c.phase == CallPhase.idle,
      hasIncoming: c.incoming != null,
      inFlight: _pickupBusy,
      now: now,
      lastAt: _pickupAt,
    )) {
      return;
    }
    _pickupBusy = true;
    _pickupAt = now;
    try {
      final items = await _api.ringing();
      if (controller.value != c || items.isEmpty) return;
      final state = await SharedPrefsCallPushStore.instance.transact((s) => s.prune(DateTime.now()));
      final skip = <String>{...state.pendingDeclines.keys, ...state.cancelled.keys};
      final picked = c.adoptRinging(items, skip: skip);
      if (picked != null) {
        _chat?.loadPeople();
        unawaited(_coordinator.markSeen(picked.call.callId));
      }
    } catch (e) {
      debugPrint('[Call] pickupRinging failed: $e');
    } finally {
      _pickupBusy = false;
    }
  }

  void _onMissedCall(CallState call) {
    _missedShown.add(call.callId);
    if (_missedShown.length > 30) _missedShown.removeAt(0);
  }

  /// Gói FCM `call.missed` đến khi app đang MỞ. Trả `true` nếu KHÔNG cần hiện thông báo hệ thống nữa (app đã báo
  /// "Cuộc gọi ... nhỡ" bằng toast cho đúng cuộc này).
  bool _onMissedPush(Map<String, dynamic> data) {
    final missed = CallMissedPush.tryParse(data);
    if (missed == null || controller.value == null) return false;
    return _missedShown.contains(missed.callId);
  }

  /// Android 14+: nhắc một lần bật "Thông báo toàn màn hình" (sau khi vào app vài giây, không chặn thao tác).
  Future<void> _promptFullScreenOnce() async {
    await Future<void>.delayed(const Duration(seconds: 6));
    final context = _navigatorKey?.currentState?.overlay?.context;
    if (context == null || !context.mounted || controller.value == null) return;
    await CallPushGuide.maybePromptFullScreen(context);
  }

  /// Từ chối bấm ở isolate nền nhưng chưa gửi được (mất mạng / phiên hết hạn): gửi bù nếu cuộc gọi còn hạn.
  Future<void> _flushPendingDeclines() async {
    final state = await SharedPrefsCallPushStore.instance.transact((s) => s.prune(DateTime.now()));
    for (final callId in state.duePendingDeclines(DateTime.now())) {
      final ack = await _api.decline(callId);
      if (ack.ok || ack.error != 'unavailable') {
        await SharedPrefsCallPushStore.instance.transact((s) => s.removePendingDecline(callId));
      }
    }
  }

  /// Mở app (bấm biểu tượng app, không bấm thông báo) đang lúc thông báo cuộc gọi do push còn đổ chuông: hiện hộp nhận cuộc gọi
  /// trong app theo trạng thái thật của máy chủ thay vì để thông báo kêu tiếp.
  Future<void> _adoptRingingFromPush() async {
    final c = controller.value;
    if (c == null || c.incoming != null || c.phase != CallPhase.idle) return;
    final state = await SharedPrefsCallPushStore.instance.transact((s) => s.prune(DateTime.now()));
    final callId = state.ringingCallId;
    if (callId == null || !state.isRinging(DateTime.now())) return;
    final ack = await _api.heartbeat(callId);
    final call = ack.call;
    if (controller.value != c || c.incoming != null || c.phase != CallPhase.idle) return;
    // Chưa hỏi được máy chủ (socket chưa nối): để nguyên thông báo, không đoán.
    if (!ack.ok && ack.error == 'unavailable') return;
    final left = Duration(milliseconds: state.ringingUntilMs - DateTime.now().millisecondsSinceEpoch);
    if (!ack.ok || call == null || call.isEnded || call.statusOf(c.me) != 'invited' || left <= Duration.zero) {
      await _coordinator.finishRinging(callId, cancelled: call == null || call.isEnded);
      return;
    }
    c.onIncoming(CallIncoming(call: call, ringTimeout: left));
  }

  void _stop() {
    CallVoipIos.onPending = null;
    CallLaunchInbox.listen(null);
    CallLaunchInbox.listenMeeting(null);
    if (PushNotificationService.callPushForegroundHandler == _onForegroundPush) {
      PushNotificationService.callPushForegroundHandler = null;
    }
    if (PushNotificationService.callMissedForegroundHandler == _onMissedPush) {
      PushNotificationService.callMissedForegroundHandler = null;
    }
    _missedShown.clear();
    _awake.releaseAll();
    if (_proximityOn) {
      _proximityOn = false;
      unawaited(CallNative.setProximity(false));
    }
    _acceptViaCallKit.clear();
    if (_activeMarked != null) {
      _activeMarked = null;
      unawaited(_coordinator.setActiveCall(null));
    }

    for (final off in _subscriptions) {
      off();
    }
    _subscriptions.clear();
    final c = controller.value;
    controller.value = null;
    if (c != null) {
      if (c.call != null && (c.phase == CallPhase.inCall || c.phase == CallPhase.joining)) unawaited(c.hangup());
      c.removeListener(_onControllerChanged);
      c.dispose();
    }
    _endedTimer?.cancel();
    minimized.value = false;
    _releaseSocket?.call();
    _releaseSocket = null;
    _binding?.dispose();
    _binding = null;
    _ringingCallId = null;
    unawaited(_ringer.stop());
    unawaited(_ringback.stop());
    unawaited(_notifications.cancelIncoming());
    _cancelOngoing();
    if (_routeOpen) _navigatorKey?.currentState?.popUntil((route) => route.settings.name != CallScreen.routeName);
    _routeOpen = false;
  }

  /// Hỏi máy chủ cấu hình gọi (bật/tắt, số người tối đa). Lỗi thì ẩn nút gọi (giống web).
  Future<void> refreshConfig({bool force = false}) async {
    final c = controller.value;
    if (c == null) return;
    final last = _configLoadedAt;
    if (!force && last != null && DateTime.now().difference(last) < const Duration(minutes: 5)) return;
    _configLoadedAt = DateTime.now();
    final config = await _api.config();
    if (controller.value == c) c.setConfig(config);
  }

  String _nameOf(String userId) {
    final pushed = _pushNames[userId] ?? _binding?.nameOf(userId);
    final chat = _chat;
    final name = chat == null ? 'Người dùng' : chatSenderName(userId, chat.people);
    // Danh bạ chat chưa tải kịp (vừa mở app từ thông báo): dùng tên máy chủ gửi kèm gói push.
    return name == 'Người dùng' && pushed != null && pushed.isNotEmpty ? pushed : name;
  }

  /// Cuộc gọi khách ↔ nhân viên: khách không có trong danh bạ nhân viên, nhân viên không có trong "danh bạ" của khách: lấy tên
  /// từ khối `connect` của máy chủ.
  void _rememberConnectNames(CallState state) {
    final info = state.connect;
    if (info == null) return;
    if (info.customerName.isNotEmpty) _pushNames[info.customerId] = info.customerName;
    if (info.staffName.isNotEmpty) {
      for (final p in state.participants) {
        if (p.userId.toLowerCase() != info.customerId.toLowerCase()) _pushNames[p.userId] = info.staffName;
      }
    }
  }

  Future<void> _loadPrefs(CallController c) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_prefsKey);
      if (raw == null || raw.length < 3 || controller.value != c || c.phase != CallPhase.idle) return;
      c.setPrefs(c.prefs.copyWith(micOn: raw[0] == '1', cameraOn: raw[1] == '1', frontCamera: raw[2] == '1'));
    } catch (_) {}
  }

  void _savePrefs(CallPrefs p) {
    unawaited(SharedPreferences.getInstance().then(
      (prefs) => prefs.setStringList(_prefsKey, [p.micOn ? '1' : '0', p.cameraOn ? '1' : '0', p.frontCamera ? '1' : '0']),
    ).catchError((_) => false));
  }

  /// Tiêu đề hiện ở màn cuộc gọi: tên hội thoại (gọi đi) hoặc tên người gọi / "Cuộc gọi nhóm".
  String titleFor(CallController c) {
    if (c.isMeeting) {
      final t = c.meetingTitle;
      return t.isNotEmpty ? t : 'Cuộc họp';
    }
    final preview = c.preview;
    if (preview != null && !preview.isAccept && preview.title.isNotEmpty) return preview.title;
    final call = c.call ?? preview?.call;
    if (call == null) return 'Cuộc gọi';
    final saved = _titles[call.conversationId] ?? _titles['$kConnectCallPrefix${call.conversationId}'];
    if (saved != null && saved.isNotEmpty) return saved;
    final info = call.connect;
    if (info != null) {
      final customerSide = info.customerId.toLowerCase() == c.me.toLowerCase();
      if (customerSide) return info.staffName.isNotEmpty ? info.staffName : (info.businessName.isNotEmpty ? info.businessName : 'Cuộc gọi');
      return info.customerName.isNotEmpty ? info.customerName : 'Khách hàng';
    }
    final others = call.participants.where((p) => p.userId.toLowerCase() != c.me.toLowerCase()).toList();
    if (others.length == 1) return c.nameOf(others.first.userId);
    if (call.initiatorId.toLowerCase() != c.me.toLowerCase()) {
      return '${c.nameOf(call.initiatorId)} và ${others.length - 1} người khác';
    }
    return 'Cuộc gọi nhóm';
  }

  /* ------------------------------------------------------------ hành động từ giao diện */

  /// Bấm nút gọi ở đầu hội thoại.
  void startCall(ChatConversation conversation, CallMedia media, String title) {
    final c = controller.value;
    if (c == null) return;
    _titles[conversation.id] = title;
    c.beginStart(conversation.id, media, title, group: conversation.kind != 'direct');
  }

  /// Mở cuộc họp bằng link [code]: tra thông tin (cùng công ty) rồi mở màn xem trước mic/camera. Chưa đăng nhập / chưa có bộ
  /// điều khiển thì giữ mã trong [CallLaunchInbox] để mở sau khi đăng nhập. Trả `true` nếu đã mở màn xem trước (hoặc quay lại
  /// đúng cuộc họp đang tham gia); lỗi thì đã báo bằng toast.
  Future<bool> openMeeting(String code, {String? knownTitle}) async {
    final c = controller.value;
    if (c == null) {
      CallLaunchInbox.putMeeting(code);
      return false;
    }
    if (c.busy) {
      if (c.isMeeting && (c.meetingCode ?? '').toLowerCase() == code.toLowerCase()) {
        openCallScreen();
        return true;
      }
      _toast('Bạn đang trong một cuộc gọi khác.', isError: true);
      return false;
    }
    if (!c.enabled) await refreshConfig(force: true);
    if (controller.value != c) return false;
    var title = knownTitle ?? '';
    if (title.isEmpty) {
      try {
        title = (await MeetingApiClient().byCode(code)).title;
      } on MeetingApiException catch (e) {
        _toast(e.message, isError: true);
        return false;
      }
    }
    if (controller.value != c || c.busy) return false;
    c.beginMeeting(code, title);
    return c.phase == CallPhase.preview;
  }

  /// Gọi lại từ lịch sử cuộc gọi: mở màn xem trước tới hội thoại [conversationId]. `false` nếu không gọi được lúc này
  /// (chưa đăng nhập, tính năng gọi tắt, đang bận) — khi đó đã báo lỗi bằng toast.
  bool startCallTo(String conversationId, CallMedia media, String title) {
    final c = controller.value;
    if (c == null || conversationId.isEmpty) return false;
    _titles[conversationId] = title;
    c.beginStart(conversationId, media, title);
    return c.phase == CallPhase.preview;
  }

  /// Mở lại màn cuộc gọi (bấm thanh nổi hoặc thông báo "đang trong cuộc gọi").
  void openCallScreen() {
    final c = controller.value;
    if (c == null || c.phase == CallPhase.idle) return;
    minimized.value = false;
    _pushRoute();
  }

  /// Thu nhỏ: đóng màn cuộc gọi, cuộc gọi vẫn tiếp tục, hiện thanh nổi.
  void minimize() {
    final c = controller.value;
    if (c == null || (c.phase != CallPhase.inCall && c.phase != CallPhase.joining)) return;
    minimized.value = true;
    if (_routeOpen) _navigatorKey?.currentState?.popUntil((route) => route.settings.name != CallScreen.routeName);
  }

  /// Màn cuộc gọi báo đã đóng (pop).
  void onRouteClosed() {
    _routeOpen = false;
    final c = controller.value;
    if (c == null) return;
    if (c.phase == CallPhase.inCall || c.phase == CallPhase.joining) {
      minimized.value = true;
    } else if (c.phase == CallPhase.ended) {
      c.dismissEnded();
    }
  }

  void _pushRoute() {
    if (_routeOpen) return;
    final nav = _navigatorKey?.currentState;
    if (nav == null) return;
    _routeOpen = true;
    unawaited(nav.push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: CallScreen.routeName),
      builder: (_) => const CallScreen(),
    )).whenComplete(onRouteClosed));
  }

  /* ------------------------------------------------------------ phản ứng theo trạng thái */

  void _onControllerChanged() {
    final c = controller.value;
    if (c == null) return;
    _syncCallKit(c);
    _syncKeepAwake(c);
    _syncRinging(c);
    _syncRingback(c);
    final phase = c.phase;
    if (phase != _lastPhase) {
      final previous = _lastPhase;
      _lastPhase = phase;
      _onPhaseChanged(c, previous, phase);
    }
    _syncOngoing(c);
    if (phase == CallPhase.joining) unawaited(_startOngoingEarly(c));
    _syncActive(c);
    _syncProximity(c);
    _surfaceMessages(c);
  }

  /// Ghi cờ "đang trong cuộc gọi" vào bộ nhớ chung để isolate nền bỏ qua cuộc gọi đến thứ hai (bận).
  void _syncActive(CallController c) {
    final String? id = (c.phase == CallPhase.idle || c.phase == CallPhase.ended)
        ? null
        : (c.call?.callId ?? c.preview?.call?.callId ?? c.remoteCallId ?? 'pending');
    if (id == _activeMarked) return;
    _activeMarked = id;
    unawaited(_coordinator.setActiveCall(id));
    // Hết cuộc gọi: trả quyền "hiện trên màn hình khoá" (đã bật khi app được mở từ cuộc gọi đến lúc máy khoá).
    if (id == null) unawaited(CallNative.releaseLockScreen());
  }

  void _onPhaseChanged(CallController c, CallPhase previous, CallPhase phase) {
    if (phase == CallPhase.preview || phase == CallPhase.joining) {
      if (!minimized.value) _pushRoute();
    }
    if (phase == CallPhase.joining || phase == CallPhase.inCall) {
      _releaseSocket ??= _binding?.holdInBackground();
    } else {
      _releaseSocket?.call();
      _releaseSocket = null;
    }
    if (phase == CallPhase.ended || phase == CallPhase.idle) CallHeadsetWatcher.stop();
    if (phase == CallPhase.ended) {
      _cancelOngoing();
      _endedTimer?.cancel();
      if (!_routeOpen) {
        // Đang thu nhỏ: báo kết thúc bằng toast rồi dọn.
        minimized.value = false;
        final text = c.ended?.text;
        if (text != null) _toast(text);
        c.dismissEnded();
      } else {
        _endedTimer = Timer(const Duration(seconds: 4), () {
          if (controller.value == c && c.phase == CallPhase.ended) {
            _navigatorKey?.currentState?.popUntil((route) => route.settings.name != CallScreen.routeName);
          }
        });
      }
    }
    if (phase == CallPhase.idle) {
      minimized.value = false;
      _cancelOngoing();
      if (_routeOpen) {
        _navigatorKey?.currentState?.popUntil((route) => route.settings.name != CallScreen.routeName);
        // Màn đã đóng: lỗi báo ngay sau đó (vd. mời thất bại) phải hiện bằng toast.
        _routeOpen = false;
      }
    }
  }

  void _syncOngoing(CallController c) {
    final call = c.call;
    if (c.phase != CallPhase.inCall || call == null) return;
    // Dịch vụ nền loại micro chỉ khi micro đã bật (đã có quyền) và app đang ở trước (luật Android 14).
    final withMic = c.micOn && _lifecycle == AppLifecycleState.resumed;
    if (_ongoingCallId == call.callId && (_ongoingWithMic || !withMic)) return;
    _ongoingCallId = call.callId;
    _ongoingWithMic = withMic;
    unawaited(_notifications.showOngoing(callId: call.callId, title: titleFor(c), withMicService: withMic));
  }

  /// Android: bật dịch vụ nền loại micro NGAY lúc đang nối (app đang ở trước, đã có quyền micro), không đợi vào phòng xong —
  /// tắt màn hình trong lúc nối thì micro vẫn được giữ (không có dịch vụ này Android chặn micro khi app ở nền → bên kia
  /// không nghe tiếng).
  bool _earlyOngoingBusy = false;

  Future<void> _startOngoingEarly(CallController c) async {
    if (_earlyOngoingBusy || _lifecycle != AppLifecycleState.resumed || _ongoingWithMic || c.isMeeting) return;
    final callId = c.remoteCallId ?? c.call?.callId;
    if (callId == null) return;
    _earlyOngoingBusy = true;
    try {
      if (!await CallNative.hasMicPermission()) return;
      if (controller.value != c || c.phase != CallPhase.joining || _lifecycle != AppLifecycleState.resumed || _ongoingWithMic) return;
      _ongoingCallId = callId;
      _ongoingWithMic = true;
      await _notifications.showOngoing(callId: callId, title: titleFor(c), withMicService: true);
    } finally {
      _earlyOngoingBusy = false;
    }
  }

  void _cancelOngoing() {
    _ongoingCallId = null;
    _ongoingWithMic = false;
    unawaited(_notifications.cancelOngoing());
  }

  /// Nhạc chờ cho người gọi: phát trong lúc đang gọi mà chưa ai nhận, tắt khi có người nhận / từ chối / hết giờ / mình rời.
  void _syncRingback(CallController c) {
    final call = c.call;
    final waiting = (c.phase == CallPhase.inCall || c.phase == CallPhase.joining) &&
        call != null &&
        call.answeredAt == null &&
        !call.isMeeting &&
        !call.isEnded &&
        call.initiatorId.toLowerCase() == c.me.toLowerCase();
    if (waiting) {
      if (!_ringback.isActive) unawaited(_ringback.start());
    } else if (_ringback.isActive) {
      unawaited(_ringback.stop());
    }
  }

  void _syncRinging(CallController c) {
    final incoming = c.incoming;
    final id = incoming?.call.callId;
    if (id == _ringingCallId) return;
    final previous = _ringingCallId;
    _ringingCallId = id;
    if (incoming == null) {
      unawaited(_ringer.stop());
      unawaited(_notifications.cancelIncoming());
      if (previous != null) unawaited(_coordinator.finishRinging(previous));
      return;
    }
    _ring(c, incoming);
  }

  void _ring(CallController c, CallIncomingView incoming) {
    final left = incoming.ringTimeout - DateTime.now().difference(incoming.receivedAt);
    final callId = incoming.call.callId;
    if (_lifecycle == AppLifecycleState.resumed) {
      unawaited(_notifications.cancelIncoming());
      unawaited(_coordinator.finishRinging(callId));
      // Màn trong app đã đổ chuông: tắt màn hình CallKit của cùng cuộc (nếu push VoIP đã hiện nó) để khỏi kêu hai nơi.
      unawaited(CallVoipIos.ringingInApp(callId));
      unawaited(_ringer.start());
    } else if (CallVoipIos.ringsViaCallKit) {
      // iPhone đã đăng ký VoIP: máy chủ đổ chuông bằng CallKit, app ở nền không hiện thêm thông báo (tránh kêu hai lần).
      unawaited(_ringer.stop());
    } else {
      unawaited(_ringer.stop());
      unawaited(_showNotificationOnce(c, incoming, left.isNegative ? Duration.zero : left));
    }
  }

  /// Hiện thông báo cuộc gọi đến (app ở nền) trừ khi push FCM đã hiện thông báo của cuộc này (tránh chuông lặp hai lần).
  Future<void> _showNotificationOnce(CallController c, CallIncomingView incoming, Duration left) async {
    final callId = incoming.call.callId;
    final show = await _coordinator.claimNotification(CallPushIncomingLite(callId: callId, ringFor: left));
    if (!show) return;
    // Trong lúc chờ, cuộc gọi có thể đã hết / app đã quay lại phía trước.
    if (controller.value != c || c.incoming?.call.callId != callId || _lifecycle == AppLifecycleState.resumed) {
      await _coordinator.finishRinging(callId);
      return;
    }
    await _notifications.showIncoming(
      callId: callId,
      caller: c.nameOf(incoming.call.initiatorId),
      video: incoming.call.media == CallMedia.video,
      ringFor: left,
      conversationId: incoming.call.conversationId,
      meetingTitle: incoming.call.isMeeting ? (incoming.call.meetingTitle ?? 'Cuộc họp') : null,
      expiresAt: incoming.receivedAt.add(incoming.ringTimeout),
    );
  }

  void _surfaceMessages(CallController c) {
    final error = c.error;
    if (error != null && error != _lastError) {
      // Màn cuộc gọi đang mở thì nó tự hiện lỗi; còn lại hiện toast.
      if (!_routeOpen) {
        _toast(error, isError: true);
        c.dismissError();
      }
    }
    _lastError = c.error;
    final notice = c.notice;
    if (notice != null && notice != _lastNotice && !_routeOpen) _toast(notice);
    _lastNotice = notice;
  }

  void _toast(String message, {bool isError = false}) {
    final context = _navigatorKey?.currentState?.overlay?.context;
    if (context == null) return;
    AppToast.show(context, message, isError: isError, duration: const Duration(seconds: 4));
  }

  bool _onNotificationResponse(NotificationResponse response) {
    final parsed = CallNotifications.parsePayload(response.payload);
    if (parsed == null) return false;
    if (controller.value == null) return true;
    if (parsed.kind == 'incoming') {
      final intent = CallLaunchIntent.fromNotification(response.payload, response.actionId);
      if (intent != null) _onLaunchIntent(intent);
    } else if (parsed.kind == 'ongoing') {
      openCallScreen();
    }
    return true;
  }

  /// Người dùng bấm thông báo cuộc gọi đến (Nhận / thân thông báo / màn toàn màn hình tự mở app).
  /// Nhận: vào ngay theo lựa chọn mic/camera đã nhớ. Thân thông báo: màn xem trước rồi nhận. Cả hai đợi socket nối (tối đa
  /// ~10 giây, "Đang kết nối...") trước khi hỏi máy chủ.
  void _onLaunchIntent(CallLaunchIntent intent) {
    final c = controller.value;
    if (c == null) return;
    final binding = _binding;
    if (binding != null && binding.isCustomer && c.phase == CallPhase.idle && intent.action != CallNotificationAction.show) {
      // Khách nhiều doanh nghiệp: cuộc gọi của doanh nghiệp khác -> chuyển doanh nghiệp trước, làm tiếp ở phiên mới.
      // Giữ sẵn TRƯỚC khi chuyển: phiên mới có thể dựng xong trước khi lời hỏi này trả về.
      _afterRebind = intent;
      unawaited(binding.redirectIfForeign(callId: intent.callId).then((moved) {
        if (moved) return;
        if (_afterRebind == intent) _afterRebind = null;
        if (controller.value == c) _handleLaunchIntent(c, intent);
      }));
      return;
    }
    _handleLaunchIntent(c, intent);
  }

  void _handleLaunchIntent(CallController c, CallLaunchIntent intent) {
    // Thông báo cuộc gọi kiểu điện thoại: thân thông báo / màn toàn màn hình khi máy khoá → hiện màn cuộc gọi đến đang đổ
    // chuông (không tự nhận, không tắt chuông, không ghi chống trùng để nút Nghe/Từ chối bấm sau vẫn chạy).
    if (!callLaunchStopsRinging(intent.action)) {
      unawaited(_showRingingFromNotification(c, intent));
      return;
    }
    // Cùng một cú bấm có thể tới hai đường (phản hồi thông báo + chi tiết khởi chạy): chỉ xử lý một lần.
    final now = DateTime.now();
    if (_lastLaunchCallId == intent.callId && _lastLaunchAt != null && now.difference(_lastLaunchAt!) < const Duration(seconds: 20)) {
      return;
    }
    _lastLaunchCallId = intent.callId;
    _lastLaunchAt = now;
    // Song song với REST nhận: ép socket nối lại ngay bằng cookie mới (để có `call.state`, nhịp tim, cuộc gọi sau).
    _kickRealtime();
    unawaited(_notifications.cancelIncoming());
    unawaited(_coordinator.finishRinging(intent.callId));
    switch (intent.action) {
      case CallNotificationAction.accept:
        unawaited(c.beginAcceptRemote(
          intent.callId,
          withPreview: false,
          callerName: intent.caller,
          allowCamera: !_acceptInBackground.remove(intent.callId),
          viaCallKit: _acceptViaCallKit.remove(intent.callId),
        ));
      case CallNotificationAction.open:
        unawaited(c.beginAcceptRemote(intent.callId, withPreview: true, callerName: intent.caller));
      case CallNotificationAction.decline:
        unawaited(_declineRemote(c, intent.callId));
      case CallNotificationAction.show:
        break;
    }
  }

  /// Mở app từ thông báo cuộc gọi đang đổ chuông: dựng màn cuộc gọi đến trong app theo trạng thái thật của máy chủ (khi đã
  /// hiện thì thôi). Màn trong app hiện ra thì thông báo/chuông hệ thống được thay bằng chuông của app ([_ring]).
  Future<void> _showRingingFromNotification(CallController c, CallLaunchIntent intent) async {
    if (c.incoming?.call.callId == intent.callId || c.phase != CallPhase.idle) return;
    await _adoptRingingFromPush();
    if (controller.value != c || c.incoming != null || c.phase != CallPhase.idle) return;
    await pickupRinging();
  }

  Future<void> _declineRemote(CallController c, String callId) async {
    if (c.incoming?.call.callId == callId) {
      await c.decline();
    } else {
      await _api.decline(callId);
    }
  }

  /// Gói FCM cuộc gọi đến khi app đang MỞ: socket thường đã báo `call.incoming` (bỏ qua nếu trùng); socket chậm/mất thì
  /// dựng hộp nhận cuộc gọi từ gói push rồi lấy trạng thái thật từ máy chủ.
  Future<void> _onForegroundPush(Map<String, dynamic> data, DateTime? sentAt) async {
    final c = controller.value;
    if (c == null) return;
    switch (classifyCallPush(data)) {
      case CallPushKind.incoming:
        final push = CallPushIncoming.tryParse(data, sentAt: sentAt);
        final now = DateTime.now();
        if (push == null || c.incoming != null || c.phase != CallPhase.idle) return;
        // Khách: chuông của doanh nghiệp khác -> chuyển doanh nghiệp; phiên mới tự nhặt cuộc đang đổ chuông (`calls/ringing`).
        if (await (_binding?.redirectIfForeign(tenantCode: push.tenantCode) ?? Future.value(false))) return;
        final state = await SharedPrefsCallPushStore.instance.transact((s) => s.prune(now));
        if (decideIncoming(push, state, now) != CallPushVerdict.ring || controller.value != c || c.incoming != null) return;
        await _coordinator.markSeen(push.callId);
        if (push.fromUserId.isNotEmpty && push.fromName.isNotEmpty) _pushNames[push.fromUserId] = push.fromName;
        _chat?.loadPeople();
        c.onIncoming(CallIncoming(
          call: CallState(
            callId: push.callId,
            conversationId: push.conversationId,
            media: push.media,
            initiatorId: push.fromUserId,
            hostId: push.fromUserId,
            mode: 'pair',
            status: 'ringing',
            participants: [
              CallParticipant(userId: push.fromUserId, status: 'joined'),
              CallParticipant(userId: c.me, status: 'invited'),
            ],
            maxParticipants: kCallDefaultMaxParticipants,
            startedAt: now.toUtc().toIso8601String(),
          ),
          ringTimeout: push.ringFor(now),
        ));
        // Trạng thái thật (đủ người, có thể đã được nhận ở nơi khác) thay bản dựng từ gói push.
        unawaited(_api.heartbeat(push.callId).then((ack) {
          final call = ack.call;
          if (ack.ok && call != null && controller.value == c) c.onState(call);
        }));
      case CallPushKind.cancelled:
        final cancel = CallPushCancel.tryParse(data);
        if (cancel == null) return;
        c.dismissIncoming(cancel.callId);
        unawaited(CallVoipIos.endCall(cancel.callId, reason: 'missed'));
        await _coordinator.finishRinging(cancel.callId, cancelled: true);
      case CallPushKind.other:
        return;
    }
  }

  /// Nhận push/thông báo cuộc gọi do người dùng bấm từ thông báo của hệ điều hành (iOS alert thường, Android do FCM tự hiện):
  /// đẩy vào hộp thư để mở màn nhận cuộc gọi. `true` nếu gói là gói cuộc gọi (đã xử lý, không đi tiếp vào router thông báo chung).
  bool handleNotificationTap(Map<String, dynamic> data, {DateTime? sentAt}) {
    CallLaunchIntent? intent;
    if (data['type']?.toString() == CallNotificationPayload.type) {
      intent = CallLaunchIntent.fromNotification(jsonEncode(data), data['actionId']?.toString());
    } else if (classifyCallPush(data) == CallPushKind.incoming) {
      intent = CallLaunchIntent.fromPushData(data, sentAt: sentAt) ??
          (data['callId']?.toString().isNotEmpty == true
              ? CallLaunchIntent(callId: data['callId'].toString(), action: CallNotificationAction.open, caller: data['fromName']?.toString() ?? '')
              : null);
    } else if (classifyCallPush(data) == CallPushKind.cancelled) {
      return true;
    }
    if (intent == null) return false;
    CallLaunchInbox.put(intent);
    return true;
  }

  /* ------------------------------------------------------------ iOS CallKit (push VoIP) */

  String? _callKitIncomingId;
  String? _callKitActiveId;

  /// Cuộc nhận từ CallKit lúc app chưa mở (máy khoá / ở nền): vào phòng không camera.
  final Set<String> _acceptInBackground = {};

  /// Cuộc nhận bằng nút Nghe của CallKit: âm thanh chỉ chạy khi CallKit đã bật phiên âm thanh.
  final Set<String> _acceptViaCallKit = {};

  /// Lấy các thao tác bấm trên màn hình CallKit và xử lý như bấm thông báo cuộc gọi: Nghe → nhận và vào phòng ngay,
  /// Từ chối → từ chối (gửi bù khi socket chưa nối), Kết thúc → rời cuộc gọi đang diễn ra.
  Future<void> _drainVoip() async {
    for (final action in await CallVoipIos.takePending()) {
      final c = controller.value;
      if (c == null) return;
      if (action.action == 'end') {
        if (c.call?.callId == action.callId || c.remoteCallId == action.callId) unawaited(c.hangup());
        continue;
      }
      if (action.action == 'mute' || action.action == 'unmute') {
        if (c.call?.callId == action.callId) unawaited(c.setMicOn(action.action == 'unmute'));
        continue;
      }
      if (action.action == 'callback') {
        // Bấm cuộc gọi của app trong Nhật ký cuộc gọi của iPhone: gọi lại đúng hội thoại.
        if (!c.busy) startCallTo(action.conversationId, action.video ? CallMedia.video : CallMedia.audio, action.caller);
        continue;
      }
      if (action.action == 'accept') {
        _acceptViaCallKit.add(action.callId);
        if (!await CallVoipIos.appActive()) _acceptInBackground.add(action.callId);
      }
      CallLaunchInbox.put(CallLaunchIntent(
        callId: action.callId,
        action: action.action == 'accept' ? CallNotificationAction.accept : CallNotificationAction.decline,
        caller: action.caller,
        expiresAtMs: action.expiresAtMs,
      ));
    }
  }

  /// Hộp cuộc gọi đến trong app được xử lý (nhận, từ chối, huỷ, nhận ở máy khác) hoặc cuộc gọi kết thúc: tắt màn CallKit
  /// của cuộc đó. Native bỏ qua cuộc không có trên CallKit.
  void _syncCallKit(CallController c) {
    if (!CallVoipIos.supported) return;
    final incomingId = c.incoming?.call.callId;
    if (incomingId != _callKitIncomingId) {
      final previous = _callKitIncomingId;
      _callKitIncomingId = incomingId;
      final nowActive = c.call?.callId ?? c.remoteCallId;
      if (previous != null && previous != nowActive) unawaited(CallVoipIos.endCall(previous));
    }
    final activeId = (c.phase == CallPhase.idle || c.phase == CallPhase.ended) ? null : (c.call?.callId ?? c.remoteCallId);
    if (activeId != _callKitActiveId) {
      final previous = _callKitActiveId;
      _callKitActiveId = activeId;
      if (previous != null) unawaited(CallVoipIos.endCall(previous));
    }
  }

  /// `call.state` từ máy chủ: cuộc đã kết thúc, hoặc mình đã nhận/từ chối ở máy khác mà máy này không ở trong cuộc → tắt
  /// màn CallKit đang đổ chuông của cuộc đó.
  void _endCallKitIfSettled(CallState state) {
    if (!CallVoipIos.supported) return;
    final c = controller.value;
    final mine = c != null && (c.call?.callId == state.callId || c.remoteCallId == state.callId);
    final status = c == null ? null : state.statusOf(c.me);
    if (state.isEnded || (!mine && status != null && status != 'invited')) {
      final missed = state.isEnded && status != 'joined' && (state.endReason == 'cancelled' || state.endReason == 'timeout');
      unawaited(CallVoipIos.endCall(state.callId, reason: missed ? 'missed' : 'elsewhere'));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    final c = controller.value;
    if (c == null) return;
    final incoming = c.incoming;
    if (incoming != null && (state == AppLifecycleState.resumed || state == AppLifecycleState.paused)) {
      _ring(c, incoming);
    } else if (incoming == null && state == AppLifecycleState.resumed && c.phase == CallPhase.idle) {
      // Chờ một chút: bấm Nhận từ thông báo thì ý định mở cuộc gọi đến gần như cùng lúc, đừng đổ chuông chen vào.
      unawaited(_adoptRingingFromPush()
          .then((_) => Future<void>.delayed(const Duration(milliseconds: 700)))
          .whenComplete(pickupRinging));
    }
    if (state == AppLifecycleState.resumed) _syncOngoing(c);
    _syncProximity(c);
  }
}
