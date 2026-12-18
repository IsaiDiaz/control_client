/// Where a route sits in the side menu, in display order. Sections that share
/// a [group] sit under one collapsible heading; [heading] is the subheading
/// inside it. A null [group] is a plain entry with no heading (Archivos).
enum NavigationSection {
  administration('Administración', null),
  production('Operación', 'Producción'),
  handover('Operación', 'Traspasos'),
  tracking('Operación', 'Seguimiento'),
  files(null, null);

  const NavigationSection(this.group, this.heading);
  final String? group;
  final String? heading;
}

class NavigationRoute {
  const NavigationRoute(this.title, this.permission, this.section);
  final String title;
  final String permission;
  final NavigationSection section;
}

const adminRoutes = [
  NavigationRoute(
    'Proyectos',
    'PANTALLA_PROYECTOS',
    NavigationSection.administration,
  ),
  NavigationRoute(
    'Usuarios',
    'PANTALLA_USUARIOS',
    NavigationSection.administration,
  ),
];

/// Process order; the menu groups them by [NavigationRoute.section].
const operationRoutes = [
  NavigationRoute(
    'Impresión',
    'PANTALLA_IMPRESION',
    NavigationSection.production,
  ),
  NavigationRoute(
    'Entrega supervisor',
    'PANTALLA_ENTREGA_SUP',
    NavigationSection.handover,
  ),
  NavigationRoute(
    'Revisión',
    'PANTALLA_REVISION',
    NavigationSection.production,
  ),
  NavigationRoute('Doblado', 'PANTALLA_DOBLADO', NavigationSection.production),
  NavigationRoute(
    'Ensobrado',
    'PANTALLA_ENSOBRADO',
    NavigationSection.production,
  ),
  NavigationRoute(
    'Control de calidad 1',
    'PANTALLA_CONTROL_CALIDAD_1',
    NavigationSection.production,
  ),
  NavigationRoute(
    'Control de calidad 2',
    'PANTALLA_CONTROL_CALIDAD_2',
    NavigationSection.production,
  ),
  NavigationRoute(
    'División',
    'PANTALLA_DIVISION',
    NavigationSection.production,
  ),
  NavigationRoute('Entrega', 'PANTALLA_ENTREGA', NavigationSection.handover),
  NavigationRoute(
    'Recepción',
    'PANTALLA_RECEPCION',
    NavigationSection.handover,
  ),
  NavigationRoute('Rehacer', 'PANTALLA_REHACER', NavigationSection.production),
  NavigationRoute('Monitor', 'PANTALLA_MONITOR', NavigationSection.tracking),
  NavigationRoute(
    'Casos especiales',
    'PANTALLA_CASOS_ESPECIALES',
    NavigationSection.tracking,
  ),
  NavigationRoute('Archivos', 'PANTALLA_ARCHIVOS', NavigationSection.files),
];

List<NavigationRoute> authorizedRoutes(
  Iterable<NavigationRoute> routes,
  Set<String> permissionCodes,
) => routes.where((route) => permissionCodes.contains(route.permission)).toList();
