import 'package:control_client/features/access/application/navigation_catalog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:control_client/features/access/presentation/navigation_menu.dart';
import 'package:control_client/features/access/presentation/session_page.dart';
import 'package:control_client/shared/data/models.dart';
import 'package:control_client/shared/widgets/coming_soon.dart';

void main() {
  test('only authorized operations appear, in agreed order with Files last', () {
    final routes = authorizedRoutes(operationRoutes, {
      'PANTALLA_ARCHIVOS',
      'PANTALLA_REVISION',
      'UNKNOWN',
    });

    expect(
      routes.map((route) => route.permission),
      ['PANTALLA_REVISION', 'PANTALLA_ARCHIVOS'],
    );
    expect(operationRoutes.last.permission, 'PANTALLA_ARCHIVOS');
    expect(adminRoutes.map((route) => route.permission), [
      'PANTALLA_PROYECTOS',
      'PANTALLA_USUARIOS',
    ]);
  });

  test('administrator navigation is limited to assigned admin and operation codes', () {
    final permissions = {
      'PANTALLA_PROYECTOS',
      'PANTALLA_USUARIOS',
      'PANTALLA_IMPRESION',
      'PANTALLA_REVISION',
    };
    expect(
      authorizedRoutes([...adminRoutes, ...operationRoutes], permissions)
          .map((route) => route.permission),
      [
        'PANTALLA_PROYECTOS',
        'PANTALLA_USUARIOS',
        'PANTALLA_IMPRESION',
        'PANTALLA_REVISION',
      ],
    );
    expect(
      authorizedRoutes([...adminRoutes, ...operationRoutes], {
        'PANTALLA_IMPRESION',
      }).map((route) => route.permission),
      ['PANTALLA_IMPRESION'],
    );
  });

  testWidgets('drawer hides empty groups and their dividers', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: SessionPage(
        onLogout: () {},
        routes: const [],
        onNavigate: (_) {},
      ),
    ));
    await tester.tap(find.byTooltip('Navegación'));
    await tester.pumpAndSettle();
    for (final header in ['Administración', 'Operación', 'Archivos']) {
      expect(find.text(header), findsNothing);
    }
    expect(find.byKey(const ValueKey('PANTALLA_REVISION')), findsNothing);
    expect(find.byType(Divider), findsNothing);
  });

  testWidgets('drawer places one divider between each non-empty group', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NavigationMenu(
          routes: [...adminRoutes, ...operationRoutes],
          onSelected: (_) {},
        ),
      ),
    ));
    expect(find.byType(Divider), findsNWidgets(2));
  });

  testWidgets('drawer keeps legacy area order with full and partial access', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NavigationMenu(
          routes: [...adminRoutes, ...operationRoutes],
          onSelected: (_) {},
        ),
      ),
    ));
    double y(Finder finder) => tester.getTopLeft(finder).dy;
    Finder tile(String code) => find.byKey(ValueKey(code));
    final order = [
      find.text('Administración'),
      tile('PANTALLA_PROYECTOS'),
      tile('PANTALLA_USUARIOS'),
      find.text('Operación'),
      tile('PANTALLA_IMPRESION'),
      tile('PANTALLA_ENTREGA_SUP'),
      tile('PANTALLA_REVISION'),
      tile('PANTALLA_DOBLADO'),
      tile('PANTALLA_ENSOBRADO'),
      tile('PANTALLA_CONTROL_CALIDAD_1'),
      tile('PANTALLA_CONTROL_CALIDAD_2'),
      tile('PANTALLA_DIVISION'),
      tile('PANTALLA_ENTREGA'),
      tile('PANTALLA_RECEPCION'),
      tile('PANTALLA_REHACER'),
      tile('PANTALLA_MONITOR'),
      tile('PANTALLA_CASOS_ESPECIALES'),
      tile('PANTALLA_ARCHIVOS'),
    ];
    for (var i = 1; i < order.length; i++) {
      expect(y(order[i]), greaterThan(y(order[i - 1])), reason: '$i');
    }
    expect(find.text('Operación'), findsOneWidget);
    for (final heading in ['PRODUCCIÓN', 'TRASPASOS', 'SEGUIMIENTO']) {
      expect(find.text(heading), findsNothing);
    }
    // Archivos is a plain entry: no heading of its own.
    expect(find.text('Archivos'), findsOneWidget);
    expect(find.byType(ExpansionTile), findsNWidgets(2));

    const partial = [
      'PANTALLA_ENTREGA_SUP',
      'PANTALLA_REVISION',
      'PANTALLA_RECEPCION',
      'PANTALLA_REHACER',
      'PANTALLA_MONITOR',
    ];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NavigationMenu(
          routes: authorizedRoutes(operationRoutes, partial.reversed.toSet()),
          selectedPermission: 'PANTALLA_REVISION',
          onSelected: (_) {},
        ),
      ),
    ));
    expect(find.text('Operación'), findsOneWidget);
    expect(find.byType(ListTile), findsNWidgets(partial.length + 1));
    for (var i = 1; i < partial.length; i++) {
      expect(y(tile(partial[i])), greaterThan(y(tile(partial[i - 1]))));
    }
    expect(tester.widget<ListTile>(tile('PANTALLA_REVISION')).selected, isTrue);
    expect(find.byType(Divider), findsNothing);
  });

  testWidgets('unbuilt areas say Próximamente in visible text', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ComingSoon())),
    );
    expect(find.text('Próximamente'), findsOneWidget);
    expect(
      find.text('Esta pantalla aún no está disponible en esta versión.'),
      findsOneWidget,
    );
    expect(find.byType(Tooltip), findsNothing);
  });

  testWidgets('logout asks first, naming the user, and only logs out on accept', (
    tester,
  ) async {
    var logouts = 0;
    const user = User(
      id: 'u1',
      username: 'ANA.PU',
      firstName: 'Ana',
      middleName: '',
      firstSurname: 'Pérez',
      secondSurname: 'Uría',
      document: '123',
      roleId: 'r1',
    );
    await tester.pumpWidget(MaterialApp(
      home: SessionPage(user: user, onLogout: () => logouts++),
    ));
    await tester.tap(find.byTooltip('Cerrar sesión'));
    await tester.pumpAndSettle();
    expect(
      find.text('¿Cerrar la sesión de Ana Pérez Uría (ANA.PU)?'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Cancelar'));
    await tester.pumpAndSettle();
    expect(logouts, 0);

    await tester.tap(find.byTooltip('Cerrar sesión'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
    await tester.pumpAndSettle();
    expect(logouts, 1);
  });

  testWidgets('account-only profile still shows role and origin', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: SessionPage(
        onLogout: () {},
        accountOnly: true,
        role: 'LAPTOP',
        roleDescription: 'principal',
      ),
    ));
    expect(find.text('Rol: LAPTOP (principal)'), findsOneWidget);
    expect(tester.widget<AppBar>(find.byType(AppBar)).centerTitle, isNull);
  });
}
