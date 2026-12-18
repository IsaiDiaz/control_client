import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../../shared/account_fields.dart';
import '../../../shared/data/app_errors.dart';
import '../../../shared/data/models.dart';

export '../../../shared/account_fields.dart';
export '../../../shared/data/app_errors.dart';
export '../../../shared/data/models.dart';

class AccountService {
  AccountService(this.client, {this.canWrite});

  final PocketBase client;
  final bool Function()? canWrite;

  void _requireAccess() {
    if (canWrite != null && !canWrite!()) {
      throw const ForbiddenError();
    }
  }

  Future<T> _run<T>(String operation, Future<T> Function() action) async {
    if (kDebugMode) debugPrint('[account] $operation start');
    try {
      final result = await action();
      if (kDebugMode) debugPrint('[account] $operation success');
      return result;
    } catch (error, stack) {
      if (kDebugMode) {
        debugPrint('[account] $operation error type=${error.runtimeType}');
      }
      Error.throwWithStackTrace(toAppError(error), stack);
    }
  }

  Future<User> saveIdentity(
    User original,
    Map<String, String> draft,
  ) => _run('Identity update', () async {
    _requireAccess();
    final id = client.authStore.record?.id;
    if (id == null) throw const ForbiddenError();
    if (original.id != id) throw const ForbiddenError();
    final latest = await client.collection('usuario').getOne(id);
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
    if (body.isEmpty) return User.fromRecord(latest);
    _requireAccess();
    final saved = await client.collection('usuario').update(id, body: body);
    if (client.authStore.token.isNotEmpty) {
      client.authStore.save(client.authStore.token, saved);
    }
    return User.fromRecord(saved);
  });

  Future<void> changeOwnPassword({
    required String current,
    required String password,
    required String confirm,
  }) => _run('Own password', () async {
    _requireAccess();
    if (current.isEmpty) {
      throw const ValidationError('Introduce tu contraseña actual.');
    }
    if (!validPassword(password) || password != confirm) {
      throw const ValidationError('Revisa la nueva contraseña.');
    }
    final id = client.authStore.record?.id;
    if (id == null) throw const ForbiddenError();
    try {
      await client.collection('usuario').update(
        id,
        body: {
          'oldPassword': current,
          'password': password,
          'passwordConfirm': confirm,
        },
      );
    } catch (e) {
      final error = toAppError(e);
      if (error is ValidationError &&
          error.fields['oldPassword'] == 'validation_invalid_old_password') {
        throw const ValidationError('Contraseña actual incorrecta.');
      }
      throw error;
    }
  });

  static bool validPassword(String value) =>
      value.length >= minPasswordLength && value.length <= maxPasswordLength;
}
