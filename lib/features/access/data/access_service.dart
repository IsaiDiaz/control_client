import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../auth/data/auth_service.dart';
import '../../../shared/permission_relations.dart';

class InvalidProjectRole extends StateError {
  InvalidProjectRole() : super('Invalid project role');
}

List<String> _permissionIds(Object? value) {
  final ids = value is String ? jsonDecode(value) : value;
  if (ids is! List ||
      ids.any((id) => id is! String || id.isEmpty || id.trim() != id)) {
    throw StateError('Invalid permission relation');
  }
  return ids.cast<String>();
}

@visibleForTesting
bool isOptionalResetSubscriptionDenied(Object error) =>
    error is ClientException && error.statusCode == 403;

class AccessSnapshot {
  AccessSnapshot({
    required this.user,
    required this.principalRole,
    required this.role,
    this.project,
    this.membership,
    this.assignedProjects = const [],
    this.projectIds = const [],
    this.projectHasBase = false,
    this.permissionCodes = const {},
  });
  final RecordModel user, principalRole, role;
  final RecordModel? project, membership;
  final List<RecordModel> assignedProjects;
  final List<String> projectIds;
  final bool projectHasBase;
  final Set<String> permissionCodes;
  bool get administrator =>
      principalRole.getStringValue('nombre_rol') == 'ADMINISTRADOR';
  bool get accountOnly =>
      !administrator && (membership == null || project == null);
  Set<String> get permissions {
    if (administrator) return relationIds(principalRole, 'permisos');
    if (accountOnly) return const {};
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
  // Keep the shared client's auth/transport, but never reuse another session's SSE map.
  late final _realtime = RealtimeService(client);
  bool get connected => _realtime.clientId.isNotEmpty;
  bool _subscriptionsLost = false;
  bool get subscriptionsLost => _subscriptionsLost;

  void onDisconnect(VoidCallback callback) {
    _realtime.onDisconnect = (_) => callback();
  }

  void close() {
    _realtime.onDisconnect = null;
  }

  // Join the SDK's reconnect POST, retrying optional reset separately only
  // after the server has acknowledged the mandatory topics.
  Future<void> resumeRequiredTopics() =>
      _realtime.unsubscribeByPrefix('project_reset/');

  Future<UnsubscribeFunc> _subscribe(
    String topic,
    SubscriptionFunc listener, {
    String? filter,
  }) async {
    try {
      if (connected) {
        await _realtime.subscribe(topic, listener, filter: filter);
      } else {
        // SDK 0.26 throws failed PB_CONNECT POSTs from an async SSE listener
        // instead of completing subscribe(). Closing SSE drains its pending connect.
        final ready = Completer<void>();
        ClientException? connectError;
        runZonedGuarded(() async {
          try {
            await _realtime.subscribe(topic, listener, filter: filter);
            ready.complete();
          } catch (error, stack) {
            ready.completeError(connectError ?? error, stack);
          }
        }, (error, stack) async {
          if (error is! ClientException ||
              error.url != client.buildURL('/api/realtime')) {
            Error.throwWithStackTrace(error, stack);
          }
          connectError = error;
          _subscriptionsLost = true;
          if (kDebugMode) {
            debugPrint('[access] SSE subscription failed status=${error.statusCode}');
          }
          await _realtime.unsubscribe();
        });
        await ready.future;
        _subscriptionsLost = false;
      }
      // SDK listener-only unsubscribe leaves empty keys in subsequent POSTs.
      return () => _realtime.unsubscribe(topic);
    } catch (_) {
      try {
        await _realtime.unsubscribe(topic);
      } on ClientException catch (cleanupError) {
        // This POST contains only the remaining topics, not the optional reset.
        if (kDebugMode) {
          debugPrint('[access] Cleanup denied status=${cleanupError.statusCode}');
        }
        throw StateError('Failed to restore realtime subscriptions');
      }
      rethrow;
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
      final unsubscribe = await _subscribe(
        topic,
        listener,
        filter: filter,
      );
      if (kDebugMode) debugPrint('[access] Subscribe success');
      return unsubscribe;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[access] Subscribe error type=${error.runtimeType}');
      }
      rethrow;
    }
  }

  Future<UnsubscribeFunc?> watchProjectReset(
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

    final topic = 'project_reset/$userId';
    try {
      final unsubscribe = await _subscribe(topic, listener);
      if (kDebugMode) debugPrint('[access] Reset signal subscribe success');
      return unsubscribe;
    } catch (error) {
      if (isOptionalResetSubscriptionDenied(error)) {
        if (kDebugMode) {
          debugPrint(
            '[access] Reset signal subscribe unavailable stage=reset subscription statusCode=403',
          );
        }
        return null;
      }
      if (kDebugMode) {
        final status = error is ClientException ? error.statusCode : null;
        debugPrint(
          '[access] Reset signal subscribe error stage=reset subscription'
          '${status == null ? '' : ' statusCode=$status'} type=${error.runtimeType}',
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
    var stage = 'user';
    try {
      final id = client.authStore.record?.id;
      if (id == null) throw StateError('No session');
      final user = await client.collection('usuario').getOne(id);
      final principalId = user.data['rol'] as String? ?? '';
      stage = 'principal role';
      final principal = principalId.isEmpty
          ? RecordModel()
          : await client.collection('rol').getOne(principalId);
      if (principalId.isNotEmpty &&
          (principal.id != principalId ||
              principal.data['nombre_rol'] is! String ||
              principal.getStringValue('nombre_rol').isEmpty)) {
        throw StateError('Missing principal role name');
      }
      // Publish verified authority before project context can fail.
      await onPrincipalVerified?.call(user, principal);
      RecordModel? project, membership, selectedRow;
      final assignedProjects = <RecordModel>[];
      final projectIds = <String>[];
      var projectHasBase = false;
      if (principal.getStringValue('nombre_rol') != 'ADMINISTRADOR') {
        stage = 'project membership/base';
        final own = await client.collection('usuario_roles_permisos').getFullList(
          filter: client.filter('usuario_id = {:user}', {'user': id}),
        );
        final seen = <String>{};
        for (final row in own) {
          final projectId = row.data['proyecto'];
          final name = row.data['nombre_proyecto'];
          final count = row.data['cantidad_butacas'];
          if (row.data['id'] is! String ||
              row.id.isEmpty ||
              row.data['usuario_id'] != id ||
              row.data['rol_principal'] != principalId ||
              projectId is! String ||
              projectId.isEmpty ||
              name is! String ||
              count is! int ||
              count < 0 ||
              !seen.add(projectId)) {
            throw StateError('Invalid or ambiguous membership');
          }
          projectIds.add(projectId);
          final assigned = RecordModel({
            'id': projectId,
            'nombre_proyecto': name,
          });
          assignedProjects.add(assigned);
          if (projectId == selectedProjectId) {
            selectedRow = row;
            project = assigned;
            final override = row.data['membresia'];
            if (!row.data.containsKey('membresia') ||
                (override != null && override is! String)) {
              throw InvalidProjectRole();
            }
            membership = RecordModel({
              'id': row.id,
              'usuario': id,
              'proyecto': projectId,
              'rol': override ?? '',
              'permisos_adicionales': _permissionIds(row.data['permisos_adicionales']),
              'permisos_revocados': _permissionIds(row.data['permisos_revocados']),
            });
            projectHasBase = count > 0;
          }
        }
      }
      final roleId = resolveRoleId(user, [?membership]);
      stage = 'effective role';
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
      if (role.id != roleId ||
          role.data['nombre_rol'] is! String ||
          role.getStringValue('nombre_rol').isEmpty) {
        if (membership != null && roleId != principalId) {
          throw InvalidProjectRole();
        }
        throw StateError('Missing role name');
      }
      if (principal.getStringValue('nombre_rol') != 'ADMINISTRADOR' &&
          role.getStringValue('nombre_rol') == 'ADMINISTRADOR') {
        throw InvalidProjectRole();
      }
      final isAdministrator =
          principal.getStringValue('nombre_rol') == 'ADMINISTRADOR';
      if (selectedRow != null) {
        if (selectedRow.data['rol_efectivo'] != roleId ||
            selectedRow.data['nombre_rol'] != role.data['nombre_rol']) {
          throw InvalidProjectRole();
        }
        final ids = _permissionIds(selectedRow.data['permisos_rol']);
        if (!setEquals(ids.toSet(), relationIds(role, 'permisos'))) {
          throw StateError('Inconsistent role permissions');
        }
      }
      final effectiveIds = isAdministrator
          ? relationIds(principal, 'permisos')
          : membership != null
          ? effectivePermissions(
              relationIds(role, 'permisos'),
              relationIds(membership, 'permisos_adicionales'),
              relationIds(membership, 'permisos_revocados'),
            )
          : <String>{};
      final permissionCodes = <String>{};
      var permissionCatalogCount = 0;
      if (effectiveIds.isNotEmpty) {
        stage = 'permission catalog';
        try {
          final catalog = await client.collection('permiso').getFullList();
          permissionCatalogCount = catalog.length;
          for (final permission in catalog) {
            if (effectiveIds.contains(permission.id)) {
              final code = permission.getStringValue('codigo_permiso');
              if (code.isNotEmpty) permissionCodes.add(code);
            }
          }
        } catch (error) {
          if (kDebugMode) {
            debugPrint(
              '[access] Permission catalog error type=${error.runtimeType}',
            );
          }
          rethrow;
        }
      }
      if (kDebugMode) {
        debugPrint(
          '[access] Permissions resolved membership=${membership != null} '
          'base=$projectHasBase roleIds=${relationIds(role, 'permisos').length} '
          'effectiveIds=${effectiveIds.length} catalog=$permissionCatalogCount '
          'codes=${permissionCodes.length}',
        );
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
        permissionCodes: permissionCodes,
      );
      if (kDebugMode) debugPrint('[access] Read success');
      return result;
    } catch (error) {
      if (kDebugMode) {
        final status = error is ClientException ? error.statusCode : null;
        debugPrint(
          '[access] Read error stage=$stage type=${error.runtimeType}'
          '${status == null ? '' : ' statusCode=$status'}',
        );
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
