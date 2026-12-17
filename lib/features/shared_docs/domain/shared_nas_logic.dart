import 'shared_nas_link.dart';
import 'shared_nas_models.dart';

/// Tìm theo tên chỉ chạy từ chừng này ký tự (như web `SEARCH_MIN_LENGTH`).
const nasSearchMinLength = 2;

/// Độ dài tên mục tối đa mà hầu hết hệ tệp chấp nhận; máy chủ vẫn là nơi kiểm cuối.
const nasNameMaxLength = 255;

/// Một đoạn của thanh đường dẫn: `path` là đường dẫn đầy đủ tới đoạn đó trong thư mục chia sẻ.
class NasCrumb {
  final String name;
  final String path;
  const NasCrumb(this.name, this.path);
}

/// Các đoạn đường dẫn (không gồm gốc thư mục chia sẻ), vd `a/b` → [a, a/b].
List<NasCrumb> nasCrumbs(String path) {
  final parts = path.split('/').where((p) => p.isNotEmpty).toList();
  return [for (var i = 0; i < parts.length; i++) NasCrumb(parts[i], parts.sublist(0, i + 1).join('/'))];
}

/// Thư mục trước, tệp sau; giữ nguyên thứ tự máy chủ trong mỗi nhóm (sắp ổn định).
List<NasEntry> sortNasEntries(Iterable<NasEntry> entries) {
  final list = entries.toList();
  return [...list.where((e) => e.isDir), ...list.where((e) => !e.isDir)];
}

/// Từ khoá tìm: gộp khoảng trắng; dưới [nasSearchMinLength] ký tự thì không tìm.
String nasSearchTerm(String raw) => raw.trim().replaceAll(RegExp(r'\s+'), ' ');

bool nasIsSearchable(String term) => term.length >= nasSearchMinLength;

/// Xem trước được trong app (như web `PREVIEWABLE`): PDF và ảnh.
bool nasIsPreviewable(String fileName) => RegExp(r'\.(pdf|jpe?g|png|gif|webp)$', caseSensitive: false).hasMatch(fileName);

/// Nhãn loại ở ô vuông cạnh tên: thư mục hiện "THƯ MỤC" ở nơi khác; ở đây chỉ trả viết tắt tệp.
String nasTypeLabel(NasEntry e) {
  if (e.isDir) return 'DIR';
  switch (e.extension) {
    case 'pdf':
      return 'PDF';
    case 'doc':
    case 'docx':
    case 'rtf':
      return 'DOC';
    case 'xls':
    case 'xlsx':
    case 'csv':
      return 'XLS';
    case 'ppt':
    case 'pptx':
      return 'PPT';
    case 'dwg':
      return 'DWG';
    case 'jpg':
    case 'jpeg':
    case 'png':
    case 'gif':
    case 'webp':
    case 'bmp':
    case 'svg':
    case 'heic':
      return 'IMG';
    case 'zip':
    case 'rar':
    case '7z':
      return 'ZIP';
    case 'txt':
      return 'TXT';
    default:
      return 'TỆP';
  }
}

/// Lỗi tên thư mục/tệp nhập tay (null là hợp lệ). Chỉ chặn lỗi hiển nhiên; máy chủ quyết định cuối cùng.
String? nasNameError(String raw) {
  final name = raw.trim();
  if (name.isEmpty) return 'Vui lòng nhập tên.';
  if (name == '.' || name == '..') return 'Tên không hợp lệ.';
  if (name.length > nasNameMaxLength) return 'Tên quá dài (tối đa $nasNameMaxLength ký tự).';
  if (RegExp(r'[\\/]').hasMatch(name)) return 'Tên không được chứa dấu / hoặc \\.';
  if (RegExp(r'[\u0000-\u001f]').hasMatch(name)) return 'Tên có ký tự không hợp lệ.';
  return null;
}

/// Vị trí kết thúc phần tên (trước phần mở rộng) để bôi đen khi đổi tên tệp.
int nasBaseNameEnd(String name, {required bool isDir}) {
  if (isDir) return name.length;
  final i = name.lastIndexOf('.');
  return i > 0 ? i : name.length;
}

/// Tổng kết sau khi tải lên, mỗi phần tử là một dòng thông báo (rỗng nếu không có gì để báo).
List<String> nasUploadSummary({required int total, required int existing, required List<String> failures}) {
  final uploaded = total - existing - failures.length;
  return [
    if (uploaded > 0) 'Đã tải lên $uploaded tệp.',
    if (existing > 0) '$existing tệp đã có cùng tên trong thư mục, bỏ qua.',
    if (failures.isNotEmpty) '${failures.length} tệp lỗi. ${failures.first}',
  ];
}

/// Thứ tự hiện thư mục chia sẻ: "Thư mục của tôi" đứng đầu, còn lại giữ thứ tự máy chủ.
List<NasShare> nasOrderedShares(Iterable<NasShare> shares) {
  final list = shares.toList();
  return [...list.where((s) => s.personal), ...list.where((s) => !s.personal)];
}

/// Thư mục chia sẻ mở sẵn mặc định: thư mục chia sẻ đầu tiên KHÔNG phải thư mục cá nhân (chỉ có thư mục cá nhân thì lấy nó).
NasShare? nasDefaultShare(Iterable<NasShare> shares) {
  NasShare? personal;
  for (final s in shares) {
    if (!s.personal) return s;
    personal ??= s;
  }
  return personal;
}

/// Mở "Thư mục của tôi" mà NAS chưa có thư mục cá nhân (`NAS_NOT_FOUND`): báo nhẹ, không phải lỗi.
bool nasIsHomeMissing(NasShare share, String? errorCode) => share.personal && errorCode == 'NAS_NOT_FOUND';

/// Nút Xoá theo `listing.canDelete` của máy chủ (trong thư mục của mình là true dù không có quyền xoá Kho NAS); không xoá từ kết quả tìm.
bool nasCanDelete(NasListing? listing, {required bool inSearch}) => !inSearch && (listing?.canDelete ?? false);

enum NasLinkOutcomeKind {
  /// Vào thư mục chia sẻ [NasLinkOutcome.share], thư mục [NasLinkOutcome.folder]; có [NasLinkOutcome.entry] thì bôi sáng tệp đó.
  open,

  /// Không còn ở vị trí cũ: thông báo kèm nút mở thư mục cha gần nhất ([NasLinkOutcome.folder] của [NasLinkOutcome.share]).
  missing,

  /// Không có quyền, Kho NAS tắt, NAS hỏng, lỗi mạng...: chỉ thông báo, không lộ tên.
  notice,
}

/// Kết quả hiểu một liên kết Kho NAS từ câu trả lời của máy chủ và danh sách thư mục chia sẻ người xem được vào (thuần, để thử được).
class NasLinkOutcome {
  final NasLinkOutcomeKind kind;
  final NasShare? share;
  final String folder;
  final NasEntry? entry;
  final String message;
  const NasLinkOutcome(this.kind, {this.share, this.folder = '', this.entry, this.message = ''});
}

NasLinkOutcome nasLinkOutcome(NasLinkPreview? preview, NasOverview overview, {String? failure}) {
  NasShare? shareOf(String? name) {
    for (final s in overview.shares) {
      if (s.name == name) return s;
    }
    return null;
  }

  if (preview != null && preview.ok) {
    final share = shareOf(preview.share);
    if (share != null) {
      final path = preview.path;
      final entry = preview.isDir || path == null || path.isEmpty
          ? null
          : NasEntry(name: preview.name ?? nasNameOf(path), path: path, isDir: false, sizeBytes: preview.sizeBytes);
      return NasLinkOutcome(NasLinkOutcomeKind.open, share: share, folder: preview.folderPath ?? '', entry: entry);
    }
  }
  if (preview != null && preview.status == 'missing') {
    // Không kèm `share` (vd. chưa có thư mục cá nhân): chỉ hiện lời máy chủ, KHÔNG mở thư mục cha.
    if ((preview.share ?? '').isEmpty) {
      return NasLinkOutcome(NasLinkOutcomeKind.notice, message: preview.message ?? 'Tệp hoặc thư mục này không còn ở vị trí cũ.');
    }
    final share = shareOf(preview.share);
    if (share != null) {
      return NasLinkOutcome(
        NasLinkOutcomeKind.missing,
        share: share,
        folder: preview.nearestFolder ?? '',
        message: preview.message ?? 'Tệp hoặc thư mục này không còn ở vị trí cũ.',
      );
    }
  }
  // Máy chủ báo không có quyền (hoặc thư mục chia sẻ không còn trong danh sách được vào): một câu chung, không kèm tên.
  return NasLinkOutcome(NasLinkOutcomeKind.notice, message: failure ?? preview?.message ?? 'Bạn không có quyền xem mục này.');
}
