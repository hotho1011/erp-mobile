import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;

/// Nén ảnh gửi trong chat TRƯỚC khi tải lên, như web (`chat-image-compress.ts`): cạnh dài tối đa [kChatImageMaxEdge], JPEG chất lượng
/// [kChatImageQuality]. Giải mã bằng bộ giải mã của hệ điều hành (xoay đúng theo EXIF, đọc được HEIC) rồi mã hoá lại nên mất hết EXIF/GPS.
/// Không nén: GIF, PNG/WebP động, ảnh nhỏ hơn [kChatImageSkipBytes], ảnh không giải mã được. PNG/WebP trong suốt giữ PNG (chỉ thu kích
/// thước). Nén xong không nhỏ hơn bản gốc thì gửi bản gốc. Nút "Tệp" gửi nguyên bản (không qua đây).
const int kChatImageMaxEdge = 2048;
const int kChatImageQuality = 80;
const int kChatImageSkipBytes = 300 * 1024;

/// Ảnh quá lớn thì không giải mã trên máy (dễ hết RAM): gửi nguyên, máy chủ vẫn giữ giới hạn cũ.
const int _maxSourceBytes = 40 * 1024 * 1024;
const int _maxSourcePixels = 60000000;

typedef ChatCompressedImage = ({Uint8List bytes, String fileName, String contentType});

/// Loại ảnh nén được (theo loại khai báo, không có thì theo đuôi tệp); null = không nén.
String? chatCompressibleImageType(String fileName, String contentType) {
  var type = contentType.toLowerCase().split(';').first.trim();
  if (type.isEmpty || type == 'application/octet-stream') {
    final dot = fileName.lastIndexOf('.');
    final ext = dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
    type = switch (ext) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'heic' => 'image/heic',
      'heif' => 'image/heif',
      _ => '',
    };
  }
  if (type == 'image/jpg') type = 'image/jpeg';
  const types = {'image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif'};
  return types.contains(type) ? type : null;
}

/// Có đáng thử nén không (ảnh nén được, không quá nhỏ, không quá lớn).
bool chatImageWorthCompressing({required String fileName, required String contentType, required int sizeBytes}) =>
    chatCompressibleImageType(fileName, contentType) != null && sizeBytes >= kChatImageSkipBytes && sizeBytes <= _maxSourceBytes;

/// Kích thước sau khi thu sao cho cạnh dài không quá [maxEdge] (giữ tỉ lệ, không phóng to).
({int width, int height}) fitChatImage(int width, int height, {int maxEdge = kChatImageMaxEdge}) {
  final longest = width > height ? width : height;
  if (longest <= maxEdge) return (width: width, height: height);
  final scale = maxEdge / longest;
  int side(int v) {
    final r = (v * scale).round();
    return r < 1 ? 1 : r;
  }

  return (width: side(width), height: side(height));
}

String _ascii(Uint8List bytes, int start, int length) => String.fromCharCodes(bytes.sublist(start, start + length));

/// PNG động (APNG: khúc `acTL` trước `IDAT`) hoặc WebP động (cờ ANIM trong `VP8X`), đọc từ phần đầu tệp.
bool isAnimatedChatImage(Uint8List head, String contentType) {
  if (contentType == 'image/webp') {
    return head.length >= 21 &&
        _ascii(head, 0, 4) == 'RIFF' &&
        _ascii(head, 8, 4) == 'WEBP' &&
        _ascii(head, 12, 4) == 'VP8X' &&
        (head[20] & 0x02) != 0;
  }
  if (contentType == 'image/png') {
    var offset = 8;
    while (offset + 8 <= head.length) {
      final length = (head[offset] << 24) | (head[offset + 1] << 16) | (head[offset + 2] << 8) | head[offset + 3];
      final type = _ascii(head, offset + 4, 4);
      if (type == 'acTL') return true;
      if (type == 'IDAT') return false;
      offset += 12 + length;
    }
  }
  return false;
}

/// Đổi đuôi tệp theo định dạng mới (`IMG_01.HEIC` → `IMG_01.jpg`).
String renameChatImage(String fileName, String contentType) {
  final ext = contentType == 'image/png' ? 'png' : 'jpg';
  final base = fileName.replaceFirst(RegExp(r'\.[^./\\]{1,5}$'), '');
  return '${base.isEmpty ? 'anh' : base}.$ext';
}

/// Có điểm ảnh nào trong suốt (RGBA, alpha < 255).
bool chatImageHasTransparency(Uint8List rgba) {
  for (var i = 3; i < rgba.length; i += 4) {
    if (rgba[i] < 255) return true;
  }
  return false;
}

/// Mã hoá trong isolate riêng (JPEG thuần Dart mất vài trăm ms với ảnh 2048 px): trả null khi ảnh trong suốt mà không cần thu nhỏ.
({Uint8List bytes, bool png})? _encode(({Uint8List rgba, int width, int height, bool checkAlpha, bool resized}) job) {
  final (:rgba, :width, :height, :checkAlpha, :resized) = job;
  final transparent = checkAlpha && chatImageHasTransparency(rgba);
  if (transparent && !resized) return null;
  final pixels = img.Image.fromBytes(width: width, height: height, bytes: rgba.buffer, numChannels: 4, order: img.ChannelOrder.rgba);
  return transparent
      ? (bytes: img.encodePng(pixels, level: 6), png: true)
      : (bytes: img.encodeJpg(pixels, quality: kChatImageQuality), png: false);
}

/// Bản nén của ảnh, hoặc null khi không cần/không nên nén (gửi bản gốc). Không bao giờ ném lỗi.
Future<ChatCompressedImage?> compressChatImage(List<int> source, {required String fileName, required String contentType}) async {
  final type = chatCompressibleImageType(fileName, contentType);
  if (type == null || !chatImageWorthCompressing(fileName: fileName, contentType: contentType, sizeBytes: source.length)) return null;
  final bytes = source is Uint8List ? source : Uint8List.fromList(source);
  if (isAnimatedChatImage(bytes.sublist(0, bytes.length < 256 * 1024 ? bytes.length : 256 * 1024), type)) return null;
  ui.Codec? codec;
  ui.Image? decoded;
  ui.Image? scaled;
  try {
    codec = await ui.instantiateImageCodec(bytes);
    if (codec.frameCount > 1) return null;
    decoded = (await codec.getNextFrame()).image;
    final width = decoded.width;
    final height = decoded.height;
    if (width <= 0 || height <= 0 || width * height > _maxSourcePixels) return null;
    final target = fitChatImage(width, height);
    final resized = target.width != width || target.height != height;
    var frame = decoded;
    if (resized) {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImageRect(
        decoded,
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        ui.Rect.fromLTWH(0, 0, target.width.toDouble(), target.height.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.high,
      );
      final picture = recorder.endRecording();
      scaled = await picture.toImage(target.width, target.height);
      picture.dispose();
      frame = scaled;
    }
    final data = await frame.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    if (data == null) return null;
    final rgba = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    final checkAlpha = type == 'image/png' || type == 'image/webp';
    final out = await compute(_encode, (rgba: rgba, width: target.width, height: target.height, checkAlpha: checkAlpha, resized: resized));
    if (out == null || out.bytes.isEmpty || out.bytes.length >= bytes.length) return null;
    final outType = out.png ? 'image/png' : 'image/jpeg';
    return (bytes: out.bytes, fileName: renameChatImage(fileName, outType), contentType: outType);
  } catch (_) {
    return null;
  } finally {
    scaled?.dispose();
    decoded?.dispose();
    codec?.dispose();
  }
}
