import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../../shared/account_fields.dart';

export '../../../shared/account_fields.dart';

class AccountService {
  AccountService(this.client, {this.canWrite});

  final PocketBase client;
  final bool Function()? canWrite;

  void _requireAccess() {
    if (canWrite != null && !canWrite!()) {
      throw StateError('Access unknown or revoked');
    }
  }

  Future<T> _run<T>(String operation, Future<T> Function() action) async {
    if (kDebugMode) debugPrint('[account] $operation start');
    try {
      final result = await action();
      if (kDebugMode) debugPrint('[account] $operation success');
      return result;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[account] $operation error type=${error.runtimeType}');
      }
      rethrow;
    }
  }

  Future<RecordModel> saveIdentity(
    RecordModel original,
    Map<String, String> draft,
  ) => _run('Identity update', () async {
    _requireAccess();
    final id = client.authStore.record?.id;
    if (id == null) throw StateError('No authenticated user');
    if (original.id != id) throw StateError('Not own account');
    final latest = await client.collection('usuario').getOne(id);
    final body = <String, dynamic>{};
    for (final field in identityFields) {
      final value = (draft[field] ?? original.getStringValue(field)).trim();
      if (value.length > 100 || (field != 'segundo_nombre' && value.isEmpty)) {
        throw const AccountValidation('Revisa los nombres y apellidos.');
      }
      if (value != original.getStringValue(field)) body[field] = value;
    }
    for (final field in ['carnet_identidad', 'nombre_usuario']) {
      final value = (draft[field] ?? original.getStringValue(field)).trim();
      if (value.isEmpty || value.length > 100) {
        throw const AccountValidation('Revisa el CI y el nombre de usuario.');
      }
      if (value != original.getStringValue(field)) body[field] = value;
    }
    if (body.isEmpty) return latest;
    _requireAccess();
    final saved = await client.collection('usuario').update(id, body: body);
    if (client.authStore.token.isNotEmpty) {
      client.authStore.save(client.authStore.token, saved);
    }
    return saved;
  });

  Future<void> changeOwnPassword({
    required String current,
    required String password,
    required String confirm,
  }) => _run('Own password', () async {
    _requireAccess();
    if (current.isEmpty) {
      throw const AccountValidation('Introduce tu contraseña actual.');
    }
    if (!validPassword(password) || password != confirm) {
      throw const AccountValidation('Revisa la nueva contraseña.');
    }
    final id = client.authStore.record?.id;
    if (id == null) throw StateError('No authenticated user');
    try {
      await client.collection('usuario').update(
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
        throw const AccountValidation('Contraseña actual incorrecta.');
      }
      rethrow;
    }
  });

  static bool validPassword(String value) =>
      value.length >= minPasswordLength && value.length <= maxPasswordLength;
}
