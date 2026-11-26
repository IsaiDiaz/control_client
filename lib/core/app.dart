import 'package:flutter/material.dart';

import '../features/auth/data/auth_service.dart';
import '../features/auth/presentation/login_page.dart';
import 'theme/app_theme.dart';

class ControlApp extends StatelessWidget {
  const ControlApp({super.key, required this.service});

  final AuthService service;

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: appTheme,
    home: LoginPage(service: service),
  );
}
