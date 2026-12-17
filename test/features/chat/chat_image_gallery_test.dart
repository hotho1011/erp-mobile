import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/features/chat/data/models/chat_models.dart';
import 'package:power_quality_analysis/features/chat/presentation/widgets/components/chat_image_gallery_screen.dart';
import 'package:power_quality_analysis/features/chat/presentation/widgets/components/chat_image_gallery_source.dart';

const _m0 = '00000000-0000-4000-8000-000000000000';
const _m1 = '00000000-0000-4000-8000-000000000001';
const _m2 = '00000000-0000-4000-8000-000000000002';
const _m3 = '00000000-0000-4000-8000-000000000003';
const _t0 = '2026-12-14T08:00:00.000Z';
const _t1 = '2026-12-15T08:00:00.000Z';
const _t2 = '2026-12-15T09:00:00.000Z';
const _t3 = '2026-12-15T10:00:00.000Z';

ChatAttachment _att(String id) => ChatAttachment(id: id, fileName: '$id.png', contentType: 'image/png', sizeBytes: 10, isImage: true);

ChatSharedItem _item(String messageId, int index, String id, String createdAt, {bool video = false}) => ChatSharedItem(
  kind: 'media',
  key: '$messageId:$index',
  messageId: messageId,
  senderId: 'u1',
  createdAt: createdAt,
  attachment: video ? ChatAttachment(id: id, fileName: '$id.mp4', contentType: 'video/mp4', sizeBytes: 10) : _att(id),
  isVideo: video,
);

ChatGalleryImage _img(String messageId, int index, String id, String createdAt) =>
    ChatGalleryImage(key: '$messageId:$index', attachment: _att(id), messageId: messageId, senderId: 'u1', createdAt: createdAt);

ChatSharedPage _page(List<ChatSharedItem> items, bool hasMore, {bool after = false}) => ChatSharedPage(
  items: items,
  hasMore: hasMore,
  nextBefore: !after && hasMore ? items.last.key : null,
  nextAfter: after && hasMore ? items.last.key : null,
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  group('hàm thuần của thư viện ảnh', () {
    test('ma trận phóng giữ nguyên điểm chạm; hệ số đọc lại đúng', () {
      final m = galleryZoomMatrix(2.5, const Offset(100, 40));
      expect(galleryScaleOf(m), closeTo(2.5, 1e-9));
      final p = MatrixUtils.transformPoint(m, const Offset(100, 40));
      expect(p.dx, closeTo(100, 1e-9));
      expect(p.dy, closeTo(40, 1e-9));
      expect(galleryScaleOf(Matrix4.identity()), 1.0);
    });

    test('thứ tự thời gian: giờ gửi, mã tin, chỉ số tệp; gộp bỏ trùng', () {
      final a = _img(_m2, 1, 'a2', _t2), b = _img(_m2, 0, 'a1', _t2), c = _img(_m1, 0, 'a0', _t1);
      expect(([a, b, c]..sort(chatGalleryCompare)).map((i) => i.attachment.id), ['a0', 'a1', 'a2']);
      expect(chatGalleryMerge([c, b], [b, a]).map((i) => i.attachment.id), ['a0', 'a1', 'a2']);
      final same = [c];
      expect(identical(chatGalleryMerge(same, [c]), same), isTrue);
    });

    test('chỉ lấy ảnh: bỏ video; chat công việc bỏ tin đã xoá', () {
      expect(chatGalleryImagesOf([_item(_m1, 0, 'i', _t1), _item(_m1, 1, 'v', _t1, video: true)]).map((i) => i.attachment.id), ['i']);
      final msgs = [
        ChatMessage(id: _m1, conversationId: 'c', senderId: 'u', body: '', attachments: [_att('x'), ChatAttachment(id: 'f', fileName: 'a.pdf', contentType: 'application/pdf')], createdAt: _t1, updatedAt: _t1),
        ChatMessage(id: _m2, conversationId: 'c', senderId: 'u', body: '', attachments: [_att('y')], isDeleted: true, createdAt: _t2, updatedAt: _t2),
      ];
      expect(chatGalleryImagesOfMessages(msgs).map((i) => i.key), ['$_m1:0']);
    });

    test('trang đầy: bỏ tin cuối, mốc quay về đầu tin; hết thì mốc null; cả trang một tin dùng mốc máy chủ', () {
      final items = [_item(_m3, 0, 'x', _t3), _item(_m2, 0, 'y', _t2), _item(_m2, 1, 'z', _t2)];
      final step = chatGalleryPageStep(_page(items, true), forward: false);
      expect(step.items.map((i) => i.key), ['$_m3:0']);
      expect(step.cursor, '$_m2:-1');
      expect(chatGalleryPageStep(_page(items, false), forward: false).cursor, isNull);
      final one = [_item(_m2, 0, 'y', _t2), _item(_m2, 1, 'z', _t2)];
      expect(chatGalleryPageStep(_page(one, true, after: true), forward: true).cursor, '$_m2:1');
    });

    test('vị trí "3 / 12", thêm "+" khi còn ảnh chưa nạp', () {
      expect(chatGalleryPosition(2, 12, false), '3 / 12');
      expect(chatGalleryPosition(2, 12, true), '3 / 12+');
    });
  });

  group('ChatConversationGallery', () {
    test('nạp hai phía từ mốc theo cả tin; bỏ video; hết thì không còn cũ/mới', () async {
      final calls = <String>[];
      final gallery = ChatConversationGallery(
        conversationId: 'c1',
        seed: [_img(_m2, 0, 'm0', _t2), _img(_m2, 1, 'm1', _t2)],
        loader: ({String? before, String? after, required int limit}) async {
          calls.add('${before ?? ''}|${after ?? ''}|$limit');
          if (before != null) return _page([_item(_m1, 0, 'o1', _t1), _item(_m1, 1, 'o2', _t1)], false);
          return _page([_item(_m3, 0, 'v', _t3, video: true), _item(_m3, 1, 'n1', _t3)], false, after: true);
        },
      );
      expect(gallery.hasOlder && gallery.hasNewer, isTrue);
      gallery.loadOlder();
      gallery.loadNewer();
      expect(gallery.loadingOlder && gallery.loadingNewer, isTrue);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(calls, ['$_m2:-1||30', '|$_m2:1|30']);
      expect(gallery.items.map((i) => i.attachment.id), ['o1', 'o2', 'm0', 'm1', 'n1']);
      expect(gallery.hasOlder || gallery.hasNewer, isFalse);
      gallery.dispose();
    });

    test('máy chủ lỗi: dừng ở phần đã có, không thử lại', () async {
      var count = 0;
      final gallery = ChatConversationGallery(
        conversationId: 'c1',
        seed: [_img(_m2, 0, 'm0', _t2)],
        loader: ({String? before, String? after, required int limit}) async {
          count++;
          return null;
        },
      );
      gallery.loadOlder();
      await Future<void>.delayed(Duration.zero);
      expect(gallery.hasOlder, isFalse);
      gallery.loadOlder();
      expect(count, 1);
      gallery.dispose();
    });

    test('tin bị cắt giữa trang được nạp lại trọn ở trang sau', () async {
      final gallery = ChatConversationGallery(
        conversationId: 'c1',
        seed: [_img(_m3, 0, 'm0', _t3)],
        loader: ({String? before, String? after, required int limit}) async {
          if (before == '$_m3:-1') return _page([_item(_m2, 0, 'o1', _t2), _item(_m1, 0, 'p1', _t1)], true);
          return _page([_item(_m1, 0, 'p1', _t1), _item(_m1, 1, 'p2', _t1)], false);
        },
      );
      gallery.loadOlder();
      await Future<void>.delayed(Duration.zero);
      expect(gallery.items.map((i) => i.attachment.id), ['o1', 'm0']);
      expect(gallery.hasOlder, isTrue);
      gallery.loadOlder();
      await Future<void>.delayed(Duration.zero);
      expect(gallery.items.map((i) => i.attachment.id), ['p1', 'p2', 'o1', 'm0']);
      gallery.dispose();
    });
  });

  group('ChatImageGalleryScreen', () {
    Future<void> open(
      WidgetTester tester,
      ChatImageGallerySource source,
      String initialId, {
      String? actionsMessageId,
      VoidCallback? onReply,
      double textScale = 1.0,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: ChatImageGalleryScreen(
            source: source,
            initialId: initialId,
            actionsMessageId: actionsMessageId,
            onReply: onReply,
            urlLoader: (a) async => 'https://kho.test/${a.id}',
          ),
        ),
      );
      await _settle(tester);
    }

    ChatLoadedGallery three() => ChatLoadedGallery(
      images: [_img(_m1, 0, 'a', _t1), _img(_m2, 0, 'b', _t2), _img(_m3, 0, 'c', _t3)],
      nameOf: (_) => 'Lan',
    );

    String position(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('galleryPosition'))).data!;

    testWidgets('bấm mũi tên chuyển ảnh theo thứ tự thời gian; đầu và cuối không có mũi tên; hiện người gửi và vị trí', (tester) async {
      await open(tester, three(), 'a');
      expect(position(tester), startsWith('1 / 3'));
      expect(find.text('Lan'), findsOneWidget);
      expect(find.byKey(const Key('galleryPrevious')), findsNothing);
      await tester.tap(find.byKey(const Key('galleryNext')));
      await _settle(tester);
      expect(position(tester), startsWith('2 / 3'));
      expect(find.byKey(const Key('galleryPrevious')), findsOneWidget);
      await tester.tap(find.byKey(const Key('galleryNext')));
      await _settle(tester);
      expect(position(tester), startsWith('3 / 3'));
      expect(find.byKey(const Key('galleryNext')), findsNothing);
      await tester.tap(find.byKey(const Key('galleryPrevious')));
      await _settle(tester);
      expect(position(tester), startsWith('2 / 3'));
    });

    testWidgets('vuốt ngang chuyển ảnh: vuốt trái = ảnh sau, vuốt phải = ảnh trước; phím mũi tên cũng được', (tester) async {
      await open(tester, three(), 'b');
      await tester.drag(find.byType(PageView), const Offset(-500, 0));
      await _settle(tester);
      expect(position(tester), startsWith('3 / 3'));
      await tester.drag(find.byType(PageView), const Offset(500, 0));
      await _settle(tester);
      expect(position(tester), startsWith('2 / 3'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await _settle(tester);
      expect(position(tester), startsWith('1 / 3'));
    });

    testWidgets('đang phóng to thì kéo ngang KHÔNG chuyển ảnh (kéo ảnh); bấm đúp thu về thì vuốt chuyển ảnh lại được', (tester) async {
      await open(tester, three(), 'b');
      expect(position(tester), startsWith('2 / 3'));
      final area = find.byType(GalleryZoomableImage);
      expect(area, findsOneWidget);
      // Bấm đúp: phóng to.
      await tester.tap(area);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(area);
      await tester.pump(const Duration(milliseconds: 50)); // khung đầu: hiệu ứng bắt đầu
      await tester.pump(const Duration(milliseconds: 400)); // chạy hết hiệu ứng
      await tester.pump(); // khung kế tiếp: màn cha dựng lại sau khi nhận báo đang phóng
      expect(tester.widget<PageView>(find.byType(PageView)).physics, isA<NeverScrollableScrollPhysics>());
      expect(find.byKey(const Key('galleryNext')), findsNothing, reason: 'đang phóng to thì ẩn mũi tên');
      // Kéo ngang khi đã phóng: vẫn ở ảnh 2.
      await tester.drag(area, const Offset(-300, 0));
      await _settle(tester);
      expect(position(tester), startsWith('2 / 3'));
      // Bấm đúp lần nữa: thu về, vuốt chuyển ảnh được.
      await tester.tap(area);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(area);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(tester.widget<PageView>(find.byType(PageView)).physics, isA<PageScrollPhysics>());
      await tester.drag(find.byType(PageView), const Offset(-500, 0));
      await _settle(tester);
      expect(position(tester), startsWith('3 / 3'));
    });

    testWidgets('chạm đầu danh sách thì nạp ảnh cũ, giữ nguyên ảnh đang xem và hiện "+" khi còn nữa', (tester) async {
      final gallery = ChatConversationGallery(
        conversationId: 'c1',
        seed: [_img(_m2, 0, 'b', _t2)],
        nameOf: (_) => 'Lan',
        loader: ({String? before, String? after, required int limit}) async {
          if (before == '$_m2:-1') return _page([_item(_m1, 0, 'a', _t1), _item(_m0, 0, 'z', _t0)], true);
          if (before != null) return _page([_item(_m0, 0, 'z', _t0), _item(_m0, 1, 'z2', _t0)], true);
          return _page([], false, after: true);
        },
      );
      await open(tester, gallery, 'b');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await _settle(tester);
      // Đang xem ảnh b, giữ nguyên dù ảnh cũ được chèn phía trước; mốc lặp (máy chủ trả lại trang cũ) thì dừng.
      expect(position(tester), startsWith('4 / 4'));
      await tester.tap(find.byKey(const Key('galleryPrevious')));
      await _settle(tester);
      expect(position(tester), startsWith('3 / 4'));
    });

    testWidgets('Trả lời chỉ hiện với ảnh của tin đã mở màn xem', (tester) async {
      var replied = 0;
      await open(tester, three(), 'b', actionsMessageId: _m2, onReply: () => replied++);
      expect(find.byKey(const Key('galleryReply')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _settle(tester);
      expect(find.byKey(const Key('galleryReply')), findsNothing);
      expect(replied, 0);
    });

    testWidgets('chữ lớn (Cá nhân hoá): thanh tiêu đề và mũi tên không tràn', (tester) async {
      await open(tester, three(), 'b', textScale: 1.8);
      expect(tester.takeException(), isNull);
      expect(position(tester), startsWith('2 / 3'));
      expect(tester.getSize(find.byKey(const Key('galleryNext'))).width, greaterThanOrEqualTo(44 * 1.5));
    });

    testWidgets('danh sách cố định (chỉ có tệp đính kèm): giữ thứ tự đưa vào, không nạp thêm', (tester) async {
      final fixed = ChatLoadedGallery(
        images: [for (var i = 0; i < 12; i++) ChatGalleryImage(key: '$i', attachment: _att('p$i'))],
        keepOrder: true,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ChatImageGalleryScreen(source: fixed, fixedOrder: true, initialId: 'p10', urlLoader: (a) async => 'https://kho.test/${a.id}'),
        ),
      );
      await _settle(tester);
      expect(position(tester), startsWith('11 / 12'));
    });
  });
}
