import 'package:control_client/core/app_platform.dart';
import 'package:control_client/features/auth/application/login_controller.dart';
import 'package:control_client/features/auth/data/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketbase/pocketbase.dart';

void main() {
  test('requires exactly one active project', () {
    final project = RecordModel({'id': 'project-1', 'nombre_proyecto': 'Test'});
    expect(requireSingleActiveProject([project]).id, 'project-1');
    expect(
      () => requireSingleActiveProject([]),
      throwsA(AuthFailure.noActiveProject),
    );
    expect(
      () => requireSingleActiveProject([project, project]),
      throwsA(AuthFailure.other),
    );
  });

  test(
    'membership role overrides principal role and falls back when absent',
    () {
      final user = RecordModel({'id': 'user-1', 'rol': 'principal'});
      expect(
        resolveRoleId(user, [
          RecordModel({'id': 'membership', 'rol': 'override'}),
        ]),
        'override',
      );
      expect(resolveRoleId(user, []), 'principal');
      expect(
        resolveRoleId(user, [
          RecordModel({'id': 'membership', 'rol': ''}),
        ]),
        'principal',
      );
      expect(
        () => resolveRoleId(user, [
          RecordModel({'id': 'one', 'rol': 'a'}),
          RecordModel({'id': 'two', 'rol': 'b'}),
        ]),
        throwsA(AuthFailure.other),
      );
    },
  );

  test('enforces confirmed role and platform combinations', () {
    const roles = [
      'LAPTOP',
      'ENSOBRADOR',
      'IMPRESOR',
      'SUPERVISOR',
      'ADMINISTRADOR',
    ];
    for (final role in roles) {
      expect(
        roleAllowed(AppPlatform.androidMobile, role, false),
        role != 'LAPTOP',
      );
      expect(
        roleAllowed(AppPlatform.windowsDesktop, role, true),
        role == 'LAPTOP' || role == 'ADMINISTRADOR',
      );
    }
    expect(
      roleAllowed(AppPlatform.windowsDesktop, 'ADMINISTRADOR', false),
      isFalse,
    );
    expect(
      roleAllowed(AppPlatform.unsupported, 'ADMINISTRADOR', true),
      isFalse,
    );
    expect(
      roleAllowed(AppPlatform.androidMobile, 'UNKNOWN_ROLE', false),
      isFalse,
    );
  });
}
