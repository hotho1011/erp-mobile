import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/theme/colors.dart';
import '../../../shared/widgets/in_app_file_viewer_screen.dart';
import '../data/nas_link_service.dart';
import '../data/shared_repository.dart';
import '../domain/shared_models.dart';
import '../domain/shared_nas_link.dart';
import '../domain/shared_nas_logic.dart';
import '../domain/shared_nas_models.dart';
import 'shared_widgets.dart';
import '../../../core/theme/text_scale.dart';

/// Kho NAS (web `NasView`): thư mục chia sẻ của NAS công ty hiện trong ERP. Quyền do máy chủ trả theo cấu hình NAS
/// (tài khoản NAS ghép với người dùng, nhóm, luật từng thư mục); app không tự suy quyền.
class SharedNasScreen extends StatefulWidget {
  /// Mở từ một liên kết Kho NAS (dán trong chat, thông báo): vào đúng thư mục chia sẻ, thư mục, và bôi sáng/mở tệp. Máy chủ kiểm quyền người xem.
  final NasLinkTarget? initialLink;
  const SharedNasScreen({super.key, this.initialLink});

  @override
  State<SharedNasScreen> createState() => _SharedNasScreenState();
}

class _SharedNasScreenState extends State<SharedNasScreen> {
  final _repo = SharedRepository.instance;
  static const _searchDebounce = Duration(milliseconds: 450);

  NasOverview? _overview;
  bool _canDownload = false;
  bool _booting = true;
  String? _bootError;

  NasShare? _share;
  String _path = '';
  NasListing? _listing;
  bool _loading = false;
  bool _loadingMore = false;
  String? _listError;

  /// Báo nhẹ thay cho danh sách (vd. chưa có thư mục cá nhân trên NAS).
  String? _listNotice;
  int _listSeq = 0;

  final _search = TextEditingController();
  String _term = '';
  bool _searchAll = false;
  NasSearchResult? _found;
  bool _searching = false;
  String? _searchError;
  Timer? _debounce;
  int _searchSeq = 0;

  String? _progress;
  bool _busy = false;

  /// Tệp được liên kết trỏ tới: bôi sáng, cuộn tới. `_linkNotice` là thông báo khi mở từ liên kết (không có quyền, không còn ở vị trí cũ, tệp).
  String? _highlightPath;
  _LinkNotice? _linkNotice;
  bool _linkHandled = false;
  bool _scrolledToHighlight = false;
  final GlobalKey _highlightKey = GlobalKey();

  bool get _inSearch => nasIsSearchable(_term);

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _toast(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? const Color(0xFFDC2626) : null, behavior: SnackBarBehavior.floating));
  }

  String _msg(Object e, String fallback) {
    final s = e.toString();
    return s.isEmpty ? fallback : s;
  }

  // ------------------------------------------------------------ nạp dữ liệu

  Future<void> _boot() async {
    setState(() {
      _booting = true;
      _bootError = null;
    });
    try {
      final overview = await _repo.nasOverview();
      var canDownload = false;
      try {
        final caps = await _repo.capabilities();
        canDownload = caps.isTenantAdmin || caps.canDownloadDocuments;
      } catch (_) {
        // Không đọc được quyền tải về thì coi như không có.
      }
      if (!mounted) return;
      setState(() {
        _overview = overview;
        _canDownload = canDownload;
        // Thư mục đang mở không còn trong danh sách được vào thì thoát ra danh sách.
        if (_share != null && !overview.shares.any((s) => s.name == _share!.name)) _leaveShare();
      });
      if (!_linkHandled && widget.initialLink != null && overview.usable) {
        _linkHandled = true;
        await _openLink(widget.initialLink!, overview);
      } else if (_share != null) {
        await _load();
      }
    } catch (e) {
      if (mounted) setState(() => _bootError = _msg(e, 'Không tải được Kho NAS.'));
    } finally {
      if (mounted) setState(() => _booting = false);
    }
  }

  /// `more` là tải trang kế, nối vào danh sách đang có.
  Future<void> _load({bool more = false}) async {
    final share = _share;
    if (share == null) return;
    final path = _path;
    final offset = more ? (_listing?.entries.length ?? 0) : 0;
    final seq = ++_listSeq;
    setState(() {
      _listError = null;
      _listNotice = null;
      if (more) {
        _loadingMore = true;
      } else {
        _loading = true;
      }
    });
    try {
      final next = await _repo.nasEntries(share.name, path, offset: offset);
      if (!mounted || seq != _listSeq) return;
      setState(() {
        final cur = _listing;
        _listing = more && cur != null
            ? NasListing(
                share: next.share,
                path: next.path,
                canWrite: next.canWrite,
                canDelete: next.canDelete,
                entries: [...cur.entries, ...next.entries],
                total: next.total,
                offset: cur.offset,
              )
            : next;
      });
    } catch (e) {
      if (!mounted || seq != _listSeq) return;
      if (!more && nasIsHomeMissing(share, e is SharedApiException ? e.code : null)) {
        // Chưa có thư mục cá nhân trên NAS: báo nhẹ, không phải lỗi đỏ.
        setState(() {
          _listNotice = _msg(e, 'Bạn chưa có thư mục cá nhân trên NAS.');
          _listing = null;
        });
      } else if (more) {
        _toast(_msg(e, 'Không đọc được thư mục trên NAS.'), error: true);
      } else {
        setState(() {
          _listError = _msg(e, 'Không đọc được thư mục trên NAS.');
          _listing = null;
        });
      }
    } finally {
      if (mounted && seq == _listSeq) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _refresh() async {
    if (_share == null) return _boot();
    await _load();
    if (_inSearch) await _runSearch();
  }

  void _onQueryChanged(String raw) {
    _debounce?.cancel();
    final term = nasSearchTerm(raw);
    setState(() {
      _term = term;
      _found = null;
      _searchError = null;
      _searching = nasIsSearchable(term);
      _searchSeq++;
    });
    if (!nasIsSearchable(term)) return;
    _debounce = Timer(_searchDebounce, _runSearch);
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    setState(() {
      _term = '';
      _found = null;
      _searchError = null;
      _searching = false;
      _searchSeq++;
    });
  }

  void _setSearchAll(bool v) {
    _debounce?.cancel();
    setState(() {
      _searchAll = v;
      _found = null;
      _searchError = null;
    });
    if (_inSearch) {
      setState(() => _searching = true);
      _runSearch();
    }
  }

  Future<void> _runSearch() async {
    final share = _share;
    if (share == null || !_inSearch) return;
    final seq = ++_searchSeq;
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final r = await _repo.nasSearch(share.name, _searchAll ? '' : _path, _term);
      if (!mounted || seq != _searchSeq) return;
      setState(() => _found = r);
    } catch (e) {
      if (mounted && seq == _searchSeq) setState(() => _searchError = _msg(e, 'Không tìm được trên NAS.'));
    } finally {
      if (mounted && seq == _searchSeq) setState(() => _searching = false);
    }
  }

  // ------------------------------------------------------------ liên kết

  /// Mở một liên kết: hỏi máy chủ (kiểm quyền) rồi vào đúng thư mục chia sẻ, thư mục; tệp thì bôi sáng và mở xem trước (PDF, ảnh) hoặc hiện
  /// thanh thông tin có nút Tải về. Không có quyền, không còn ở vị trí cũ: thông báo gọn, không lộ tên.
  Future<void> _openLink(NasLinkTarget link, NasOverview overview) async {
    NasLinkPreview? result;
    String? failure;
    try {
      result = await SharedRepository.instance.nasLinkPreview(link.share, link.path);
    } catch (e) {
      failure = _msg(e, 'Không mở được liên kết Kho NAS.');
    }
    if (!mounted) return;
    final outcome = nasLinkOutcome(result, overview, failure: failure);
    switch (outcome.kind) {
      case NasLinkOutcomeKind.open:
        final target = outcome.share!;
        final entry = outcome.entry;
        setState(() {
          _clearSearchState();
          _share = target;
          _path = outcome.folder;
          _listing = null;
          _highlightPath = entry?.path;
          _scrolledToHighlight = false;
        });
        await _load();
        if (!mounted || entry == null) return;
        if (nasIsPreviewable(entry.name)) {
          await _openEntry(entry);
        } else {
          final size = entry.sizeBytes == null ? '' : ' (${formatBytes(entry.sizeBytes!)})';
          setState(() => _linkNotice = _LinkNotice('Tệp được liên kết: ${entry.name}$size · ${nasLinkTrail(result?.shareLabel ?? target.label, outcome.folder)}', entry: entry));
        }
      case NasLinkOutcomeKind.missing:
        setState(() => _linkNotice = _LinkNotice(outcome.message, nearestShare: outcome.share, nearestFolder: outcome.folder, warn: true));
      case NasLinkOutcomeKind.notice:
        setState(() => _linkNotice = _LinkNotice(outcome.message, warn: true));
    }
  }

  /// "Mở thư mục cha gần nhất" của liên kết không còn ở vị trí cũ.
  void _openNearest(_LinkNotice n) {
    final share = n.nearestShare;
    if (share == null) return;
    setState(() {
      _linkNotice = null;
      _highlightPath = null;
      _clearSearchState();
      _share = share;
      _path = n.nearestFolder ?? '';
      _listing = null;
    });
    _load();
  }

  /// Chép liên kết (đọc được, dán vào chat hay công việc): người nhận mở thì tới đúng mục nếu có quyền trong thư mục chia sẻ đó.
  Future<void> _copyLink(String path) async {
    final share = _share;
    if (share == null) return;
    try {
      await Clipboard.setData(ClipboardData(text: NasLinkService.instance.link(NasLinkTarget(share.name, path))));
      _toast('Đã sao chép liên kết');
    } catch (_) {
      _toast('Không sao chép được liên kết.', error: true);
    }
  }

  // ------------------------------------------------------------ điều hướng

  void _leaveShare() {
    _listSeq++;
    _share = null;
    _path = '';
    _listing = null;
    _listError = null;
    _listNotice = null;
    _loading = false;
    _loadingMore = false;
    _clearSearchState();
  }

  void _clearSearchState() {
    _debounce?.cancel();
    _search.clear();
    _term = '';
    _searchAll = false;
    _found = null;
    _searchError = null;
    _searching = false;
    _searchSeq++;
  }

  void _openShare(NasShare s) {
    setState(() {
      _highlightPath = null;
      _linkNotice = null;
      _clearSearchState();
      _share = s;
      _path = '';
      _listing = null;
    });
    _load();
  }

  void _goTo(String path) {
    setState(() {
      _highlightPath = null;
      _clearSearchState();
      _path = path;
      _listing = null;
    });
    _load();
  }

  /// Lên một cấp; ở gốc thư mục chia sẻ thì về danh sách thư mục chia sẻ.
  void _up() {
    if (_inSearch) {
      _clearSearch();
      return;
    }
    if (_path.isNotEmpty) {
      _goTo(nasParentOf(_path));
    } else {
      setState(_leaveShare);
    }
  }

  // ------------------------------------------------------------ thao tác

  Future<void> _openEntry(NasEntry e) async {
    final share = _share;
    if (share == null) return;
    if (e.isDir) {
      _goTo(e.path);
      return;
    }
    final preview = nasIsPreviewable(e.name);
    if (!preview && !_canDownload) {
      _toast('Bạn không có quyền tải tệp này về máy.', error: true);
      return;
    }
    try {
      final t = await _repo.nasDownloadTicket(share.name, e.path, preview: preview);
      if (!mounted) return;
      if (preview) {
        await InAppFileViewerScreen.open(context, fileName: t.fileName.isEmpty ? e.name : t.fileName, url: t.url, contentType: t.contentType);
      } else {
        await InAppFileViewerScreen.downloadAndShare(context, fileName: t.fileName.isEmpty ? e.name : t.fileName, url: t.url);
      }
    } catch (err) {
      _toast(_msg(err, 'Không mở được tệp.'), error: true);
    }
  }

  Future<void> _download(NasEntry e) async {
    final share = _share;
    if (share == null) return;
    if (!_canDownload) {
      _toast('Bạn không có quyền tải tệp này về máy.', error: true);
      return;
    }
    try {
      final t = await _repo.nasDownloadTicket(share.name, e.path);
      if (!mounted) return;
      await InAppFileViewerScreen.downloadAndShare(context, fileName: t.fileName.isEmpty ? e.name : t.fileName, url: t.url);
    } catch (err) {
      _toast(_msg(err, 'Không tải được tệp.'), error: true);
    }
  }

  Future<void> _createFolder() async {
    final share = _share;
    if (share == null) return;
    final name = await showDialog<String>(context: context, builder: (_) => const _NasNameDialog(title: 'Thư mục mới', okLabel: 'Tạo'));
    if (name == null) return;
    try {
      await _repo.nasCreateFolder(share.name, _path, name);
      _toast('Đã tạo thư mục $name.');
      await _load();
    } catch (e) {
      _toast(_msg(e, 'Không tạo được thư mục.'), error: true);
    }
  }

  Future<void> _rename(NasEntry e) async {
    final share = _share;
    if (share == null) return;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NasNameDialog(title: e.isDir ? 'Đổi tên thư mục' : 'Đổi tên tệp', okLabel: 'Lưu', initial: e.name, isDir: e.isDir),
    );
    if (name == null || name == e.name) return;
    try {
      await _repo.nasRename(share.name, e.path, name);
      _toast('Đã đổi tên thành $name.');
      await _load();
    } catch (err) {
      _toast(_msg(err, 'Không đổi được tên.'), error: true);
    }
  }

  Future<void> _delete(NasEntry e) async {
    final share = _share;
    if (share == null) return;
    final ok = await confirmDialog(
      context,
      title: e.isDir ? 'Xoá thư mục "${e.name}"?' : 'Xoá tệp "${e.name}"?',
      body: e.isDir ? 'Toàn bộ nội dung bên trong cũng sẽ bị xoá khỏi NAS. Không thể hoàn tác.' : 'Tệp sẽ bị xoá khỏi NAS. Không thể hoàn tác.',
      okLabel: 'Xoá',
      danger: true,
    );
    if (ok != true) return;
    try {
      await _repo.nasDelete(share.name, e.path);
      _toast('Đã xoá ${e.name}.');
      await _load();
    } catch (err) {
      _toast(_msg(err, 'Không xoá được.'), error: true);
    }
  }

  Future<void> _upload() async {
    final share = _share;
    if (share == null || _busy) return;
    final target = _path;
    final List<PlatformFile> picked;
    try {
      picked = await FilePicker.pickFiles();
    } catch (e) {
      _toast(_msg(e, 'Không chọn được tệp.'), error: true);
      return;
    }
    if (picked.isEmpty || !mounted) return;
    setState(() => _busy = true);
    var done = 0;
    var existing = 0;
    final failures = <String>[];
    void report() {
      if (mounted) setState(() => _progress = 'Đang tải lên ${done + 1 > picked.length ? picked.length : done + 1}/${picked.length} tệp…');
    }

    report();
    for (final f in picked) {
      try {
        final bytes = await f.readAsBytes();
        await _repo.nasUpload(share.name, target, f.name, bytes);
      } on SharedApiException catch (e) {
        if (e.code == 'NAS_CONFLICT') {
          existing++;
        } else {
          failures.add('${f.name}: ${e.message}');
        }
      } catch (e) {
        failures.add('${f.name}: ${_msg(e, 'không tải lên được')}');
      }
      done++;
      report();
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _progress = null;
    });
    final lines = nasUploadSummary(total: picked.length, existing: existing, failures: failures);
    if (lines.isNotEmpty) _toast(lines.join('\n'), error: failures.isNotEmpty);
    // Chỉ làm mới nếu người dùng vẫn đang ở thư mục đã tải lên.
    if (_share?.name == share.name && _path == target) await _load();
  }

  // ------------------------------------------------------------ giao diện

  @override
  Widget build(BuildContext context) {
    final overview = _overview;
    final inShare = _share != null && overview != null;
    return PopScope(
      canPop: !inShare && !_inSearch,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _up();
      },
      child: Scaffold(
        backgroundColor: AppColors.slate50,
        appBar: AppBar(
          backgroundColor: AppColors.slate900,
          foregroundColor: Colors.white,
          elevation: 0,
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(overview?.label ?? 'Kho NAS', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            Text(inShare ? _share!.label : 'Thư mục chia sẻ của NAS công ty', style: const TextStyle(fontSize: 11, color: AppColors.slate400), overflow: TextOverflow.ellipsis),
          ]),
          actions: [IconButton(icon: const Icon(Icons.refresh), tooltip: 'Làm mới', onPressed: _booting ? null : _refresh)],
        ),
        floatingActionButton: inShare && (_listing?.canWrite ?? false) && !_busy ? _addButton() : null,
        body: _body(),
      ),
    );
  }

  Widget _addButton() => PopupMenuButton<String>(
        onSelected: (v) => v == 'folder' ? _createFolder() : _upload(),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'folder', child: ListTile(dense: true, leading: Icon(Icons.create_new_folder_outlined), title: Text('Thư mục mới'))),
          PopupMenuItem(value: 'upload', child: ListTile(dense: true, leading: Icon(Icons.upload_file), title: Text('Tải tệp lên'))),
        ],
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(color: const Color(0xFFFBBF24), borderRadius: BorderRadius.circular(28), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 3))]),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.add, color: Color(0xFF1E293B)), SizedBox(width: 6), Text('Thêm', style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF1E293B)))]),
        ),
      );

  Widget _notice(String text, {bool error = false, VoidCallback? retry, String? detail}) => RefreshIndicator(
        onRefresh: _boot,
        child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(24), children: [
          const SizedBox(height: 60),
          Icon(error ? Icons.error_outline : Icons.folder_off_outlined, size: 42, color: error ? const Color(0xFFB91C1C) : AppColors.slate400),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: TextStyle(color: error ? const Color(0xFFB91C1C) : AppColors.slate600, fontSize: 14, fontWeight: detail == null ? FontWeight.w400 : FontWeight.w700)),
          if (detail != null) ...[
            const SizedBox(height: 6),
            Text(detail, key: const Key('nasNoticeDetail'), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.slate500, fontSize: 13)),
          ],
          if (retry != null) Center(child: TextButton(onPressed: retry, child: const Text('Thử lại'))),
        ]),
      );

  Widget _body() {
    final overview = _overview;
    if (_booting && overview == null) return const Center(child: CircularProgressIndicator());
    if (_bootError != null && overview == null) return _notice(_bootError!, error: true, retry: _boot);
    if (overview == null) return const SizedBox.shrink();
    if (!overview.enabled) return _notice('Kho NAS chưa được bật cho công ty của bạn.');
    if (overview.account == null || overview.account!.isEmpty) {
      return _notice('Chưa liên kết tài khoản NAS', detail: 'Quản trị ghép tài khoản NAS cho bạn ở Dung lượng → Kết nối NAS.');
    }
    if (overview.shares.isEmpty) return _notice('Bạn chưa được cấp quyền thư mục nào trên NAS.');
    if (_share == null) return _shareList(overview);
    return _browser();
  }

  Widget _shareList(NasOverview overview) => RefreshIndicator(
        onRefresh: _boot,
        child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(14, 12, 14, 24), children: [
          for (final s in nasOrderedShares(overview.shares))
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppColors.slate200)),
              child: ListTile(
                key: Key('nasShare_${s.name}'),
                leading: Icon(s.personal ? Icons.home_rounded : Icons.dns_rounded, color: s.personal ? const Color(0xFF0D9488) : const Color(0xFF2563EB), size: 30),
                title: Text(s.label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                subtitle: Text(s.access == 'write' ? 'Được ghi' : 'Chỉ đọc', style: const TextStyle(fontSize: 12)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openShare(s),
              ),
            ),
        ]),
      );

  Widget _browser() {
    final share = _share!;
    final crumbs = nasCrumbs(_path);
    final listing = _listing;
    final inSearch = _inSearch;
    final entries = sortNasEntries(inSearch ? (_found?.entries ?? const []) : (listing?.entries ?? const []));
    final busyList = inSearch ? _searching : _loading;
    final error = inSearch ? _searchError : _listError;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
        child: TextField(
          controller: _search,
          decoration: InputDecoration(
            hintText: 'Tìm theo tên (từ 2 ký tự)',
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: _search.text.isEmpty ? null : IconButton(icon: const Icon(Icons.close, size: 18), tooltip: 'Xoá tìm kiếm', onPressed: _clearSearch),
            isDense: true,
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onChanged: _onQueryChanged,
        ),
      ),
      SwitchListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 18),
        title: Text('Tìm trong cả ${share.label}', style: const TextStyle(fontSize: 13)),
        value: _searchAll,
        onChanged: _setSearchAll,
      ),
      SizedBox(
        height: scaledExtent(context, 38),
        child: Row(children: [
          IconButton(
            icon: const Icon(Icons.arrow_upward, size: 20),
            tooltip: _path.isEmpty ? 'Về danh sách thư mục chia sẻ' : 'Lên một cấp',
            onPressed: _up,
          ),
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              reverse: false,
              children: [
                _crumb(share.label, _path.isEmpty ? null : () => _goTo('')),
                for (var i = 0; i < crumbs.length; i++) ...[
                  const Icon(Icons.chevron_right, size: 18, color: AppColors.slate400),
                  _crumb(crumbs[i].name, i == crumbs.length - 1 ? null : () => _goTo(crumbs[i].path)),
                ],
              ],
            ),
          ),
          IconButton(icon: const Icon(Icons.link, size: 20), tooltip: 'Sao chép liên kết thư mục này', onPressed: () => _copyLink(_path)),
        ]),
      ),
      if (_linkNotice != null) _linkBar(_linkNotice!),
      if (_progress != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const LinearProgressIndicator(minHeight: 4),
            const SizedBox(height: 4),
            Text(_progress!, style: const TextStyle(fontSize: 12, color: AppColors.slate600)),
          ]),
        ),
      if (inSearch && !busyList && error == null && (_found?.truncated ?? false))
        const Padding(
          padding: EdgeInsets.fromLTRB(14, 2, 14, 4),
          child: Text('Chưa tìm hết: gõ thêm từ khoá hoặc vào thư mục con rồi tìm lại.', style: TextStyle(fontSize: 12, color: Color(0xFFB45309))),
        ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 100),
            children: [
              if (!inSearch && _listNotice != null && !busyList)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 50, horizontal: 12),
                  child: Column(children: [
                    const Icon(Icons.home_outlined, size: 40, color: AppColors.slate400),
                    const SizedBox(height: 10),
                    Text(_listNotice!, key: const Key('nasListNotice'), textAlign: TextAlign.center, style: const TextStyle(color: AppColors.slate600, fontSize: 14)),
                  ]),
                )
              else if (error != null) ...[
                Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(error, style: const TextStyle(color: Color(0xFFB91C1C)))),
                TextButton(onPressed: inSearch ? _runSearch : _load, child: const Text('Thử lại')),
              ] else if (busyList)
                const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
              else ...[
                for (final e in entries) _entryTile(e, listing, inSearch),
                if (!inSearch && listing != null && listing.hasMore)
                  Center(
                    child: _loadingMore
                        ? const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator())
                        : TextButton(onPressed: () => _load(more: true), child: Text('Xem thêm (${listing.entries.length}/${listing.total})')),
                  ),
                if (entries.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 50),
                    child: Center(child: Text(inSearch ? 'Không tìm thấy mục nào khớp.' : 'Thư mục trống.', style: const TextStyle(color: AppColors.slate500))),
                  ),
              ],
            ],
          ),
        ),
      ),
    ]);
  }

  Widget _linkBar(_LinkNotice n) => Container(
        margin: const EdgeInsets.fromLTRB(14, 2, 14, 6),
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        decoration: BoxDecoration(
          color: n.warn ? const Color(0xFFFFF8E6) : AppColors.slate100,
          border: Border.all(color: n.warn ? const Color(0xFFF0C36D) : AppColors.slate200),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(n.text, style: const TextStyle(fontSize: 12.5)),
              if (n.nearestShare != null)
                TextButton(style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 30), alignment: Alignment.centerLeft), onPressed: () => _openNearest(n), child: const Text('Mở thư mục cha gần nhất'))
              else if (n.entry != null && _canDownload)
                TextButton(style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 30), alignment: Alignment.centerLeft), onPressed: () => _download(n.entry!), child: const Text('Tải về')),
            ]),
          ),
          IconButton(icon: const Icon(Icons.close, size: 18), tooltip: 'Đóng thông báo', onPressed: () => setState(() => _linkNotice = null)),
        ]),
      );

  Widget _crumb(String text, VoidCallback? onTap) => Center(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Text(text, style: TextStyle(fontSize: 13, fontWeight: onTap == null ? FontWeight.w800 : FontWeight.w500, color: onTap == null ? AppColors.slate900 : const Color(0xFF2563EB))),
          ),
        ),
      );

  Widget _entryTile(NasEntry e, NasListing? listing, bool inSearch) {
    final canWrite = (listing?.canWrite ?? false) && !inSearch;
    final canDelete = nasCanDelete(listing, inSearch: inSearch);
    final canDownload = !e.isDir && _canDownload;
    final parent = nasParentOf(e.path);
    final meta = [
      if (!e.isDir && e.sizeBytes != null) formatBytes(e.sizeBytes!),
      if (e.modifiedAt != null) formatSharedDateTime(e.modifiedAt),
    ].join(' · ');
    final linked = _highlightPath != null && e.path == _highlightPath;
    if (linked && !_scrolledToHighlight) {
      // Cuộn tới tệp được liên kết trỏ tới: một lần sau khi danh sách hiện ra.
      _scrolledToHighlight = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _highlightKey.currentContext;
        if (ctx != null && mounted) Scrollable.ensureVisible(ctx, alignment: 0.3, duration: const Duration(milliseconds: 250));
      });
    }
    return Card(
      key: linked ? _highlightKey : null,
      margin: const EdgeInsets.only(bottom: 6),
      elevation: 0,
      color: linked ? const Color(0xFFFEF3C7) : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: linked ? const Color(0xFFF59E0B) : AppColors.slate200, width: linked ? 1.5 : 1)),
      child: ListTile(
        leading: e.isDir ? const SizedBox(width: 40, height: 40, child: Icon(Icons.folder_rounded, color: Color(0xFFF59E0B), size: 32)) : FileBadgeBox(label: nasTypeLabel(e)),
        title: Text(e.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (meta.isNotEmpty) Text(meta, style: const TextStyle(fontSize: 12)),
          if (inSearch) Text(parent.isEmpty ? '/' : parent, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: AppColors.slate500)),
        ]),
        trailing: PopupMenuButton<String>(
          onSelected: (a) {
            switch (a) {
              case 'open':
                _openEntry(e);
              case 'link':
                _copyLink(e.path);
              case 'download':
                _download(e);
              case 'rename':
                _rename(e);
              case 'delete':
                _delete(e);
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'open', child: Text('Mở')),
            const PopupMenuItem(value: 'link', child: Text('Sao chép liên kết')),
            if (canDownload) const PopupMenuItem(value: 'download', child: Text('Tải về')),
            if (canWrite) const PopupMenuItem(value: 'rename', child: Text('Đổi tên')),
            if (canDelete) const PopupMenuItem(value: 'delete', child: Text('Xoá', style: TextStyle(color: Color(0xFFDC2626)))),
          ],
        ),
        onTap: () => _openEntry(e),
      ),
    );
  }
}

/// Thông báo trên đầu danh sách khi mở từ liên kết: tệp được trỏ tới (có nút Tải về), không có quyền, hoặc không còn ở vị trí cũ (có nút mở thư mục cha).
class _LinkNotice {
  final String text;
  final bool warn;
  final NasEntry? entry;
  final NasShare? nearestShare;
  final String? nearestFolder;
  const _LinkNotice(this.text, {this.warn = false, this.entry, this.nearestShare, this.nearestFolder});
}

/// Hộp nhập tên thư mục mới / tên mới; trả về tên đã cắt khoảng trắng hoặc null khi huỷ.
class _NasNameDialog extends StatefulWidget {
  final String title;
  final String okLabel;
  final String initial;
  final bool isDir;
  const _NasNameDialog({required this.title, required this.okLabel, this.initial = '', this.isDir = true});

  @override
  State<_NasNameDialog> createState() => _NasNameDialogState();
}

class _NasNameDialogState extends State<_NasNameDialog> {
  late final TextEditingController _c;
  String? _error;

  @override
  void initState() {
    super.initState();
    _c = TextEditingController(text: widget.initial);
    _c.selection = TextSelection(baseOffset: 0, extentOffset: nasBaseNameEnd(widget.initial, isDir: widget.isDir));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final err = nasNameError(_c.text);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    Navigator.pop(context, _c.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _c,
          autofocus: true,
          decoration: InputDecoration(labelText: 'Tên', errorText: _error, border: const OutlineInputBorder()),
          textInputAction: TextInputAction.done,
          onChanged: (_) => _error == null ? null : setState(() => _error = null),
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
          FilledButton(onPressed: _submit, child: Text(widget.okLabel)),
        ],
      );
}
