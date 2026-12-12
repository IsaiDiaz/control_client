class NavigationRoute {
  const NavigationRoute(this.title, this.permission);
  final String title;
  final String permission;
}

const adminRoutes = [
  NavigationRoute('Proyectos', 'PANTALLA_PROYECTOS'),
  NavigationRoute('Usuarios', 'PANTALLA_USUARIOS'),
];

const operationRoutes = [
  NavigationRoute('Impresión', 'PANTALLA_IMPRESION'),
  NavigationRoute('Entrega supervisor', 'PANTALLA_ENTREGA_SUP'),
  NavigationRoute('Revisión', 'PANTALLA_REVISION'),
  NavigationRoute('Doblado', 'PANTALLA_DOBLADO'),
  NavigationRoute('Ensobrado', 'PANTALLA_ENSOBRADO'),
  NavigationRoute('Control de calidad 1', 'PANTALLA_CONTROL_CALIDAD_1'),
  NavigationRoute('Control de calidad 2', 'PANTALLA_CONTROL_CALIDAD_2'),
  NavigationRoute('División', 'PANTALLA_DIVISION'),
  NavigationRoute('Entrega', 'PANTALLA_ENTREGA'),
  NavigationRoute('Recepción', 'PANTALLA_RECEPCION'),
  NavigationRoute('Rehacer', 'PANTALLA_REHACER'),
  NavigationRoute('Monitor', 'PANTALLA_MONITOR'),
  NavigationRoute('Casos especiales', 'PANTALLA_CASOS_ESPECIALES'),
  NavigationRoute('Archivos', 'PANTALLA_ARCHIVOS'),
];

List<NavigationRoute> authorizedRoutes(
  Iterable<NavigationRoute> routes,
  Set<String> permissionCodes,
) => routes.where((route) => permissionCodes.contains(route.permission)).toList();
