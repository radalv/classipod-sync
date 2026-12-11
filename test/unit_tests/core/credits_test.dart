import 'dart:io';

import 'package:classipod/core/constants/credits.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the About screen version matches pubspec.yaml', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    final version = line.split(':')[1].trim().split('+').first;
    expect(Credits.version, version);
  });
}
