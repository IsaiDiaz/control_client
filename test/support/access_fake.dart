import 'package:control_client/features/access/data/access_service.dart';
import 'package:control_client/features/auth/data/auth_service.dart';
import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

Map<String, Object?> accessRow({
  String project = 'p',
  String principal = 'principal',
  String? membership = '',
  String roleName = 'LAPTOP',
  List<String> permissions = const [],
  int count = 1,
}) => {
  'id': 'm$project',
  'usuario_id': 'self',
  'proyecto': project,
  'nombre_proyecto': project.toUpperCase(),
  'rol_principal': principal,
  'membresia': membership,
  'rol_efectivo': membership == null || membership.isEmpty ? principal : membership,
  'nombre_rol': roleName,
  'permisos_rol': permissions,
  'permisos_adicionales': [],
  'permisos_revocados': [],
  'cantidad_butacas': count,
};

class FakeAccessService extends AccessService {
  FakeAccessService(super.client);
  late final channel = FakeAccessService(client);
  @override
  AccessService separateChannel() => channel;
  final callbacks = <String, VoidCallback>{};
  final filters = <String, String?>{};
  final projections = <String, String?>{};
  final removed = <String>[];
  VoidCallback? disconnected;
  void Function(String projectId)? resetCallback;
  bool online = true, failWatch = false, failRead = false, resetForbidden = false;
  Future<AccessSnapshot> Function()? reader;
  int reads = 0;
  @override
  bool get connected => online;
  @override
  Future<UnsubscribeFunc?> watchProjectReset(
    String userId,
    void Function(String projectId) callback,
  ) async {
    resetCallback = callback;
    if (resetForbidden) return null;
    return () async => resetCallback = null;
  }

  @override
  void onDisconnect(VoidCallback callback) => disconnected = callback;
  @override
  void close() => disconnected = null;
  @override
  Future<AccessSnapshot> read({
    String? selectedProjectId,
    Future<void> Function(User user, Role principal)?
    onPrincipalVerified,
  }) async {
    reads++;
    if (failRead) throw StateError('Read denied');
    if (reader == null) {
      return super.read(
        selectedProjectId: selectedProjectId,
        onPrincipalVerified: onPrincipalVerified,
      );
    }
    final result = await reader!();
    await onPrincipalVerified?.call(result.user, result.principalRole);
    return result;
  }

  @override
  Future<UnsubscribeFunc> watch(
    String topic,
    VoidCallback callback, {
    String? filter,
    String? fields,
  }) async {
    if (failWatch) throw StateError('Subscription denied');
    callbacks[topic] = callback;
    filters[topic] = filter;
    projections[topic] = fields;
    return () async {
      removed.add(topic);
      if (callbacks[topic] == callback) callbacks.remove(topic);
    };
  }
}

class RealtimeTestAuth extends AuthService {
  RealtimeTestAuth(super.client);
  late final access = FakeAccessService(client);
  @override
  AccessService createAccessService() => access;
}
