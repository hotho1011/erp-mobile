/// Kho NAS (web `NasView`): thư mục chia sẻ của NAS công ty hiện trong ERP, đọc ghi trực tiếp trên NAS. Quyền theo cấu hình NAS ở web
/// (tài khoản NAS ghép với người dùng, nhóm, luật từng thư mục); điện thoại chỉ hiện đúng những gì máy chủ trả về.
/// Thư mục chia sẻ ẢO "Thư mục của tôi" (máy chủ trỏ tới `/homes/<tài khoản NAS của người xem>`).
const String nasHomeShare = 'home';

class NasShare {
  final String name;
  final String label;

  /// `read` hoặc `write` (quyền cao nhất người này có trên thư mục chia sẻ).
  final String access;

  /// Thư mục cá nhân của người xem (`SharedNasShare.personal`).
  final bool personal;
  const NasShare(this.name, this.label, this.access, {this.personal = false});

  factory NasShare.fromJson(Map<String, dynamic> j) => NasShare(
        j['name']?.toString() ?? '',
        (j['label']?.toString().isNotEmpty ?? false) ? j['label'].toString() : (j['name']?.toString() ?? ''),
        j['access']?.toString() ?? 'read',
        personal: j['personal'] == true || j['name']?.toString() == nasHomeShare,
      );
}

class NasOverview {
  final bool enabled;
  final String label;

  /// Tài khoản NAS ghép với người đang dùng; trống là chưa ghép nên không vào được Kho NAS.
  final String? account;
  final List<NasShare> shares;
  const NasOverview({required this.enabled, required this.label, this.account, this.shares = const []});

  /// Có gì để hiện: bật, đã ghép tài khoản và có ít nhất một thư mục chia sẻ được vào.
  bool get usable => enabled && (account?.isNotEmpty ?? false) && shares.isNotEmpty;

  static const off = NasOverview(enabled: false, label: 'Kho NAS');

  factory NasOverview.fromJson(Map<String, dynamic> j) => NasOverview(
        enabled: j['enabled'] == true,
        label: (j['label']?.toString().isNotEmpty ?? false) ? j['label'].toString() : 'Kho NAS',
        account: j['account']?.toString(),
        shares: [
          for (final s in (j['shares'] is List ? j['shares'] as List : const []))
            if (s is Map) NasShare.fromJson(Map<String, dynamic>.from(s)),
        ],
      );
}

class NasEntry {
  final String name;

  /// Đường dẫn trong thư mục chia sẻ, không có "/" đầu.
  final String path;
  final bool isDir;
  final int? sizeBytes;
  final DateTime? modifiedAt;
  const NasEntry({required this.name, required this.path, required this.isDir, this.sizeBytes, this.modifiedAt});

  factory NasEntry.fromJson(Map<String, dynamic> j) => NasEntry(
        name: j['name']?.toString() ?? '',
        path: j['path']?.toString() ?? '',
        isDir: j['isDir'] == true,
        sizeBytes: (j['sizeBytes'] as num?)?.toInt(),
        modifiedAt: DateTime.tryParse(j['modifiedAt']?.toString() ?? '')?.toLocal(),
      );

  String get extension {
    final i = name.lastIndexOf('.');
    return i > 0 ? name.substring(i + 1).toLowerCase() : '';
  }
}

class NasListing {
  final String share;
  final String path;
  final bool canWrite;
  final bool canDelete;
  final List<NasEntry> entries;
  final int total;
  final int offset;
  const NasListing({
    required this.share,
    required this.path,
    required this.canWrite,
    required this.canDelete,
    required this.entries,
    required this.total,
    required this.offset,
    this.homeFolder,
  });

  /// Thư mục cá nhân thật trên NAS (`homes/<tài khoản>`) khi đang xem share `home`; null ở thư mục chia sẻ thường.
  final String? homeFolder;

  bool get hasMore => offset + entries.length < total;

  factory NasListing.fromJson(Map<String, dynamic> j) => NasListing(
        share: j['share']?.toString() ?? '',
        path: j['path']?.toString() ?? '',
        canWrite: j['canWrite'] == true,
        canDelete: j['canDelete'] == true,
        total: (j['total'] as num?)?.toInt() ?? 0,
        offset: (j['offset'] as num?)?.toInt() ?? 0,
        homeFolder: (j['homeFolder']?.toString().isNotEmpty ?? false) ? j['homeFolder'].toString() : null,
        entries: [
          for (final e in (j['entries'] is List ? j['entries'] as List : const []))
            if (e is Map) NasEntry.fromJson(Map<String, dynamic>.from(e)),
        ],
      );
}

class NasSearchResult {
  final String query;
  final List<NasEntry> entries;

  /// Chưa tìm hết: nên gõ thêm từ khoá hoặc vào thư mục con rồi tìm lại.
  final bool truncated;
  const NasSearchResult({required this.query, required this.entries, required this.truncated});

  factory NasSearchResult.fromJson(Map<String, dynamic> j) => NasSearchResult(
        query: j['query']?.toString() ?? '',
        truncated: j['truncated'] == true,
        entries: [
          for (final e in (j['entries'] is List ? j['entries'] as List : const []))
            if (e is Map) NasEntry.fromJson(Map<String, dynamic>.from(e)),
        ],
      );
}

/// Đường dẫn thư mục cha ("" là gốc thư mục chia sẻ).
String nasParentOf(String path) {
  final i = path.lastIndexOf('/');
  return i < 0 ? '' : path.substring(0, i);
}

/// Tên mục cuối của đường dẫn.
String nasNameOf(String path) {
  final i = path.lastIndexOf('/');
  return i < 0 ? path : path.substring(i + 1);
}
