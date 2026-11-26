import 'package:flutter/material.dart';

import '../features/health/data/health_service.dart';
import '../features/health/presentation/pages/health_page.dart';

class ControlApp extends StatelessWidget {
  const ControlApp({super.key, required this.service});

  final HealthService service;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: HealthPage(service: service),
  );
}
