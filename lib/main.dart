import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:pocketbase/pocketbase.dart';

import 'core/app.dart';
import 'core/app_platform.dart';
import 'features/auth/data/auth_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load();
  final baseUrl = dotenv.env['API_BASE_URL'];
  if (baseUrl == null || baseUrl.isEmpty) {
    throw StateError('API_BASE_URL is required');
  }
  runApp(
    ControlApp(
      service: AuthService(PocketBase(baseUrl)),
      platform: detectAppPlatform(),
    ),
  );
}
