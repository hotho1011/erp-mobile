import 'package:flutter/foundation.dart';

import '../../../core/config/app_environment.dart';

/// Liên kết của kênh khách: link mời (`.../<mã-dn>/moi/<mã>`), mở hội thoại (`.../<mã-dn>/chat/<id>`) hoặc chỉ mã doanh nghiệp.
///
/// Nhận dạng:
/// - `https://<connectHost>/<mã-dn>/moi/<mã>` (host lấy từ `AppEnvironment.connectBaseUrl`, mặc định connect.svndts.com)
/// - `savinaerp://connect/<mã-dn>/moi/<mã>` và `savinaerp://connect/<mã-dn>/chat/<id>` (không phụ thuộc tên miền)
class ConnectLink {
  const ConnectLink({required this.tenantCode, this.inviteCode, this.conversationId, this.deviceCode, this.isShared = false, this.isGroupLink = false});

  final String tenantCode;
  final String? inviteCode;
  final String? conversationId;

  /// Mã đăng nhập thiết bị mới bằng QR (`/d/<mã>`): thiết bị đã đăng nhập quét để duyệt.
  final String? deviceCode;

  bool get isInvite => (inviteCode ?? '').isNotEmpty;

  /// Link chung của doanh nghiệp (không gắn cá nhân).
  final bool isShared;
  final bool isGroupLink;
  bool get isDeviceLogin => (deviceCode ?? '').isNotEmpty;

  static const String customScheme = 'savinaerp';
  static const String customHost = 'connect';

  /// Tên đường dẫn: `moi` = mời, `chat` = hội thoại.
  static const String inviteSegment = 'moi';
  static const String chatSegment = 'chat';

  /// Link/QR CHUNG của doanh nghiệp: `/<mã-dn>/chung/<mã>` (mỗi người quét tạo hội thoại mới vào hộp thư chung).
  static const String sharedSegment = 'chung';

  /// Link vào NHÓM: `/<mã-dn>/nhom/<mã>` (dùng như lời mời, đi qua `guest/start`).
  static const String groupSegment = 'nhom';

  /// `https://<connectHost>/ghep/<mã>`: QR đăng nhập thiết bị mới (khớp web của backend).
  static const String deviceSegment = 'ghep';

  static final RegExp _tenantPattern = RegExp(r'^[a-z0-9][a-z0-9_-]{0,62}$');

  static ConnectLink? tryParse(String raw, {String? connectHost}) {
    final text = raw.trim();
    if (text.isEmpty || text.startsWith('/')) return null;
    final uri = Uri.tryParse(text);
    if (uri == null) return null;
    final scheme = uri.scheme.toLowerCase();
    List<String> segments;
    if (scheme == 'https' || scheme == 'http') {
      final host = (connectHost ?? AppEnvironment.connectHost).toLowerCase();
      if (host.isEmpty || uri.host.toLowerCase() != host) return null;
      segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    } else if (scheme == customScheme && uri.host.toLowerCase() == customHost) {
      segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    } else {
      return null;
    }
    if (segments.isEmpty) return null;
    if (segments.first == deviceSegment) {
      return segments.length == 2 && segments[1].isNotEmpty ? ConnectLink(tenantCode: '', deviceCode: segments[1]) : null;
    }
    final tenant = segments.first.toLowerCase();
    if (!_tenantPattern.hasMatch(tenant)) return null;
    String? invite;
    String? conversation;
    final shared = segments.length >= 3 && segments[1] == sharedSegment;
    final groupLink = segments.length >= 3 && segments[1] == groupSegment;
    if (segments.length >= 3 && (segments[1] == inviteSegment || segments[1] == sharedSegment || segments[1] == groupSegment)) {
      invite = segments[2];
    } else if (segments.length >= 3 && segments[1] == chatSegment) {
      conversation = segments[2];
    } else if (segments.length != 1) {
      return null;
    }
    return ConnectLink(tenantCode: tenant, inviteCode: invite, conversationId: conversation, isShared: shared, isGroupLink: groupLink);
  }

  /// Đường dẫn KHÔNG kèm tên miền mà hệ điều hành giao khi mở app bằng App Links / Universal Links lúc app còn tắt (Flutter chỉ đưa
  /// `path?query`): chỉ nhận đúng dạng link mời `/<mã-dn>/moi|chung|nhom/<mã>` và QR thiết bị `/ghep/<mã>` (web ERP không có đường
  /// dẫn nào trùng dạng này). Link hội thoại / mã doanh nghiệp trơn không nhận để khỏi lẫn với đường dẫn ERP.
  static ConnectLink? tryParsePath(String raw) {
    final text = raw.trim();
    if (!text.startsWith('/') || text.startsWith('//')) return null;
    final path = text.split(RegExp(r'[?#]')).first;
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    final isDevice = segments.length == 2 && segments.first == deviceSegment;
    final isInvite = segments.length == 3 && (segments[1] == inviteSegment || segments[1] == sharedSegment || segments[1] == groupSegment);
    if (!isDevice && !isInvite) return null;
    return tryParse('$customScheme://$customHost/${segments.join('/')}');
  }

  /// Link trong dữ liệu push của kênh khách: `type` bắt đầu bằng `connect.`.
  static ConnectLink? fromPushData(Map<String, dynamic> data) {
    final type = (data['type'] ?? data['eventType'] ?? '').toString();
    // `connect.call.*` là chuông cuộc gọi (phân hệ call xử lý), không phải thông báo tin.
    if (!type.startsWith('connect.') || type.startsWith(staffInboxPrefix) || type.startsWith('connect.call.')) return null;
    final conv = (data['conversationId'] ?? data['conversation_id'])?.toString().trim();
    final tenant = (data['tenantCode'] ?? data['tenant_code'] ?? '').toString().trim().toLowerCase();
    return ConnectLink(tenantCode: tenant, conversationId: (conv == null || conv.isEmpty) ? null : conv);
  }

  /// Push gửi cho NHÂN VIÊN về hội thoại khách (`connect.inbox.*`).
  static const String staffInboxPrefix = 'connect.inbox.';

  static String? staffInboxConversationId(Map<String, dynamic> data) {
    final type = (data['type'] ?? data['eventType'] ?? '').toString();
    if (!type.startsWith(staffInboxPrefix)) return null;
    final conv = (data['conversationId'] ?? data['conversation_id'])?.toString().trim();
    return (conv == null || conv.isEmpty) ? null : conv;
  }

  /// Link mời mà app tự dựng (thử nghiệm, hiển thị).
  String toWebLink() {
    final base = AppEnvironment.connectBaseUrl;
    if (isDeviceLogin) return '$base/$deviceSegment/$deviceCode';
    if (isInvite) return '$base/$tenantCode/${isGroupLink ? groupSegment : isShared ? sharedSegment : inviteSegment}/$inviteCode';
    if (conversationId != null) return '$base/$tenantCode/$chatSegment/$conversationId';
    return '$base/$tenantCode';
  }
}

/// Hộp thư giữ link khách đến khi màn phù hợp sẵn sàng (màn chọn lối đăng nhập nhận link mời; vỏ khách nhận link mở hội thoại).
class ConnectLinkInbox {
  ConnectLinkInbox._();

  static final ValueNotifier<ConnectLink?> pending = ValueNotifier<ConnectLink?>(null);

  static ConnectLink? take() {
    final link = pending.value;
    pending.value = null;
    return link;
  }
}
