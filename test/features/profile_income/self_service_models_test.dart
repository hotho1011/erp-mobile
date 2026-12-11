// Nhân viên tự xem Quá trình công tác, Mức lương: parse chịu lỗi (máy chủ cũ / mới), nhãn trạng thái,
// ẩn tab "Mức lương" theo quyền. Phiếu lương: test/core/payslip_view_test.dart.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/features/profile_income/data/models/self_service_models.dart';

void main() {
  group('CareerEventView', () {
    test('máy chủ cũ (không có trường mới): không nhãn, quyết định không có ngày kết thúc', () {
      final ev = CareerEventView.fromJson({
        'id': 'd1',
        'source': 'DECISION',
        'kind': 'APPOINT',
        'title': 'Bổ nhiệm',
        'effectiveDate': '2025-01-01',
        'endDate': null,
        'positionName': 'Trưởng phòng',
        'unitName': 'Phòng Kế toán',
        'reference': 'QD-01',
        'note': null,
      });
      expect(ev.isDecision, isTrue);
      expect(ev.badges, isEmpty);
      expect(ev.issueDate, isNull);
      expect(ev.rangeEnd, isNull);
      expect(ev.pending, isFalse);
      expect(ev.expired, isFalse);
    });

    test('quyết định mới: ngày ban hành, hiệu lực đến, nhãn chờ hiệu lực / hết hiệu lực / đã áp dụng', () {
      final pending = CareerEventView.fromJson({
        'id': 'd2',
        'source': 'DECISION',
        'kind': 'TRANSFER',
        'title': 'Điều chuyển',
        'effectiveDate': '2027-01-01',
        'status': 'APPROVED',
        'issueDate': '2026-12-01',
        'effectiveTo': '2027-06-30',
        'pending': true,
        'expired': false,
      });
      expect(pending.badges, [CareerEventBadge.pending]);
      expect(pending.issueDate, '2026-12-01');
      expect(pending.rangeEnd, '2027-06-30');

      final expired = CareerEventView.fromJson({
        'id': 'd3',
        'source': 'DECISION',
        'effectiveDate': '2024-01-01',
        'status': 'APPLIED',
        'effectiveTo': '2024-12-31',
        'pending': false,
        'expired': true,
      });
      expect(expired.badges, [CareerEventBadge.expired]);

      final applied = CareerEventView.fromJson({
        'id': 'd4',
        'source': 'DECISION',
        'effectiveDate': '2025-03-01',
        'status': 'applied',
        'pending': false,
        'expired': false,
      });
      expect(applied.badges, [CareerEventBadge.applied]);

      final recorded = CareerEventView.fromJson({
        'id': 'd5',
        'source': 'DECISION',
        'effectiveDate': '2020-03-01',
        'status': 'RECORDED',
      });
      expect(recorded.badges, isEmpty);
    });

    test('mốc lương: số tiền (cả dạng chuỗi), loại lương, mốc tương lai là chờ hiệu lực', () {
      final ev = CareerEventView.fromJson({
        'id': 's1',
        'source': 'SALARY',
        'kind': 'SALARY',
        'title': 'Thay đổi lương',
        'effectiveDate': '2027-01-01',
        'endDate': null,
        'pending': true,
        'baseSalary': '15000000',
      });
      expect(ev.isSalary, isTrue);
      expect(ev.baseSalary, 15000000);
      expect(ev.badges, [CareerEventBadge.pending]);
      expect(ev.rangeEnd, isNull);
    });

    test('hợp đồng dựng từ danh sách hợp đồng (effectiveFrom, effectiveTo, contractCode)', () {
      final ev = CareerEventView.fromJson({
        'id': 'c1',
        'source': 'CONTRACT',
        'title': 'Hợp đồng thử việc',
        'contractCode': 'HD-01',
        'effectiveFrom': '2024-01-01',
        'endDate': null,
        'effectiveTo': '2024-03-01',
      });
      expect(ev.source, CareerEventSource.contract);
      expect(ev.reference, 'HD-01');
      expect(ev.effectiveDate, '2024-01-01');
      expect(ev.rangeEnd, '2024-03-01');
    });

    test('parseCareerEvents bỏ phần tử không phải object, nguồn lạ coi như hợp đồng', () {
      final list = parseCareerEvents([
        {'id': 'a', 'source': 'WHATEVER'},
        'rác',
        null,
        {'id': 'b', 'source': 'DECISION'},
      ]);
      expect(list.map((e) => e.id), ['a', 'b']);
      expect(list.first.source, CareerEventSource.contract);
    });
  });

  group('MySalary', () {
    final body = {
      'data': {
        'current': {
          'baseSalary': 12000000,
          'currency': 'VND',
          'effectiveFrom': '2026-01-01',
          'effectiveTo': null,
          'changeReason': 'Tăng lương định kỳ',
        },
        'upcoming': {
          'baseSalary': '15000000',
          'currency': 'VND',
          'effectiveFrom': '2027-01-01',
          'effectiveTo': null,
          'changeReason': null,
        },
        'history': [
          {'baseSalary': 15000000, 'effectiveFrom': '2027-01-01'},
          {'baseSalary': 12000000, 'effectiveFrom': '2026-01-01', 'effectiveTo': '2026-12-31'},
          'rác',
        ],
        'asOf': '2026-12-10',
      },
      'meta': {'requestId': 'x'},
    };

    test('đọc mức hiện hành, sắp tới, lịch sử', () {
      final s = MySalary.fromJson(body);
      expect(s.current?.baseSalary, 12000000);
      expect(s.current?.changeReason, 'Tăng lương định kỳ');
      expect(s.upcoming?.baseSalary, 15000000);
      expect(s.history, hasLength(2));
      expect(s.history.last.effectiveTo, '2026-12-31');
      expect(s.asOf, '2026-12-10');
      expect(s.isEmpty, isFalse);
    });

    test('thiếu trường thì để trống, không ném lỗi', () {
      final s = MySalary.fromJson({'data': {'current': null}});
      expect(s.current, isNull);
      expect(s.upcoming, isNull);
      expect(s.history, isEmpty);
      expect(s.isEmpty, isTrue);
    });

    test('MySalaryResult: 403/404 ẩn mục, 200 có dữ liệu, lỗi khác giữ thông báo', () {
      expect(MySalaryResult.fromResponse(403, {'message': 'x'}).denied, isTrue);
      expect(MySalaryResult.fromResponse(404, null).denied, isTrue);
      final ok = MySalaryResult.fromResponse(200, body);
      expect(ok.denied, isFalse);
      expect(ok.salary?.current?.baseSalary, 12000000);
      expect(ok.error, isNull);
      final failed = MySalaryResult.fromResponse(400, {'message': 'Lỗi'}, message: 'Lỗi');
      expect(failed.denied, isFalse);
      expect(failed.error, 'Lỗi');
      expect(MySalaryResult.fromResponse(null, null).error, '');
    });
  });

  group('Tab "Mức lương" theo quyền', () {
    test('ẩn khi không có hrm.self.salary, hiện giữa Hồ sơ và Phiếu lương khi có', () {
      expect(profileIncomeTabs(canSalary: false), [ProfileIncomeTab.profile, ProfileIncomeTab.payslips]);
      expect(profileIncomeTabs(canSalary: true),
          [ProfileIncomeTab.profile, ProfileIncomeTab.salary, ProfileIncomeTab.payslips]);
    });

    test('initialTabIndex cũ vẫn mở đúng tab (1 là Phiếu lương dù có thêm tab Mức lương)', () {
      expect(initialProfileIncomeTab(0), ProfileIncomeTab.profile);
      expect(initialProfileIncomeTab(1), ProfileIncomeTab.payslips);
      expect(initialProfileIncomeTab(2), ProfileIncomeTab.salary);
      expect(initialProfileIncomeTab(0, payslipId: 'p1'), ProfileIncomeTab.payslips);
      expect(initialProfileIncomeTab(0, payslipId: '  '), ProfileIncomeTab.profile);

      final withSalary = profileIncomeTabs(canSalary: true);
      final noSalary = profileIncomeTabs(canSalary: false);
      expect(profileIncomeTabIndex(withSalary, ProfileIncomeTab.payslips), 2);
      expect(profileIncomeTabIndex(noSalary, ProfileIncomeTab.payslips), 1);
      // Không có quyền thì về tab đầu.
      expect(profileIncomeTabIndex(noSalary, ProfileIncomeTab.salary), 0);
    });
  });

  test('chữ tiếng Việt của nhãn trạng thái', () {
    final vi = jsonDecode(File('assets/translations/vi.json').readAsStringSync()) as Map<String, dynamic>;
    expect(vi['profile.work.badge_pending'], 'Chờ hiệu lực');
    expect(vi['profile.work.badge_expired'], 'Đã hết hiệu lực');
    expect(vi['profile.work.badge_applied'], 'Đã áp dụng');
    expect(vi['profile.work.issue_date'], contains('Ngày ban hành'));
    expect(vi['profile.screen.tab_salary'], 'Mức lương');
  });
}
