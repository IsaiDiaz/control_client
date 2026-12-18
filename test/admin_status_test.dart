import 'package:control_client/core/feedback.dart';
import 'package:control_client/features/admin/data/project_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketbase/pocketbase.dart';

import 'support/provider_harness.dart';

void main() {
  testWidgets(
    'project feedback stays until the next user action',
    (tester) async {
      final controller = createAdminController(
        ProjectService(PocketBase('http://example.test')),
      );

      controller.report(const AppFeedback.error('No se guardó.'));
      await tester.pump(const Duration(minutes: 1));
      expect(controller.feedback, const AppFeedback.error('No se guardó.'));

      controller.select(null);
      expect(controller.feedback, isNull);
    },
  );

  testWidgets('an uncertain project band cannot be dismissed', (tester) async {
    final controller = createAdminController(
      ProjectService(PocketBase('http://example.test')),
    );
    const uncertain = AppFeedback.uncertain('No lo repitas.');
    controller.report(uncertain);
    controller.dismissFeedback();
    expect(controller.feedback, uncertain);

    controller.report(const AppFeedback.error('No se guardó.'));
    controller.dismissFeedback();
    expect(controller.feedback, isNull);
  });
}
