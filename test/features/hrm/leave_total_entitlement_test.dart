import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/features/hrm/my_leave/domain/my_leave_models.dart';

void main() {
  test('Phép năm: tổng hiển thị = quỹ cả năm gồm thâm niên (13), không phải phần đã phát sinh', () {
    final b = HrmLeaveTypeBalance.fromJson({
      'leaveTypeId': 't1',
      'leaveTypeName': 'Phép năm',
      'isAnnual': true,
      'entitlement': 9.0,
      'projectedEntitlement': 13,
      'projectedSeniority': 1,
      'seniorityAccrued': 0.5,
    });
    expect(b.totalEntitlement, 13);
    expect(b.seniorityTotal, 1);
  });

  test('Phép năm: không có projectedEntitlement thì lấy entitlement, thâm niên lấy phần đã cộng', () {
    final b = HrmLeaveTypeBalance.fromJson({
      'leaveTypeId': 't1',
      'leaveTypeName': 'Phép năm',
      'isAnnual': true,
      'entitlement': 12,
      'seniorityAccrued': 1,
    });
    expect(b.totalEntitlement, 12);
    expect(b.seniorityTotal, 1);
  });
}
