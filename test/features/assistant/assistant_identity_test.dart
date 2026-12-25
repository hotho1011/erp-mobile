import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/features/assistant/data/services/assistant_identity.dart';
import 'package:power_quality_analysis/features/assistant/presentation/widgets/assistant_identity_builder.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dio trả sẵn [body] cho mọi GET (không ra mạng).
Dio _fakeDio(Object? body, {int status = 200}) {
  final dio = Dio(BaseOptions(baseUrl: 'https://erp.test'));
  dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
    handler.resolve(Response(requestOptions: options, statusCode: status, data: body));
  }));
  return dio;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AssistantIdentity.instance.resetForTest();
    AssistantIdentity.dioFactory = () => _fakeDio({'name': 'ERP AI'});
  });

  test('mặc định ERP AI, chưa có ảnh', () {
    expect(AssistantIdentity.instance.name, 'ERP AI');
    expect(AssistantIdentity.instance.avatarUrl, isNull);
  });

  test('lấy tên + ảnh của công ty từ API (cùng API với web)', () async {
    await AssistantIdentity.instance.ensure(
      dio: _fakeDio({'name': 'Posotec AI', 'avatarUrl': '/api/platform/v1/assistant-identity/avatar?v=3'}),
    );
    expect(AssistantIdentity.instance.name, 'Posotec AI');
    expect(AssistantIdentity.instance.avatarUrl, endsWith('/api/platform/v1/assistant-identity/avatar?v=3'));
  });

  test('tên sai / quá 30 ký tự thì về ERP AI; ảnh lạ bị bỏ', () {
    AssistantIdentity.instance.apply({'name': 'x' * 31, 'avatarUrl': 'https://evil.example/a.png'});
    expect(AssistantIdentity.instance.name, 'ERP AI');
    expect(AssistantIdentity.instance.avatarUrl, isNull);
    AssistantIdentity.instance.apply({'name': 'ệ' * 30});
    expect(AssistantIdentity.instance.name, 'ệ' * 30);
  });

  test('máy chủ lỗi thì giữ giá trị đang có', () async {
    AssistantIdentity.instance.apply({'name': 'Savi'});
    await AssistantIdentity.instance.ensure(force: true, dio: _fakeDio({'message': 'x'}, status: 401));
    expect(AssistantIdentity.instance.name, 'Savi');
  });

  testWidgets('AssistantIdentityBuilder: hiện ERP AI rồi vẽ lại theo tên của công ty', (tester) async {
    AssistantIdentity.dioFactory = () => _fakeDio({'name': 'Trợ lý Posotec'});
    await tester.pumpWidget(MaterialApp(
      home: AssistantIdentityBuilder(builder: (context, a) => Text(a.name, textDirection: TextDirection.ltr)),
    ));
    expect(find.text('ERP AI'), findsOneWidget);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Trợ lý Posotec'), findsOneWidget);
  });
}
