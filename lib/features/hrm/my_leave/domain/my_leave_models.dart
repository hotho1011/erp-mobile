class MyLeaveForbiddenException implements Exception {
  final String message;
  const MyLeaveForbiddenException(this.message);
  @override
  String toString() => message;
}

class HrmLeaveSummary {
  final double openingBalance;
  final double accrued;
  final double adjusted;
  final double entitlement;
  final double used;
  final double pending;
  final double remaining;
  final double available;
  final double? carryoverRemaining;
  final String? carryoverExpiryDate;

  const HrmLeaveSummary({
    required this.openingBalance,
    required this.accrued,
    required this.adjusted,
    required this.entitlement,
    required this.used,
    required this.pending,
    required this.remaining,
    required this.available,
    this.carryoverRemaining,
    this.carryoverExpiryDate,
  });

  static double _num(dynamic v) => (v as num?)?.toDouble() ?? double.tryParse('${v ?? ''}') ?? 0.0;

  factory HrmLeaveSummary.fromJson(Map<String, dynamic> json) {
    return HrmLeaveSummary(
      openingBalance: _num(json['openingBalance'] ?? json['opening_balance']),
      accrued: _num(json['accrued']),
      adjusted: _num(json['adjusted']),
      entitlement: _num(json['entitlement']),
      used: _num(json['used']),
      pending: _num(json['pending']),
      remaining: _num(json['remaining']),
      available: _num(json['available']),
      carryoverRemaining: json['carryoverRemaining'] != null || json['carryover_remaining'] != null
          ? _num(json['carryoverRemaining'] ?? json['carryover_remaining'])
          : null,
      carryoverExpiryDate: (json['carryoverExpiryDate'] ?? json['carryover_expiry_date'])?.toString(),
    );
  }
}

class HrmLeaveTypeBalance {
  final String leaveTypeId;
  final String leaveTypeName;
  final bool isAnnual;
  final double openingBalance;
  final double accrued;
  final double adjusted;
  final double entitlement;
  final double used;
  final double pending;
  final double remaining;
  final double available;
  final double? carryover;
  final String unit; // DAYS | HOURS

  /// Quỹ CẢ NĂM theo chính sách (định mức + thâm niên, như web `projectedEntitlement`); null khi loại phép không có lịch theo HĐ.
  final double? projectedEntitlement;

  /// Phép thâm niên cả năm theo chính sách (đã nằm trong [projectedEntitlement]).
  final double projectedSeniority;

  /// Phép thâm niên đã cộng vào quỹ đến hiện tại (đã nằm trong [accrued]).
  final double seniorityAccrued;

  const HrmLeaveTypeBalance({
    required this.leaveTypeId,
    required this.leaveTypeName,
    required this.isAnnual,
    this.openingBalance = 0,
    this.accrued = 0,
    this.adjusted = 0,
    required this.entitlement,
    required this.used,
    required this.pending,
    required this.remaining,
    required this.available,
    this.carryover,
    this.unit = 'DAYS',
    this.projectedEntitlement,
    this.projectedSeniority = 0,
    this.seniorityAccrued = 0,
  });

  /// Tổng phép được hưởng cả năm để HIỂN THỊ: quỹ cả năm theo chính sách (gồm thâm niên) nếu có, không thì phần đã được hưởng
  /// (tồn đầu năm + phát sinh + điều chỉnh). Cùng cách web tính "tổng" ở trang chủ nhân sự: người có phép thâm niên thấy 13, không phải 12.
  double get totalEntitlement => projectedEntitlement ?? entitlement;

  /// Phép thâm niên hiển thị: cả năm theo chính sách, không có thì phần đã cộng.
  double get seniorityTotal => projectedSeniority > 0 ? projectedSeniority : seniorityAccrued;

  static double _num(dynamic v) => (v as num?)?.toDouble() ?? double.tryParse('${v ?? ''}') ?? 0.0;

  factory HrmLeaveTypeBalance.fromJson(Map<String, dynamic> json) {
    return HrmLeaveTypeBalance(
      leaveTypeId: (json['leaveTypeId'] ?? json['leave_type_id'] ?? json['id'] ?? '').toString(),
      leaveTypeName: (json['leaveTypeName'] ?? json['leave_type_name'] ?? json['name'] ?? 'Loại phép').toString(),
      isAnnual: json['isAnnual'] == true || json['is_annual'] == true,
      openingBalance: _num(json['openingBalance'] ?? json['opening_balance']),
      accrued: _num(json['accrued']),
      adjusted: _num(json['adjusted']),
      entitlement: _num(json['entitlement']),
      used: _num(json['used']),
      pending: _num(json['pending']),
      remaining: _num(json['remaining']),
      available: _num(json['available'] ?? json['remaining']),
      carryover: json['carryover'] != null ? _num(json['carryover']) : null,
      unit: (json['leaveUnit'] ?? json['leave_unit'] ?? json['unit'] ?? 'DAYS').toString().toUpperCase(),
      projectedEntitlement: json['projectedEntitlement'] != null ? _num(json['projectedEntitlement']) : null,
      projectedSeniority: _num(json['projectedSeniority']),
      seniorityAccrued: _num(json['seniorityAccrued']),
    );
  }
}

class HrmMyLeaveBalances {
  final int year;
  final String employeeId;
  final HrmLeaveSummary? summary;
  final List<HrmLeaveTypeBalance> balances;

  const HrmMyLeaveBalances({
    required this.year,
    required this.employeeId,
    this.summary,
    required this.balances,
  });

  /// Các quỹ phép năm của nhân viên.
  List<HrmLeaveTypeBalance> get annualBalances => balances.where((b) => b.isAnnual).toList();

  /// TỔNG phép năm được hưởng cả năm (gồm thâm niên): cộng quỹ cả năm của các loại phép năm; không có quỹ phép năm thì lấy tóm tắt.
  double get annualTotalEntitlement {
    final rows = annualBalances;
    if (rows.isEmpty) return summary?.entitlement ?? 0;
    return rows.fold<double>(0, (sum, b) => sum + b.totalEntitlement);
  }

  /// Phép thâm niên trong tổng phép năm (0 khi không có).
  double get annualSeniority => annualBalances.fold<double>(0, (sum, b) => sum + b.seniorityTotal);

  /// Phần định mức (không gồm thâm niên) trong tổng phép năm.
  double get annualBase => annualTotalEntitlement - annualSeniority;

  factory HrmMyLeaveBalances.fromJson(Map<String, dynamic> json) {
    final rawBalances = (json['balances'] as List?) ?? const [];
    return HrmMyLeaveBalances(
      year: (json['year'] as num?)?.toInt() ?? DateTime.now().year,
      employeeId: (json['employeeId'] ?? json['employee_id'] ?? '').toString(),
      summary: json['summary'] is Map
          ? HrmLeaveSummary.fromJson(Map<String, dynamic>.from(json['summary'] as Map))
          : null,
      balances: rawBalances
          .whereType<Map>()
          .map((e) => HrmLeaveTypeBalance.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

class HrmCompOffLot {
  final String openedOn;
  final String? expiresOn;
  final double granted;
  final double remaining;
  final bool expired;

  const HrmCompOffLot({
    required this.openedOn,
    this.expiresOn,
    required this.granted,
    required this.remaining,
    required this.expired,
  });

  static double _num(dynamic v) => (v as num?)?.toDouble() ?? double.tryParse('${v ?? ''}') ?? 0.0;

  factory HrmCompOffLot.fromJson(Map<String, dynamic> json) {
    return HrmCompOffLot(
      openedOn: (json['openedOn'] ?? json['opened_on'] ?? '').toString(),
      expiresOn: (json['expiresOn'] ?? json['expires_on'])?.toString(),
      granted: _num(json['granted']),
      remaining: _num(json['remaining']),
      expired: json['expired'] == true,
    );
  }
}

class HrmCompOffEntry {
  final String kind; // ACCRUAL | RESERVE | USAGE | RELEASE | ADJUST | EXPIRE
  final double days;
  final String occurredOn;
  final String? expiresOn;
  final String? reason;

  const HrmCompOffEntry({
    required this.kind,
    required this.days,
    required this.occurredOn,
    this.expiresOn,
    this.reason,
  });

  static double _num(dynamic v) => (v as num?)?.toDouble() ?? double.tryParse('${v ?? ''}') ?? 0.0;

  factory HrmCompOffEntry.fromJson(Map<String, dynamic> json) {
    return HrmCompOffEntry(
      kind: (json['kind'] ?? '').toString().toUpperCase(),
      days: _num(json['days']),
      occurredOn: (json['occurredOn'] ?? json['occurred_on'] ?? '').toString(),
      expiresOn: (json['expiresOn'] ?? json['expires_on'])?.toString(),
      reason: json['reason']?.toString(),
    );
  }
}

class HrmMyCompOff {
  final bool enabled;
  final double available;
  final double reserved;
  final double usageStepDays;
  final String? nextExpiry;
  final List<HrmCompOffLot> lots;
  final List<HrmCompOffEntry> entries;
  final int page;
  final int pageSize;
  final int total;

  const HrmMyCompOff({
    required this.enabled,
    required this.available,
    required this.reserved,
    required this.usageStepDays,
    this.nextExpiry,
    required this.lots,
    required this.entries,
    required this.page,
    required this.pageSize,
    required this.total,
  });

  static double _num(dynamic v) => (v as num?)?.toDouble() ?? double.tryParse('${v ?? ''}') ?? 0.0;

  factory HrmMyCompOff.fromJson(Map<String, dynamic> json) {
    final rawLots = (json['lots'] as List?) ?? const [];
    final rawEntries = (json['entries'] as List?) ?? const [];
    final pag = json['pagination'] is Map ? Map<String, dynamic>.from(json['pagination'] as Map) : const <String, dynamic>{};
    return HrmMyCompOff(
      enabled: json['enabled'] == true,
      available: _num(json['available']),
      reserved: _num(json['reserved']),
      usageStepDays: _num(json['usageStepDays'] ?? json['usage_step_days']),
      nextExpiry: (json['nextExpiry'] ?? json['next_expiry'])?.toString(),
      lots: rawLots.whereType<Map>().map((e) => HrmCompOffLot.fromJson(Map<String, dynamic>.from(e))).toList(),
      entries: rawEntries.whereType<Map>().map((e) => HrmCompOffEntry.fromJson(Map<String, dynamic>.from(e))).toList(),
      page: (pag['page'] as num?)?.toInt() ?? 1,
      pageSize: (pag['pageSize'] ?? pag['page_size'] as num?)?.toInt() ?? 20,
      total: (pag['total'] as num?)?.toInt() ?? rawEntries.length,
    );
  }
}

String formatYmdToDmy(String? ymd) {
  if (ymd == null || ymd.trim().isEmpty) return '—';
  final clean = ymd.trim().length >= 10 ? ymd.trim().substring(0, 10) : ymd.trim();
  final parts = clean.split('-');
  if (parts.length == 3) return '${parts[2]}/${parts[1]}/${parts[0]}';
  return clean;
}
