import 'dart:convert';

import 'package:control_client/core/feedback.dart';
import 'package:control_client/features/admin/application/users_controller.dart';
import 'package:control_client/features/admin/data/user_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

import 'support/provider_harness.dart';

Map<String, dynamic> membership({bool states = true}) => {
  'id': 'm',
  'usuario': 'other',
  'proyecto': 'p',
  'rol': '',
  if (states) 'disponible': true,
};

UsersController editor(
  List<http.Request> requests, {
  bool states = true,
  int patchStatus = 200,
  bool canWrite = true,
  bool confirmStates = true,
}) {
  final c = createUsersController(
    UserService(
      PocketBase(
        'http://example.test',
        httpClientFactory: () => MockClient((r) async {
          requests.add(r);
          if (r.method == 'PATCH') {
            return http.Response(
              jsonEncode({
                ...membership(states: states),
                if (confirmStates) ...jsonDecode(r.body) as Map,
              }),
              patchStatus,
            );
          }
          return http.Response(
            jsonEncode({
              'id': 'role',
              'nombre_rol': 'SUPERVISOR',
              'permisos': [],
            }),
            200,
          );
        }),
      ),
      canWrite: () => canWrite,
    ),
  );
  c.selected = User.fromRecord(RecordModel({'id': 'other', 'rol': 'role'}));
  c.roles = [
    Role.fromRecord(RecordModel({'id': 'role', 'nombre_rol': 'SUPERVISOR'})),
  ];
  c.catalogsReady = true;
  c.memberships = [Membership.fromRecord(RecordModel(membership(states: states)))];
  c.selectMembership('p');
  return c;
}

void main() {
  test('membership states are saved with the role and exceptions', () async {
    final requests = <http.Request>[];
    final c = editor(requests);
    expect(c.disponible, isTrue);
    c.setMembershipState(disponible: false);
    await c.saveMembership();
    final patch = requests.singleWhere((r) => r.method == 'PATCH');
    expect(jsonDecode(patch.body), {
      'permisos_adicionales': [],
      'permisos_revocados': [],
      'disponible': false,
    });
    expect(c.feedback[UsersSurface.membership], isNull);
    expect(noticeFor(c)?.text, 'Cambios guardados.');
    expect(c.disponible, isFalse);
    c.selectMembership('p');
    expect(c.disponible, isFalse);
    disposeController(c);
  });

  test('a save finishing after leaving the account leaves no draft', () async {
    final c = editor([]);
    c.setMembershipState(disponible: false);
    c.setOverride('extra', PermissionOverride.allow);
    final saving = c.saveMembership();
    c.discardAccountDraft();
    expect(c.disponible, isTrue);
    expect(c.grants, isEmpty);
    await saving;
    expect(c.membership!.available, isFalse);
    expect(c.membership!.grants, {'extra'});
    // El borrador sigue al registro guardado: si no, parecería sin guardar.
    expect(c.disponible, isFalse);
    expect(c.grants, {'extra'});
    disposeController(c);
  });

  test('own account: states are not saved', () async {
    final requests = <http.Request>[];
    final c = editor(requests);
    c.own = true;
    c.setMembershipState(disponible: false);
    await c.saveMembership();
    expect(requests.where((r) => r.method == 'PATCH'), isEmpty);
    disposeController(c);
  });

test('unchanged availability is not sent', () async {
    final requests = <http.Request>[];
    final c = editor(requests);
    await c.saveMembership();
    final body = jsonDecode(
      requests.singleWhere((r) => r.method == 'PATCH').body,
    ) as Map;
    expect(body, isNot(contains('disponible')));
    expect(body.keys.toSet(), {
      'permisos_adicionales',
      'permisos_revocados',
    });
    disposeController(c);
  });

  test('without administrator access states are not saved', () async {
    final requests = <http.Request>[];
    final c = editor(requests, canWrite: false);
    c.setMembershipState(disponible: false);
    await c.saveMembership();
    expect(requests.where((r) => r.method == 'PATCH'), isEmpty);
    disposeController(c);
  });

  test(
    'a failed save is not presented as success and keeps the draft',
    () async {
      final requests = <http.Request>[];
      final c = editor(requests, patchStatus: 500);
      c.setMembershipState(disponible: false);
      await c.saveMembership();
      expect(requests.where((r) => r.method == 'PATCH').length, 1);
      expect(c.feedback[UsersSurface.membership]?.kind, FeedbackKind.uncertain);
      expect(noticeFor(c), isNull);
      expect(c.disponible, isFalse);
      disposeController(c);
    },
  );

  test('states not received from the server cannot be drafted', () async {
    final requests = <http.Request>[];
    final c = editor(requests, states: false);
    c.setMembershipState(disponible: false);
    expect(c.disponible, isNull);
    await c.saveMembership();
    expect(
      (jsonDecode(
        requests.singleWhere((r) => r.method == 'PATCH').body,
      ) as Map).keys,
      isNot(contains('disponible')),
    );
    disposeController(c);
  });

  test('non-boolean states are unknown and never sent', () async {
    final requests = <http.Request>[];
    final c = editor(requests);
    c.memberships = [
      Membership.fromRecord(RecordModel({...membership(), 'disponible': 1})),
    ];
    c.selectMembership('p');
    expect(c.disponible, isNull);
    c.setMembershipState(disponible: false);
    await c.saveMembership();
    final body = jsonDecode(
      requests.singleWhere((r) => r.method == 'PATCH').body,
    ) as Map;
    expect(body, isNot(contains('disponible')));
    disposeController(c);
  });

  test('unconfirmed server result keeps draft without success', () async {
    final requests = <http.Request>[];
    final c = editor(requests, confirmStates: false);
    c.setMembershipState(disponible: false);
    await c.saveMembership();
    expect(c.feedback[UsersSurface.membership]?.kind, FeedbackKind.uncertain);
    expect(noticeFor(c), isNull);
    expect(c.disponible, isFalse);
    expect(c.membership!.available, isTrue);
    disposeController(c);
  });
}
