import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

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
  Future<bool> get isLoopbackHost async {
    var originalBaseURL = client.baseURL; // Store the original baseURL
    try {
      client.baseURL = 'http://localhost:8090';
      final response = await client.send('/api/health');
      return response['code'] == 200;
    } catch (_) {
      return false;
    }
    //once verified that localhost is reachable, reset the baseURL to the original value
    finally {
      client.baseURL = originalBaseURL;
    }
  }

  Future<(ActiveProject?, String)> resolveProjectRole() async {
    final user = client.authStore.record;
    if (user == null) {
      debugPrint('[auth] No authenticated user');
      throw AuthFailure.other;
    }
    final principalRoleId = user.data['rol'] as String?;
    RecordModel? principalRole;
    ClientException? principalRoleError;
    if (principalRoleId != null && principalRoleId.isNotEmpty) {
      try {
        principalRole = await client.collection('rol').getOne(principalRoleId);
      } on ClientException catch (error) {
        // An unavailable principal role must not prevent a membership override.
        principalRoleError = error;
      }
      if (principalRole?.data['nombre_rol'] == 'ADMINISTRADOR') {
        return (null, 'ADMINISTRADOR');
      }
    }
    debugPrint('[auth] Resolving active project for userId=${user.id}');
    final projects = await client
        .collection('proyecto')
        .getFullList(filter: 'proyecto_actual = true');
    debugPrint(
      '[auth] Active project resolution count=${projects.length} ids=${projects.map((project) => project.id).toList()}',
    );
    if (projects.isEmpty && principalRoleError != null) {
      throw principalRoleError;
    }
    final activeProject = requireSingleActiveProject(projects);
    debugPrint('[auth] Active project id=${activeProject.id}');
    final memberships = await client
        .collection('proyecto_usuario')
        .getFullList(
          filter: 'usuario = "${user.id}" && proyecto = "${activeProject.id}"',
        );
    debugPrint(
      '[auth] Membership resolution count=${memberships.length} ids=${memberships.map((membership) => membership.id).toList()}',
    );
    final roleId = resolveRoleId(user, memberships);
    debugPrint('[auth] Resolved role id=$roleId');
    if (roleId == null || roleId.isEmpty) throw AuthFailure.other;
    final role = roleId == principalRoleId && principalRole != null
        ? principalRole
        : await client.collection('rol').getOne(roleId);
    final roleName = role.data['nombre_rol'];
    if (roleName is! String || roleName.isEmpty) throw AuthFailure.other;
    debugPrint('[auth] Resolved role name=$roleName');
    return (activeProject, roleName);
  }

  Future<void> login(String identity, String password) async {
    final username = identity.trim().toUpperCase();
    debugPrint(
      '[auth] Login start baseURL=${client.baseURL} username=$username',
    );
    try {
      await client.collection('usuario').authWithPassword(username, password);
      debugPrint(
        '[auth] Login success baseURL=${client.baseURL} username=$username',
      );
    } on ClientException catch (error) {
      debugPrint(
        '[auth] Login failure baseURL=${client.baseURL} username=$username statusCode=${error.statusCode} response=${{'message': error.response['message'], 'code': error.response['code'], 'data': error.response['data']}}',
      );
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

  void logout() => client.authStore.clear();
}

class AccountLockedFailure implements Exception {
  const AccountLockedFailure(this.unlocksAt);

  final DateTime unlocksAt;
}
