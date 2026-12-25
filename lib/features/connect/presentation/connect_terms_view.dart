import 'package:flutter/material.dart';

/// Một khối của Thoả thuận: tiêu đề (dòng đầu, ngắn), các dòng (gạch đầu dòng "- " hoặc đoạn thường).
class ConnectTermsBlock {
  const ConnectTermsBlock({this.heading, this.lines = const []});
  final String? heading;
  final List<ConnectTermsLine> lines;
}

class ConnectTermsLine {
  const ConnectTermsLine(this.text, {this.bullet = false});
  final String text;
  final bool bullet;
}

/// Tách nội dung thoả thuận (văn bản thường Super admin nhập, web `CONNECT_DEFAULT_ACCOUNT_TERMS`): khối cách nhau dòng trống; khối nhiều dòng thì
/// dòng đầu ngắn là tiêu đề; dòng bắt đầu "- " / "• " là gạch đầu dòng. Dấu `#` đầu dòng (markdown cũ) bị bỏ.
List<ConnectTermsBlock> parseConnectTerms(String body) {
  final blocks = <ConnectTermsBlock>[];
  for (final raw in body.replaceAll('\r\n', '\n').split(RegExp(r'\n[ \t]*\n'))) {
    final lines = [for (final l in raw.split('\n')) if (l.trim().isNotEmpty) l.trim().replaceFirst(RegExp(r'^#+\s*'), '')];
    if (lines.isEmpty) continue;
    String? heading;
    if (lines.length > 1 && !_isBullet(lines.first) && lines.first.length <= 80) heading = lines.removeAt(0);
    blocks.add(ConnectTermsBlock(
      heading: heading,
      lines: [for (final l in lines) _isBullet(l) ? ConnectTermsLine(l.substring(2).trim(), bullet: true) : ConnectTermsLine(l)],
    ));
  }
  return blocks;
}

bool _isBullet(String line) => line.startsWith('- ') || line.startsWith('• ');

/// Nội dung thoả thuận đã chia khối (tiêu đề đậm, gạch đầu dòng thụt vào), chữ co giãn theo cỡ chữ máy.
class ConnectTermsBody extends StatelessWidget {
  const ConnectTermsBody({super.key, required this.body, required this.color});
  final String body;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = TextStyle(color: color, height: 1.45, fontSize: 14);
    return Column(
      key: const Key('connectTermsBody'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final b in parseConnectTerms(body)) ...[
          if (b.heading != null) Padding(padding: const EdgeInsets.only(top: 12, bottom: 4), child: Text(b.heading!, style: text.copyWith(fontWeight: FontWeight.w700, fontSize: 15))),
          for (final l in b.lines)
            Padding(
              padding: EdgeInsets.only(top: 2, bottom: 2, left: l.bullet ? 4 : 0),
              child: l.bullet
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [Text('•  ', style: text), Expanded(child: Text(l.text, style: text))],
                    )
                  : Text(l.text, style: text),
            ),
          if (b.heading == null) const SizedBox(height: 6),
        ],
      ],
    );
  }
}
