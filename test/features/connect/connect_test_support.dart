import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/core/i18n/app_i18n.dart';
import 'package:power_quality_analysis/core/storage/secure_key_value_store.dart';
import 'package:power_quality_analysis/core/storage/session_vault.dart';
import 'package:power_quality_analysis/features/auth/presentation/providers/auth_provider.dart';
import 'package:power_quality_analysis/features/chat/presentation/providers/chat_provider.dart';
import 'package:power_quality_analysis/features/connect/data/connect_services.dart';
import 'package:power_quality_analysis/features/connect/data/mock/mock_connect_backend.dart';
import 'package:power_quality_analysis/features/call/domain/call_api.dart';
import 'package:power_quality_analysis/features/call/domain/call_controller.dart';
import 'package:power_quality_analysis/features/call/domain/call_models.dart';
import 'package:power_quality_analysis/features/call/presentation/call_service.dart';
import 'package:power_quality_analysis/features/connect/call/connect_call_log.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_models.dart';
import 'package:power_quality_analysis/features/connect/presentation/auth/connect_qr_scanner.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_case_banner.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// AuthProvider cho test: không đọc kho lưu, quyền/loại phiên chỉnh được.
class TestAuth extends AuthProvider {
  TestAuth({this.staff = false, this.grants = const {}, this.uid = 'staff-1'});

  final bool staff;
  final Set<String> grants;
  final String uid;

  @override
  Future<void> init() async {}

  @override
  bool get isLoggedIn => staff;

  @override
  String? get userId => staff ? uid : null;

  @override
  bool hasTenantAction(String action) => grants.contains(action);

  @override
  bool get canManageTenant => false;
}

class FakeChatProvider extends ChatProvider {
  int loadPeopleCalls = 0;
  int loadAliasesCalls = 0;

  @override
  void init() {}

  @override
  Future<void> loadPeople({bool force = false}) async => loadPeopleCalls++;

  @override
  Future<void> loadAliases() async => loadAliasesCalls++;

  @override
  Future<void> loadPresence({bool silent = false}) async {}

  @override
  Future<void> loadConversations({bool silent = false}) async {}
}

/// Ghi lại MỌI lần mở kết nối HTTP của app (thay `HttpOverrides.global`), để chứng minh "không gọi API ERP".
class RecordingHttpOverrides extends HttpOverrides {
  final List<String> requests = [];

  @override
  HttpClient createHttpClient(SecurityContext? context) => _RecordingClient(requests);
}

class _RecordingClient implements HttpClient {
  _RecordingClient(this.log);
  final List<String> log;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final name = invocation.memberName.toString();
    if (name.contains('open') || name.contains('get') || name.contains('post') || name.contains('put') ||
        name.contains('delete') || name.contains('patch') || name.contains('head')) {
      log.add('$name ${invocation.positionalArguments.join(' ')}');
      return Future<HttpClientRequest>.error(const SocketException('blocked by test'));
    }
    return null;
  }
}

const CustomerSession kTestSession = CustomerSession(
  accountId: 'cust-1',
  displayName: 'Phạm Quốc Khách',
  tenantCode: 'demo',
  tenantName: 'Công ty Demo',
  accessToken: 'tok',
);

const CustomerSession kTestSessionAbc = CustomerSession(
  accountId: 'cust-abc-1',
  displayName: 'Phạm Quốc Khách',
  tenantCode: 'abc',
  tenantName: 'ABC Logistics',
  accessToken: 'tok-abc',
);

/// Hàm nhận mã của ô camera giả đang hiện (gọi để giả lập quét QR).
ValueChanged<String>? fakeCameraScan;

/// Gọi ở đầu `main()`: nạp bản dịch MỘT lần (rootBundle cần chạy ngoài FakeAsync của testWidgets).
void connectTestSetUpAll() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await AppI18n.instance.init();
  });
}

/// Chuẩn bị môi trường test kênh khách: kho an toàn trong bộ nhớ, prefs rỗng, bản dịch tiếng Việt, mock backend mới.
Future<MockConnectBackend> setUpConnectEnv({Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  SessionVault.resetForTest(InMemorySecureKeyValueStore());
  final backend = MockConnectBackend();
  ConnectServices.instance.useMock(backend);
  // Camera thật cần plugin native: test dùng ô giả; [fakeCameraScan] giả lập quét được mã.
  ConnectScanners.cameraBuilder = (context, {required onCode, required active}) {
    fakeCameraScan = onCode;
    return const ColoredBox(key: Key('fakeCamera'), color: Colors.black);
  };
  ConnectCaseBanner.actionsUnsupported = false;
  ConnectCallLog.instance.resetForTest();
  return backend;
}

Widget wrapApp({required AuthProvider auth, required Widget home, FakeChatProvider? chat}) {
  return MultiProvider(
    key: UniqueKey(),
    providers: [
      ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ChangeNotifierProvider<ChatProvider>.value(value: chat ?? FakeChatProvider()),
      ChangeNotifierProvider<AppI18n>.value(value: AppI18n.instance),
    ],
    child: MaterialApp(home: home),
  );
}

Future<void> setScreen(WidgetTester tester, {required double width, double height = 800, double keyboard = 0}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = Size(width, height);
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.view.resetViewInsets();
  });
}

/// Đợi các future/timer ngắn của mock (không dùng pumpAndSettle vì có timer lặp).
Future<void> settle(WidgetTester tester, {int frames = 6}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

class _NoCallApi implements CallApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Gắn một bộ điều khiển cuộc gọi giả vào `CallService` (không socket/push): [enabled] = máy chủ `calls/config.enabled`.
/// Tự gỡ khi test xong.
CallController attachFakeCalls({required String me, bool customer = true, bool enabled = true}) {
  final c = CallController(me: me, api: _NoCallApi(), createRoom: (_) => throw UnimplementedError());
  c.setConfig(CallConfig(enabled: enabled, maxParticipants: 2));
  CallService.instance.debugUseController(c, customer: customer);
  addTearDown(() {
    CallService.instance.debugUseController(null);
    c.dispose();
  });
  return c;
}
