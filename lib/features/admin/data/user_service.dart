import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../../shared/account_fields.dart';
import '../../../shared/data/app_errors.dart';
import '../../../shared/data/models.dart';

export '../../../shared/permission_relations.dart';
export '../../../shared/account_fields.dart';
export '../../../shared/data/app_errors.dart';
export '../../../shared/data/models.dart';

/// Alta sin respuesta definitiva; [username] es el nombre que se intentó.
class UnverifiedUserCreation extends UnconfirmedError {
  const UnverifiedUserCreation(this.username, {super.cause});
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

/// Una página del directorio y el total filtrado sin paginar.
typedef UserListPage = ({List<User> items, int totalItems});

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

/// Cuánto se espera una respuesta antes de abandonar una solicitud.
const requestTimeout = Duration(seconds: 15);

class UserService {
  UserService(this.client, {this.canWrite});
  final PocketBase client;
  final bool Function()? canWrite;

  /// Id of the account signed in on this client, if any.
  String? get currentUserId => client.authStore.record?.id;

  void _requireAccess() {
    if (canWrite != null && !canWrite!()) {
      throw const ForbiddenError();
    }
  }

  Future<void> _requireAdministrator() async {
    _requireAccess();
    final actorId = client.authStore.record?.id;
    if (actorId == null) throw const ForbiddenError();
    final actor = await user(actorId);
    final roleId = actor.roleId;
    if (roleId.isEmpty || (await _role(roleId)).name != 'ADMINISTRADOR') {
      throw const ForbiddenError();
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
    } catch (error, stack) {
      if (kDebugMode) {
        debugPrint('[users] $operation error type=${error.runtimeType}');
      }
      Error.throwWithStackTrace(toAppError(error), stack);
    }
  }

  Future<List<User>> listAll() => _run('List', () async {
    final records = await client
        .collection('usuario')
        .getFullList(sort: 'nombre_usuario,id');
    return records.map(User.fromRecord).toList();
  });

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
  Future<UserListPage> pageUsers({
    required Set<String>? memberIds,
    required String search,
    required int page,
    int perPage = 50,
  }) => _run('Page', () async {
    if (memberIds != null && memberIds.isEmpty) {
      return (items: <User>[], totalItems: 0);
    }
    final ids = memberIds?.toList()?..sort();
    final query = searchFilter(search);
    final result = await client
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
              // Agrupado: && se aplica antes que || y limitaría solo el primer
              // campo.
              client.filter('($query)', {'query': search.trim()}),
          ].join(' && '),
        );
    return (
      items: result.items.map(User.fromRecord).toList(),
      totalItems: result.totalItems,
    );
  });

  /// Solo identificadores: la búsqueda sigue usando la semántica de PocketBase.
  Future<Set<String>> matchingIds(String search) =>
      _run('Search IDs', () async {
        final matches = await client
            .collection('usuario')
            .getFullList(
              fields: 'id',
              sort: 'id',
              filter: client.filter(searchFilter(search), {
                'query': search.trim(),
              }),
            );
        return matches.map((u) => u.id).toSet();
      });

  /// Todos los usuarios con los campos mínimos: alimenta el resumen, el
  /// detector de CI repetidos y los candidatos del selector de asignación.
  Future<List<User>> census() => _run('Census', () async {
    final records = await client
        .collection('usuario')
        .getFullList(
          fields:
              'id,rol,carnet_identidad,nombre_usuario,${identityFields.join(',')}',
          sort: 'nombre_usuario,id',
        );
    return records.map(User.fromRecord).toList();
  });

  Future<User> createGlobal({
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
        throw const ValidationError('Revisa los nombres y apellidos.');
      }
      normalized[field] = value;
    }
    if (ci.trim().isEmpty || ci.length > 100) {
      throw const ValidationError('Revisa el CI.');
    }
    if (password.length < minPasswordLength ||
        password.length > maxPasswordLength ||
        password != passwordConfirm ||
        (ci.length >= minPasswordLength &&
            ci.length <= maxPasswordLength &&
            password != ci)) {
      throw const ValidationError('Revisa la contraseña inicial.');
    }
    if (role.isEmpty) {
      throw const ValidationError('Selecciona un rol principal.');
    }
    final selected = await _role(role);
    if (selected.name.isEmpty || selected.name.toUpperCase() == 'ADMINISTRADOR') {
      throw const ValidationError('Rol principal no permitido.');
    }
    final existing = await listAll();
    final taken = existing.map((u) => u.username).toSet();
    for (var attempt = 0; attempt < 3; attempt++) {
      final username = initialUsername(normalized, taken);
      if (username.length > 100) {
        throw const ValidationError(
          'El nombre de usuario generado supera 100 caracteres.',
        );
      }
      _requireAccess();
      try {
        return User.fromRecord(
          await client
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
              ),
        );
      } catch (e) {
        final error = toAppError(e);
        // Only a uniqueness rejection proves this POST was not committed.
        if (error is ValidationError &&
            error.fields['nombre_usuario'] == 'validation_not_unique') {
          taken.add(username);
          continue;
        }
        if (!error.definite) {
          throw UnverifiedUserCreation(username, cause: e);
        }
        throw error;
      }
    }
    throw const ValidationError(
      'No se pudo reservar un nombre de usuario. Inténtalo de nuevo.',
    );
  });

  Future<List<T>> _catalog<T>(
    String collection,
    T Function(RecordModel) fromRecord,
  ) => _run('Catalog $collection', () async {
    final records = await client.collection(collection).getFullList();
    return records.map(fromRecord).toList();
  });

  Future<List<Project>> projects() =>
      _catalog('proyecto', Project.fromRecord);

  Future<List<Role>> roles() => _catalog('rol', Role.fromRecord);

  Future<List<Permission>> permissions() =>
      _catalog('permiso', Permission.fromRecord);

  Future<Role> _role(String id) async =>
      Role.fromRecord(await client.collection('rol').getOne(id));

  Future<List<Membership>> _memberships([String? filter]) async {
    final records = await client
        .collection('proyecto_usuario')
        .getFullList(filter: filter);
    return records.map(Membership.fromRecord).toList();
  }

  Future<List<Membership>> memberships(String userId) => _run(
    'Memberships',
    () => _memberships(client.filter('usuario = {:user}', {'user': userId})),
  );

  Future<List<Membership>> projectAssignments(String projectId) => _run(
    'Project assignments',
    () => _memberships(
      client.filter('proyecto = {:project}', {'project': projectId}),
    ),
  );

  Future<List<Membership>> allAssignments() =>
      _run('All assignments', _memberships);

  Future<Set<String>> occupiedMemberships(String project) =>
      _run('Project occupancy', () async {
        _requireAccess();
        final data = await client.send<Map<String, dynamic>>(
          '/api/control/proyectos/${Uri.encodeComponent(project)}/ocupacion',
          method: 'GET',
        ).timeout(requestTimeout);
        _requireAccess();
        final ids = data['ocupados'];
        if (ids is! List ||
            ids.any((id) => id is! String || id.isEmpty || id.trim() != id)) {
          throw const FormatException();
        }
        return ids.cast<String>().toSet();
      });

  Future<User> user(String id) => _run(
    'Detail',
    () async => User.fromRecord(await client.collection('usuario').getOne(id)),
  );

  /// Puede editar sus nombres la cuenta propia y cualquier cuenta no
  /// administradora; otra cuenta administradora queda de solo lectura.
  Future<bool> canEdit(User user) async {
    if (user.id == currentUserId) return true;
    final roleId = user.roleId;
    if (roleId.isEmpty) return true;
    final role = await _run('Target role', () => _role(roleId));
    return role.name != 'ADMINISTRADOR';
  }

  /// Cambia la contraseña de otra cuenta (nunca la propia ni una administradora).
  Future<User> changePassword(
    User user,
    String password,
    String confirm,
  ) {
    if (!validPassword(password) || password != confirm) {
      throw const ValidationError('Revisa la nueva contraseña.');
    }
    return _setPassword(user.id, {
      'password': password,
      'passwordConfirm': confirm,
    });
  }

  /// Deja la contraseña de otra cuenta en su CI, la inicial del sistema.
  Future<User> resetPassword(User user) {
    final document = user.document;
    if (!validPassword(document)) {
      throw const ValidationError(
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

  Future<User> _setPassword(String userId, Map<String, String> body) =>
      _run('Password update', () async {
        _requireAccess();
        final latest = await user(userId);
        if (latest.id == currentUserId || !await canEdit(latest)) {
          throw const ForbiddenError();
        }
        _requireAccess();
        return User.fromRecord(
          await client.collection('usuario').update(userId, body: body),
        );
      });

  Future<User> saveIdentity(
    User original,
    Map<String, String> draft, {
    String? principalRole,
  }) => _run('Identity update', () async {
    await _requireAdministrator();
    final latest = await user(original.id);
    if (latest.id == currentUserId || !await canEdit(latest)) {
      throw const ForbiddenError();
    }
    final body = <String, dynamic>{};
    for (final field in identityFields) {
      final value = (draft[field] ?? original.accountValue(field)).trim();
      if (value.length > 100 || (field != 'segundo_nombre' && value.isEmpty)) {
        throw const ValidationError('Revisa los nombres y apellidos.');
      }
      if (value != original.accountValue(field)) body[field] = value;
    }
    for (final field in ['carnet_identidad', 'nombre_usuario']) {
      final value = (draft[field] ?? original.accountValue(field)).trim();
      if (value.isEmpty || value.length > 100) {
        throw const ValidationError('Revisa el CI y el nombre de usuario.');
      }
      if (value != original.accountValue(field)) body[field] = value;
    }
    if (principalRole != null && principalRole != latest.roleId) {
      final selected = await _role(principalRole);
      if (selected.name.isEmpty || selected.name == 'ADMINISTRADOR') {
        throw const ValidationError('Rol principal no permitido.');
      }
      body['rol'] = principalRole;
    }
    if (body.isEmpty) return latest;
    _requireAccess();
    return User.fromRecord(
      await client.collection('usuario').update(original.id, body: body),
    );
  });

  Future<void> unassignMembership({
    required String membershipId,
    required String userId,
    required String projectId,
  }) => _run('Membership removal', () async {
    await _requireAdministrator();
    if (membershipId.isEmpty || userId.isEmpty || projectId.isEmpty) {
      throw const StaleError();
    }
    final matches = (await memberships(userId))
        .where((m) => m.projectId == projectId)
        .toList();
    if (matches.length != 1 || matches.single.id != membershipId) {
      throw const StaleError();
    }
    // A denied item read is an error, never evidence that the row disappeared.
    final latest = Membership.fromRecord(
      await client.collection('proyecto_usuario').getOne(membershipId),
    );
    if (latest.id != membershipId ||
        latest.userId != userId ||
        latest.projectId != projectId) {
      throw const StaleError();
    }
    _requireAccess();
    await client.collection('proyecto_usuario').delete(membershipId);
  });

  Future<Membership> saveMembership({
    required Membership membership,
    required String role,
    required Set<String> grants,
    required Set<String> denials,
    bool? disponible,
  }) => _run('Membership update', () async {
    _requireAccess();
    if (role.isNotEmpty) {
      final selected = await _role(role);
      if (selected.name.isEmpty || selected.name == 'ADMINISTRADOR') {
        throw const ValidationError('Rol no permitido para el proyecto.');
      }
    }
    final body = <String, dynamic>{
      'permisos_adicionales': grants.toList()..sort(),
      'permisos_revocados': denials.toList()..sort(),
      if (role != membership.roleId) 'rol': role,
      // Solo estados recibidos y cambiados: nunca se escribe un valor inferido.
      if (disponible != null &&
          membership.available != null &&
          disponible != membership.available)
        'disponible': disponible,
    };
    _requireAccess();
    return Membership.fromRecord(
      await client
          .collection('proyecto_usuario')
          .update(membership.id, body: body),
    );
  });

  /// Asocia usuarios recién importados sin rol ni permisos.
  Future<ProjectAssignmentOutcome> assignUsersToProject({
    required String projectId,
    required Set<String> userIds,
  }) => _run('Bulk membership assignment', () async {
    _requireAccess();
    if (projectId.isEmpty) throw const StaleError();
    final ids = userIds.where((id) => id.isNotEmpty).toSet().toList()..sort();
    final present = <String, int>{};
    for (final m in await projectAssignments(projectId)) {
      present[m.userId] = (present[m.userId] ?? 0) + 1;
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
                'disponible': true,
              },
            );
        assigned.add(id);
      } catch (e) {
        if (toAppError(e).definite) {
          failed.add(id);
        } else {
          uncertain.add(id);
        }
      }
    }
    if (ids.isNotEmpty) {
      try {
        final fresh = <String, int>{};
        for (final m in await projectAssignments(projectId)) {
          fresh[m.userId] = (fresh[m.userId] ?? 0) + 1;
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
      uncertain: [
        for (final id in ids)
          if (uncertain.contains(id)) id,
      ],
    );
  });

  /// [onSend] se ejecuta justo antes de la escritura: si algo falla sin que se
  /// haya ejecutado, no se envió nada.
  Future<(Membership, bool)> assignMembership({
    required String userId,
    required String projectId,
    required String role,
    void Function()? onSend,
  }) => _run('Membership assignment', () async {
    _requireAccess();
    if (userId.isEmpty || projectId.isEmpty) {
      throw const StaleError();
    }
    // shortcut: preflight cannot prevent concurrent duplicates; that requires a server unique index.
    final existing = (await memberships(userId).timeout(requestTimeout))
        .where((m) => m.projectId == projectId)
        .toList();
    if (existing.length > 1) throw const StaleError();
    if (existing.isNotEmpty) return (existing.single, false);
    if (role.isNotEmpty) {
      final selected = await _role(role);
      if (selected.name.isEmpty || selected.name == 'ADMINISTRADOR') {
        throw const ValidationError('Rol no permitido para el proyecto.');
      }
    }
    _requireAccess();
    onSend?.call();
    final created = await client
        .collection('proyecto_usuario')
        .create(
          body: {
            'usuario': userId,
            'proyecto': projectId,
            'rol': role,
            'permisos_adicionales': <String>[],
            'permisos_revocados': <String>[],
            'disponible': true,
          },
        )
        .timeout(requestTimeout);
    return (Membership.fromRecord(created), true);
  });
}
