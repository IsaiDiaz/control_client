import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

const identityFields = [
  'primer_nombre',
  'segundo_nombre',
  'primer_apellido',
  'segundo_apellido',
];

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

  String listFilter(String search, String? projectId) {
    final filters = <String>[];
    if (search.isNotEmpty) {
      // PB LIKE treats % and _ as wildcards, even inside bound strings.
      final literal = search
          .replaceAll(r'\', r'\\')
          .replaceAll('%', r'\%')
          .replaceAll('_', r'\_');
      filters.add(
        client.filter(
          '(${[...identityFields, 'carnet_identidad', 'nombre_usuario'].map((f) => '$f ~ {:q}').join(' || ')})',
          {'q': '%$literal%'},
        ),
      );
    }
    if (projectId != null) {
      filters.add(
        client.filter('proyecto_usuario_via_usuario.proyecto ?= {:project}', {
          'project': projectId,
        }),
      );
    }
    return filters.join(' && ');
  }

  Future<ResultList<RecordModel>> list(
    int page,
    String search,
    String? project,
  ) => _run(
    'List',
    () => client
        .collection('usuario')
        .getList(
          page: page,
          perPage: 20,
          sort: 'nombre_usuario,id',
          filter: listFilter(search, project),
        ),
  );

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
          },
        );
    return (created, true);
  });
}
