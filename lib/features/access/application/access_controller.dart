import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocketbase/pocketbase.dart'
    show ClientException, UnsubscribeFunc;

import '../data/access_service.dart';
import '../../../core/app_platform.dart';
import '../../../core/app_providers.dart';
import '../../../core/admission_policy.dart';

final accessProvider = NotifierProvider.autoDispose
    .family<AccessController, AccessState, SessionKey>(AccessController.new);

class AccessState {
  const AccessState({
    this.policy = const AdmissionPolicy.production(),
    this.snapshot,
    this.principalAdministrator,
    this.known = false,
    this.refreshing = false,
    this.disconnected = false,
    this.error,
  });
  final AdmissionPolicy policy;
  final AccessSnapshot? snapshot;
  final bool? principalAdministrator;
  final bool known, refreshing, disconnected;
  final String? error;
  bool get administrator =>
      principalAdministrator != false && snapshot?.administrator == true;
  bool allows(AppPlatform platform, bool admittedAdmin) =>
      canNavigate(platform, admittedAdmin) &&
      (administrator || (!snapshot!.accountOnly && snapshot!.projectHasBase));

  bool canNavigate(AppPlatform platform, bool admittedAdmin) =>
      known && canDisplay(platform, admittedAdmin);

  bool canDisplay(AppPlatform platform, bool admittedAdmin) {
    final current = snapshot;
    if (current == null) return false;
    if (current.administrator && !administrator) return false;
    if (current.administrator && !admittedAdmin) return false;
    final role = current.principalRole.name;
    if (!current.administrator && role == 'ADMINISTRADOR') return false;
    return policy.allows(platform, role, admittedAdmin);
  }
}

class AccessController extends Notifier<AccessState> {
  AccessController(this.session);
  final SessionKey session;
  late AccessService service;
  (String, bool)? _authoritySubscriptions;
  final Map<String, (String?, UnsubscribeFunc)> _subscriptions = {};
  UnsubscribeFunc? _connect;
  UnsubscribeFunc? _resetSubscription;
  bool _resetSignaled = false;
  bool _resetAttempted = false;
  bool _reconnecting = false;
  Stopwatch? _outage;
  String? _lastMembershipProjectId;
  bool _disposed = false, _running = false, _pending = false;
  int _generation = 0;
  bool _started = false;
  bool _selectionRejected = false;
  Future<void>? _shutdown;
  Completer<void>? _resyncFinished;

  @override
  AccessState build() {
    service = ref.watch(accessServiceProvider(session));
    ref.onDispose(_dispose);
    return const AccessState();
  }

  AccessSnapshot? get snapshot => state.snapshot;
  bool? get principalAdministrator => state.principalAdministrator;
  bool get administrator => state.administrator;
  bool get known => state.known;
  String? get error => state.error;
  bool get canSelectProject =>
      !session.projectChosen && session.candidateProjectId == null;
  bool get resetSignaled => _resetSignaled;
  bool takeResetSignal() {
    final signaled = _resetSignaled;
    _resetSignaled = false;
    return signaled;
  }

  void selectProject(String id) {
    if (!_alive ||
        !known ||
        !canSelectProject ||
        !(snapshot?.assignedProjects.any((project) => project.id == id) ??
            false)) {
      return;
    }
    session.candidateProjectId = id;
    session.projectAutoAttempted = true;
    _selectionRejected = false;
    invalidate();
  }

  bool allows(AppPlatform platform, bool admittedAdmin) {
    return _alive && state.allows(platform, admittedAdmin);
  }

  bool get _alive => !_disposed && ref.read(currentSessionProvider) == session;

  Future<void> start() async {
    if (_started) return resync();
    _started = true;
    service.onDisconnect(() {
      if (!_alive) return;
      if (kDebugMode) _outage ??= Stopwatch()..start();
      ++_generation;
      _pending = false;
      state = AccessState(
        snapshot: snapshot,
        policy: state.policy,
        principalAdministrator: principalAdministrator,
        disconnected: true,
        error: 'Conexión interrumpida. Reintenta para verificar tu acceso.',
      );
    });
    await resync();
  }

  void invalidate() {
    if (!_alive) return;
    ++_generation;
    state = AccessState(
      snapshot: _resetSignaled ? null : snapshot,
      policy: state.policy,
      disconnected: state.disconnected,
      principalAdministrator: principalAdministrator,
      refreshing: true,
    );
    unawaited(resync());
  }

  Future<void> _unsubscribe(UnsubscribeFunc callback) async {
    try {
      await callback();
    } catch (_) {
      // Local access remains blocked; do not expose unsubscribe response data.
    }
  }

  bool _current(int generation) => _alive && generation == _generation;

  Future<void> _syncTopics(Map<String, String?> topics, int generation) async {
    for (final topic in _subscriptions.keys.toList()) {
      if (!_current(generation)) return;
      if (!topics.containsKey(topic) ||
          topics[topic] != _subscriptions[topic]!.$1) {
        await _unsubscribe(_subscriptions.remove(topic)!.$2);
      }
    }
    for (final entry in topics.entries) {
      if (!_current(generation)) return;
      if (!_subscriptions.containsKey(entry.key)) {
        final unsubscribe = await service.watch(
          entry.key,
          invalidate,
          filter: entry.value,
        );
        if (!_current(generation)) {
          await _unsubscribe(unsubscribe);
          return;
        }
        _subscriptions[entry.key] = (entry.value, unsubscribe);
      }
    }
  }

  Future<AccessSnapshot> _read(int generation) => service.read(
    selectedProjectId: session.candidateProjectId ?? session.selectedProjectId,
    onPrincipalVerified: (user, principal) async {
      if (!_current(generation)) return;
      if (user.id != session.user) throw StateError('Session identity changed');
      final admin = principal.name == 'ADMINISTRADOR';
      final previous = snapshot?.principalRole;
      if (principalAdministrator != admin ||
          previous != null &&
              (previous.id != principal.id ||
                  previous.name != principal.name)) {
        state = AccessState(principalAdministrator: admin, refreshing: true);
        if (kDebugMode) {
          debugPrint(
            '[access] Verified principal authority administrator=$admin',
          );
        }
      }
      if (!_resetAttempted) {
        final unsubscribe = await service.watchProjectReset(user.id, (
          projectId,
        ) {
          if (!_alive) return;
          final currentMembershipProject = snapshot?.membership?.projectId;
          if (projectId != session.selectedProjectId &&
              projectId != currentMembershipProject &&
              projectId != _lastMembershipProjectId) {
            return;
          }
          _resetSignaled = true;
          invalidate();
        });
        if (!_current(generation)) {
          if (unsubscribe != null) await _unsubscribe(unsubscribe);
          return;
        }
        _resetAttempted = true;
        _resetSubscription = unsubscribe;
      }
      final authority = (principal.id, admin);
      if (_authoritySubscriptions != authority) {
        await _syncTopics({
          'usuario/${user.id}': null,
          if (principal.id.isNotEmpty) 'rol/${principal.id}': null,
        }, generation);
        if (_current(generation)) _authoritySubscriptions = authority;
      }
    },
  );

  void _discardRevokedGrant(AccessSnapshot next) {
    final previous = snapshot;
    if (previous == null) return;
    if (!previous.accountOnly &&
            (previous.project?.id != next.project?.id ||
                previous.membership?.id != next.membership?.id ||
                previous.role.id != next.role.id ||
                previous.role.name != next.role.name ||
                previous.projectHasBase && !next.projectHasBase) ||
        !next.permissionCodes.containsAll(previous.permissionCodes)) {
      state = AccessState(
        principalAdministrator: principalAdministrator,
        refreshing: true,
      );
    }
  }

  Future<void> resync() async {
    if (!_alive) return;
    _pending = true;
    if (_running) return;
    _running = true;
    _resyncFinished = Completer<void>();
    var attemptGeneration = _generation;
    state = AccessState(
      snapshot: snapshot,
      policy: state.policy,
      disconnected: state.disconnected,
      principalAdministrator: principalAdministrator,
      refreshing: true,
    );
    try {
      if (service.subscriptionsLost) {
        _reconnecting = false;
        _connect = null;
        _authoritySubscriptions = null;
        _subscriptions.clear();
        _resetSubscription = null;
        _resetAttempted = false;
      }
      if (_connect == null) {
        final unsubscribe = await service.watch('PB_CONNECT', () {
          // Initial sync already awaits this POST; invalidate only on reconnect.
          if (_connect == null || !_alive) return;
          if (kDebugMode && _outage != null) {
            debugPrint(
              '[access] PB_CONNECT +${_outage!.elapsedMilliseconds}ms',
            );
          }
          _reconnecting = true;
          invalidate();
        });
        if (!_alive) {
          await _unsubscribe(unsubscribe);
          return;
        }
        _connect = unsubscribe;
      }
      while (_pending && _alive) {
        _pending = false;
        final generation = _generation;
        attemptGeneration = generation;
        if (_reconnecting) {
          _reconnecting = false;
          _resetAttempted = false;
          _resetSubscription = null;
          await service.resumeRequiredTopics();
          if (!_current(generation)) continue;
        }
        var next = await _read(generation);
        if (!_current(generation)) continue;
        _discardRevokedGrant(next);
        final topics = service.topics(next);
        await _syncTopics(topics, generation);
        if (!_current(generation)) continue;
        // Subscribe first, then reread to close the initial read/subscribe race.
        next = await _read(generation);
        if (!_current(generation)) continue;
        _discardRevokedGrant(next);
        if (!mapEquals(topics, service.topics(next))) {
          _pending = true;
          continue;
        }
        if (!service.connected) throw StateError('Disconnected');
        if (!next.administrator &&
            !session.projectChosen &&
            !session.projectAutoAttempted &&
            session.candidateProjectId == null &&
            next.assignedProjects.length == 1) {
          session.candidateProjectId = next.assignedProjects.single.id;
          session.projectAutoAttempted = true;
          _pending = true;
          continue;
        }
        if (!next.administrator && session.candidateProjectId != null) {
          if (next.project?.id == session.candidateProjectId &&
              next.membership != null) {
            session.selectedProjectId = session.candidateProjectId;
            session.projectChosen = true;
          } else {
            _selectionRejected = true;
          }
          session.candidateProjectId = null;
        }
        if (session.projectChosen &&
            !next.administrator &&
            session.selectedProjectId != null &&
            next.membership == null) {
          session.selectedProjectId = null;
        }
        final membershipProject = next.membership?.projectId;
        if (membershipProject != null && membershipProject.isNotEmpty) {
          _lastMembershipProjectId = membershipProject;
        }
        if (_resetSignaled && next.membership != null) {
          _resetSignaled = false;
        }
        state = AccessState(
          snapshot: next,
          policy: AdmissionPolicy.forApi(service.client.baseURL),
          principalAdministrator: principalAdministrator,
          known: true,
          error: _selectionRejected
              ? 'No se pudo seleccionar el proyecto. Selecciona otro o reintenta.'
              : null,
        );
        if (kDebugMode && _outage != null) {
          debugPrint(
            '[access] synchronized +${_outage!.elapsedMilliseconds}ms',
          );
          _outage = null;
        }
      }
    } catch (failure) {
      if (attemptGeneration == _generation) _pending = false;
      if (_current(attemptGeneration)) {
        if (failure is InvalidProjectRole &&
            session.candidateProjectId != null) {
          session.candidateProjectId = null;
          _selectionRejected = true;
          _pending = true;
          return;
        }
        final denied =
            failure is InvalidProjectRole ||
            failure is ClientException &&
                const {401, 403, 404}.contains(failure.statusCode);
        state = AccessState(
          snapshot: denied ? null : snapshot,
          policy: state.policy,
          principalAdministrator: principalAdministrator,
          error: denied
              ? 'No se pudo confirmar tu autorización. Reintenta o cierra sesión.'
              : 'No se pudo verificar tu acceso. Reintenta cuando tengas conexión.',
        );
      }
    } finally {
      _running = false;
      _resyncFinished?.complete();
      _resyncFinished = null;
      if (_alive && _pending) unawaited(resync());
    }
  }

  Future<void> shutdown() {
    return _shutdown ??= _shutdownSubscriptions();
  }

  Future<void> _shutdownSubscriptions() async {
    _disposed = true;
    ++_generation;
    _pending = false;
    final running = _resyncFinished?.future;
    if (running != null) await running;
    final callbacks = [
      ?_connect,
      ?_resetSubscription,
      ..._subscriptions.values.map((subscription) => subscription.$2),
    ];
    _connect = null;
    _resetSubscription = null;
    _subscriptions.clear();
    await Future.wait(callbacks.map(_unsubscribe));
    try {
      service.close();
    } catch (_) {
      if (kDebugMode) debugPrint('[access] Failed to close access service');
      rethrow;
    }
  }

  void _dispose() {
    unawaited(shutdown().catchError((_) {
      if (kDebugMode) debugPrint('[access] Failed to dispose access service');
    }));
  }
}
