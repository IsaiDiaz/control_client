import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../admin/data/user_service.dart';
import 'auth_service.dart';

class InvalidProjectRole extends StateError {
  InvalidProjectRole() : super('Invalid project role');
}

class AccessSnapshot {
  AccessSnapshot({
    required this.user,
    required this.principalRole,
    required this.role,
    this.project,
    this.membership,
    this.assignedProjects = const [],
    this.projectIds = const [],
    this.projectHasBase = true,
  });
  final RecordModel user, principalRole, role;
  final RecordModel? project, membership;
  final List<RecordModel> assignedProjects;
  final List<String> projectIds;
  final bool projectHasBase;
  bool get administrator =>
      principalRole.getStringValue('nombre_rol') == 'ADMINISTRADOR';
  bool get accountOnly =>
      !administrator &&
      (membership == null || project == null || !projectHasBase);
  Set<String> get permissions {
    if (project == null || membership == null || !projectHasBase) {
      return const {};
    }
    return effectivePermissions(
      relationIds(role, 'permisos'),
      relationIds(membership, 'permisos_adicionales'),
      relationIds(membership, 'permisos_revocados'),
    );
  }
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

  Future<UnsubscribeFunc> watchProjectReset(
    String userId,
    void Function(String projectId) callback,
  ) async {
    if (kDebugMode) debugPrint('[access] Reset signal subscribe start');
    void listener(dynamic event) {
      final payload = event.jsonData();
      final projectId = payload['projectId'];
      if (payload['action'] == 'project_reset' &&
          projectId is String &&
          projectId.isNotEmpty) {
        callback(projectId);
      }
    }

    try {
      final unsubscribe = await client.realtime.subscribe(
        'project_reset/$userId',
        listener,
      );
      if (kDebugMode) debugPrint('[access] Reset signal subscribe success');
      return unsubscribe;
    } catch (error) {
      await client.realtime.unsubscribeByTopicAndListener(
        'project_reset/$userId',
        listener,
      );
      if (kDebugMode) {
        debugPrint(
          '[access] Reset signal subscribe error type=${error.runtimeType}',
        );
      }
      rethrow;
    }
  }

  Future<AccessSnapshot> read({
    String? selectedProjectId,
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
      final assignedProjects = <RecordModel>[];
      final projectIds = <String>[];
      var projectHasBase = false;
      if (principal.getStringValue('nombre_rol') != 'ADMINISTRADOR') {
        final own = await client
            .collection('proyecto_usuario')
            .getFullList(
              filter: client.filter('usuario = {:user}', {'user': id}),
            );
        final seen = <String>{};
        for (final entry in own) {
          final projectId = entry.getStringValue('proyecto');
          if (entry.getStringValue('usuario') != id ||
              projectId.isEmpty ||
              !seen.add(projectId)) {
            throw StateError('Invalid or ambiguous membership');
          }
          projectIds.add(projectId);
          final assigned = await client
              .collection('proyecto')
              .getOne(projectId, fields: 'id,nombre_proyecto');
          if (assigned.id != projectId) throw StateError('Invalid project');
          final butacas = await client
              .collection('butaca')
              .getList(
                page: 1,
                perPage: 1,
                filter: client.filter('proyecto = {:project}', {
                  'project': projectId,
                }),
                fields: 'id',
              );
          final hasBase = butacas.totalItems > 0;
          if (hasBase) assignedProjects.add(assigned);
          if (projectId == selectedProjectId) {
            project = assigned;
            membership = entry;
            projectHasBase = hasBase;
          }
        }
      }
      final roleId = resolveRoleId(user, [?membership]);
      if (roleId == null || roleId.isEmpty) throw StateError('Missing role');
      RecordModel role;
      try {
        role = roleId == principalId
            ? principal
            : await client.collection('rol').getOne(roleId);
      } on ClientException catch (error) {
        if (membership != null &&
            (error.statusCode == 403 || error.statusCode == 404)) {
          throw InvalidProjectRole();
        }
        rethrow;
      }
      if (role.getStringValue('nombre_rol').isEmpty) {
        if (membership != null && roleId != principalId) {
          throw InvalidProjectRole();
        }
        throw StateError('Missing role name');
      }
      if (principal.getStringValue('nombre_rol') != 'ADMINISTRADOR' &&
          role.getStringValue('nombre_rol') == 'ADMINISTRADOR') {
        throw InvalidProjectRole();
      }
      final result = AccessSnapshot(
        user: user,
        principalRole: principal,
        role: role,
        project: project,
        membership: membership,
        assignedProjects: assignedProjects,
        projectIds: projectIds,
        projectHasBase: projectHasBase,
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
      for (final project in snapshot.assignedProjects)
        'proyecto/${project.id}': null,
      if (snapshot.projectIds.isNotEmpty)
        'butaca/*': client.filter(
          [
            for (var i = 0; i < snapshot.projectIds.length; i++)
              'proyecto = {:project$i}',
          ].join(' || '),
          {
            for (var i = 0; i < snapshot.projectIds.length; i++)
              'project$i': snapshot.projectIds[i],
          },
        ),
      'proyecto_usuario/*': client.filter('usuario = {:user}', {
        'user': snapshot.user.id,
      }),
    },
  };
}
