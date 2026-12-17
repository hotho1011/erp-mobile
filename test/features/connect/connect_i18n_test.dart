import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mọi khoá i18n connect.* dùng trong code đều có đủ vi + en, và không có chữ "email" thừa trong bản dịch kênh khách', () {
    final vi = json.decode(File('assets/translations/vi.json').readAsStringSync()) as Map<String, dynamic>;
    final en = json.decode(File('assets/translations/en.json').readAsStringSync()) as Map<String, dynamic>;
    final used = <String>{};
    final re = RegExp(r"'(connect\.(?:account|chat|choice|common|entry|inbox|login|notifications|shell|invite|device|workspaces|group|remind|forward|customers|notify|owner|pick|reach|scan|share|settings|calls|case|time)\.[a-z_.A-Z0-9]*)'");
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final m in re.allMatches(f.readAsStringSync())) {
        used.add(m.group(1)!);
      }
    }
    // Tên quyền (không phải khoá dịch).
    used.removeWhere((k) => k == 'connect.inbox.view' || k == 'connect.inbox.manage' || k == 'connect.inbox.' || k == 'connect.invite.manage');
    expect(used, isNotEmpty);
    final missingVi = used.where((k) => !vi.containsKey(k)).toList()..sort();
    final missingEn = used.where((k) => !en.containsKey(k)).toList()..sort();
    expect(missingVi, isEmpty, reason: 'thiếu bản dịch vi');
    expect(missingEn, isEmpty, reason: 'thiếu bản dịch en');
    final unused = vi.keys.where((k) => k.startsWith('connect.') && !used.contains(k)).toList()..sort();
    expect(unused, isEmpty, reason: 'khoá dịch không dùng (đã dọn)');
    // Không có kênh email trong chữ hiển thị cho khách/nhân viên của kênh Connect.
    for (final e in vi.entries.where((e) => e.key.startsWith('connect.'))) {
      expect(e.value.toString().toLowerCase(), isNot(contains('email')), reason: e.key);
    }
  });
}
