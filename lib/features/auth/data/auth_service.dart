import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

import 'access_service.dart';

enum AuthFailure {
  credentials,
  network,
  rolePlatform,
  locked,
  noActiveProject,
  other,
}

class ActiveProject {
  const ActiveProject(this.id, this.name);
  final String id;
  final String name;
}

ActiveProject requireSingleActiveProject(List<RecordModel> projects) {
  if (projects.isEmpty) throw AuthFailure.noActiveProject;
  if (projects.length != 1) throw AuthFailure.other;
  final project = projects.single;
  return ActiveProject(
    project.id,
    project.data['nombre_proyecto'] as String? ?? '',
  );
}

ActiveProject? optionalSingleActiveProject(List<RecordModel> projects) =>
    projects.isEmpty ? null : requireSingleActiveProject(projects);

String? resolveRoleId(RecordModel user, List<RecordModel> memberships) {
  if (memberships.length > 1) throw AuthFailure.other;
  final membershipRole = memberships.isEmpty
      ? null
      : memberships.single.data['rol'] as String?;
  return membershipRole == null || membershipRole.isEmpty
      ? user.data['rol'] as String?
      : membershipRole;
}

class AuthService {
  AuthService(this.client);

  final PocketBase client;
  AccessService createAccessService() => AccessService(client);
  bool principalAdministrator = false;
  Future<bool> get isLoopbackHost async {
    if (kDebugMode) debugPrint('[auth] Host check start');
    try {
      // Changing the session client's baseURL clears its auth store in SDK 0.26.
      final health = PocketBase(
        'http://localhost:8090',
        httpClientFactory: client.httpClientFactory,
      );
      final response = await health.send('/api/health');
      final available = response['code'] == 200;
      if (kDebugMode) debugPrint('[auth] Host check result=$available');
      return available;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[auth] Host check error type=${error.runtimeType}');
      }
      return false;
    }
  }

  Future<(ActiveProject?, String)> resolveProjectRole() async {
    principalAdministrator = false;
    final user = client.authStore.record;
    if (user == null) {
      if (kDebugMode) debugPrint('[auth] No authenticated user');
      throw AuthFailure.other;
    }
    final principalRoleId = user.data['rol'] as String?;
    RecordModel? principalRole;
    ClientException? principalRoleError;
    if (principalRoleId != null && principalRoleId.isNotEmpty) {
      try {
        principalRole = await client.collection('rol').getOne(principalRoleId);
      } on ClientException catch (error) {
        principalRoleError = error;
      }
      if (principalRole?.data['nombre_rol'] == 'ADMINISTRADOR') {
        principalAdministrator = true;
        return (null, 'ADMINISTRADOR');
      }
    }
    if (principalRoleError != null) throw principalRoleError;
    if (principalRole == null) throw AuthFailure.other;
    final principalName = principalRole.data['nombre_rol'];
    if (principalName is! String ||
        principalName.isEmpty ||
        principalName == 'ADMINISTRADOR') {
      throw AuthFailure.other;
    }
    if (kDebugMode) debugPrint('[auth] Resolving active project');
    final projects = await client
        .collection('proyecto')
        .getFullList(
          filter: 'proyecto_actual = true',
          fields: 'id,nombre_proyecto',
        );
    if (kDebugMode) {
      debugPrint('[auth] Active project count=${projects.length}');
    }
    final activeProject = optionalSingleActiveProject(projects);
    final memberships = activeProject == null
        ? <RecordModel>[]
        : await client
              .collection('proyecto_usuario')
              .getFullList(
                filter: client.filter(
                  'usuario = {:user} && proyecto = {:project}',
                  {'user': user.id, 'project': activeProject.id},
                ),
              );
    if (kDebugMode) debugPrint('[auth] Membership count=${memberships.length}');
    if (memberships.length > 1) throw AuthFailure.other;
    final alternateId = memberships.firstOrNull?.getStringValue('rol') ?? '';
    if (alternateId.isNotEmpty) {
      final alternate = await client.collection('rol').getOne(alternateId);
      if (alternate.getStringValue('nombre_rol').isEmpty ||
          alternate.getStringValue('nombre_rol') == 'ADMINISTRADOR') {
        throw AuthFailure.other;
      }
    }
    // Login is admitted by the principal role, not by a project override.
    if (kDebugMode) debugPrint('[auth] Role resolution success');
    return (memberships.isEmpty ? null : activeProject, principalName);
  }

  Future<void> login(String identity, String password) async {
    final username = identity.trim().toUpperCase();
    if (kDebugMode) debugPrint('[auth] Login start');
    try {
      await client.collection('usuario').authWithPassword(username, password);
      if (kDebugMode) debugPrint('[auth] Login success');
    } on ClientException catch (error) {
      if (kDebugMode) {
        debugPrint('[auth] Login failure status=${error.statusCode}');
      }
      if (error.statusCode == 0) throw AuthFailure.network;
      if (error.statusCode == 400) throw AuthFailure.credentials;
      if (error.statusCode == 423 &&
          error.response['code'] == 'ACCOUNT_LOCKED') {
        final unlocksAt = error.response['unlocksAt'];
        if (unlocksAt is String) {
          try {
            throw AccountLockedFailure(DateTime.parse(unlocksAt).toLocal());
          } on FormatException {
            throw AuthFailure.locked;
          }
        }
        throw AuthFailure.locked;
      }
      throw AuthFailure.other;
    }
  }

  void logout() {
    principalAdministrator = false;
    client.authStore.clear();
  }
}

class AccountLockedFailure implements Exception {
  const AccountLockedFailure(this.unlocksAt);

  final DateTime unlocksAt;
}
