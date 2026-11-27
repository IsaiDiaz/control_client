import 'dart:convert';

import 'package:control_client/core/app_platform.dart';
import 'package:control_client/features/auth/application/login_controller.dart';
import 'package:control_client/features/auth/data/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';

PocketBase _client(Map<String, Object?> response) => PocketBase(
  'http://example.test',
  httpClientFactory: () =>
      MockClient((_) async => http.Response(jsonEncode(response), 423)),
);

void main() {
  test(
    'maps account lock response with and without a valid timestamp',
    () async {
      final service = AuthService(
        _client({
          'code': 'ACCOUNT_LOCKED',
          'unlocksAt': '2030-01-02T03:04:05Z',
        }),
      );
      await expectLater(
        service.login('user', 'pw'),
        throwsA(isA<AccountLockedFailure>()),
      );

      final controller = LoginController(
        AuthService(_client({'code': 'ACCOUNT_LOCKED', 'unlocksAt': 'bad'})),
        AppPlatform.androidMobile,
      );
      await controller.login('user', 'pw');
      expect(controller.error, 'Cuenta bloqueada.');
      controller.dispose();
    },
  );
}
