import 'package:flutter/foundation.dart';

import 'call_api.dart';

/// Phiên mà `CallService` gắn vào: NHÂN VIÊN (socket + REST ERP, như trước) hoặc KHÁCH (SVN Connect: thẻ doanh nghiệp,
/// `/api/connect/v1/calls`, socket kênh khách). Phần chuông, CallKit, thông báo toàn màn hình, màn cuộc gọi, LiveKit dùng chung.
abstract class CallBinding {
  /// Khoá phiên: đổi khoá thì `CallService` dựng lại bộ điều khiển.
  String get key;

  /// Mã người dùng của mình trong cuộc gọi (nhân viên: userId; khách: mã người tham gia trong doanh nghiệp).
  String get me;

  bool get isCustomer;

  CallApi get api;

  /// Nghe một sự kiện realtime (dữ liệu đã bóc bao thư). Trả hàm huỷ.
  VoidCallback listen(String event, void Function(Map<String, dynamic> data) onData, {VoidCallback? onReconnected});

  /// Socket đang nối.
  ValueListenable<bool> get connection;

  void reconnectNow();

  /// Giữ socket khi app ở nền (đang gọi). Trả hàm nhả.
  VoidCallback holdInBackground();

  /// Tên hiển thị dự phòng cho [userId] (khách không có danh bạ nhân viên); null = không biết.
  String? nameOf(String userId) => null;

  /// Khách có nhiều doanh nghiệp: cuộc gọi [callId] / gói push của [tenantCode] thuộc doanh nghiệp KHÁC doanh nghiệp đang gắn thì
  /// chuyển sang doanh nghiệp đó (phiên được dựng lại) và trả `true` (người gọi giữ việc lại, làm sau khi phiên mới sẵn sàng).
  Future<bool> redirectIfForeign({String? callId, String? tenantCode}) async => false;

  void dispose() {}
}
