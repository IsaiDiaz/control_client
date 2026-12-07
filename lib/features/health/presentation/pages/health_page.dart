import 'package:flutter/material.dart';

import '../../../../shared/widgets/mosaic_loader.dart';

import '../../data/health_service.dart';

class HealthPage extends StatefulWidget {
  const HealthPage({super.key, required this.service});

  final HealthService service;

  @override
  State<HealthPage> createState() => _HealthPageState();
}

class _HealthPageState extends State<HealthPage> {
  late final Future<String> health = widget.service.getHealth();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Estado del servidor')),
    body: Center(
      child: FutureBuilder<String>(
        future: health,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const MosaicLoader();
          }
          if (snapshot.hasError) {
            return const Text('No se pudo consultar el estado del servidor.');
          }
          return Text(snapshot.data!);
        },
      ),
    ),
  );
}
