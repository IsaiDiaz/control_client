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
          final theme = Theme.of(context);
          return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 16,
                    children: [
                      Icon(
                        snapshot.hasError
                            ? Icons.cloud_off_outlined
                            : Icons.cloud_done_outlined,
                        size: 40,
                        color: snapshot.hasError
                            ? theme.colorScheme.error
                            : theme.colorScheme.primary,
                      ),
                      Text(
                        snapshot.hasError
                            ? 'No se pudo consultar el estado del servidor. Comprueba la conexión.'
                            : 'Servidor disponible.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
