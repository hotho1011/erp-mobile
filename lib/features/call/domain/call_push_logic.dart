/// Logic thuần (không phụ thuộc Flutter) cho **cuộc gọi đến qua push FCM khi app tắt hẳn / ở nền**: đọc gói data của máy
/// chủ, kiểm hạn, chống trùng theo `callId`, chọn hành động Nhận / Từ chối / Huỷ. Phần dính hệ điều hành (thông báo
/// toàn màn hình, SharedPreferences, socket) nằm ở `call_push_background.dart` và `call_notifications.dart`.
///
/// Hợp đồng gói push từ máy chủ (mọi giá trị là chuỗi):
/// - `call.incoming`: `callId`, `conversationId`, `media` (`audio`|`video`), `fromUserId`, `fromName`, `groupName` (rỗng nếu 1-1),
///   `participantCount`, `ringTimeoutMs`, `expiresAt` (ISO UTC), `deepLink`, `ringOn` (`all`).
/// - `call.cancelled`: `callId`, `reason`, có thể `handledBy: self` (đã nhận/từ chối ở thiết bị khác của chính người dùng).
library;

import 'dart:convert';
import 'dart:math';

import 'call_models.dart';

const String kCallPushIncomingType = 'call.incoming';
const String kCallPushCancelledType = 'call.cancelled';

/// Cuộc gọi của NHÂN VIÊN tới KHÁCH (SVN Connect, app khách): cùng các khoá, thêm `tenantCode`, `businessName`.
const String kConnectCallPushIncomingType = 'connect.call.incoming';
const String kConnectCallPushCancelledType = 'connect.call.cancelled';

/// Chuông tối đa dù máy chủ báo số lớn hơn (an toàn: không để máy kêu mãi).
const Duration kCallPushMaxRing = Duration(seconds: 90);

/// Giữ dấu vết `callId` đã xử lý chừng này để chống trùng (gói FCM có thể giao lại).
const Duration kCallPushSeenKeep = Duration(minutes: 15);

/// Cờ "đang trong cuộc gọi" cũ hơn mức này coi như bị bỏ quên (app chết giữa chừng).
const Duration kCallPushActiveStale = Duration(hours: 6);

/// Quá hạn chừng này sau `expiresAt` mà từ chối chưa gửi được thì thôi, không thử lại.
const Duration kCallPushDeclineGrace = Duration(seconds: 5);

enum CallPushKind { incoming, cancelled, other }

/// Phân loại gói data của FCM (đọc `type`).
CallPushKind classifyCallPush(Map<String, dynamic>? data) {
  switch (data?['type']?.toString().trim()) {
    case kCallPushIncomingType:
    case kConnectCallPushIncomingType:
      return CallPushKind.incoming;
    case kCallPushCancelledType:
    case kConnectCallPushCancelledType:
      return CallPushKind.cancelled;
  }
  return CallPushKind.other;
}

String _text(Map<String, dynamic> data, String key) => data[key]?.toString().trim() ?? '';

int? _intOf(Object? raw) => raw is num ? raw.toInt() : int.tryParse(raw?.toString().trim() ?? '');

/// Cuộc gọi đến đã đọc từ gói push.
class CallPushIncoming {
  const CallPushIncoming({
    required this.callId,
    required this.conversationId,
    required this.media,
    required this.fromUserId,
    required this.fromName,
    required this.groupName,
    required this.participantCount,
    required this.ringTimeout,
    required this.expiresAt,
    required this.deepLink,
    this.tenantCode = '',
    this.businessName = '',
    this.connect = false,
  });

  /// Cuộc gọi Connect: phía khách mang `tenantCode`/`businessName` (chọn thẻ doanh nghiệp, hiện tên doanh nghiệp); phía nhân viên
  /// mang `kind: connect` + `groupName: Khách hàng`.
  final String tenantCode;
  final String businessName;
  final bool connect;

  final String callId;
  final String conversationId;
  final CallMedia media;
  final String fromUserId;
  final String fromName;
  final String groupName;
  final int participantCount;
  final Duration ringTimeout;

  /// Thời điểm hết hạn (UTC).
  final DateTime expiresAt;
  final String deepLink;

  bool get isGroup => !connect && (groupName.isNotEmpty || participantCount > 2);

  /// Tên hiện ra: tên người gọi, thiếu thì chữ trung tính.
  String get callerLabel => fromName.isNotEmpty ? fromName : 'Có người';

  String get title => '$callerLabel đang gọi';

  String get body {
    final kind = media == CallMedia.video ? 'Cuộc gọi video đến' : 'Cuộc gọi thoại đến';
    if (connect) {
      final from = businessName.isNotEmpty ? businessName : groupName;
      return from.isEmpty ? kind : '$kind · $from';
    }
    if (groupName.isNotEmpty) return '$kind · nhóm $groupName';
    if (participantCount > 2) return '$kind · nhóm $participantCount người';
    return kind;
  }

  bool isExpired(DateTime now) => !now.toUtc().isBefore(expiresAt.toUtc());

  /// Thời gian đổ chuông còn lại: nhỏ hơn trong (`ringTimeoutMs`, tới `expiresAt`, [kCallPushMaxRing]); không âm.
  Duration ringFor(DateTime now) {
    final untilExpiry = expiresAt.toUtc().difference(now.toUtc());
    var left = ringTimeout < untilExpiry ? ringTimeout : untilExpiry;
    if (left > kCallPushMaxRing) left = kCallPushMaxRing;
    return left.isNegative ? Duration.zero : left;
  }

  /// Đọc gói `call.incoming`. `null` nếu không phải gói hợp lệ: sai `type`, thiếu `callId`, hoặc không xác định được hạn.
  /// Thiếu/hỏng `expiresAt` thì dùng [sentAt] (giờ máy chủ FCM gửi) + `ringTimeoutMs`; cả hai đều không có thì bỏ qua gói
  /// (không dám đổ chuông một gói có thể đã cũ hàng giờ).
  static CallPushIncoming? tryParse(Map<String, dynamic>? data, {DateTime? sentAt}) {
    if (data == null || classifyCallPush(data) != CallPushKind.incoming) return null;
    final callId = _text(data, 'callId');
    if (callId.isEmpty) return null;
    final rawTimeout = _intOf(data['ringTimeoutMs']);
    final timeout = Duration(
      milliseconds: (rawTimeout == null || rawTimeout <= 0 ? kCallRingTimeout.inMilliseconds : rawTimeout)
          .clamp(1000, kCallPushMaxRing.inMilliseconds),
    );
    var expires = DateTime.tryParse(_text(data, 'expiresAt'))?.toUtc();
    expires ??= sentAt?.toUtc().add(timeout);
    if (expires == null) return null;
    final media = data['media']?.toString().trim() == 'video' ? CallMedia.video : CallMedia.audio;
    return CallPushIncoming(
      callId: callId,
      conversationId: _text(data, 'conversationId'),
      media: media,
      fromUserId: _text(data, 'fromUserId'),
      fromName: _text(data, 'fromName'),
      groupName: _text(data, 'groupName'),
      participantCount: max(0, _intOf(data['participantCount']) ?? 0),
      ringTimeout: timeout,
      expiresAt: expires,
      deepLink: _text(data, 'deepLink'),
      tenantCode: _text(data, 'tenantCode').toLowerCase(),
      businessName: _text(data, 'businessName'),
      connect: _text(data, 'type') == kConnectCallPushIncomingType || _text(data, 'kind') == 'connect',
    );
  }
}

/// Gói `call.cancelled`.
class CallPushCancel {
  const CallPushCancel({required this.callId, required this.reason, required this.handledBySelf});

  final String callId;
  final String reason;

  /// Người dùng đã nhận/từ chối ở một thiết bị khác của chính họ.
  final bool handledBySelf;

  static CallPushCancel? tryParse(Map<String, dynamic>? data) {
    if (data == null || classifyCallPush(data) != CallPushKind.cancelled) return null;
    final callId = _text(data, 'callId');
    if (callId.isEmpty) return null;
    return CallPushCancel(callId: callId, reason: _text(data, 'reason'), handledBySelf: _text(data, 'handledBy') == 'self');
  }
}

/// Kết quả xét một gói `call.incoming`.
enum CallPushVerdict {
  /// Đổ chuông.
  ring,

  /// Gói hỏng/thiếu trường.
  invalid,

  /// Quá hạn (`expiresAt` đã qua).
  expired,

  /// Cùng `callId` đã xử lý rồi (gói giao lại, hoặc socket/app đã đổ chuông).
  duplicate,

  /// Máy chủ đã báo huỷ trước khi gói đến (gói đến sai thứ tự).
  cancelled,

  /// Đang ở một cuộc gọi khác, hoặc đang đổ chuông một cuộc gọi khác.
  busy,
}

/// Bộ nhớ chung của các isolate (lưu SharedPreferences dạng JSON): cuộc đã xử lý, cuộc đã huỷ, cuộc đang đổ chuông, cuộc
/// đang diễn ra, lệnh từ chối chưa gửi được. Bất biến: mọi hàm trả bản mới.
class CallPushState {
  const CallPushState({
    this.seen = const {},
    this.cancelled = const {},
    this.ringingCallId,
    this.ringingUntilMs = 0,
    this.activeCallId,
    this.activeAtMs = 0,
    this.pendingDeclines = const {},
  });

  /// `callId` → thời điểm (ms epoch) đã xử lý.
  final Map<String, int> seen;

  /// `callId` → thời điểm (ms epoch) nhận lệnh huỷ.
  final Map<String, int> cancelled;
  final String? ringingCallId;
  final int ringingUntilMs;
  final String? activeCallId;
  final int activeAtMs;

  /// `callId` → hạn (ms epoch): từ chối bấm khi không có mạng/phiên, gửi bù khi app mở lại (nếu chưa hết hạn).
  final Map<String, int> pendingDeclines;

  static const CallPushState empty = CallPushState();

  bool isRinging(DateTime now) => ringingCallId != null && ringingUntilMs > now.millisecondsSinceEpoch;

  bool isActive(DateTime now) =>
      activeCallId != null && now.millisecondsSinceEpoch - activeAtMs < kCallPushActiveStale.inMilliseconds;

  CallPushState _copy({
    Map<String, int>? seen,
    Map<String, int>? cancelled,
    Object? ringingCallId = _keep,
    int? ringingUntilMs,
    Object? activeCallId = _keep,
    int? activeAtMs,
    Map<String, int>? pendingDeclines,
  }) =>
      CallPushState(
        seen: seen ?? this.seen,
        cancelled: cancelled ?? this.cancelled,
        ringingCallId: identical(ringingCallId, _keep) ? this.ringingCallId : ringingCallId as String?,
        ringingUntilMs: ringingUntilMs ?? this.ringingUntilMs,
        activeCallId: identical(activeCallId, _keep) ? this.activeCallId : activeCallId as String?,
        activeAtMs: activeAtMs ?? this.activeAtMs,
        pendingDeclines: pendingDeclines ?? this.pendingDeclines,
      );

  static const Object _keep = Object();

  /// Bỏ dấu vết cũ (quá [kCallPushSeenKeep]) và lệnh từ chối quá hạn.
  CallPushState prune(DateTime now) {
    final ms = now.millisecondsSinceEpoch;
    final cutoff = ms - kCallPushSeenKeep.inMilliseconds;
    Map<String, int> keepNew(Map<String, int> m) => {for (final e in m.entries) if (e.value >= cutoff) e.key: e.value};
    final ringingAlive = ringingCallId != null && ringingUntilMs > ms;
    return _copy(
      seen: keepNew(seen),
      cancelled: keepNew(cancelled),
      ringingCallId: ringingAlive ? ringingCallId : null,
      ringingUntilMs: ringingAlive ? ringingUntilMs : 0,
      activeCallId: isActive(now) ? activeCallId : null,
      activeAtMs: isActive(now) ? activeAtMs : 0,
      pendingDeclines: {for (final e in pendingDeclines.entries) if (e.value > ms) e.key: e.value},
    );
  }

  CallPushState markSeen(String callId, DateTime now) =>
      _copy(seen: {...seen, callId: now.millisecondsSinceEpoch});

  CallPushState markCancelled(String callId, DateTime now) => _copy(
        seen: {...seen, callId: now.millisecondsSinceEpoch},
        cancelled: {...cancelled, callId: now.millisecondsSinceEpoch},
      );

  CallPushState startRinging(String callId, DateTime until) =>
      _copy(ringingCallId: callId, ringingUntilMs: until.millisecondsSinceEpoch);

  CallPushState stopRinging([String? callId]) {
    if (callId != null && ringingCallId != callId) return this;
    return _copy(ringingCallId: null, ringingUntilMs: 0);
  }

  CallPushState setActive(String? callId, DateTime now) {
    if (callId == null) return _copy(activeCallId: null, activeAtMs: 0);
    return _copy(activeCallId: callId, activeAtMs: now.millisecondsSinceEpoch);
  }

  CallPushState addPendingDecline(String callId, DateTime until) =>
      _copy(pendingDeclines: {...pendingDeclines, callId: until.millisecondsSinceEpoch});

  CallPushState removePendingDecline(String callId) {
    if (!pendingDeclines.containsKey(callId)) return this;
    return _copy(pendingDeclines: {...pendingDeclines}..remove(callId));
  }

  /// Các `callId` còn hạn cần gửi từ chối bù.
  List<String> duePendingDeclines(DateTime now) =>
      [for (final e in pendingDeclines.entries) if (e.value > now.millisecondsSinceEpoch) e.key];

  String toJsonString() => jsonEncode({
        'seen': seen,
        'cancelled': cancelled,
        'ringing': ringingCallId == null ? null : {'id': ringingCallId, 'until': ringingUntilMs},
        'active': activeCallId == null ? null : {'id': activeCallId, 'at': activeAtMs},
        'pendingDeclines': pendingDeclines,
      });

  /// Đọc lại; dữ liệu hỏng/lạ thì trả trạng thái trống (không bao giờ ném).
  static CallPushState fromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return empty;
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return empty;
      Map<String, int> ints(Object? v) {
        if (v is! Map) return const {};
        final out = <String, int>{};
        v.forEach((k, value) {
          final n = _intOf(value);
          if (k is String && k.isNotEmpty && n != null) out[k] = n;
        });
        return out;
      }

      final ringing = json['ringing'];
      final active = json['active'];
      return CallPushState(
        seen: ints(json['seen']),
        cancelled: ints(json['cancelled']),
        ringingCallId: ringing is Map && (ringing['id']?.toString().isNotEmpty ?? false) ? ringing['id'].toString() : null,
        ringingUntilMs: ringing is Map ? (_intOf(ringing['until']) ?? 0) : 0,
        activeCallId: active is Map && (active['id']?.toString().isNotEmpty ?? false) ? active['id'].toString() : null,
        activeAtMs: active is Map ? (_intOf(active['at']) ?? 0) : 0,
        pendingDeclines: ints(json['pendingDeclines']),
      );
    } catch (_) {
      return empty;
    }
  }
}

/// Xét một gói `call.incoming` ([incoming] `null` = gói hỏng) so với bộ nhớ chung [state].
CallPushVerdict decideIncoming(CallPushIncoming? incoming, CallPushState state, DateTime now) {
  if (incoming == null) return CallPushVerdict.invalid;
  if (incoming.isExpired(now)) return CallPushVerdict.expired;
  if (state.cancelled.containsKey(incoming.callId)) return CallPushVerdict.cancelled;
  if (state.seen.containsKey(incoming.callId)) return CallPushVerdict.duplicate;
  if (state.isActive(now) && state.activeCallId != incoming.callId) return CallPushVerdict.busy;
  if (state.isRinging(now) && state.ringingCallId != incoming.callId) return CallPushVerdict.busy;
  return CallPushVerdict.ring;
}

/// Kết quả xét một gói `call.cancelled`: có cần tắt thông báo/chuông đang hiện không.
class CallCancelPlan {
  const CallCancelPlan({required this.dismissNotification});

  /// Thông báo đang hiện đúng là của `callId` này.
  final bool dismissNotification;
}

CallCancelPlan decideCancel(CallPushCancel cancel, CallPushState state) =>
    CallCancelPlan(dismissNotification: state.ringingCallId == cancel.callId);

/// Hành động người dùng chọn trên thông báo cuộc gọi.
enum CallNotificationAction {
  accept,
  decline,

  /// Bấm thân thông báo (hoặc màn toàn màn hình tự mở): mở màn nhận cuộc gọi, xem trước.
  open,

  /// Thông báo cuộc gọi kiểu điện thoại (Android, `ep_call_ring`): bấm thân thông báo hoặc màn toàn màn hình khi máy khoá
  /// → hiện màn cuộc gọi đến (đang đổ chuông, Nghe/Từ chối) trong app, KHÔNG tự nhận và không tắt chuông.
  show,
}

const String kCallActionAccept = 'ep_call_accept';
const String kCallActionDecline = 'ep_call_decline';
const String kCallActionShow = 'ep_call_show';

/// Id nút của thông báo → hành động; rỗng/lạ = bấm thân thông báo.
CallNotificationAction callActionFromId(String? actionId) {
  switch (actionId) {
    case kCallActionAccept:
      return CallNotificationAction.accept;
    case kCallActionDecline:
      return CallNotificationAction.decline;
    case kCallActionShow:
      return CallNotificationAction.show;
  }
  return CallNotificationAction.open;
}

/// Payload JSON gắn vào thông báo cuộc gọi cục bộ.
class CallNotificationPayload {
  const CallNotificationPayload({
    required this.kind,
    required this.callId,
    this.caller = '',
    this.media = CallMedia.audio,
    this.expiresAtMs = 0,
    this.conversationId = '',
  });

  static const String type = 'ep.call';

  /// `incoming` (đang đổ chuông) hoặc `ongoing` (đang trong cuộc gọi).
  final String kind;
  final String callId;
  final String caller;
  final CallMedia media;
  final int expiresAtMs;
  final String conversationId;

  String encode() => jsonEncode({
        'type': type,
        'kind': kind,
        'callId': callId,
        if (caller.isNotEmpty) 'caller': caller,
        'media': media.wire,
        if (expiresAtMs > 0) 'expiresAtMs': expiresAtMs,
        if (conversationId.isNotEmpty) 'conversationId': conversationId,
      });

  static CallNotificationPayload? tryParse(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final data = jsonDecode(payload);
      if (data is Map && data['type'] == type) {
        return CallNotificationPayload(
          kind: data['kind']?.toString() ?? '',
          callId: data['callId']?.toString() ?? '',
          caller: data['caller']?.toString() ?? '',
          media: CallMedia.parse(data['media']),
          expiresAtMs: _intOf(data['expiresAtMs']) ?? 0,
          conversationId: data['conversationId']?.toString() ?? '',
        );
      }
    } catch (_) {}
    return null;
  }
}

/// Ý định mở cuộc gọi từ thông báo, giữ lại tới khi app đăng nhập xong và có bộ điều khiển cuộc gọi.
class CallLaunchIntent {
  const CallLaunchIntent({required this.callId, required this.action, this.caller = '', this.expiresAtMs = 0});

  final String callId;
  final CallNotificationAction action;
  final String caller;
  final int expiresAtMs;

  bool isExpired(DateTime now) => expiresAtMs > 0 && now.millisecondsSinceEpoch >= expiresAtMs;

  /// Từ payload thông báo cục bộ + id nút. `null` nếu không phải thông báo "đang đổ chuông" của một cuộc gọi.
  static CallLaunchIntent? fromNotification(String? payload, String? actionId) {
    final parsed = CallNotificationPayload.tryParse(payload);
    if (parsed == null || parsed.kind != 'incoming' || parsed.callId.isEmpty) return null;
    return CallLaunchIntent(
      callId: parsed.callId,
      action: callActionFromId(actionId),
      caller: parsed.caller,
      expiresAtMs: parsed.expiresAtMs,
    );
  }

  /// Từ gói data FCM khi người dùng bấm thông báo của hệ điều hành (iOS alert thường, Android thông báo do FCM tự hiện).
  static CallLaunchIntent? fromPushData(Map<String, dynamic>? data, {DateTime? sentAt}) {
    final incoming = CallPushIncoming.tryParse(data, sentAt: sentAt);
    if (incoming == null) return null;
    return CallLaunchIntent(
      callId: incoming.callId,
      action: CallNotificationAction.open,
      caller: incoming.fromName,
      expiresAtMs: incoming.expiresAt.millisecondsSinceEpoch,
    );
  }
}
