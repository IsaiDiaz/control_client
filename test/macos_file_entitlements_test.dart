import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final profile in ['DebugProfile', 'Release']) {
    test(
      '$profile allows reading and writing user-selected files in the sandbox',
      () {
        final entitlements = File('macos/Runner/$profile.entitlements')
            .readAsStringSync();
        expect(
          entitlements,
          matches(
            RegExp(
              r'<key>com\.apple\.security\.files\.user-selected\.read-write</key>\s*<true\s*/>',
            ),
          ),
        );
        expect(
          entitlements,
          matches(
            RegExp(
              r'<key>com\.apple\.security\.app-sandbox</key>\s*<true\s*/>',
            ),
          ),
        );
      },
    );
  }
}
