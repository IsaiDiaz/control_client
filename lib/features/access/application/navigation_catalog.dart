/// Side menu groups in display order. Archivos is a plain entry.
enum NavigationSection {
  administration('Administración'),
  operation('Operación'),
  files(null);

  const NavigationSection(this.group);
  final String? group;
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

/// Legacy area order, followed by Archivos.
const operationRoutes = [
  NavigationRoute(
    'Impresión',
    'PANTALLA_IMPRESION',
    NavigationSection.operation,
  ),
  NavigationRoute(
    'Entrega supervisor',
    'PANTALLA_ENTREGA_SUP',
    NavigationSection.operation,
  ),
  NavigationRoute(
    'Revisión',
    'PANTALLA_REVISION',
    NavigationSection.operation,
  ),
  NavigationRoute('Doblado', 'PANTALLA_DOBLADO', NavigationSection.operation),
  NavigationRoute(
    'Ensobrado',
    'PANTALLA_ENSOBRADO',
    NavigationSection.operation,
  ),
  NavigationRoute(
    'Control de calidad 1',
    'PANTALLA_CONTROL_CALIDAD_1',
    NavigationSection.operation,
  ),
  NavigationRoute(
    'Control de calidad 2',
    'PANTALLA_CONTROL_CALIDAD_2',
    NavigationSection.operation,
  ),
  NavigationRoute(
    'División',
    'PANTALLA_DIVISION',
    NavigationSection.operation,
  ),
  NavigationRoute('Entrega', 'PANTALLA_ENTREGA', NavigationSection.operation),
  NavigationRoute(
    'Recepción',
    'PANTALLA_RECEPCION',
    NavigationSection.operation,
  ),
  NavigationRoute('Rehacer', 'PANTALLA_REHACER', NavigationSection.operation),
  NavigationRoute('Monitor', 'PANTALLA_MONITOR', NavigationSection.operation),
  NavigationRoute(
    'Casos especiales',
    'PANTALLA_CASOS_ESPECIALES',
    NavigationSection.operation,
  ),
  NavigationRoute('Archivos', 'PANTALLA_ARCHIVOS', NavigationSection.files),
];

List<NavigationRoute> authorizedRoutes(
  Iterable<NavigationRoute> routes,
  Set<String> permissionCodes,
) => routes.where((route) => permissionCodes.contains(route.permission)).toList();
