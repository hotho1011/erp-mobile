import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:power_quality_analysis/core/i18n/app_i18n.dart';
import 'package:power_quality_analysis/features/hrm/decisions/presentation/widgets/dialog_parts/decision_salary_form.dart';

Widget _form({bool alwaysChanged = false, double? current, required TextEditingController pct, required TextEditingController delta, required TextEditingController base}) {
  return MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: SizedBox(
          width: 360,
          child: DecisionSalaryForm(
            salaryChanged: true,
            alwaysChanged: alwaysChanged,
            onSalaryChangedToggle: (_) {},
            currentSalary: current,
            pctCtrl: pct,
            deltaCtrl: delta,
            onPctChanged: () {},
            onDeltaChanged: () {},
            baseSalaryCtrl: base,
            onBaseSalaryChanged: () {},
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppI18n.instance.init();
  });

  testWidgets('có mức hiện tại: hiện mức hiện tại và ô tăng %, tăng thêm; không còn ô ngạch bậc', (tester) async {
    final pct = TextEditingController();
    final delta = TextEditingController();
    final base = TextEditingController();
    await tester.pumpWidget(_form(current: 10000000, pct: pct, delta: delta, base: base));
    expect(find.byKey(const Key('decision_salary_current')), findsOneWidget);
    expect(find.textContaining('10.000.000'), findsOneWidget);
    expect(find.byKey(const Key('decision_salary_pct')), findsOneWidget);
    expect(find.byKey(const Key('decision_salary_delta')), findsOneWidget);
    expect(find.textContaining('Mức hiện tại'), findsOneWidget);
    expect(find.textContaining('Ngạch'), findsNothing);
    expect(find.textContaining('Bậc lương'), findsNothing);
    expect(find.textContaining('Gross'), findsNothing);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('điều chỉnh lương: không có ô bật tắt đổi lương, vẫn có ô lương mới', (tester) async {
    final pct = TextEditingController();
    final delta = TextEditingController();
    final base = TextEditingController();
    await tester.pumpWidget(_form(alwaysChanged: true, current: 10000000, pct: pct, delta: delta, base: base));
    expect(find.byType(Checkbox), findsNothing);
    expect(find.byKey(const Key('decision_salary_pct')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('chưa có mức hiện tại: ẩn ô tăng %, vẫn nhập được lương mới', (tester) async {
    final pct = TextEditingController();
    final delta = TextEditingController();
    final base = TextEditingController();
    await tester.pumpWidget(_form(current: null, pct: pct, delta: delta, base: base));
    expect(find.byKey(const Key('decision_salary_current')), findsNothing);
    expect(find.byKey(const Key('decision_salary_pct')), findsNothing);
    expect(find.byType(TextFormField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
