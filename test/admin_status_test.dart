import 'package:control_client/features/admin/data/project_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketbase/pocketbase.dart';

import 'support/provider_harness.dart';

void main() {
  testWidgets(
    'project status messages expire, reset, and stop on disposal',
    (tester) async {
      final controller = createAdminController(
        ProjectService(PocketBase('http://example.test')),
      );

      controller.message = 'first';
      await tester.pump(const Duration(seconds: 3));
      controller.message = 'second';
      await tester.pump(const Duration(seconds: 1));
      expect(controller.message, 'second');
      await tester.pump(const Duration(seconds: 3));
      expect(controller.message, isNull);

      controller.error = 'failure';
      await tester.pump(const Duration(seconds: 3));
      expect(controller.error, 'failure');
      await tester.pump(const Duration(seconds: 1));
      expect(controller.error, isNull);

      controller.message = 'disposed';
      controller.error = 'disposed';
      disposeController(controller);
      // Finish before expiry so flutter_test catches any uncancelled timers.
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
