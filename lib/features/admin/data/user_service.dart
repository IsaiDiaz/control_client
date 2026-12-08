import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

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

class UserService {
  UserService(this.client, {this.canWrite});
  final PocketBase client;
  final bool Function()? canWrite;
  void _requireAccess() {
    if (canWrite != null && !canWrite!()) {
      throw StateError('Access unknown or revoked');
    }
  }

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
    if (password.length < 8 ||
        password.length > 71 ||
        password != passwordConfirm ||
        (ci.length >= 8 && ci.length <= 71 && password != ci)) {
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

  Future<bool> canEdit(RecordModel user) async {
    if (user.id == client.authStore.record?.id) return false;
    final roleId = user.getStringValue('rol');
    if (roleId.isEmpty) return true;
    final role = await _run(
      'Target role',
      () => client.collection('rol').getOne(roleId),
    );
    return role.getStringValue('nombre_rol') != 'ADMINISTRADOR';
  }

  Future<RecordModel> saveIdentity(
    RecordModel original,
    Map<String, String> draft,
  ) => _run('Identity update', () async {
    _requireAccess();
    final latest = await user(original.id);
    if (!await canEdit(latest)) throw StateError('Protected account');
    final body = <String, dynamic>{};
    for (final field in identityFields) {
      final value = draft[field]?.trim() ?? '';
      if (value.length > 100 || (field != 'segundo_nombre' && value.isEmpty)) {
        throw FormatException('Revisa los nombres y apellidos.');
      }
      if (value != original.getStringValue(field)) body[field] = value;
    }
    if (body.isEmpty) return latest;
    _requireAccess();
    return client.collection('usuario').update(original.id, body: body);
  });

  Future<RecordModel> saveMembership({
    required RecordModel membership,
    required String role,
    required Set<String> grants,
    required Set<String> denials,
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
    };
    _requireAccess();
    return client
        .collection('proyecto_usuario')
        .update(membership.id, body: body);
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
