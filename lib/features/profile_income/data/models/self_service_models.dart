// Nhân viên tự xem: Quá trình công tác (`GET /hrm/v1/my-profile/career-events?include=pending,salary`) và
// Mức lương của tôi (`GET /hrm/v1/my-salary`). Phiếu lương (`lines`, phiếu điều chỉnh): `core/utils/payslip_view.dart`.
//
// Parse chịu lỗi: máy chủ cũ thiếu trường mới thì trường đó là null/false và giao diện giữ cách hiển thị cũ.

/// Nguồn của một sự kiện trong "Lịch sử bổ nhiệm và công tác" (web `HrmCareerEvent.source`).
enum CareerEventSource { decision, contract, salary }

/// Nhãn trạng thái hiện cạnh sự kiện.
enum CareerEventBadge {
  /// Quyết định đã duyệt nhưng chưa đến ngày hiệu lực (`pending`), hoặc mốc lương ở tương lai.
  pending,

  /// Quyết định có hiệu lực đến trước hôm nay (`expired`).
  expired,

  /// Quyết định đã áp dụng vào sơ đồ tổ chức (`status = APPLIED`).
  applied,
}

String? _str(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty || s == 'null' ? null : s;
}

num? _num(dynamic v) {
  if (v == null) return null;
  if (v is num) return v;
  return num.tryParse(v.toString().trim());
}

bool _bool(dynamic v) => v == true || v == 'true' || v == 1;

Map<String, dynamic>? _map(dynamic v) {
  if (v is Map<String, dynamic>) return v;
  if (v is Map) return v.map((k, value) => MapEntry(k.toString(), value));
  return null;
}

class CareerEventView {
  final String id;
  final CareerEventSource source;
  final String kind;
  final String? title;
  final String? effectiveDate;
  final String? endDate;
  final String? positionName;
  final String? unitName;
  final String? reference;
  final String? note;
  final String? laneId;
  final String? status;
  final String? issueDate;
  final String? effectiveTo;
  final bool pending;
  final bool expired;
  final num? baseSalary;

  const CareerEventView({
    required this.id,
    required this.source,
    this.kind = '',
    this.title,
    this.effectiveDate,
    this.endDate,
    this.positionName,
    this.unitName,
    this.reference,
    this.note,
    this.laneId,
    this.status,
    this.issueDate,
    this.effectiveTo,
    this.pending = false,
    this.expired = false,
    this.baseSalary,
  });

  /// Đọc một phần tử của `career-events`, hoặc phần tử dựng từ hợp đồng (màn cũ ghép `effectiveFrom`, `contractCode`).
  factory CareerEventView.fromJson(Map<String, dynamic> json) {
    final rawSource = _str(json['source'])?.toUpperCase();
    final source = switch (rawSource) {
      'DECISION' => CareerEventSource.decision,
      'SALARY' => CareerEventSource.salary,
      _ => CareerEventSource.contract,
    };
    return CareerEventView(
      id: _str(json['id']) ?? '',
      source: source,
      kind: _str(json['kind']) ?? '',
      title: _str(json['title']),
      effectiveDate: _str(json['effectiveDate']) ?? _str(json['effectiveFrom']),
      endDate: _str(json['endDate']),
      positionName: _str(json['positionName']),
      unitName: _str(json['unitName']),
      reference: _str(json['reference']) ?? _str(json['contractCode']),
      note: _str(json['note']),
      laneId: _str(json['laneId']),
      status: _str(json['status'])?.toUpperCase(),
      issueDate: _str(json['issueDate']),
      effectiveTo: _str(json['effectiveTo']),
      pending: _bool(json['pending']),
      expired: _bool(json['expired']),
      baseSalary: _num(json['baseSalary']),
    );
  }

  bool get isDecision => source == CareerEventSource.decision;
  bool get isSalary => source == CareerEventSource.salary;

  /// Nhãn trạng thái theo thứ tự hiển thị. Sự kiện của máy chủ cũ (không có trường mới) không có nhãn nào.
  List<CareerEventBadge> get badges => [
        if (pending) CareerEventBadge.pending,
        if (expired) CareerEventBadge.expired,
        if (isDecision && status == 'APPLIED' && !pending && !expired) CareerEventBadge.applied,
      ];

  /// Hạn kết thúc hiển thị: quyết định chỉ có khi có "hiệu lực đến"; hợp đồng, mốc lương dùng `endDate` (rỗng là hiện tại).
  /// Máy chủ cũ đôi khi gửi `effectiveTo` cho phần tử hợp đồng dựng tay: vẫn dùng làm ngày kết thúc.
  String? get rangeEnd => isDecision ? effectiveTo : (endDate ?? effectiveTo);
}

/// Đọc danh sách `career-events`; bỏ phần tử không phải object.
List<CareerEventView> parseCareerEvents(Iterable<dynamic> raw) => [
      for (final item in raw)
        if (_map(item) != null) CareerEventView.fromJson(_map(item)!),
    ];

/// Một mức lương trong lịch sử (`HrmSalaryEntry`).
class SalaryEntry {
  final num? baseSalary;
  final String currency;
  final String? effectiveFrom;
  final String? effectiveTo;
  final String? changeReason;

  const SalaryEntry({
    this.baseSalary,
    this.currency = 'VND',
    this.effectiveFrom,
    this.effectiveTo,
    this.changeReason,
  });

  static SalaryEntry? tryParse(dynamic raw) {
    final json = _map(raw);
    if (json == null) return null;
    return SalaryEntry(
      baseSalary: _num(json['baseSalary']),
      currency: _str(json['currency']) ?? 'VND',
      effectiveFrom: _str(json['effectiveFrom']),
      effectiveTo: _str(json['effectiveTo']),
      changeReason: _str(json['changeReason']),
    );
  }
}

/// `GET /hrm/v1/my-salary` (`HrmMySalary`).
class MySalary {
  final SalaryEntry? current;
  final SalaryEntry? upcoming;
  final List<SalaryEntry> history;
  final String? asOf;

  const MySalary({this.current, this.upcoming, this.history = const [], this.asOf});

  /// Nhận cả thân phản hồi `{data: {...}}` lẫn phần `data`.
  factory MySalary.fromJson(Map<String, dynamic> json) {
    final body = _map(json['data']) ?? json;
    final rawHistory = body['history'];
    return MySalary(
      current: SalaryEntry.tryParse(body['current']),
      upcoming: SalaryEntry.tryParse(body['upcoming']),
      history: rawHistory is List
          ? [for (final e in rawHistory) ?SalaryEntry.tryParse(e)]
          : const [],
      asOf: _str(body['asOf']),
    );
  }

  bool get isEmpty => current == null && upcoming == null && history.isEmpty;
}

/// Kết quả gọi `my-salary`: [denied] khi máy chủ trả 403 (không có quyền) hoặc 404 (máy chủ chưa có API) để ẩn mục.
class MySalaryResult {
  final MySalary? salary;
  final bool denied;
  final String? error;

  const MySalaryResult({this.salary, this.denied = false, this.error});

  /// Từ mã HTTP và thân phản hồi của `my-salary`. [statusCode] null là lỗi mạng (giữ tab, báo lỗi).
  factory MySalaryResult.fromResponse(int? statusCode, Map<String, dynamic>? body, {String? message}) {
    if (statusCode == 403 || statusCode == 404) return const MySalaryResult(denied: true);
    if (statusCode == 200 && body != null) {
      try {
        return MySalaryResult(salary: MySalary.fromJson(body));
      } catch (_) {
        return const MySalaryResult(error: '');
      }
    }
    return MySalaryResult(error: message ?? '');
  }
}

/// Tab của màn "Hồ sơ và thu nhập".
enum ProfileIncomeTab { profile, salary, payslips }

/// Tab hiện theo quyền: "Mức lương" chỉ khi có `hrm.self.salary` (và máy chủ không từ chối). Thứ tự như web
/// (`/profile`: hồ sơ, mức lương, phiếu lương).
List<ProfileIncomeTab> profileIncomeTabs({required bool canSalary}) => [
      ProfileIncomeTab.profile,
      if (canSalary) ProfileIncomeTab.salary,
      ProfileIncomeTab.payslips,
    ];

/// `initialTabIndex` cũ của [ProfileIncomeScreen]: 0 hồ sơ, 1 phiếu lương, 2 mức lương. Có mã phiếu lương thì mở phiếu lương.
ProfileIncomeTab initialProfileIncomeTab(int initialTabIndex, {String? payslipId}) {
  if (payslipId != null && payslipId.trim().isNotEmpty) return ProfileIncomeTab.payslips;
  return switch (initialTabIndex) {
    1 => ProfileIncomeTab.payslips,
    2 => ProfileIncomeTab.salary,
    _ => ProfileIncomeTab.profile,
  };
}

/// Vị trí của [wanted] trong [tabs]; tab không hiện (thiếu quyền) thì về tab đầu.
int profileIncomeTabIndex(List<ProfileIncomeTab> tabs, ProfileIncomeTab wanted) {
  final i = tabs.indexOf(wanted);
  return i < 0 ? 0 : i;
}
