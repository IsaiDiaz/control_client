import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../admin/data/user_service.dart';
import 'auth_service.dart';

class AccessSnapshot {
  AccessSnapshot({
    required this.user,
    required this.principalRole,
    required this.role,
    this.project,
    this.membership,
    this.assignedProjects = const [],
  });
  final RecordModel user, principalRole, role;
  final RecordModel? project, membership;
  final List<RecordModel> assignedProjects;
  bool get administrator =>
      principalRole.getStringValue('nombre_rol') == 'ADMINISTRADOR';
  bool get accountOnly => !administrator && membership == null;
  Set<String> get permissions => effectivePermissions(
    project != null && membership != null
        ? relationIds(role, 'permisos')
        : <String>{},
    relationIds(membership, 'permisos_adicionales'),
    relationIds(membership, 'permisos_revocados'),
  );
}

class AccessService {
  AccessService(this.client);
  final PocketBase client;
  void Function(Map<String, List<SubscriptionFunc>>)? _previousDisconnect;
  void Function(Map<String, List<SubscriptionFunc>>)? _disconnect;
  bool get connected => client.realtime.clientId.isNotEmpty;

  void onDisconnect(VoidCallback callback) {
    _previousDisconnect = client.realtime.onDisconnect;
    _disconnect = (subscriptions) {
      _previousDisconnect?.call(subscriptions);
      callback();
    };
    client.realtime.onDisconnect = _disconnect;
  }

  void close() {
    if (client.realtime.onDisconnect == _disconnect) {
      client.realtime.onDisconnect = _previousDisconnect;
    }
  }

  Future<UnsubscribeFunc> watch(
    String topic,
    VoidCallback callback, {
    String? filter,
  }) async {
    if (kDebugMode) debugPrint('[access] Subscribe start');
    void listener(dynamic _) => callback();
    try {
      final unsubscribe = await client.realtime.subscribe(
        topic,
        listener,
        filter: filter,
      );
      if (kDebugMode) debugPrint('[access] Subscribe success');
      return unsubscribe;
    } catch (error) {
      await client.realtime.unsubscribeByTopicAndListener(topic, listener);
      if (kDebugMode) {
        debugPrint('[access] Subscribe error type=${error.runtimeType}');
      }
      rethrow;
    }
  }

  Future<AccessSnapshot> read({
    Future<void> Function(RecordModel user, RecordModel principal)?
    onPrincipalVerified,
  }) async {
    if (kDebugMode) debugPrint('[access] Read start');
    try {
      final id = client.authStore.record?.id;
      if (id == null) throw StateError('No session');
      final user = await client.collection('usuario').getOne(id);
      final principalId = user.getStringValue('rol');
      final principal = principalId.isEmpty
          ? RecordModel()
          : await client.collection('rol').getOne(principalId);
      if (principalId.isNotEmpty &&
          principal.getStringValue('nombre_rol').isEmpty) {
        throw StateError('Missing principal role name');
      }
      // Publish verified authority before project context can fail.
      await onPrincipalVerified?.call(user, principal);
      RecordModel? project, membership;
      if (principal.getStringValue('nombre_rol') != 'ADMINISTRADOR') {
        final projects = await client
            .collection('proyecto')
            .getFullList(
              filter: 'proyecto_actual = true',
              fields: 'id,nombre_proyecto',
            );
        project = optionalSingleActiveProject(projects) == null
            ? null
            : projects.single;
        final entries = project == null
            ? <RecordModel>[]
            : await client
                  .collection('proyecto_usuario')
                  .getFullList(
                    filter: client.filter(
                      'usuario = {:user} && proyecto = {:project}',
                      {'user': id, 'project': project.id},
                    ),
                  );
        if (entries.length > 1) throw StateError('Ambiguous membership');
        membership = entries.firstOrNull;
        if (membership == null) project = null;
      }
      final assignedProjects = <RecordModel>[];
      if (project == null &&
          principal.getStringValue('nombre_rol') != 'ADMINISTRADOR') {
        final own = await client
            .collection('proyecto_usuario')
            .getFullList(
              filter: client.filter('usuario = {:user}', {'user': id}),
            );
        for (final entry in own) {
          final projectId = entry.getStringValue('proyecto');
          if (projectId.isEmpty) continue;
          try {
            assignedProjects.add(
              await client
                  .collection('proyecto')
                  .getOne(projectId, fields: 'id,nombre_proyecto'),
            );
          } on ClientException catch (error) {
            if (error.statusCode != 403 && error.statusCode != 404) rethrow;
            // The project view rule may deny a readable membership's project.
          }
        }
      }
      final roleId = resolveRoleId(user, [?membership]);
      if (roleId == null || roleId.isEmpty) throw StateError('Missing role');
      final role = roleId == principalId
          ? principal
          : await client.collection('rol').getOne(roleId);
      if (role.getStringValue('nombre_rol').isEmpty) {
        throw StateError('Missing role name');
      }
      if (principal.getStringValue('nombre_rol') != 'ADMINISTRADOR' &&
          role.getStringValue('nombre_rol') == 'ADMINISTRADOR') {
        throw StateError('Administrator membership role not allowed');
      }
      final result = AccessSnapshot(
        user: user,
        principalRole: principal,
        role: role,
        project: project,
        membership: membership,
        assignedProjects: assignedProjects,
      );
      if (kDebugMode) debugPrint('[access] Read success');
      return result;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[access] Read error type=${error.runtimeType}');
      }
      rethrow;
    }
  }

  Map<String, String?> topics(AccessSnapshot snapshot) => {
    'usuario/${snapshot.user.id}': null,
    if (snapshot.principalRole.id.isNotEmpty)
      'rol/${snapshot.principalRole.id}': null,
    'rol/${snapshot.role.id}': null,
    if (!snapshot.administrator) ...{
      'proyecto/*': client.filter('proyecto_actual = true || id = {:id}', {
        'id': snapshot.project?.id ?? '',
      }),
      'proyecto_usuario/*': client.filter('usuario = {:user}', {
        'user': snapshot.user.id,
      }),
    },
  };
}
