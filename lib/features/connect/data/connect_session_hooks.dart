import 'package:flutter/foundation.dart';

import '../domain/connect_models.dart';
import '../call/connect_call_log.dart';
import 'connect_push_registrar.dart';
import 'connect_services.dart';

/// Việc phải làm khi phiên KHÁCH kết thúc (gọi từ AuthProvider): gỡ thiết bị nhận push của kênh khách và huỷ mọi thẻ
/// phía máy chủ. Lỗi mạng bị bỏ qua: đăng xuất phía máy luôn thành công.
class ConnectSessionHooks {
  ConnectSessionHooks._();

  static Future<void> onCustomerLogout(List<CustomerSession> wallet, CustomerIdentity? identity) async {
    final services = ConnectServices.instance..ensureReady();
    try {
      await ConnectPushRegistrar.instance.unregister();
    } catch (e) {
      debugPrint('[Connect] unregister push failed: $e');
    }
    await ConnectCallLog.instance.clear();
    for (final session in wallet) {
      try {
        await services.auth.leaveWorkspace(session);
      } catch (e) {
        debugPrint('[Connect] server logout failed: $e');
      }
    }
  }
}
