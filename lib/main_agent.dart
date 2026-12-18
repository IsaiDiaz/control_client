// Dev-only entrypoint for agent-driven UI automation.
// Run: flutter run -d linux -t lib/main_agent.dart
// Never use for release builds: it exposes the flutter_driver extension.
// flutter_driver is a dev dependency on purpose: only this dev entrypoint uses it.
// ignore: depend_on_referenced_packages
import 'package:flutter_driver/driver_extension.dart';

import 'main.dart' as app;

Future<void> main() async {
  enableFlutterDriverExtension();
  await app.main();
}
