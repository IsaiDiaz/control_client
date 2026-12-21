import 'dart:async';
import 'dart:convert';

import 'package:control_client/app.dart';
import 'package:control_client/core/app_providers.dart';
import 'package:control_client/core/app_platform.dart';
import 'package:control_client/features/access/application/access_controller.dart';
import 'package:control_client/features/auth/application/login_controller.dart';
import 'package:control_client/features/auth/data/auth_service.dart';
import 'package:control_client/features/access/data/access_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pocketbase/pocketbase.dart';
import 'support/access_fake.dart';

const _user = {
  'id': 'user-1',
  'collectionId': '_pb_users_auth_',
  'collectionName': 'usuario',
  'rol': 'role-1',
};

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status);

PocketBase _client(Future<http.Response> Function(http.Request) handler) =>
    PocketBase(
      'http://example.test',
      httpClientFactory: () => MockClient(handler),
    );

void main() {
  test('provider disposal consumes access close failures', () async {
    final uncaught = Completer<Object>();
    final events = <String>[];
    final closeCalled = Completer<void>();
    final access = _LifecycleAccessService(
      PocketBase('http://example.test'),
      events,
      Completer<void>()..complete(),
      Completer<void>()..complete(),
    )
      ..failClose = true
      ..onClose = closeCalled;
    final session = SessionKey(user: 'user-1', admittedAdmin: true);
    final container = ProviderContainer(
      overrides: [
        currentSessionProvider.overrideWithValue(session),
        accessServiceProvider(session).overrideWithValue(access),
      ],
    );
    runZonedGuarded(() {
      container.listen(
        accessProvider(session),
        (_, _) {},
      );
      container.dispose();
    }, (error, _) {
      if (!uncaught.isCompleted) uncaught.complete(error);
    });
    await closeCalled.future.timeout(const Duration(seconds: 5));
    expect(uncaught.isCompleted, isFalse);
  });

  test('logout without a session still clears auth and finishes', () async {
    final events = <String>[];
    final access = _LifecycleAccessService(
      PocketBase('http://example.test'),
      events,
      Completer<void>(),
      Completer<void>(),
    );
    final auth = _LifecycleAuthService(access.client, access, events);
    final container = ProviderContainer(
      overrides: [
        authServiceProvider.overrideWithValue(auth),
        platformProvider.overrideWithValue(AppPlatform.windowsDesktop),
      ],
    );
    addTearDown(container.dispose);
    container.listen(loginProvider, (_, _) {});
    final login = container.read(loginProvider.notifier);

    await login.logout();

    expect(container.read(loginProvider).loggingOut, isFalse);
    expect(container.read(loginProvider).session, isNull);
    expect(events, contains('auth-clear'));
  });

  test('logout waits for prior topic unsubscriptions before auth clear and next login', () async {
    final events = <String>[];
    final unsubscribeStarted = Completer<void>();
    final releaseUnsubscribe = Completer<void>();
    final accessService = _LifecycleAccessService(
      PocketBase('http://example.test'),
      events,
      unsubscribeStarted,
      releaseUnsubscribe,
    )..reader = () async => AccessSnapshot(
      user: User.fromRecord(RecordModel({'id': 'user-1', 'rol': 'role-1'})),
      principalRole: Role.fromRecord(RecordModel({'id': 'role-1', 'nombre_rol': 'LAPTOP'})),
      role: Role.fromRecord(RecordModel({'id': 'role-1', 'nombre_rol': 'LAPTOP'})),
    );
    final auth = _LifecycleAuthService(
      accessService.client,
      accessService,
      events,
    );
    final container = ProviderContainer(
      overrides: [
        authServiceProvider.overrideWithValue(auth),
        platformProvider.overrideWithValue(AppPlatform.windowsDesktop),
      ],
    );
    addTearDown(container.dispose);
    container.listen(loginProvider, (_, _) {});
    final login = container.read(loginProvider.notifier);

    await login.login('first', 'secret');
    final firstSession = container.read(loginProvider).session!;
    container.listen(accessProvider(firstSession), (_, _) {});
    final firstAccess = container.read(accessProvider(firstSession).notifier);
    await firstAccess.start();
    events.clear();
    accessService.failClose = true;

    final ending = login.logout();
    expect(login.logout(), same(ending));
    expect(container.read(loginProvider).session, same(firstSession));
    expect(container.read(loginProvider).loggingOut, isTrue);
    await unsubscribeStarted.future;
    expect(events, contains('unsubscribe:PB_CONNECT'));
    expect(events, isNot(contains('auth-clear')));
    await login.login('too-early', 'secret');
    expect(auth.loginCalls, 1);

    releaseUnsubscribe.complete();
    await ending;
    expect(container.read(loginProvider).error, 'No se pudo cerrar la sesión por completo. Inténtalo de nuevo.');
    expect(container.read(loginProvider).session, isNull);
    expect(accessService.client.authStore.record, isNull);
    final clear = events.indexOf('auth-clear');
    final unsubscribeIndexes = [
      for (var i = 0; i < events.length; i++)
        if (events[i].startsWith('unsubscribe:')) i,
    ];
    expect(unsubscribeIndexes, isNotEmpty);
    expect(unsubscribeIndexes.every((index) => index < clear), isTrue);

    accessService.failClose = false;
    await login.login('next', 'secret');
    final nextSession = container.read(loginProvider).session!;
    container.listen(accessProvider(nextSession), (_, _) {});
    final nextAccess = container.read(accessProvider(nextSession).notifier);
    await nextAccess.start();
    expect(events.indexOf('auth-clear'), lessThan(events.indexOf('login:next')));
    expect(
      events.indexOf('login:next'),
      lessThan(events.indexOf('subscribe:PB_CONNECT')),
    );
    expect(auth.loginCalls, 2);
    await nextAccess.shutdown();
  });

  test('logout waits for in-flight watch and unsubscribes its result before auth clear', () async {
    final events = <String>[];
    final subscribeStarted = Completer<void>();
    final releaseSubscribe = Completer<void>();
    final unsubscribeStarted = Completer<void>();
    final releaseUnsubscribe = Completer<void>();
    final accessService = _LifecycleAccessService(
      PocketBase('http://example.test'),
      events,
      unsubscribeStarted,
      releaseUnsubscribe,
    )
      ..reader = (() async => AccessSnapshot(
        user: User.fromRecord(RecordModel({'id': 'user-1', 'rol': 'role-1'})),
        principalRole: Role.fromRecord(RecordModel({'id': 'role-1', 'nombre_rol': 'LAPTOP'})),
        role: Role.fromRecord(RecordModel({'id': 'role-1', 'nombre_rol': 'LAPTOP'})),
      ))
      ..blockSubscribe = true
      ..subscribeStarted = subscribeStarted
      ..releaseSubscribe = releaseSubscribe;
    final auth = _LifecycleAuthService(accessService.client, accessService, events);
    final container = ProviderContainer(
      overrides: [
        authServiceProvider.overrideWithValue(auth),
        platformProvider.overrideWithValue(AppPlatform.windowsDesktop),
      ],
    );
    addTearDown(container.dispose);
    container.listen(loginProvider, (_, _) {});
    final login = container.read(loginProvider.notifier);
    await login.login('first', 'secret');
    final session = container.read(loginProvider).session!;
    container.listen(accessProvider(session), (_, _) {});
    final access = container.read(accessProvider(session).notifier);

    final starting = access.start();
    await subscribeStarted.future.timeout(const Duration(seconds: 5));
    final ending = login.logout();
    expect(accessService.client.authStore.record, isNotNull);
    expect(events, isNot(contains('auth-clear')));

    releaseSubscribe.complete();
    await unsubscribeStarted.future.timeout(const Duration(seconds: 5));
    expect(events, contains('unsubscribe:PB_CONNECT'));
    expect(events, isNot(contains('auth-clear')));
    releaseUnsubscribe.complete();
    await ending.timeout(const Duration(seconds: 5));
    await starting.timeout(const Duration(seconds: 5));
    expect(
      events.indexOf('unsubscribe:PB_CONNECT'),
      lessThan(events.indexOf('auth-clear')),
      reason: events.toString(),
    );
    expect(accessService.client.authStore.record, isNull);
  });

  test('logs in, resolves principal role, and logs out', () async {
    final requests = <String>[];
    final client = _client((request) async {
      requests.add(request.url.path);
      switch (request.url.path) {
        case '/api/collections/usuario/auth-with-password':
          expect(jsonDecode(request.body), {
            'identity': 'MARIA',
            'password': 'secret',
          });
          return _json({'token': 'token', 'record': _user});
        case '/api/collections/proyecto/records':
          return _json({
            'page': 1,
            'perPage': 30,
            'totalItems': 1,
            'totalPages': 1,
            'items': [
              {'id': 'project-1', 'nombre_proyecto': 'Test'},
            ],
          });
        case '/api/collections/proyecto_usuario/records':
          return _json({
            'page': 1,
            'perPage': 30,
            'totalItems': 1,
            'totalPages': 1,
            'items': [
              {
                'id': 'membership-1',
                'rol': 'role-2',
                'disponible': false,
              },
            ],
          });
        case '/api/collections/rol/records/role-1':
          return _json({'id': 'role-1', 'nombre_rol': 'LAPTOP'});
        case '/api/collections/rol/records/role-2':
          return _json({'id': 'role-2', 'nombre_rol': 'SUPERVISOR'});
        default:
          return _json({}, 404);
      }
    });
    final service = AuthService(client);

    await service.login(' maria ', 'secret');
    final (project, role) = await service.resolveProjectRole();
    expect((project, role), (null, 'LAPTOP'));
    expect(requests, [
      '/api/collections/usuario/auth-with-password',
      '/api/collections/rol/records/role-1',
    ]);
    service.logout();
    expect(client.authStore.isValid, isFalse);
  });

  test('maps credential, network, and server login failures', () async {
    for (final (status, expected) in [
      (400, AuthFailure.credentials),
      (500, AuthFailure.other),
    ]) {
      final service = AuthService(_client((_) async => _json({}, status)));
      await expectLater(service.login('user', 'pw'), throwsA(expected));
    }
    final offline = AuthService(
      _client((_) async => throw http.ClientException('offline')),
    );
    await expectLater(
      offline.login('user', 'pw'),
      throwsA(AuthFailure.network),
    );
  });

  test(
    'loopback probe reads PocketBase health response and restores URL',
    () async {
      Uri? requested;
      final client = _client((request) async {
        requested = request.url;
        return _json({'code': 200});
      });
      final original = client.baseURL;
      expect(await AuthService(client).isLoopbackHost, isTrue);
      expect(requested, Uri.parse('http://localhost:8090/api/health'));
      expect(client.baseURL, original);
    },
  );

  for (final width in [680.0, 800.0, 1440.0]) {
    testWidgets('login layout at $width with large text', (tester) async {
      tester.view.physicalSize = Size(width, 768);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(ControlApp(
        service: AuthService(_client((_) async => _json({}, 400))),
        platform: AppPlatform.windowsDesktop,
        adminPageBuilder: buildAdminPage,
      ));
      final mark = tester.getRect(find.text('Control'));
      final form = tester.getRect(find.byType(Form));
      expect(form.width, lessThanOrEqualTo(440));
      if (width >= 700) {
        expect(mark.right, lessThan(form.left));
      } else {
        expect(mark.bottom, lessThan(form.top));
      }
      await tester.ensureVisible(find.text('Entrar'));
      expect(find.text('Entrar').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('login form displays authentication failure', (tester) async {
    final client = _client((_) async => _json({}, 400));
    await tester.pumpWidget(
      ControlApp(
        service: AuthService(client),
        platform: AppPlatform.windowsDesktop,
        adminPageBuilder: buildAdminPage,
      ),
    );
    await tester.enterText(find.byType(TextFormField).first, 'maria');
    await tester.enterText(find.byType(TextFormField).last, 'secret');
    await tester.tap(find.text('Entrar'));
    await tester.pumpAndSettle();
    expect(find.text('Usuario o contraseña incorrectos.'), findsOneWidget);
    expect(client.authStore.isValid, isFalse);
  });
}

class _LifecycleAuthService extends AuthService {
  _LifecycleAuthService(super.client, this.access, this.events);
  final _LifecycleAccessService access;
  final List<String> events;
  int loginCalls = 0;

  @override
  AccessService createAccessService() => access;

  @override
  Future<void> login(String identity, String password) async {
    loginCalls++;
    events.add('login:$identity');
    client.authStore.save(
      'token',
      RecordModel({'id': 'user-1', 'rol': 'role-1'}),
    );
  }

  @override
  Future<(ActiveProject?, String)> resolveProjectRole() async =>
      (null, 'LAPTOP');

  @override
  Future<bool> get isLoopbackHost async => false;

  @override
  void logout() {
    super.logout();
    events.add('auth-clear');
  }
}

class _LifecycleAccessService extends FakeAccessService {
  _LifecycleAccessService(
    super.client,
    this.events,
    this.unsubscribeStarted,
    this.releaseUnsubscribe,
  );
  final List<String> events;
  final Completer<void> unsubscribeStarted, releaseUnsubscribe;
  bool failClose = false;
  Completer<void>? onClose;
  bool _blockedFirstUnsubscribe = false;
  bool blockSubscribe = false;
  late Completer<void> subscribeStarted, releaseSubscribe;

  @override
  void close() {
    if (onClose != null && !onClose!.isCompleted) onClose!.complete();
    if (failClose) throw StateError('close failed');
    events.add('close');
    super.close();
  }

  @override
  Future<UnsubscribeFunc?> watchProjectReset(
    String userId,
    void Function(String projectId) callback,
  ) async {
    resetCallback = callback;
    events.add('subscribe:project_reset');
    return () async {
      events.add('unsubscribe:project_reset');
      resetCallback = null;
    };
  }

  @override
  Future<UnsubscribeFunc> watch(
    String topic,
    VoidCallback callback, {
    String? filter,
    String? fields,
  }) async {
    events.add('subscribe:$topic');
    if (blockSubscribe) {
      blockSubscribe = false;
      subscribeStarted.complete();
      await releaseSubscribe.future;
    }
    callbacks[topic] = callback;
    filters[topic] = filter;
    return () async {
      events.add('unsubscribe:$topic');
      if (!_blockedFirstUnsubscribe) {
        _blockedFirstUnsubscribe = true;
        unsubscribeStarted.complete();
        await releaseUnsubscribe.future;
      }
      callbacks.remove(topic);
    };
  }
}
