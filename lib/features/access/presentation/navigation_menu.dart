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
    // Visible sections in catalog order, folded into their menu groups.
    final groups =
        <String?, List<(NavigationSection, List<NavigationRoute>)>>{};
    for (final section in NavigationSection.values) {
      final visible = [
        for (final route in routes)
          if (route.section == section) route,
      ];
      if (visible.isEmpty) continue;
      groups.putIfAbsent(section.group, () => []).add((section, visible));
    }
    Widget tile(NavigationRoute route) => ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      selectedTileColor: Theme.of(context).colorScheme.primaryContainer,
      key: ValueKey(route.permission),
      leading: Icon(_icon(route.permission)),
      title: Text(route.title),
      selected: route.permission == selectedPermission,
      onTap: () {
        Navigator.pop(context);
        onSelected(route);
      },
    );
    List<Widget> sectionTiles(
      (NavigationSection, List<NavigationRoute>) entry,
    ) => [
      if (entry.$1.heading != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            entry.$1.heading!.toUpperCase(),
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              letterSpacing: .8,
            ),
          ),
        ),
      for (final route in entry.$2) tile(route),
    ];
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
          for (final (i, group) in groups.entries.indexed) ...[
            if (i > 0) const Divider(),
            if (group.key == null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final entry in group.value) ...sectionTiles(entry),
                  ],
                ),
              )
            else
              ExpansionTile(
                title: Text(
                  group.key!,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                initiallyExpanded: true,
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final entry in group.value) ...sectionTiles(entry),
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
