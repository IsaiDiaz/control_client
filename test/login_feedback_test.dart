import 'dart:async';

import 'package:control_client/app.dart';
import 'package:control_client/core/app_platform.dart';
import 'package:control_client/features/auth/data/auth_service.dart';
import 'package:control_client/shared/widgets/feedback_band.dart';
import 'package:control_client/shared/widgets/mosaic_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketbase/pocketbase.dart';

class _DelayedLogin extends AuthService {
  _DelayedLogin() : super(PocketBase('http://example.invalid'));

  final pending = Completer<void>();
  int calls = 0;

  @override
  Future<void> login(String identity, String password) {
    calls++;
    return pending.future;
  }
}

void main() {
  for (final (width, reduced) in [
    (699.0, false),
    (700.0, false),
    (701.0, true),
    (1440.0, false),
  ]) {
    testWidgets('login feedback with keyboard and scaled text at $width', (
      tester,
    ) async {
      if (reduced) {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
      }
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = Size(width * 2, 640);
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final service = _DelayedLogin();
      await tester.pumpWidget(
        ControlApp(
          service: service,
          platform: AppPlatform.windowsDesktop,
          adminPageBuilder: buildAdminPage,
        ),
      );
      await tester.enterText(find.byType(TextFormField).first, 'demo');
      await tester.enterText(find.byType(TextFormField).last, 'x');
      await tester.ensureVisible(find.text('Entrar'));
      final button = find.byType(FilledButton);
      final submit = tester.widget<FilledButton>(button).onPressed!;
      submit();
      submit();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(service.calls, 1);
      expect(find.text('Iniciando sesión…'), findsOneWidget);
      expect(find.byType(MosaicLoader), findsOneWidget);
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      service.pending.completeError(AuthFailure.credentials);
      await tester.pump();
      await tester.pump();
      if (reduced) {
        expect(
          find.descendant(
            of: find.byType(FeedbackBand),
            matching: find.byType(AnimatedSize),
          ),
          findsNothing,
        );
      }
      for (final w in [701, 700, 699, 700, 801, 1129, 147, 700]) {
        tester.view.physicalSize = Size(w * 2.0, 640);
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull, reason: '$w × 320');
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Usuario o contraseña incorrectos.'), findsOneWidget);
      expect(find.byType(MosaicLoader), findsNothing);
      await tester.ensureVisible(find.text('Entrar'));
      expect(find.text('Entrar').hitTestable(), findsOneWidget);
    });
  }
}
