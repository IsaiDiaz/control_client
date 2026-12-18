import 'package:control_client/core/app_platform.dart';
import 'package:control_client/features/auth/application/login_controller.dart';
import 'package:control_client/features/auth/data/auth_service.dart';
import 'package:control_client/shared/data/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketbase/pocketbase.dart';

void main() {
  test('requires exactly one active project', () {
    final project = Project.fromRecord(
      RecordModel({'id': 'project-1', 'nombre_proyecto': 'Test'}),
    );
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
      final user = User.fromRecord(
        RecordModel({'id': 'user-1', 'rol': 'principal'}),
      );
      expect(
        resolveRoleId(user, [
          Membership.fromRecord(RecordModel({'id': 'membership', 'rol': 'override'})),
        ]),
        'override',
      );
      expect(resolveRoleId(user, []), 'principal');
      expect(
        resolveRoleId(user, [
          Membership.fromRecord(RecordModel({'id': 'membership', 'rol': ''})),
        ]),
        'principal',
      );
      expect(
        () => resolveRoleId(user, [
          Membership.fromRecord(RecordModel({'id': 'one', 'rol': 'a'})),
          Membership.fromRecord(RecordModel({'id': 'two', 'rol': 'b'})),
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

  test('TECNICO and INVITADO sign in only from Android tablet', () {
    for (final role in ['TECNICO', 'INVITADO']) {
      expect(roleAllowed(AppPlatform.androidMobile, role, false), isTrue);
      expect(
        roleAllowed(AppPlatform.windowsDesktop, role, true),
        isFalse,
      );
      expect(
        roleAllowed(AppPlatform.macosDesktopDev, role, true),
        isFalse,
      );
      expect(roleAllowed(AppPlatform.unsupported, role, true), isFalse);
      // El nombre debe coincidir con nombre_rol: mayúsculas y sin acentos.
      expect(roleAllowed(AppPlatform.androidMobile, 'Técnico', false), isFalse);
      expect(roleAllowed(AppPlatform.androidMobile, 'invitado', false), isFalse);
    }
  });
}
