import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:power_quality_analysis/features/chat/data/services/chat_image_compress.dart';

Uint8List _bytes(List<Object> parts) {
  final out = <int>[];
  for (final part in parts) {
    if (part is String) {
      out.addAll(part.codeUnits);
    } else {
      out.addAll(part as List<int>);
    }
  }
  return Uint8List.fromList(out);
}

List<Object> _pngChunk(String type, int length) => [
      [0, 0, (length >> 8) & 0xff, length & 0xff],
      type,
      List<int>.filled(length, 0),
      [0, 0, 0, 0],
    ];

const _pngSignature = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

/// Ảnh nhiễu (khó nén) để tệp đủ lớn; [orientation] ghi vào EXIF kèm toạ độ GPS giả.
Uint8List _noisyJpeg(int width, int height, {int? orientation}) {
  final random = Random(7);
  final image = img.Image(width: width, height: height);
  for (final pixel in image) {
    pixel
      ..r = random.nextInt(256)
      ..g = random.nextInt(256)
      ..b = random.nextInt(256);
  }
  if (orientation != null) image.exif.imageIfd.orientation = orientation;
  image.exif.gpsIfd['GPSLatitudeRef'] = img.IfdValueAscii('N');
  return img.encodeJpg(image, quality: 95);
}

bool _hasExif(Uint8List jpeg) {
  for (var i = 0; i + 10 < jpeg.length && i < 4096; i++) {
    if (jpeg[i] == 0xFF && jpeg[i + 1] == 0xE1 && String.fromCharCodes(jpeg.sublist(i + 4, i + 8)) == 'Exif') return true;
  }
  return false;
}

void main() {
  group('nén ảnh chat: quy tắc', () {
    test('thu cạnh dài về 2048, giữ tỉ lệ, không phóng to', () {
      expect(fitChatImage(4000, 3000), (width: 2048, height: 1536));
      expect(fitChatImage(3000, 4000), (width: 1536, height: 2048));
      expect(fitChatImage(1200, 800), (width: 1200, height: 800));
      expect(fitChatImage(10000, 3), (width: 2048, height: 1));
    });

    test('loại nén được: JPEG/PNG/WebP/HEIC; GIF, video, tệp khác thì không', () {
      expect(chatCompressibleImageType('a.jpg', 'image/jpeg'), 'image/jpeg');
      expect(chatCompressibleImageType('a.JPG', ''), 'image/jpeg');
      expect(chatCompressibleImageType('a.heic', 'application/octet-stream'), 'image/heic');
      expect(chatCompressibleImageType('a.gif', 'image/gif'), isNull);
      expect(chatCompressibleImageType('a.mp4', 'video/mp4'), isNull);
      expect(chatCompressibleImageType('a.pdf', 'application/pdf'), isNull);
      expect(chatImageWorthCompressing(fileName: 'a.jpg', contentType: 'image/jpeg', sizeBytes: 100 * 1024), isFalse);
      expect(chatImageWorthCompressing(fileName: 'a.jpg', contentType: 'image/jpeg', sizeBytes: 2 * 1024 * 1024), isTrue);
    });

    test('nhận ra WebP/PNG động', () {
      Uint8List webp(int flags) => _bytes(['RIFF', [0, 0, 0, 0], 'WEBP', 'VP8X', [10, 0, 0, 0], [flags]]);
      expect(isAnimatedChatImage(webp(0x02), 'image/webp'), isTrue);
      expect(isAnimatedChatImage(webp(0x10), 'image/webp'), isFalse);
      final apng = _bytes([_pngSignature, ..._pngChunk('IHDR', 13), ..._pngChunk('acTL', 8), ..._pngChunk('IDAT', 4)]);
      final still = _bytes([_pngSignature, ..._pngChunk('IHDR', 13), ..._pngChunk('IDAT', 4)]);
      expect(isAnimatedChatImage(apng, 'image/png'), isTrue);
      expect(isAnimatedChatImage(still, 'image/png'), isFalse);
    });

    test('đổi đuôi tệp, dò trong suốt', () {
      expect(renameChatImage('IMG_0001.HEIC', 'image/jpeg'), 'IMG_0001.jpg');
      expect(renameChatImage('chup.webp', 'image/png'), 'chup.png');
      expect(renameChatImage('.png', 'image/jpeg'), 'anh.jpg');
      expect(chatImageHasTransparency(Uint8List.fromList([1, 2, 3, 255, 4, 5, 6, 255])), isFalse);
      expect(chatImageHasTransparency(Uint8List.fromList([1, 2, 3, 255, 4, 5, 6, 0])), isTrue);
    });

    test('ảnh nhỏ, GIF: gửi nguyên (null)', () async {
      expect(await compressChatImage(Uint8List(1000), fileName: 'a.jpg', contentType: 'image/jpeg'), isNull);
      expect(await compressChatImage(Uint8List(500 * 1024), fileName: 'a.gif', contentType: 'image/gif'), isNull);
    });
  });

  group('nén ảnh chat: giải mã thật', () {
    testWidgets('ảnh lớn: thu về 2048 px, JPEG, bỏ EXIF/GPS; xoay đúng theo EXIF', (tester) async {
      await tester.runAsync(() async {
        final source = _noisyJpeg(3000, 2000, orientation: 6);
        expect(_hasExif(source), isTrue);
        final out = await compressChatImage(source, fileName: 'IMG_0001.jpeg', contentType: 'image/jpeg');
        expect(out, isNotNull);
        expect(out!.contentType, 'image/jpeg');
        expect(out.fileName, 'IMG_0001.jpg');
        expect(out.bytes.length, lessThan(source.length));
        expect(_hasExif(out.bytes), isFalse);
        final decoded = img.decodeJpg(out.bytes)!;
        // EXIF hướng 6 = xoay 90°: ảnh 3000×2000 hiện dọc 2000×3000, thu về 1365×2048.
        expect((decoded.width, decoded.height), (1365, 2048));
      });
    });

    testWidgets('lỗi giải mã (không phải ảnh thật): gửi nguyên', (tester) async {
      await tester.runAsync(() async {
        final junk = Uint8List.fromList(List<int>.generate(400 * 1024, (i) => i % 251));
        expect(await compressChatImage(junk, fileName: 'x.jpg', contentType: 'image/jpeg'), isNull);
      });
    });
  });
}
