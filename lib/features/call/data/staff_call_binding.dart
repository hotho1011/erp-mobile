import 'package:flutter/foundation.dart';

import '../../../core/realtime/realtime_service.dart';
import '../domain/call_api.dart';
import '../domain/call_binding.dart';
import 'call_api_client.dart';

/// Phiên NHÂN VIÊN: socket realtime dùng chung + REST `/api/realtime/v1/calls` bằng cookie ERP (đúng như trước khi tách binding).
class StaffCallBinding extends CallBinding {
  StaffCallBinding(this.me, this.key);

  @override
  final String me;

  @override
  final String key;

  @override
  bool get isCustomer => false;

  @override
  late final CallApi api = CallApiClient();

  @override
  VoidCallback listen(String event, void Function(Map<String, dynamic> data) onData, {VoidCallback? onReconnected}) =>
      RealtimeService.instance.listen(event, onData, onReconnected: onReconnected);

  @override
  ValueListenable<bool> get connection => RealtimeService.instance.connection;

  @override
  void reconnectNow() => RealtimeService.instance.reconnectNow();

  @override
  VoidCallback holdInBackground() => RealtimeService.instance.holdInBackground();
}
