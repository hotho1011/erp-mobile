import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:power_quality_analysis/features/chat/data/models/chat_models.dart';
import 'package:power_quality_analysis/features/connect/data/api/connect_http.dart';
import 'package:power_quality_analysis/features/connect/data/api/connect_parsers.dart';
import 'package:power_quality_analysis/features/connect/data/connect_chat_mapper.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_account.dart';
import 'package:power_quality_analysis/features/connect/domain/connect_account_models.dart' as m;
import 'package:power_quality_analysis/features/connect/domain/connect_repositories.dart';
import 'package:power_quality_analysis/features/connect/presentation/connect_customer_theme.dart';
import 'package:power_quality_analysis/features/connect/presentation/connect_terms_view.dart';
import 'package:power_quality_analysis/features/connect/presentation/inbox/connect_moderation.dart';
import 'package:power_quality_analysis/features/connect/presentation/settings/customer_terms_gate.dart';

const _body = '1. Phạm vi\nERP Connect là ứng dụng để bạn trao đổi.\n\n2. Dữ liệu được thu thập\n- Số điện thoại.\n- Nhật ký truy cập.';

void main() {
  group('Thoả thuận (Luật BVDLCN 2025)', () {
    test('chia khối: dòng đầu ngắn là tiêu đề, "- " là gạch đầu dòng; dòng dài một mình không thành tiêu đề', () {
      final blocks = parseConnectTerms(_body);
      expect(blocks.map((b) => b.heading), ['1. Phạm vi', '2. Dữ liệu được thu thập']);
      expect(blocks[1].lines.map((l) => (l.text, l.bullet)), [('Số điện thoại.', true), ('Nhật ký truy cập.', true)]);
      final old = parseConnectTerms('1. Tài khoản: bạn dùng số điện thoại và mật khẩu của mình để đăng nhập; không chia sẻ mật khẩu cho người khác.\n2. Doanh nghiệp: x');
      expect(old.single.heading, isNull);
      expect(old.single.lines, hasLength(2));
    });

    test('phải đồng ý lại khi phiên bản đổi hoặc chưa từng đồng ý', () {
      m.ConnectAccountMe me(String? accepted) => m.ConnectAccountMe(
        account: m.ConnectAccountProfile.fromJson(const {'id': 'a', 'displayName': 'A'}),
        terms: m.ConnectAccountTerms(version: '2026-12-25', title: 'T', body: _body, acceptedVersion: accepted),
      );
      expect(me(null).termsOutdated, isTrue);
      expect(me('2026-12-23').termsOutdated, isTrue);
      expect(me('2026-12-25').termsOutdated, isFalse);
    });

    testWidgets('màn chặn: Đồng ý gửi đúng phiên bản; Không đồng ý = đăng xuất; không lùi ra được', (tester) async {
      String? accepted;
      var declined = 0;
      final terms = m.ConnectAccountTerms(version: '2026-12-25', title: 'Thoả thuận sử dụng', body: _body);
      Future<void> open(WidgetTester tester) async {
        await tester.pumpWidget(MaterialApp(
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showConnectTermsGate(ctx, terms: terms, accept: (v) async => accepted = v, decline: () async => declined++),
              child: const Text('open'),
            ),
          ),
        ));
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
      }

      await open(tester);
      expect(find.byKey(const Key('termsGate')), findsOneWidget);
      expect(find.text('2. Dữ liệu được thu thập'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('termsGate')), findsOneWidget, reason: 'nút Back không bỏ qua được thoả thuận');
      await tester.tap(find.byKey(const Key('termsGateAgree')));
      await tester.pumpAndSettle();
      expect(accepted, '2026-12-25');
      expect(find.byKey(const Key('termsGate')), findsNothing);

      await open(tester);
      await tester.tap(find.byKey(const Key('termsGateDecline')));
      await tester.pumpAndSettle();
      expect(declined, 1);
    });
  });

  group('Khoá tài khoản khách', () {
    test('403 company_blocked: dùng câu ngắn của máy chủ; lỗi khác không phải khoá', () {
      expect(connectCompanyBlockedText(const ConnectApiException(status: 403, code: 'company_blocked', message: 'Tài khoản đã bị khoá')), 'Tài khoản đã bị khoá');
      expect(connectCompanyBlockedText(const ConnectAccountException(ConnectAccountError.companyBlocked, message: 'Tài khoản đã bị khoá')), 'Tài khoản đã bị khoá');
      expect(connectCompanyBlockedText(const ConnectApiException(status: 401)), isNull);
      expect(connectAccountErrorText(const ConnectAccountException(ConnectAccountError.companyBlocked, message: 'Tài khoản đã bị khoá')), 'Tài khoản đã bị khoá');
    });
  });

  group('Kiểm duyệt phía nhân viên', () {
    test('lý do bắt buộc, làm gọn khoảng trắng', () {
      expect(connectModerationReason('  Spam   quảng cáo '), 'Spam quảng cáo');
      expect(connectModerationReason('ab'), isNull);
      expect(connectModerationReason(null), isNull);
    });

    test('tin bị gỡ: "Tin nhắn đã bị gỡ", không lộ nội dung', () {
      final msg = parseMessage(const {'id': 'm1', 'conversationId': 'c1', 'senderId': 'cu1', 'body': '', 'isDeleted': true, 'moderated': true, 'createdAt': '2026-12-25T01:00:00Z'});
      expect(msg.moderated, isTrue);
      final chat = connectMessageToChat(msg);
      expect(chat.body, kChatModeratedText);
      expect(chat.isDeleted, isTrue);
      expect(connectMessageToChat(parseMessage(const {'id': 'm2', 'conversationId': 'c1', 'senderId': 'cu1', 'body': '', 'isDeleted': true, 'createdAt': '2026-12-25T01:00:00Z'})).body, isNot(kChatModeratedText));
    });

    test('nhật ký truy cập: đọc dòng, nhãn sự kiện, giờ dd/MM HH:mm', () {
      final e = ConnectAccessLogEntry.fromJson(const {'id': '1', 'at': '2026-12-25T02:30:00Z', 'event': 'logout', 'device': 'Windows · Chrome', 'ip': '203.0.113.5'});
      expect(e.ip, '203.0.113.5');
      expect(connectAccessEventLabel('revoked'), isNotEmpty);
      expect(connectAccessTime(DateTime(2026, 12, 25, 9, 5), now: DateTime(2026, 12, 26)), '25/12 09:05');
      expect(connectAccessTime(DateTime(2025, 1, 2, 9, 5), now: DateTime(2026, 12, 26)), '02/01/2025 09:05');
    });

    testWidgets('hộp lý do: chưa đủ lý do thì báo, đủ thì trả lý do', (tester) async {
      String? result = 'chưa';
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (ctx) => TextButton(onPressed: () async => result = await showConnectReasonDialog(ctx, title: 'Gỡ tin', confirm: 'Gỡ tin'), child: const Text('open'))),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('moderationReason')), 'x');
      await tester.tap(find.byKey(const Key('moderationConfirm')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('moderationReason')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('moderationReason')), 'Lừa đảo');
      await tester.tap(find.byKey(const Key('moderationConfirm')));
      await tester.pumpAndSettle();
      expect(result, 'Lừa đảo');
    });
  });
}
