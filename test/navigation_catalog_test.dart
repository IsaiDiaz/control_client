import 'package:control_client/features/access/application/navigation_catalog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:control_client/features/access/presentation/navigation_menu.dart';
import 'package:control_client/features/access/presentation/session_page.dart';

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
