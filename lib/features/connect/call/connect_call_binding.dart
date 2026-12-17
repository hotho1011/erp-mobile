import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as sio;

import '../../../core/config/app_environment.dart';
import '../../auth/presentation/providers/auth_provider.dart';
import '../../call/domain/call_api.dart';
import '../../call/domain/call_binding.dart';
import '../../call/domain/call_models.dart';
import '../data/connect_services.dart';
import '../domain/connect_models.dart';
import 'connect_call_api.dart';
import 'connect_call_log.dart';

/// Socket kênh khách của MỘT doanh nghiệp cho cuộc gọi: chỉ NGHE `call.incoming` / `call.state` (mọi thao tác đi REST, hợp đồng mục 3).
abstract class ConnectCallSocket {
  void on(String event, void Function(Map<String, dynamic> data) handler);
  void onConnect(VoidCallback handler);
  void onDisconnect(VoidCallback handler);
  void connect();
  void reconnect();
  void dispose();
}

class _IoCallSocket implements ConnectCallSocket {
  _IoCallSocket(String token)
    : _s = sio.io(
        AppEnvironment.connectBaseUrl,
        sio.OptionBuilder().setPath('/realtime/socket.io').setTransports(['websocket']).setAuth({'token': token}).disableAutoConnect().enableReconnection().build(),
      );

  final sio.Socket _s;

  @override
  void on(String event, void Function(Map<String, dynamic> data) handler) => _s.on(event, (payload) {
    // Bao thư realtime `{ data: ... }` (có thể nằm trong mảng ack).
    final env = payload is List ? (payload.isEmpty ? null : payload.first) : payload;
    final data = env is Map ? env['data'] : null;
    if (data is Map) handler(Map<String, dynamic>.from(data));
  });

  @override
  void onConnect(VoidCallback handler) => _s.onConnect((_) => handler());

  @override
  void onDisconnect(VoidCallback handler) => _s.onDisconnect((_) => handler());

  @override
  void connect() => _s.connect();

  @override
  void reconnect() {
    if (_s.connected) return;
    _s.connect();
  }

  @override
  void dispose() => _s.dispose();
}

/// Phiên cuộc gọi của KHÁCH cho doanh nghiệp đang mở trong ví (gắn vào `CallService`). Nghe socket của MỌI doanh nghiệp trong ví:
/// cuộc gọi đến của doanh nghiệp khác thì chuyển doanh nghiệp đang mở (phiên này bị thay, phiên mới tự nhặt chuông qua `calls/ringing`).
class ConnectCallBinding extends CallBinding {
  ConnectCallBinding({
    required this.session,
    required List<CustomerSession> wallet,
    required this.connectApi,
    required this.switchTenant,
    ConnectCallSocket Function(String token)? socketFactory,
  }) : _wallet = wallet,
       _socketFactory = socketFactory ?? _IoCallSocket.new;

  final CustomerSession session;
  final List<CustomerSession> _wallet;
  final ConnectCustomerCallApi connectApi;
  final Future<void> Function(String tenantCode) switchTenant;
  final ConnectCallSocket Function(String token) _socketFactory;

  final ValueNotifier<bool> _connected = ValueNotifier<bool>(false);
  final Map<String, ConnectCallSocket> _sockets = {};
  final Map<String, List<void Function(Map<String, dynamic>)>> _handlers = {};
  final List<VoidCallback> _reconnected = [];
  bool _disposed = false;

  /// Dựng phiên cho doanh nghiệp đang mở của [AuthProvider]; null khi không phải phiên khách / chế độ giả lập / kênh khách tắt.
  static ConnectCallBinding? forActive() {
    final auth = AuthProvider.instance;
    final s = auth?.customerSession;
    if (auth == null || s == null || !AppEnvironment.connectEnabled || AppEnvironment.connectUseMock) return null;
    final services = ConnectServices.instance..ensureReady();
    return ConnectCallBinding(
      session: s,
      wallet: auth.customerWallet,
      connectApi: ConnectCustomerCallApi(
        tenantCode: s.tenantCode,
        send: connectCallSender(services.customerClientFor),
        tenants: () => [for (final w in AuthProvider.instance?.customerWallet ?? const <CustomerSession>[]) w.tenantCode],
      ),
      switchTenant: (code) async => AuthProvider.instance?.setActiveWorkspace(code),
    );
  }

  @override
  String get key => '${session.tenantCode}|${session.accountId}|${(_wallet.map((w) => w.tenantCode).toList()..sort()).join(',')}';

  @override
  String get me => session.accountId;

  @override
  bool get isCustomer => true;

  @override
  CallApi get api => connectApi;

  @override
  ValueListenable<bool> get connection => _connected;

  void _ensureSockets() {
    if (_sockets.isNotEmpty || _disposed) return;
    for (final w in _wallet) {
      if (w.accessToken.isEmpty) continue;
      final socket = _socketFactory(w.accessToken);
      final mine = w.tenantCode == session.tenantCode;
      for (final ev in const [kCallIncomingEvent, kCallStateEvent]) {
        socket.on(ev, (data) => _dispatch(w.tenantCode, ev, data));
      }
      if (mine) {
        var first = true;
        socket.onConnect(() {
          _connected.value = true;
          if (first) {
            first = false;
            return;
          }
          for (final cb in List<VoidCallback>.of(_reconnected)) {
            cb();
          }
        });
        socket.onDisconnect(() => _connected.value = false);
      }
      socket.connect();
      _sockets[w.tenantCode] = socket;
    }
  }

  void _dispatch(String tenant, String event, Map<String, dynamic> data) {
    if (_disposed) return;
    if (tenant != session.tenantCode) {
      // Doanh nghiệp khác gọi tới: chuyển sang doanh nghiệp đó (phiên mới nhặt chuông). Trạng thái của doanh nghiệp khác thì bỏ.
      if (event == kCallIncomingEvent) {
        final incoming = CallIncoming.tryParse(data);
        if (incoming != null) ConnectCustomerCallApi.callTenants[incoming.call.callId] = tenant;
        unawaited(switchTenant(tenant));
      }
      return;
    }
    final call = event == kCallIncomingEvent ? CallState.tryParse(data['call']) : CallState.tryParse(data);
    if (call != null) ConnectCustomerCallApi.callTenants[call.callId] = tenant;
    // Nhật ký tab "Cuộc gọi" (trên máy): ghi khi cuộc gọi kết thúc.
    final logged = call == null ? null : ConnectCallLogEntry.fromEnded(call, tenantCode: tenant);
    if (logged != null) unawaited(ConnectCallLog.instance.add(logged));
    for (final h in List.of(_handlers[event] ?? const <void Function(Map<String, dynamic>)>[])) {
      try {
        h(data);
      } catch (e) {
        debugPrint('[ConnectCall] handler $event failed: $e');
      }
    }
  }

  @override
  VoidCallback listen(String event, void Function(Map<String, dynamic> data) onData, {VoidCallback? onReconnected}) {
    _ensureSockets();
    final list = _handlers.putIfAbsent(event, () => []);
    list.add(onData);
    if (onReconnected != null) _reconnected.add(onReconnected);
    return () {
      list.remove(onData);
      if (onReconnected != null) _reconnected.remove(onReconnected);
    };
  }

  @override
  void reconnectNow() {
    for (final s in _sockets.values) {
      s.reconnect();
    }
  }

  @override
  VoidCallback holdInBackground() => () {};

  @override
  Future<bool> redirectIfForeign({String? callId, String? tenantCode}) async {
    final inWallet = {for (final w in _wallet) w.tenantCode};
    String? target;
    final code = (tenantCode ?? '').toLowerCase();
    if (code.isNotEmpty) {
      target = code;
    } else if (callId != null && callId.isNotEmpty) {
      target = ConnectCustomerCallApi.tenantOf(callId);
      if (target == null) {
        // Chưa biết cuộc gọi thuộc đâu (bấm Nghe trên CallKit): doanh nghiệp đang mở trước, rồi các doanh nghiệp khác.
        for (final t in [session.tenantCode, ...inWallet.where((t) => t != session.tenantCode)]) {
          final items = await connectApi.ringingOf(t);
          if (items.any((i) => i.call.callId == callId)) {
            target = t;
            break;
          }
        }
      }
    }
    if (target == null || target == session.tenantCode || !inWallet.contains(target)) return false;
    await switchTenant(target);
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    for (final s in _sockets.values) {
      s.dispose();
    }
    _sockets.clear();
    _handlers.clear();
    _reconnected.clear();
  }
}
