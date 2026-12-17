import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../../core/i18n/app_i18n.dart';
import '../../domain/connect_links.dart';
import '../connect_style.dart';

/// Quét QR / nhập mã trong app. Giao diện cắm được: bản mặc định cho DÁN link hoặc gõ mã ngắn (dùng được mọi máy, không cần quyền camera);
/// bản quét bằng camera (thư viện nhận QR) gắn vào đây khi đã kiểm tra build gốc trên máy thật. Khách quét QR mời bằng camera điện thoại
/// vẫn mở thẳng app qua App Links/Universal Links.
abstract class ConnectQrScanner {
  /// Trả nội dung quét được (link hoặc mã), null nếu huỷ.
  Future<String?> scan(BuildContext context, {required String title, required String hint});
}

class PasteConnectQrScanner implements ConnectQrScanner {
  const PasteConnectQrScanner();

  @override
  Future<String?> scan(BuildContext context, {required String title, required String hint}) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => _PasteDialog(title: title, hint: hint),
    );
  }
}

class _PasteDialog extends StatefulWidget {
  const _PasteDialog({required this.title, required this.hint});
  final String title;
  final String hint;

  @override
  State<_PasteDialog> createState() => _PasteDialogState();
}

class _PasteDialogState extends State<_PasteDialog> {
  final _ctl = TextEditingController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const Key('scanInput'),
        controller: _ctl,
        autofocus: true,
        autocorrect: false,
        decoration: ConnectStyle.field(widget.hint),
        onSubmitted: (v) => Navigator.pop(context, v.trim()),
      ),
      actions: [
        TextButton(style: TextButton.styleFrom(minimumSize: const Size(48, 48)), onPressed: () => Navigator.pop(context), child: Text('connect.common.cancel'.tr())),
        TextButton(
          key: const Key('scanOk'),
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => Navigator.pop(context, _ctl.text.trim()),
          child: Text('connect.common.continue'.tr()),
        ),
      ],
    );
  }
}

/// Quét QR bằng camera TRONG app (mời khách, ghép thiết bị). Camera chỉ được xin quyền lúc màn quét mở; từ chối/không có camera thì còn nút "Dán link".
class CameraConnectQrScanner implements ConnectQrScanner {
  const CameraConnectQrScanner();

  @override
  Future<String?> scan(BuildContext context, {required String title, required String hint}) {
    return Navigator.of(context).push<String>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => ConnectScanPage(title: title, hint: hint)));
  }
}

class ConnectScanPage extends StatefulWidget {
  const ConnectScanPage({super.key, required this.title, required this.hint});
  final String title;
  final String hint;

  @override
  State<ConnectScanPage> createState() => _ConnectScanPageState();
}

class _ConnectScanPageState extends State<ConnectScanPage> {
  final MobileScannerController _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode], autoStart: true);
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _finish(String? value) {
    if (_done) return;
    _done = true;
    Navigator.of(context).pop(value);
  }

  Future<void> _paste() async {
    final v = await const PasteConnectQrScanner().scan(context, title: widget.title, hint: widget.hint);
    if (v != null && v.isNotEmpty) _finish(v);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title),
        leading: IconButton(constraints: const BoxConstraints(minWidth: 48, minHeight: 48), icon: const Icon(Icons.close_rounded), onPressed: () => _finish(null)),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              for (final b in capture.barcodes) {
                final v = b.rawValue;
                if (v != null && v.isNotEmpty) {
                  _finish(v);
                  return;
                }
              }
            },
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('connect.scan.no_camera'.tr(), key: const Key('scanNoCamera'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 16 + MediaQuery.of(context).padding.bottom,
            child: FilledButton.icon(
              key: const Key('scanPaste'),
              style: FilledButton.styleFrom(backgroundColor: Colors.white24, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(ConnectStyle.touch)),
              icon: const Icon(Icons.link_rounded),
              label: Text('connect.scan.paste'.tr()),
              onPressed: _paste,
            ),
          ),
        ],
      ),
    );
  }
}

/// Dựng ô camera quét QR nhúng trong màn: [onCode] nhận nội dung quét được; [active] = false thì tạm dừng camera (màn khác đang phủ).
typedef ConnectCameraBuilder = Widget Function(BuildContext context, {required ValueChanged<String> onCode, required bool active});

/// Điểm cấp bộ quét (thay được khi test). Mặc định quét bằng camera.
class ConnectScanners {
  ConnectScanners._();
  static ConnectQrScanner scanner = const CameraConnectQrScanner();

  static Widget _defaultCamera(BuildContext context, {required ValueChanged<String> onCode, required bool active}) =>
      ConnectCameraView(onCode: onCode, active: active);

  static ConnectCameraBuilder cameraBuilder = _defaultCamera;
}

/// Ô camera nhúng (mobile_scanner). Quyền camera do hệ điều hành hỏi lúc ô này dựng lần đầu (khách vừa chọn "Khách hàng").
/// Bị từ chối / không có camera: hiện lời ngắn + "Thử lại"; khách vẫn dán link được ở dưới.
class ConnectCameraView extends StatefulWidget {
  const ConnectCameraView({super.key, required this.onCode, this.active = true});
  final ValueChanged<String> onCode;
  final bool active;

  @override
  State<ConnectCameraView> createState() => _ConnectCameraViewState();
}

class _ConnectCameraViewState extends State<ConnectCameraView> {
  final MobileScannerController _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode], autoStart: true);
  String? _last;
  DateTime _lastAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void didUpdateWidget(ConnectCameraView old) {
    super.didUpdateWidget(old);
    if (old.active == widget.active) return;
    if (widget.active) {
      _controller.start().catchError((_) {});
    } else {
      _controller.stop().catchError((_) {});
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: MobileScanner(
        controller: _controller,
        onDetect: (capture) {
          if (!widget.active) return;
          for (final b in capture.barcodes) {
            final v = b.rawValue;
            if (v == null || v.isEmpty) continue;
            // Cùng một mã liên tục trong 2 giây: chỉ báo một lần.
            final now = DateTime.now();
            if (v == _last && now.difference(_lastAt) < const Duration(seconds: 2)) return;
            _last = v;
            _lastAt = now;
            widget.onCode(v);
            return;
          }
        },
        errorBuilder: (context, error) => Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.no_photography_outlined, color: Colors.white70, size: 36),
                const SizedBox(height: 8),
                Text('connect.scan.no_camera'.tr(), key: const Key('scanNoCamera'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 14)),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(48, 48)),
                  onPressed: () => _controller.start().catchError((_) {}),
                  child: Text('connect.common.retry'.tr()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Chuẩn hoá nội dung quét/dán thành [ConnectLink]: nhận link đầy đủ, hoặc cặp `mã-dn/mã-mời` gõ tay.
ConnectLink? connectLinkFromScan(String raw) {
  final t = raw.trim();
  if (t.isEmpty) return null;
  final direct = ConnectLink.tryParse(t);
  if (direct != null) return direct;
  final parts = t.split(RegExp(r'[/\s]+')).where((e) => e.isNotEmpty).toList();
  if (parts.length == 2) return ConnectLink.tryParse('${ConnectLink.customScheme}://${ConnectLink.customHost}/${parts[0]}/${ConnectLink.inviteSegment}/${parts[1]}');
  return null;
}
