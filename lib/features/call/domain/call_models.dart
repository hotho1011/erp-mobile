/// Hợp đồng cuộc gọi thoại/video của chat nội bộ — bản Dart của `packages/contracts/realtime/src/lib/call-signal.ts` (web).
///
/// Phân vai giống web: realtime-api lo MỜI / CHUÔNG / TỪ CHỐI / HẾT GIỜ / người tham gia / chủ phòng qua socket realtime
/// (không ghi DB), còn tiếng/hình đi qua máy chủ LiveKit. Client xin thẻ vào phòng ở
/// `POST /api/realtime/v1/calls/:callId/token` rồi nối thẳng tới LiveKit. Xem `docs/internal-calls.md` của web.
library;

/// Tên sự kiện máy chủ → client (cũng là `event` của bao thư realtime).
const String kCallIncomingEvent = 'call.incoming';
const String kCallStateEvent = 'call.state';

/// Tên sự kiện client → máy chủ, mỗi sự kiện có ack trả [CallAck].
const String kCallInviteEvent = 'call.invite';

/// Tiền tố mã hội thoại khi NHÂN VIÊN gọi KHÁCH (hội thoại SVN Connect, không phải chat nội bộ): `connect:<id hội thoại Connect>`.
const String kConnectCallPrefix = 'connect:';
const String kCallAcceptEvent = 'call.accept';
const String kCallDeclineEvent = 'call.decline';
const String kCallEndEvent = 'call.end';
const String kCallAddEvent = 'call.add';
const String kCallModerateEvent = 'call.moderate';
const String kCallHeartbeatEvent = 'call.heartbeat';

/// Vào phòng họp bằng link (socket, ack `CallAck`; thẻ LiveKit xin ở `calls/:id/token` như cuộc gọi).
const String kMeetingJoinEvent = 'meeting.join';

/// Giới hạn chung (máy chủ và client dùng cùng số).
const Duration kCallRingTimeout = Duration(milliseconds: 45000);
const Duration kCallHeartbeatInterval = Duration(milliseconds: 20000);
const int kCallDefaultMaxParticipants = 50;

/// Kênh dữ liệu LiveKit của chat trong cuộc gọi (tin chữ) và kênh byte stream chở tệp.
const String kCallChatTopic = 'ep.call.chat';
const String kCallFileTopic = 'ep.call.file';

/// Thuộc tính của byte stream tệp: id tin do người gửi đặt.
const String kCallFileAttrId = 'mid';

/// Tối đa 20 MB một tệp, 5 tệp một lượt (giống `CALL_FILE_MAX_BYTES`, `CALL_FILE_MAX_COUNT` của web).
const int kCallFileMaxBytes = 20 * 1024 * 1024;
const int kCallFileMaxCount = 5;

enum CallMedia {
  audio,
  video;

  String get wire => this == CallMedia.video ? 'video' : 'audio';

  /// Chữ trong câu: "Cuộc gọi thoại", "Cuộc gọi video".
  String get label => this == CallMedia.video ? 'video' : 'thoại';

  static CallMedia parse(Object? raw) => raw == 'video' ? CallMedia.video : CallMedia.audio;
}

/// Trạng thái một người trong cuộc gọi: `invited`, `joined`, `declined`, `missed`, `left`, `busy`.
class CallParticipant {
  const CallParticipant({required this.userId, required this.status, this.invitedAt});

  final String userId;
  final String status;
  final String? invitedAt;

  factory CallParticipant.fromJson(Map<String, dynamic> json) => CallParticipant(
        userId: json['userId']?.toString() ?? '',
        status: json['status']?.toString() ?? 'invited',
        invitedAt: json['invitedAt']?.toString(),
      );
}

/// Ảnh chụp trạng thái cuộc gọi do máy chủ gửi (`call.state` và phần thân của `call.incoming`). Máy chủ là nguồn sự thật.
class CallState {
  const CallState({
    required this.callId,
    required this.conversationId,
    required this.media,
    required this.initiatorId,
    required this.hostId,
    required this.mode,
    required this.status,
    required this.participants,
    required this.maxParticipants,
    required this.startedAt,
    this.answeredAt,
    this.endedAt,
    this.endReason,
    this.meetingId,
    this.meetingCode,
    this.meetingTitle,
    this.connect,
  });

  /// Cuộc gọi giữa KHÁCH và NHÂN VIÊN (SVN Connect, khối `connect` của máy chủ); `null` với cuộc gọi nội bộ.
  final CallConnectInfo? connect;

  bool get isConnect => connect != null;

  final String callId;
  final String conversationId;
  final CallMedia media;
  final String initiatorId;
  final String hostId;

  /// `pair` (1-1/nhóm vừa gọi) hoặc `room` (đã mời thêm người giữa chừng).
  final String mode;

  /// `ringing`, `active`, `ended`.
  final String status;
  final List<CallParticipant> participants;
  final int maxParticipants;
  final String startedAt;
  final String? answeredAt;
  final String? endedAt;

  /// `hangup`, `cancelled`, `declined`, `timeout`, `busy`, `host_ended`.
  final String? endReason;

  /// Cuộc họp bằng link gắn với phòng này (`call.meeting`); `null` với cuộc gọi thường. Cuộc họp KHÔNG có `conversationId` (để trống).
  final String? meetingId;
  final String? meetingCode;
  final String? meetingTitle;

  bool get isMeeting => (meetingId ?? '').isNotEmpty;

  bool get isEnded => status == 'ended';

  /// Trạng thái của [userId] trong cuộc (so sánh không phân biệt hoa thường như máy chủ).
  String? statusOf(String userId) {
    final key = userId.toLowerCase();
    for (final p in participants) {
      if (p.userId.toLowerCase() == key) return p.status;
    }
    return null;
  }

  static CallState? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final json = Map<String, dynamic>.from(raw);
    final callId = json['callId']?.toString() ?? '';
    if (callId.isEmpty) return null;
    final list = json['participants'];
    final rawMeeting = json['meeting'];
    final meeting = rawMeeting is Map ? Map<String, dynamic>.from(rawMeeting) : null;
    final connect = CallConnectInfo.tryParse(json['connect']);
    return CallState(
      callId: callId,
      // Cuộc gọi khách không có `conversationId` cấp ngoài (đó là hội thoại chat nội bộ): dùng hội thoại Connect.
      conversationId: _nonEmpty(json['conversationId']) ?? connect?.conversationId ?? '',
      connect: connect,
      media: CallMedia.parse(json['media']),
      initiatorId: json['initiatorId']?.toString() ?? '',
      hostId: json['hostId']?.toString() ?? json['initiatorId']?.toString() ?? '',
      mode: json['mode']?.toString() ?? 'pair',
      status: json['status']?.toString() ?? 'ringing',
      participants: list is List
          ? list.whereType<Map>().map((p) => CallParticipant.fromJson(Map<String, dynamic>.from(p))).toList()
          : const [],
      maxParticipants: (json['maxParticipants'] as num?)?.toInt() ?? kCallDefaultMaxParticipants,
      startedAt: json['startedAt']?.toString() ?? '',
      answeredAt: json['answeredAt']?.toString(),
      endedAt: json['endedAt']?.toString(),
      endReason: json['endReason']?.toString(),
      // Máy chủ: `call.meeting = { id, code, title, ownerId }` (phẳng `meetingId/Code/Title` chỉ để tương thích).
      meetingId: _nonEmpty(meeting?['id']) ?? _nonEmpty(json['meetingId']),
      meetingCode: _nonEmpty(meeting?['code']) ?? _nonEmpty(json['meetingCode']),
      meetingTitle: _nonEmpty(meeting?['title']) ?? _nonEmpty(json['meetingTitle']),
    );
  }
}

/// Khối `connect` của trạng thái cuộc gọi khách ↔ nhân viên (hợp đồng `connect-goi-hop-dong.md` mục 2).
class CallConnectInfo {
  const CallConnectInfo({
    required this.conversationId,
    required this.customerId,
    this.customerName = '',
    this.staffName = '',
    this.callerType = 'staff',
    this.tenantCode = '',
    this.businessName = '',
  });

  final String conversationId;
  final String customerId;
  final String customerName;

  /// Nhân viên đang/đã ở trong cuộc (người gọi, hoặc người nhận cuộc khách gọi); rỗng khi chưa ai nhận.
  final String staffName;

  /// `staff` (nhân viên gọi khách) hoặc `customer` (khách gọi).
  final String callerType;
  final String tenantCode;
  final String businessName;

  bool get customerCalled => callerType == 'customer';

  static CallConnectInfo? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final conv = _nonEmpty(raw['conversationId']);
    final customer = _nonEmpty(raw['customerId']);
    if (conv == null || customer == null) return null;
    return CallConnectInfo(
      conversationId: conv,
      customerId: customer,
      customerName: _nonEmpty(raw['customerName']) ?? '',
      staffName: _nonEmpty(raw['staffName']) ?? '',
      callerType: raw['callerType']?.toString() == 'customer' ? 'customer' : 'staff',
      tenantCode: (_nonEmpty(raw['tenantCode']) ?? '').toLowerCase(),
      businessName: _nonEmpty(raw['businessName']) ?? '',
    );
  }
}

String? _nonEmpty(Object? v) {
  final s = v?.toString().trim() ?? '';
  return s.isEmpty ? null : s;
}

/// Cuộc gọi đến (`call.incoming`). `ringOn` (`desktop` | `all`) web dùng để chỉ đổ chuông ở trợ lý máy tính; điện thoại
/// không phải "web" nên LUÔN đổ chuông, trường này chỉ được đọc để ghi lại.
class CallIncoming {
  const CallIncoming({required this.call, required this.ringTimeout, this.ringOn = 'all'});

  final CallState call;
  final Duration ringTimeout;
  final String ringOn;

  static CallIncoming? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final call = CallState.tryParse(raw['call']);
    if (call == null) return null;
    final ms = (raw['ringTimeoutMs'] as num?)?.toInt() ?? kCallRingTimeout.inMilliseconds;
    return CallIncoming(
      call: call,
      ringTimeout: Duration(milliseconds: ms.clamp(0, kCallRingTimeout.inMilliseconds * 2)),
      ringOn: raw['ringOn'] == 'desktop' ? 'desktop' : 'all',
    );
  }
}

/// Kết quả của một thao tác gọi (ack của socket). Lỗi: `invalid`, `forbidden`, `not_found`, `busy`, `too_many`,
/// `not_supported`, `rate_limited`, `ended`, `unavailable`.
class CallAck {
  const CallAck.ok(CallState this.call)
      : ok = true,
        error = null,
        message = '';
  const CallAck.fail(String this.error, this.message)
      : ok = false,
        call = null;

  final bool ok;
  final CallState? call;
  final String? error;
  final String message;

  static const CallAck offline = CallAck.fail('unavailable', 'Chưa kết nối máy chủ, vui lòng kiểm tra mạng rồi thử lại.');

  /// Đọc ack thô của socket; không đúng dạng thì coi như chưa kết nối (giống `call-api.ts`).
  static CallAck parse(Object? raw) {
    final value = raw is List && raw.isNotEmpty ? raw.first : raw;
    if (value is! Map || !value.containsKey('ok')) return offline;
    if (value['ok'] == true) {
      final call = CallState.tryParse(value['call']);
      return call == null ? offline : CallAck.ok(call);
    }
    return CallAck.fail(
      value['error']?.toString() ?? 'unavailable',
      value['message']?.toString().trim().isNotEmpty == true
          ? value['message'].toString()
          : 'Chưa xử lý được cuộc gọi, vui lòng thử lại.',
    );
  }
}

/// `GET /api/realtime/v1/calls/config`.
class CallConfig {
  const CallConfig({required this.enabled, required this.maxParticipants});

  final bool enabled;
  final int maxParticipants;

  factory CallConfig.fromJson(Map<String, dynamic> json) => CallConfig(
        enabled: json['enabled'] == true,
        maxParticipants: (json['maxParticipants'] as num?)?.toInt() ?? kCallDefaultMaxParticipants,
      );
}

/// `POST /api/realtime/v1/calls/:callId/token`.
class CallTokenResponse {
  const CallTokenResponse({required this.url, required this.token, required this.identity, required this.isHost});

  final String url;
  final String token;
  final String identity;
  final bool isHost;

  factory CallTokenResponse.fromJson(Map<String, dynamic> json) => CallTokenResponse(
        url: json['url']?.toString() ?? '',
        token: json['token']?.toString() ?? '',
        identity: json['identity']?.toString() ?? '',
        isHost: json['isHost'] == true,
      );
}

/// Mô tả tệp gắn vào tin chat cuộc gọi (nội dung đi riêng qua byte stream, chỉ nằm trong bộ nhớ).
class CallChatFile {
  const CallChatFile({required this.id, required this.name, required this.size, required this.type});

  final String id;
  final String name;
  final int size;
  final String type;
}

/// Tin chat trong cuộc gọi. Không lưu ở đâu: hết cuộc gọi là xoá.
class CallChatMessage {
  const CallChatMessage({required this.id, required this.from, required this.text, required this.at, this.file});

  final String id;
  final String from;

  /// Tin có tệp thì để trống.
  final String text;
  final String at;
  final CallChatFile? file;

  /// JSON gửi trên kênh `ep.call.chat` (chỉ tin chữ; tệp không bao giờ đi qua kênh này).
  Map<String, dynamic> toWire() => {'id': id, 'from': from, 'text': text, 'at': at};

  /// Đọc tin chữ nhận từ kênh dữ liệu; [sender] là danh tính LiveKit (không tin trường `from` tự khai).
  static CallChatMessage? fromWire(Object? raw, {String? sender}) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final from = raw['from'];
    final text = raw['text'];
    if (id is! String || from is! String || text is! String) return null;
    final at = raw['at'];
    return CallChatMessage(
      id: id,
      from: (sender != null && sender.isNotEmpty) ? sender : from,
      text: text.length > 2000 ? text.substring(0, 2000) : text,
      at: at is String ? at : DateTime.now().toUtc().toIso8601String(),
    );
  }
}

/// Định dạng thời lượng như web (`formatDuration`): `mm:ss` hoặc `h:mm:ss`.
String formatCallDuration(Duration d) {
  final total = d.isNegative ? 0 : d.inSeconds;
  final minutes = total ~/ 60;
  final seconds = total % 60;
  final hours = minutes ~/ 60;
  String pad(int v) => v.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:${pad(minutes % 60)}:${pad(seconds)}' : '${pad(minutes)}:${pad(seconds)}';
}
