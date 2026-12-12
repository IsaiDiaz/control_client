import 'package:flutter/material.dart';

import '../application/navigation_catalog.dart';
import '../../../shared/widgets/mosaic_mark.dart';

class NavigationMenu extends StatelessWidget {
  const NavigationMenu({
    super.key,
    required this.routes,
    required this.onSelected,
    this.selectedPermission,
  });
  final List<NavigationRoute> routes;
  final ValueChanged<NavigationRoute> onSelected;
  final String? selectedPermission;

  @override
  Widget build(BuildContext context) {
    final groups = [
      (
        'Administración',
        routes
            .where(
              (route) =>
                  route.permission == 'PANTALLA_PROYECTOS' ||
                  route.permission == 'PANTALLA_USUARIOS',
            )
            .toList(),
      ),
      (
        'Operación',
        routes
            .where(
              (route) =>
                  route.permission != 'PANTALLA_PROYECTOS' &&
                  route.permission != 'PANTALLA_USUARIOS' &&
                  route.permission != 'PANTALLA_ARCHIVOS',
            )
            .toList(),
      ),
      (
        'Archivos',
        routes
            .where((route) => route.permission == 'PANTALLA_ARCHIVOS')
            .toList(),
      ),
    ].where((group) => group.$2.isNotEmpty).toList();
    return SafeArea(
      child: ListView(
        children: [
          Container(
            color: Theme.of(context).colorScheme.primary,
            padding: const EdgeInsets.all(24),
            child: Row(
              children: [
                const MosaicMark(size: 32),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'CONTROL',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < groups.length; i++) ...[
            if (i > 0) const Divider(),
            ExpansionTile(
              title: Text(
                groups[i].$1,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              initiallyExpanded: true,
              children: [
                for (final route in groups[i].$2)
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    selectedTileColor: Theme.of(context)
                        .colorScheme
                        .primaryContainer,
                    key: ValueKey(route.permission),
                    leading: Icon(_icon(route.permission)),
                    title: Text(route.title),
                    selected: route.permission == selectedPermission,
                    onTap: () {
                      Navigator.pop(context);
                      onSelected(route);
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  IconData _icon(String permission) => switch (permission) {
    'PANTALLA_PROYECTOS' => Icons.folder_outlined,
    'PANTALLA_USUARIOS' => Icons.people_outline,
    'PANTALLA_ARCHIVOS' => Icons.attach_file,
    'PANTALLA_MONITOR' => Icons.monitor,
    'PANTALLA_IMPRESION' => Icons.print_outlined,
    'PANTALLA_ENTREGA' ||
    'PANTALLA_ENTREGA_SUP' => Icons.local_shipping_outlined,
    'PANTALLA_REVISION' ||
    'PANTALLA_CONTROL_CALIDAD_1' ||
    'PANTALLA_CONTROL_CALIDAD_2' => Icons.fact_check_outlined,
    _ => Icons.work_outline,
  };
}
