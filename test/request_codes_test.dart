import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The activity offers every result to each channel in turn, so a code two of them share is
/// answered by the wrong one: the export of the settings once waited for ever like that.
void main() {
  test('no two channels ask Android with the same code', () {
    final RegExp constant = RegExp(r'const val (\w*(?:_CODE|_REQUEST|REQUEST_CODE)) = (\d+)');
    final Map<String, String> owners = {};
    for (final File file in Directory('android/app/src/main/kotlin')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.kt'))) {
      for (final Match match in constant.allMatches(file.readAsStringSync())) {
        final String name = '${file.uri.pathSegments.last} ${match[1]}';
        expect(owners[match[2]!], isNull, reason: '$name and ${owners[match[2]!]} are both ${match[2]}');
        owners[match[2]!] = name;
      }
    }
    expect(owners.length, greaterThanOrEqualTo(7));
  });
}
