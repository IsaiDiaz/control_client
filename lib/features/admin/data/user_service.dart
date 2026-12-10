import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

const minPasswordLength = 6;
const maxPasswordLength = 71;

const identityFields = [
  'primer_nombre',
  'segundo_nombre',
  'primer_apellido',
  'segundo_apellido',
];

class UnverifiedUserCreation implements Exception {
  UnverifiedUserCreation(this.username);
  final String username;
}

String initialUsername(Map<String, String> names, Set<String> taken) {
  final base =
      '${names['primer_nombre']!.trim().toUpperCase()}.'
      '${names['primer_apellido']!.trim()[0].toUpperCase()}'
      '${names['segundo_apellido']!.trim()[0].toUpperCase()}';
  if (!taken.contains(base)) return base;
  var suffix = 2;
  while (taken.contains('$base$suffix')) {
    suffix++;
  }
  return '$base$suffix';
}

Set<String> relationIds(RecordModel? record, String field) =>
    record == null ? {} : record.getListValue<String>(field).toSet();

Set<String> effectivePermissions(
  Set<String> inherited,
  Set<String> grants,
  Set<String> denials,
) => {...inherited, ...grants}.difference(denials);

/// Resultado confirmado de una asociación masiva a un proyecto.
class ProjectAssignmentOutcome {
  ProjectAssignmentOutcome({
    required List<String> assigned,
    required List<String> failed,
    List<String> uncertain = const [],
  }) : assigned = List.unmodifiable(assigned),
       failed = List.unmodifiable(failed),
       uncertain = List.unmodifiable(uncertain);

  final List<String> assigned, failed, uncertain;
}

class UserService {
  UserService(this.client, {this.canWrite});
  final PocketBase client;
  final bool Function()? canWrite;
  void _requireAccess() {
    if (canWrite != null && !canWrite!()) {
      throw StateError('Access unknown or revoked');
    }
  }

  Future<void> _requireAdministrator() async {
    _requireAccess();
    final actorId = client.authStore.record?.id;
    if (actorId == null) throw StateError('No authenticated actor');
    final actor = await user(actorId);
    final roleId = actor.getStringValue('rol');
    if (roleId.isEmpty ||
        (await client.collection('rol').getOne(roleId))
                .getStringValue('nombre_rol') !=
            'ADMINISTRADOR') {
      throw StateError('Administrator required');
    }
    _requireAccess();
  }

  /// Recheck server identity and effective session guard before a sensitive read.
  Future<void> requireAdministrator() =>
      _run('Export authorization', _requireAdministrator);

  Future<T> _run<T>(String operation, Future<T> Function() action) async {
    if (kDebugMode) debugPrint('[users] $operation start');
    try {
      final result = await action();
      if (kDebugMode) debugPrint('[users] $operation success');
      return result;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[users] $operation error type=${error.runtimeType}');
      }
      rethrow;
    }
  }

  Future<List<RecordModel>> listAll() => _run(
    'List',
    () => client.collection('usuario').getFullList(sort: 'nombre_usuario,id'),
  );

  /// Búsqueda por CI, los cuatro nombres, usuario y nombre de rol. El texto
  /// del usuario solo entra como parámetro de `client.filter`, nunca concatenado.
  static String searchFilter(String search) {
    if (search.trim().isEmpty) return '';
    return [
      'carnet_identidad',
      ...identityFields,
      'nombre_usuario',
      'rol.nombre_rol',
    ].map((field) => '$field ~ {:query}').join(' || ');
  }

  /// Usuarios que coinciden con [search], una página de [perPage] ordenada por
  /// usuario; `totalItems` es el total sin paginar. Con [memberIds] se limita a
  /// los miembros de un proyecto (vacío: sin miembros); `null`: todos los usuarios.
  /// shortcut: la pertenencia al proyecto se expresa con `id = ...` por cada
  /// miembro leído de `proyecto_usuario` (campos `usuario` y `proyecto`), para no
  /// depender del nombre de la relación inversa; si la base confirma ese nombre,
  /// conviene un único filtro de relación inversa.
  Future<ResultList<RecordModel>> pageUsers({
    required Set<String>? memberIds,
    required String search,
    required int page,
    int perPage = 50,
  }) => _run('Page', () {
    if (memberIds != null && memberIds.isEmpty) {
      return Future.value(ResultList(page: page, perPage: perPage));
    }
    final ids = memberIds?.toList()?..sort();
    final query = searchFilter(search);
    return client
        .collection('usuario')
        .getList(
          page: page,
          perPage: perPage,
          sort: 'nombre_usuario,id',
          filter: [
            if (ids != null)
              '(${[
                for (var i = 0; i < ids.length; i++) client.filter('id = {:id$i}', {'id$i': ids[i]}),
              ].join(' || ')})',
            if (query.isNotEmpty)
              client.filter(query, {'query': search.trim()}),
          ].join(' && '),
        );
  });

  /// Todos los usuarios con los campos mínimos: alimenta el resumen, el
  /// detector de CI repetidos y los candidatos del selector de asignación.
  Future<List<RecordModel>> census() => _run(
    'Census',
    () => client
        .collection('usuario')
        .getFullList(
          fields:
              'id,rol,carnet_identidad,nombre_usuario,${identityFields.join(',')}',
          sort: 'nombre_usuario,id',
        ),
  );

  Future<RecordModel> createGlobal({
    required Map<String, String> names,
    required String ci,
    required String role,
    required String password,
    required String passwordConfirm,
  }) => _run('Create global', () async {
    _requireAccess();
    final normalized = <String, String>{};
    for (final field in identityFields) {
      final value = (names[field] ?? '').trim().toUpperCase();
      if (value.length > 100 || (field != 'segundo_nombre' && value.isEmpty)) {
        throw FormatException('Revisa los nombres y apellidos.');
      }
      normalized[field] = value;
    }
    if (ci.trim().isEmpty || ci.length > 100) {
      throw FormatException('Revisa el CI.');
    }
    if (password.length < minPasswordLength ||
        password.length > maxPasswordLength ||
        password != passwordConfirm ||
        (ci.length >= minPasswordLength &&
            ci.length <= maxPasswordLength &&
            password != ci)) {
      throw FormatException('Revisa la contraseña inicial.');
    }
    if (role.isEmpty) throw FormatException('Selecciona un rol principal.');
    final selected = await client.collection('rol').getOne(role);
    if (selected.getStringValue('nombre_rol').isEmpty ||
        selected.getStringValue('nombre_rol').toUpperCase() ==
            'ADMINISTRADOR') {
      throw StateError('Rol principal no permitido.');
    }
    final existing = await listAll();
    final taken = existing
        .map((u) => u.getStringValue('nombre_usuario'))
        .toSet();
    for (var attempt = 0; attempt < 3; attempt++) {
      final username = initialUsername(normalized, taken);
      if (username.length > 100) {
        throw FormatException(
          'El nombre de usuario generado supera 100 caracteres.',
        );
      }
      _requireAccess();
      try {
        return await client
            .collection('usuario')
            .create(
              body: {
                ...normalized,
                'carnet_identidad': ci,
                'nombre_usuario': username,
                'rol': role,
                'password': password,
                'passwordConfirm': passwordConfirm,
              },
            );
      } on ClientException catch (e) {
        final data = e.response['data'];
        final field = data is Map ? data['nombre_usuario'] : null;
        // Only a 400 uniqueness rejection proves this POST was not committed.
        if (e.statusCode == 400 &&
            field is Map &&
            field['code'] == 'validation_not_unique') {
          taken.add(username);
          continue;
        }
        if (e.statusCode < 400 ||
            e.statusCode >= 500 ||
            e.statusCode == 408 ||
            e.statusCode == 429) {
          throw UnverifiedUserCreation(username);
        }
        rethrow;
      } catch (_) {
        throw UnverifiedUserCreation(username);
      }
    }
    throw StateError('No se pudo reservar un nombre de usuario.');
  });

  Future<List<RecordModel>> catalog(String collection) => _run(
    'Catalog $collection',
    () => client.collection(collection).getFullList(),
  );

  Future<List<RecordModel>> memberships(String userId) => _run(
    'Memberships',
    () => client
        .collection('proyecto_usuario')
        .getFullList(
          filter: client.filter('usuario = {:user}', {'user': userId}),
        ),
  );

  Future<List<RecordModel>> projectAssignments(String projectId) => _run(
    'Project assignments',
    () => client
        .collection('proyecto_usuario')
        .getFullList(
          filter: client.filter('proyecto = {:project}', {
            'project': projectId,
          }),
        ),
  );

  Future<List<RecordModel>> allAssignments() => _run(
    'All assignments',
    () => client.collection('proyecto_usuario').getFullList(),
  );

  Future<RecordModel> user(String id) =>
      _run('Detail', () => client.collection('usuario').getOne(id));

  /// Puede editar sus nombres la cuenta propia y cualquier cuenta no
  /// administradora; otra cuenta administradora queda de solo lectura.
  Future<bool> canEdit(RecordModel user) async {
    if (user.id == client.authStore.record?.id) return true;
    final roleId = user.getStringValue('rol');
    if (roleId.isEmpty) return true;
    final role = await _run(
      'Target role',
      () => client.collection('rol').getOne(roleId),
    );
    return role.getStringValue('nombre_rol') != 'ADMINISTRADOR';
  }

  /// Cambia la contraseña de otra cuenta (nunca la propia ni una administradora).
  Future<RecordModel> changePassword(
    RecordModel user,
    String password,
    String confirm,
  ) {
    if (!validPassword(password) || password != confirm) {
      throw FormatException('Revisa la nueva contraseña.');
    }
    return _setPassword(user.id, {
      'password': password,
      'passwordConfirm': confirm,
    });
  }

  /// Deja la contraseña de otra cuenta en su CI, la inicial del sistema.
  Future<RecordModel> resetPassword(RecordModel user) {
    final document = user.getStringValue('carnet_identidad');
    if (!validPassword(document)) {
      throw FormatException(
        'El CI no tiene entre $minPasswordLength y $maxPasswordLength caracteres.',
      );
    }
    return _setPassword(user.id, {
      'password': document,
      'passwordConfirm': document,
    });
  }

  static bool validPassword(String value) =>
      value.length >= minPasswordLength && value.length <= maxPasswordLength;

  Future<RecordModel> _setPassword(String userId, Map<String, String> body) =>
      _run('Password update', () async {
        _requireAccess();
        final latest = await user(userId);
        if (latest.id == client.authStore.record?.id ||
            !await canEdit(latest)) {
          throw StateError('Protected account');
        }
        _requireAccess();
        return client.collection('usuario').update(userId, body: body);
      });

  /// Contraseña propia: el servidor comprueba la actual mediante `oldPassword`
  /// en la misma actualización, sin iniciar sesión (no cuenta como intento
  /// fallido de inicio de sesión).
  Future<void> changeOwnPassword({
    required String current,
    required String password,
    required String confirm,
  }) => _run('Own password', () async {
    _requireAccess();
    if (current.isEmpty) {
      throw FormatException('Introduce tu contraseña actual.');
    }
    if (!validPassword(password) || password != confirm) {
      throw FormatException('Revisa la nueva contraseña.');
    }
    final id = client.authStore.record?.id;
    if (id == null) throw StateError('No authenticated user');
    try {
      await client
          .collection('usuario')
          .update(
            id,
            body: {
              'oldPassword': current,
              'password': password,
              'passwordConfirm': confirm,
            },
          );
    } on ClientException catch (e) {
      final data = e.response['data'];
      final old = data is Map ? data['oldPassword'] : null;
      if (e.statusCode == 400 &&
          old is Map &&
          old['code'] == 'validation_invalid_old_password') {
        throw const FormatException('Contraseña actual incorrecta.');
      }
      rethrow;
    }
  });

  Future<RecordModel> saveIdentity(
    RecordModel original,
    Map<String, String> draft, {
    String? principalRole,
  }) => _run('Identity update', () async {
    final own = original.id == client.authStore.record?.id;
    _requireAccess();
    if (!own) await _requireAdministrator();
    final latest = await user(original.id);
    if (!own && !await canEdit(latest)) throw StateError('Protected account');
    final body = <String, dynamic>{};
    for (final field in identityFields) {
      final value = (draft[field] ?? original.getStringValue(field)).trim();
      if (value.length > 100 || (field != 'segundo_nombre' && value.isEmpty)) {
        throw FormatException('Revisa los nombres y apellidos.');
      }
      if (value != original.getStringValue(field)) body[field] = value;
    }
    for (final field in ['carnet_identidad', 'nombre_usuario']) {
      final value = (draft[field] ?? original.getStringValue(field)).trim();
      if (value.isEmpty || value.length > 100) {
        throw FormatException('Revisa el CI y el nombre de usuario.');
      }
      if (value != original.getStringValue(field)) body[field] = value;
    }
    if (principalRole != null &&
        principalRole != latest.getStringValue('rol')) {
      if (own) throw StateError('No puedes cambiar tu rol principal.');
      final selected = await client.collection('rol').getOne(principalRole);
      if (selected.getStringValue('nombre_rol').isEmpty ||
          selected.getStringValue('nombre_rol') == 'ADMINISTRADOR') {
        throw StateError('Rol principal no permitido.');
      }
      body['rol'] = principalRole;
    }
    if (body.isEmpty) return latest;
    _requireAccess();
    final saved = await client
        .collection('usuario')
        .update(original.id, body: body);
    if (own && client.authStore.token.isNotEmpty) {
      client.authStore.save(client.authStore.token, saved);
    }
    return saved;
  });

  Future<void> unassignMembership({
    required String membershipId,
    required String userId,
    required String projectId,
  }) => _run('Membership removal', () async {
    await _requireAdministrator();
    if (membershipId.isEmpty || userId.isEmpty || projectId.isEmpty) {
      throw StateError('Missing membership identity');
    }
    final matches = (await memberships(userId))
        .where((m) => m.getStringValue('proyecto') == projectId)
        .toList();
    if (matches.length != 1 || matches.single.id != membershipId) {
      throw StateError('Missing or ambiguous membership');
    }
    // A denied item read is an error, never evidence that the row disappeared.
    final latest = await client
        .collection('proyecto_usuario')
        .getOne(membershipId);
    if (latest.id != membershipId ||
        latest.getStringValue('usuario') != userId ||
        latest.getStringValue('proyecto') != projectId) {
      throw StateError('Membership changed');
    }
    _requireAccess();
    await client.collection('proyecto_usuario').delete(membershipId);
  });

  Future<RecordModel> saveMembership({
    required RecordModel membership,
    required String role,
    required Set<String> grants,
    required Set<String> denials,
    bool? included,
    bool? disponible,
  }) => _run('Membership update', () async {
    _requireAccess();
    if (role.isNotEmpty) {
      final selected = await client.collection('rol').getOne(role);
      if (selected.getStringValue('nombre_rol').isEmpty ||
          selected.getStringValue('nombre_rol') == 'ADMINISTRADOR') {
        throw StateError('Invalid membership role');
      }
    }
    final body = <String, dynamic>{
      'permisos_adicionales': grants.toList()..sort(),
      'permisos_revocados': denials.toList()..sort(),
      if (role != membership.getStringValue('rol')) 'rol': role,
      // Solo estados recibidos y cambiados: nunca se escribe un valor inferido.
      if (included != null &&
          membership.data['incluido'] is bool &&
          included != membership.data['incluido'])
        'incluido': included,
      if (disponible != null &&
          membership.data['disponible'] is bool &&
          disponible != membership.data['disponible'])
        'disponible': disponible,
    };
    _requireAccess();
    return client
        .collection('proyecto_usuario')
        .update(membership.id, body: body);
  });

  /// Asocia usuarios recién importados sin rol ni permisos.
  Future<ProjectAssignmentOutcome> assignUsersToProject({
    required String projectId,
    required Set<String> userIds,
  }) => _run('Bulk membership assignment', () async {
    _requireAccess();
    if (projectId.isEmpty) throw StateError('Missing project');
    final ids = userIds.where((id) => id.isNotEmpty).toSet().toList()..sort();
    final present = <String, int>{};
    for (final m in await projectAssignments(projectId)) {
      final id = m.getStringValue('usuario');
      present[id] = (present[id] ?? 0) + 1;
    }
    final assigned = <String>{};
    final failed = <String>[];
    final uncertain = <String>{};
    for (final id in ids) {
      if ((present[id] ?? 0) > 1) {
        uncertain.add(id);
        continue;
      }
      if (present.containsKey(id)) {
        assigned.add(id);
        continue;
      }
      try {
        _requireAccess();
        await client
            .collection('proyecto_usuario')
            .create(
              body: {
                'usuario': id,
                'proyecto': projectId,
                'rol': '',
                'permisos_adicionales': <String>[],
                'permisos_revocados': <String>[],
                'habilitado': true,
                'incluido': true,
                'disponible': true,
              },
            );
        assigned.add(id);
      } on ClientException catch (e) {
        final definite =
            e.statusCode >= 400 &&
            e.statusCode < 500 &&
            e.statusCode != 408 &&
            e.statusCode != 429;
        if (definite) {
          failed.add(id);
        } else {
          uncertain.add(id);
        }
      } catch (_) {
        uncertain.add(id);
      }
    }
    if (ids.isNotEmpty) {
      try {
        final fresh = <String, int>{};
        for (final m in await projectAssignments(projectId)) {
          final id = m.getStringValue('usuario');
          fresh[id] = (fresh[id] ?? 0) + 1;
        }
        for (final id in ids) {
          if ((fresh[id] ?? 0) > 1) {
            assigned.remove(id);
            failed.remove(id);
            uncertain.add(id);
          }
        }
      } catch (_) {}
    }
    return ProjectAssignmentOutcome(
      assigned: [
        for (final id in ids)
          if (assigned.contains(id)) id,
      ],
      failed: [
        for (final id in ids)
          if (failed.contains(id)) id,
      ],
      uncertain: [for (final id in ids) if (uncertain.contains(id)) id],
    );
  });

  Future<(RecordModel, bool)> assignMembership({
    required String userId,
    required String projectId,
    required String role,
  }) => _run('Membership assignment', () async {
    _requireAccess();
    if (userId.isEmpty || projectId.isEmpty) {
      throw StateError('Missing relation');
    }
    // shortcut: preflight cannot prevent concurrent duplicates; that requires a server unique index.
    final existing = (await memberships(userId))
        .where((m) => m.getStringValue('proyecto') == projectId)
        .toList();
    if (existing.length > 1) throw StateError('Duplicate memberships');
    if (existing.isNotEmpty) return (existing.single, false);
    if (role.isNotEmpty) {
      final selected = await client.collection('rol').getOne(role);
      if (selected.getStringValue('nombre_rol').isEmpty ||
          selected.getStringValue('nombre_rol') == 'ADMINISTRADOR') {
        throw StateError('Invalid membership role');
      }
    }
    _requireAccess();
    final created = await client
        .collection('proyecto_usuario')
        .create(
          body: {
            'usuario': userId,
            'proyecto': projectId,
            'rol': role,
            'permisos_adicionales': <String>[],
            'permisos_revocados': <String>[],
            'habilitado': true,
            'incluido': true,
            'disponible': true,
          },
        );
    return (created, true);
  });
}
