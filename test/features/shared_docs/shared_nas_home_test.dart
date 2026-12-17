import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/features/shared_docs/domain/shared_nas_link.dart';
import 'package:power_quality_analysis/features/shared_docs/domain/shared_nas_logic.dart';
import 'package:power_quality_analysis/features/shared_docs/domain/shared_nas_models.dart';

/// Share ảo "home" = "Thư mục của tôi" (`/homes/<tài khoản NAS của người xem>`).
void main() {
  final overview = NasOverview.fromJson({
    'enabled': true,
    'label': 'Kho NAS',
    'account': 'tho',
    'shares': [
      {'name': 'KyThuat', 'label': 'Kỹ thuật', 'access': 'write'},
      {'name': 'home', 'label': 'Thư mục của tôi', 'access': 'write', 'personal': true},
      {'name': 'KeToan', 'label': 'Kế toán', 'access': 'read'},
    ],
  });

  test('đọc personal của thư mục chia sẻ và homeFolder của danh sách', () {
    final home = overview.shares.firstWhere((s) => s.name == nasHomeShare);
    expect(home.personal, isTrue);
    expect(overview.shares.first.personal, isFalse);
    final listing = NasListing.fromJson({'share': 'home', 'path': '', 'canWrite': true, 'canDelete': true, 'entries': [], 'total': 0, 'offset': 0, 'homeFolder': 'homes/tho'});
    expect(listing.homeFolder, 'homes/tho');
    expect(NasListing.fromJson({'share': 'KyThuat', 'path': '', 'entries': [], 'homeFolder': null}).homeFolder, isNull);
  });

  test('Thư mục của tôi đứng đầu danh sách, nhưng mặc định vẫn là thư mục chia sẻ đầu tiên không phải cá nhân', () {
    expect(nasOrderedShares(overview.shares).map((s) => s.name), ['home', 'KyThuat', 'KeToan']);
    expect(nasDefaultShare(overview.shares)!.name, 'KyThuat');
    expect(nasDefaultShare([overview.shares[1]])!.name, 'home', reason: 'chỉ có thư mục cá nhân thì mở nó');
    expect(nasDefaultShare(const []), isNull);
  });

  test('mở home mà NAS chưa có thư mục cá nhân (NAS_NOT_FOUND): báo nhẹ; thư mục chia sẻ thường thì vẫn là lỗi', () {
    final home = overview.shares.firstWhere((s) => s.personal);
    expect(nasIsHomeMissing(home, 'NAS_NOT_FOUND'), isTrue);
    expect(nasIsHomeMissing(home, 'NAS_FORBIDDEN'), isFalse);
    expect(nasIsHomeMissing(overview.shares.first, 'NAS_NOT_FOUND'), isFalse);
  });

  test('nút Xoá theo listing.canDelete (thư mục của mình: true dù không có quyền xoá Kho NAS); không xoá từ kết quả tìm', () {
    final mine = NasListing.fromJson({'share': 'home', 'path': '', 'canWrite': true, 'canDelete': true, 'entries': []});
    expect(nasCanDelete(mine, inSearch: false), isTrue);
    expect(nasCanDelete(mine, inSearch: true), isFalse);
    final ro = NasListing.fromJson({'share': 'KeToan', 'path': '', 'canWrite': true, 'canDelete': false, 'entries': []});
    expect(nasCanDelete(ro, inSearch: false), isFalse);
    expect(nasCanDelete(null, inSearch: false), isFalse);
  });

  test('link xem trước trả share home (chủ mở link homes/<mình>/...): mở trong Thư mục của tôi', () {
    final out = nasLinkOutcome(
      NasLinkPreview.fromJson({'status': 'ok', 'share': 'home', 'shareLabel': 'Thư mục của tôi', 'path': 'Bao cao/a.pdf', 'name': 'a.pdf', 'folderPath': 'Bao cao'}),
      overview,
    );
    expect(out.kind, NasLinkOutcomeKind.open);
    expect(out.share!.name, 'home');
    expect(out.folder, 'Bao cao');
    expect(out.entry!.name, 'a.pdf');
  });

  test('status missing KHÔNG kèm share (chưa có thư mục cá nhân): hiện message, không mở thư mục cha', () {
    final out = nasLinkOutcome(NasLinkPreview.fromJson({'status': 'missing', 'message': 'Bạn chưa có thư mục cá nhân trên NAS.', 'nearestFolder': ''}), overview);
    expect(out.kind, NasLinkOutcomeKind.notice);
    expect(out.message, 'Bạn chưa có thư mục cá nhân trên NAS.');
    expect(out.share, isNull);
    // Có share thì vẫn mở thư mục cha như cũ.
    final withShare = nasLinkOutcome(NasLinkPreview.fromJson({'status': 'missing', 'share': 'home', 'nearestFolder': 'Bao cao', 'message': 'Không còn ở vị trí cũ.'}), overview);
    expect(withShare.kind, NasLinkOutcomeKind.missing);
    expect(withShare.folder, 'Bao cao');
  });
}
