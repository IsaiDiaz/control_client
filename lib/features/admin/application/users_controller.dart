import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocketbase/pocketbase.dart';

import '../data/user_service.dart';
import '../../../core/app_providers.dart';
import '../../../core/notices.dart';

enum PermissionOverride { inherit, allow, deny }

enum CreationCheck { detected, uncertain, unavailable }

final usersProvider = NotifierProvider.autoDispose
    .family<UsersController, UsersState, SessionKey>(UsersController.new);

// In-memory only; a new admitted session discards the previous session's locks.
final importedAssignmentLocksProvider = Provider<Map<String, Set<String>>>((
  ref,
) {
  ref.watch(currentSessionProvider);
  return {};
});

const _unchanged = Object();

/// Usuarios por grupo; cada grupo es una página de PocketBase.
const usersGroupSize = 50;

/// Opción del selector de proyecto que reúne a todos los usuarios.
const allUsersFilter = '*all';

/// Pausa antes de enviar cada búsqueda al servidor.
const searchDebounce = Duration(milliseconds: 300);

/// Orden de roles del gestor original en la tabla (identificador del legado).
const legacyRoleOrder = [
  'ADMINISTRADOR',
  'SUPERVISOR',
  'IMPRESOR',
  'ENSOBRADOR',
  'TECNICO',
  'LAPTOP',
];

/// Orden de roles del módulo de resumen del gestor original.
const summaryRoleOrder = [
  'ADMINISTRADOR',
  'LAPTOP',
  'SUPERVISOR',
  'IMPRESOR',
  'ENSOBRADOR',
  'TECNICO',
];

/// Nombre completo con apellidos primero, como en el gestor original.
String fullName(RecordModel user) => [
  user.getStringValue('primer_apellido'),
  user.getStringValue('segundo_apellido'),
  user.getStringValue('primer_nombre'),
  user.getStringValue('segundo_nombre'),
].where((s) => s.isNotEmpty).join(' ');

/// Estados del original: solo un booleano recibido define el estado.
String stateLabel(Object? value, {required String yes, required String no}) =>
    value is bool ? (value ? yes : no) : '—';

class UsersState {
  UsersState({
    List<RecordModel> users = const [],
    List<RecordModel> census = const [],
    this.total,
    projects = const [],
    roles = const [],
    permissions = const [],
    memberships = const [],
    assignments = const [],
    bulkSelection = const <String>{},
    this.projectFilter,
    this.selected,
    this.membership,
    Map<String, String> draft = const {},
    fieldErrors = const {},
    Set<String> grants = const <String>{},
    denials = const <String>{},
    this.role = '',
    this.disponible,
    this.search = '',
    this.group = 0,
    this.error,
    this.message,
    this.revision = 0,
    this.loading = false,
    this.saving = false,
    this.editable = false,
    this.own = false,
    this.catalogsReady = false,
  }) : users = List.unmodifiable(users),
       census = List.unmodifiable(census),
       projects = List.unmodifiable(projects),
       roles = List.unmodifiable(roles),
       permissions = List.unmodifiable(permissions),
       memberships = List.unmodifiable(memberships),
       assignments = List.unmodifiable(assignments),
       bulkSelection = Set.unmodifiable(bulkSelection),
       draft = Map.unmodifiable(draft),
       fieldErrors = Map.unmodifiable(fieldErrors),
       grants = Set.unmodifiable(grants),
       denials = Set.unmodifiable(denials);
  final List<RecordModel> users;
  final List<RecordModel> census;
  final int? total;
  final List<RecordModel> projects, roles, permissions, memberships;
  final List<RecordModel> assignments;
  final Set<String> bulkSelection;
  final String? projectFilter;
  final RecordModel? selected, membership;
  final Map<String, String> draft, fieldErrors;
  final Set<String> grants, denials;
  final String role, search;

  /// Disponibilidad de la membresía; nula si el servidor no la envió.
  final bool? disponible;
  final String? error, message;
  final int group, revision;
  final bool loading, saving, editable, catalogsReady;

  /// La cuenta abierta es la del administrador de esta sesión.
  final bool own;
  bool get busy => loading || saving;

  /// Vista «Todos los usuarios»: ningún proyecto concreto.
  bool get allUsers => projectFilter == null || projectFilter == allUsersFilter;

  UsersState copyWith({
    List<RecordModel>? users,
    List<RecordModel>? census,
    Object? total = _unchanged,
    projects,
    roles,
    permissions,
    memberships,
    assignments,
    Set<String>? bulkSelection,
    Object? projectFilter = _unchanged,
    Object? selected = _unchanged,
    membership = _unchanged,
    Map<String, String>? draft,
    fieldErrors,
    Set<String>? grants,
    denials,
    String? role,
    Object? disponible = _unchanged,
    search,
    int? group,
    Object? error = _unchanged,
    message = _unchanged,
    int? revision,
    bool? loading,
    saving,
    own,
    editable,
    catalogsReady,
  }) => UsersState(
    users: users ?? this.users,
    census: census ?? this.census,
    total: identical(total, _unchanged) ? this.total : total as int?,
    projects: projects ?? this.projects,
    roles: roles ?? this.roles,
    permissions: permissions ?? this.permissions,
    memberships: memberships ?? this.memberships,
    assignments: assignments ?? this.assignments,
    bulkSelection: bulkSelection ?? this.bulkSelection,
    projectFilter: identical(projectFilter, _unchanged)
        ? this.projectFilter
        : projectFilter as String?,
    selected: identical(selected, _unchanged)
        ? this.selected
        : selected as RecordModel?,
    membership: identical(membership, _unchanged)
        ? this.membership
        : membership as RecordModel?,
    draft: draft ?? this.draft,
    fieldErrors: fieldErrors ?? this.fieldErrors,
    grants: grants ?? this.grants,
    denials: denials ?? this.denials,
    role: role ?? this.role,
    disponible: identical(disponible, _unchanged)
        ? this.disponible
        : disponible as bool?,
    search: search ?? this.search,
    group: group ?? this.group,
    error: identical(error, _unchanged) ? this.error : error as String?,
    message: identical(message, _unchanged) ? this.message : message as String?,
    revision: revision ?? this.revision,
    loading: loading ?? this.loading,
    saving: saving ?? this.saving,
    own: own ?? this.own,
    editable: editable ?? this.editable,
    catalogsReady: catalogsReady ?? this.catalogsReady,
  );

  String roleName(String id) =>
      roles
          .where((r) => r.id == id)
          .map((r) => r.getStringValue('nombre_rol'))
          .firstOrNull ??
      '';

  String membershipRoleLabel(RecordModel membership) {
    final alternate = membership.getStringValue('rol');
    final name = roleName(
      alternate.isEmpty ? selected?.getStringValue('rol') ?? '' : alternate,
    );
    return '${name.isEmpty ? 'No disponible' : name}${alternate.isEmpty ? ' (heredado)' : ''}';
  }

  String? get selectedStatusProject =>
      !allUsers && projects.any((p) => p.id == projectFilter)
      ? projectFilter
      : null;

  /// Los estados solo tienen sentido para un proyecto seleccionado.
  String? get statusProject => selectedStatusProject;

  Set<String> get memberIds => {
    if (projectFilter != null)
      for (final m in assignments)
        if (m.getStringValue('proyecto') == projectFilter)
          m.getStringValue('usuario'),
  };

  /// Usuarios del alcance del resumen: miembros del proyecto o todos.
  List<RecordModel> get projectUsers => allUsers
      ? census
      : census.where((u) => memberIds.contains(u.id)).toList();

  /// Candidatos a asignar: del censo, los que aún no son miembros.
  List<RecordModel> get eligibleUsers {
    if (allUsers) return [];
    final ids = memberIds;
    return census.where((u) => !ids.contains(u.id)).toList();
  }
  List<RecordModel> eligibleUsersFor(String projectId) {
    final assigned = assignments
        .where((m) => m.getStringValue('proyecto') == projectId)
        .map((m) => m.getStringValue('usuario'))
        .toSet();
    return census.where((u) => !assigned.contains(u.id)).toList();
  }

  bool? assignedToSelectedProject(String userId) {
    if (selectedStatusProject == null) return null;
    return assignments.any(
      (m) =>
          m.getStringValue('usuario') == userId &&
          m.getStringValue('proyecto') == selectedStatusProject,
    );
  }

  RecordModel? assignmentFor(String userId) {
    final projectId = statusProject;
    if (projectId == null) return null;
    final matches = assignments.where(
      (m) =>
          m.getStringValue('usuario') == userId &&
          m.getStringValue('proyecto') == projectId,
    );
    return matches.length == 1 ? matches.single : null;
  }

  List<RecordModel> projectsFor(String userId) {
    final ids = assignments
        .where((m) => m.getStringValue('usuario') == userId)
        .map((m) => m.getStringValue('proyecto'))
        .where((id) => id.isNotEmpty)
        .toSet();
    return [
      for (final id in ids)
        projects.where((p) => p.id == id).firstOrNull ??
            RecordModel({'id': id, 'nombre_proyecto': id}),
    ];
  }

  int _rank(RecordModel user) {
    final known = legacyRoleOrder.indexOf(
      roleName(user.getStringValue('rol')).toUpperCase(),
    );
    if (known >= 0) return known;
    // Roles no previstos en el original: después de los conocidos, por catálogo.
    final position = roles.indexWhere(
      (r) => r.id == user.getStringValue('rol'),
    );
    return legacyRoleOrder.length + (position < 0 ? roles.length : position);
  }

  /// Conteo de miembros del proyecto seleccionado por rol.
  Map<String, int> get roleCounts => {
    for (final role in roles)
      role.id: projectUsers
          .where((u) => u.getStringValue('rol') == role.id)
          .length,
  };

  /// Catálogo de roles: orden conocido del resumen y el resto al final.
  List<RecordModel> get orderedRoles {
    int rank(RecordModel role) {
      final known = summaryRoleOrder.indexOf(
        role.getStringValue('nombre_rol').toUpperCase(),
      );
      return known < 0 ? summaryRoleOrder.length + roles.indexOf(role) : known;
    }

    return [...roles]..sort((a, b) => rank(a).compareTo(rank(b)));
  }

  /// Orden del original dentro de la página: por rol y luego por usuario.
  /// shortcut: los cortes de página los fija el servidor por usuario; el orden
  /// global por rol requiere ordenar en servidor por rol, no disponible aquí.
  List<RecordModel> get sortedUsers => List.of(users)
    ..sort((a, b) {
      final byRole = _rank(a).compareTo(_rank(b));
      return byRole != 0
          ? byRole
          : a
                .getStringValue('nombre_usuario')
                .compareTo(b.getStringValue('nombre_usuario'));
    });

  /// Grupos según el total del servidor, no según la página mostrada.
  int get groupCount => ((total ?? users.length) / usersGroupSize).ceil();

  List<RecordModel> get filteredUsers => sortedUsers;

  List<RecordModel> get visibleUsers => sortedUsers;

  /// CI repetidos en la lista completa; un CI vacío no cuenta como repetido.
  Set<String> get duplicateDocuments {
    final seen = <String>{}, duplicates = <String>{};
    for (final user in projectUsers) {
      final document = user.getStringValue('carnet_identidad');
      if (document.isNotEmpty && !seen.add(document)) duplicates.add(document);
    }
    return duplicates;
  }

  Set<String> get inherited {
    final id = role.isEmpty ? selected?.getStringValue('rol') : role;
    final matches = roles.where((r) => r.id == id);
    return matches.length == 1 ? relationIds(matches.single, 'permisos') : {};
  }

  bool get roleValid {
    final id = role.isEmpty ? selected?.getStringValue('rol') : role;
    return roles.any(
      (r) =>
          r.id == id &&
          (role.isEmpty || r.getStringValue('nombre_rol') != 'ADMINISTRADOR'),
    );
  }

  Set<String> get effective => effectivePermissions(inherited, grants, denials);
}

class UsersController extends Notifier<UsersState> {
  UsersController(this.session);
  final SessionKey session;
  late UserService service;
  bool _disposed = false;
  bool get _alive => !_disposed && ref.read(currentSessionProvider) == session;
  int _listGeneration = 0, _detailGeneration = 0;
  Timer? _searchTimer;
  UsersState _snapshot = UsersState();
  // shortcut: a missing read after POST is not proof of absence; keep local
  // uncertainty until a later read confirms it (server uniqueness is not guaranteed).
  final Map<String, Set<String>> _unverifiedAssignments = {};
  final Map<String, Set<String>> _confirmedAssignments = {};
  final Set<String> _uncertainRemovals = {};
  String? _unverifiedUsername;
  (int, int)? _pendingDocument;
  final _blockedDocuments = <(int, int)>{};
  final _salt = (
    Random.secure().nextInt(1 << 32),
    Random.secure().nextInt(1 << 32),
  );
  (int, int) _documentKey(String ci) =>
      (Object.hash(_salt.$1, ci), Object.hash(_salt.$2, ci));
  bool get creationUnverified => _unverifiedUsername != null;

  // Riverpod throws on `state` after dispose; keep the last snapshot so late
  // widgets and tests read stale data instead of crashing.
  UsersState get _view {
    if (!_disposed) _snapshot = state;
    return _snapshot;
  }

  void _set(UsersState next) {
    state = next;
    _snapshot = next;
  }

  @override
  UsersState build() {
    service = ref.watch(userServiceProvider(session));
    ref.onDispose(() {
      _disposed = true;
      _searchTimer?.cancel();
      ++_listGeneration;
      ++_detailGeneration;
    });
    return _snapshot = UsersState();
  }

  List<RecordModel> get users => _view.users;
  Set<String> get bulkSelection => _view.bulkSelection;
  set users(List<RecordModel> value) => _set(state.copyWith(users: value));
  List<RecordModel> get census => _view.census;
  set census(List<RecordModel> value) => _set(state.copyWith(census: value));
  set total(int? value) => _set(state.copyWith(total: value));
  bool get own => _view.own;
  set own(bool value) => _set(state.copyWith(own: value));
  List<RecordModel> get projects => _view.projects;
  set projects(List<RecordModel> value) =>
      _set(state.copyWith(projects: value));
  List<RecordModel> get roles => _view.roles;
  set roles(List<RecordModel> value) => _set(state.copyWith(roles: value));
  List<RecordModel> get permissions => _view.permissions;
  set permissions(List<RecordModel> value) =>
      _set(state.copyWith(permissions: value));
  List<RecordModel> get memberships => _view.memberships;
  set memberships(List<RecordModel> value) =>
      _set(state.copyWith(memberships: value));
  void filterProject(String? id) {
    if (!_alive) return;
    ++_listGeneration;
    _set(
      state.copyWith(
        projectFilter: id,
        group: 0,
        users: [],
        total: null,
        error: null,
        bulkSelection: <String>{},
      ),
    );
    load();
  }

  void toggleBulk(String id, {String? targetProjectId}) {
    final eligible = targetProjectId == null
        ? _view.eligibleUsers
        : _view.eligibleUsersFor(targetProjectId);
    if (!_alive || busy || !eligible.any((u) => u.id == id)) return;
    final selected = {..._view.bulkSelection};
    if (!selected.add(id)) selected.remove(id);
    _set(state.copyWith(bulkSelection: selected));
  }

  void selectAllEligible({String? targetProjectId}) {
    if (!_alive || busy) return;
    _set(
      state.copyWith(
        bulkSelection: (targetProjectId == null
                ? _view.eligibleUsers
                : _view.eligibleUsersFor(targetProjectId))
            .map((u) => u.id)
            .toSet(),
      ),
    );
  }

  void clearBulk() {
    if (!_alive || busy) return;
    _set(state.copyWith(bulkSelection: <String>{}));
  }

  Future<bool> assignSelected({String? targetProjectId}) async {
    if (!_alive ||
        busy ||
        (targetProjectId ?? _view.projectFilter) == null ||
        _view.bulkSelection.isEmpty ||
        service.canWrite?.call() == false) {
      return false;
    }
    final projectId = targetProjectId ?? _view.projectFilter!;
    final locked = ref.read(importedAssignmentLocksProvider)[projectId] ?? {};
    final pending = _unverifiedAssignments.putIfAbsent(
      projectId,
      () => <String>{},
    );
    final confirmedAttempts = _confirmedAssignments.putIfAbsent(
      projectId,
      () => <String>{},
    );
    final selectedIds = _view.bulkSelection;
    List<RecordModel>? latestAssignments;
    var completed = false;
    saving = true;
    error = null;
    message = null;
    try {
      final existing = await service.projectAssignments(projectId);
      if (!_alive) return false;
      final assigned = existing.map((m) => m.getStringValue('usuario')).toSet();
      final targets = _view.census
          .where(
            (u) => selectedIds.contains(u.id) && !assigned.contains(u.id),
          )
          .toList();
      final createdIds = <String, String>{};
      final failed = <String, String>{};
      final failedIds = <String>{};
      var skipped = selectedIds.intersection(assigned).length;
      var revoked = false;
      for (final user in targets) {
        if (!_alive || service.canWrite?.call() == false) {
          revoked = true;
          break;
        }
        if (locked.contains(user.id)) {
          failed[user.id] = user.getStringValue('nombre_usuario');
          failedIds.add(user.id);
          continue;
        }
        if (pending.contains(user.id)) continue;
        // Only this operation's immediate readback may reconcile an uncertain
        // POST; a later generic load cannot attribute a relation to this attempt.
        confirmedAttempts.add(user.id);
        try {
          final (_, created) = await service.assignMembership(
            userId: user.id,
            projectId: projectId,
            role: '',
          );
          if (created) {
            createdIds[user.id] = user.getStringValue('nombre_usuario');
            pending.add(user.id);
          } else {
            skipped++;
          }
          assigned.add(user.id);
        } catch (failure) {
          failed[user.id] = user.getStringValue('nombre_usuario');
          failedIds.add(user.id);
          // A timeout or server error after POST may hide a committed create.
          if (failure is! ClientException ||
              failure.statusCode < 400 ||
              failure.statusCode >= 500 ||
              failure.statusCode == 408 ||
              failure.statusCode == 429) {
            pending.add(user.id);
          } else {
            confirmedAttempts.remove(user.id);
          }
          if (service.canWrite?.call() == false) {
            revoked = true;
            break;
          }
        }
      }
      if (revoked) {
        failedIds.addAll(
          targets.map((u) => u.id).where((id) => !assigned.contains(id)),
        );
      }
      if (!_alive) return false;
      // Releer siempre: nunca presentar una escritura como confirmada sin
      // reflejar la fuente remota, incluso si hubo fallos parciales.
      try {
        final fresh = await service.allAssignments();
        latestAssignments = fresh;
        if (!_alive) return false;
        final verified = fresh
            .where((m) => m.getStringValue('proyecto') == projectId)
            .map((m) => m.getStringValue('usuario'))
            .toSet();
        final confirmedReadback = verified.intersection(confirmedAttempts);
        pending.removeAll(confirmedReadback);
        confirmedAttempts.clear();
        final unverified = targets
            .where((u) => pending.contains(u.id))
            .toList();
        failedIds.addAll(selectedIds.intersection(pending));
        final confirmed =
            createdIds.entries
                .where((e) => verified.contains(e.key))
                .map((e) => e.value)
                .toList()
              ..addAll(
                failed.entries
                    .where((e) => verified.contains(e.key))
                    .map((e) => e.value),
              );
        failedIds.removeAll(verified);
        final rejected = failed.entries
            .where((e) => !verified.contains(e.key) && !pending.contains(e.key))
            .map((e) => e.value)
            .toList();
        failedIds.addAll(unverified.map((u) => u.id));
        _set(
          state.copyWith(
            assignments: fresh,
            memberships: selected == null
                ? memberships
                : fresh
                      .where((m) => m.getStringValue('usuario') == selected!.id)
                      .toList(),
            bulkSelection: failedIds,
          ),
        );
        final complete = rejected.isEmpty && unverified.isEmpty && !revoked;
        completed = complete;
        message = complete
            ? null
            :
            'Asignados: ${confirmed.isEmpty ? "ninguno" : confirmed.join(", ")}. '
            'Ya asignados: $skipped. '
            'Fallidos: ${rejected.isEmpty ? "ninguno" : rejected.join(", ")}.'
            '${revoked ? " Acceso revocado; resto sin procesar." : ""}';
        if (rejected.isNotEmpty) {
          error = 'No se pudieron asignar: ${rejected.join(", ")}.';
        } else if (complete) {
          ref
              .read(noticeProvider.notifier)
              .success('Asignación completada.');
        }
        if (unverified.isNotEmpty) {
          error =
              'No se pudo verificar asignación: ${unverified.map((u) => u.getStringValue('nombre_usuario')).join(", ")}. Relee las membresías antes de reintentar; no se reenviarán estas altas sin confirmación.';
        }
      } catch (_) {
        failedIds.addAll(targets.map((u) => u.id).where(pending.contains));
        _set(state.copyWith(bulkSelection: failedIds));
        error =
            'Resultado sin verificar: ${createdIds.length} asignaciones aceptadas, '
            '${failed.length} fallidas o no verificadas, $skipped ya asignadas. '
            'No se pudieron actualizar las membresías; verifica antes de reintentar.';
      }
    } catch (_) {
      if (_alive) {
        error = 'No se pudieron comprobar las membresías; no se asignó nadie.';
      }
    } finally {
      if (_alive) saving = false;
    }
    if (_alive) {
      await load(knownAssignments: latestAssignments, preserveError: true);
    }
    return _alive && completed;
  }

  /// Asocia los usuarios recién importados al proyecto elegido. Devuelve null
  /// si no se puede iniciar la operación.
  Future<ProjectAssignmentOutcome?> assignImportedUsers({
    required Set<String> userIds,
    required String projectId,
  }) async {
    if (!_alive ||
        busy ||
        service.canWrite?.call() == false ||
        userIds.isEmpty ||
        projectId.isEmpty) {
      return null;
    }
    saving = true;
    error = null;
    final locks = ref
        .read(importedAssignmentLocksProvider)
        .putIfAbsent(projectId, () => <String>{});
    final blocked = userIds.intersection(locks);
    final targets = userIds.difference(locks);
    locks.addAll(targets);
    try {
      final outcome = targets.isEmpty
          ? ProjectAssignmentOutcome(assigned: [], failed: [])
          : await service.assignUsersToProject(
              projectId: projectId,
              userIds: targets,
            );
      locks.removeAll(outcome.assigned);
      locks.removeAll(outcome.failed);
      final combined = ProjectAssignmentOutcome(
        assigned: outcome.assigned,
        failed: outcome.failed,
        uncertain: [...blocked, ...outcome.uncertain],
      );
      if (!_alive) return combined;
      await load();
      return combined;
    } catch (_) {
      locks.addAll(userIds);
      if (_alive) {
        error = 'No se pudieron asociar los usuarios al proyecto.';
      }
      return ProjectAssignmentOutcome(
        assigned: const [],
        failed: const [],
        uncertain: userIds.toList(),
      );
    } finally {
      if (_alive) saving = false;
    }
  }

  RecordModel? get selected => _view.selected;
  set selected(RecordModel? value) => _set(state.copyWith(selected: value));
  RecordModel? get membership => _view.membership;
  set membership(RecordModel? value) => _set(state.copyWith(membership: value));
  Map<String, String> get draft => _view.draft;
  set draft(Map<String, String> value) => _set(state.copyWith(draft: value));
  Map<String, String> get fieldErrors => _view.fieldErrors;
  set fieldErrors(Map<String, String> value) =>
      _set(state.copyWith(fieldErrors: value));
  Set<String> get grants => _view.grants;
  set grants(Set<String> value) => _set(state.copyWith(grants: value));
  Set<String> get denials => _view.denials;
  set denials(Set<String> value) => _set(state.copyWith(denials: value));
  String get role => _view.role;
  set role(String value) => _set(state.copyWith(role: value));
  bool? get disponible => _view.disponible;
  void setMembershipState({bool? disponible}) {
    if (!_alive ||
        busy ||
        own ||
        membership == null ||
        !catalogsReady ||
        !roleValid ||
        service.canWrite?.call() == false) {
      return;
    }
    _set(
      state.copyWith(
        disponible: disponible != null && _view.disponible != null
            ? disponible
            : _unchanged,
      ),
    );
  }

  String get search => _view.search;
  set search(String value) => _set(state.copyWith(search: value));
  int get group => _view.group;
  set group(int value) => _set(state.copyWith(group: value));
  String? get error => _view.error;
  set error(String? value) => _set(state.copyWith(error: value));
  String? get message => _view.message;
  set message(String? value) => _set(state.copyWith(message: value));
  int get revision => _view.revision;
  set revision(int value) => _set(state.copyWith(revision: value));
  bool get loading => _view.loading;
  set loading(bool value) => _set(state.copyWith(loading: value));
  bool get saving => _view.saving;
  set saving(bool value) => _set(state.copyWith(saving: value));
  bool get editable => _view.editable;
  set editable(bool value) => _set(state.copyWith(editable: value));
  bool get catalogsReady => _view.catalogsReady;
  set catalogsReady(bool value) => _set(state.copyWith(catalogsReady: value));
  bool get busy => _view.busy;
  int get groupCount => _view.groupCount;
  Set<String> get duplicateDocuments => _view.duplicateDocuments;
  Set<String> get inherited => _view.inherited;
  bool get roleValid => _view.roleValid;
  Set<String> get effective => _view.effective;
  void editIdentity(String field, String value) =>
      draft = {...draft, field: value};

  Future<bool> createGlobal({
    required Map<String, String> names,
    required String ci,
    required String role,
    required String password,
    required String passwordConfirm,
  }) async {
    if (!_alive ||
        busy ||
        service.canWrite?.call() == false ||
        creationUnverified) {
      return false;
    }
    if (_blockedDocuments.contains(_documentKey(ci))) {
      error = 'Este CI pertenece a un intento sin respuesta definitiva. No repitas esa alta en esta sesión.';
      return false;
    }
    saving = true;
    error = null;
    message = null;
    try {
      await service.createGlobal(
        names: names,
        ci: ci,
        role: role,
        password: password,
        passwordConfirm: passwordConfirm,
      );
      if (!_alive) return true;
      saving = false;
      await load();
      if (_alive) {
        final failed = error != null;
        error = null;
        if (failed) {
          _blockedDocuments.add(_documentKey(ci));
          message = 'Cuenta creada; no se pudo actualizar la lista. Recarga antes de asignarla; no repitas el alta.';
          ref.read(noticeProvider.notifier).success(message!);
          return true;
        }
        message = 'Cuenta creada. Para verla aquí, asígnala al proyecto con Agregar usuarios.';
        ref.read(noticeProvider.notifier).success(message!);
      }
      return true;
    } on UnverifiedUserCreation catch (e) {
      _unverifiedUsername = e.username;
      _pendingDocument = _documentKey(ci);
      _blockedDocuments.add(_pendingDocument!);
      if (_alive) {
        error = 'Resultado sin verificar. Usa Comprobar resultado; no repitas esta alta.';
      }
    } on FormatException catch (e) {
      if (_alive) {
        error = e.message;
      }
    } catch (_) {
      if (_alive) {
        error =
            'No se pudo crear la cuenta. Revisa los datos y las reglas API.';
      }
    } finally {
      if (_alive) saving = false;
    }
    return false;
  }

  Future<CreationCheck> checkCreation() async {
    if (!_alive || !creationUnverified || busy) {
      return CreationCheck.unavailable;
    }
    loading = true;
    try {
      final fresh = await service.listAll();
      if (!_alive) return CreationCheck.unavailable;
      final found = fresh.any(
        (u) =>
            u.getStringValue('nombre_usuario') == _unverifiedUsername &&
            _documentKey(u.getStringValue('carnet_identidad')) ==
                _pendingDocument,
      );
      if (found) {
        // La comprobación necesita la lista completa; la tabla recarga su página.
        _unverifiedUsername = null;
        _pendingDocument = null;
        error = null;
        message = 'Cuenta detectada en el servidor. Para verla aquí, asígnala al proyecto con Agregar usuarios.';
        await load();
        return CreationCheck.detected;
      }
      error = 'No se detectó la cuenta. Su ausencia en esta lectura no demuestra que el alta falló; no la repitas.';
      return CreationCheck.uncertain;
    } catch (_) {
      if (_alive) {
        error = 'No se pudo comprobar el resultado. No se sabe si la cuenta fue creada; no la repitas.';
      }
      return CreationCheck.unavailable;
    } finally {
      if (_alive) loading = false;
    }
  }

  void startDifferentCreation() {
    if (!_alive || !creationUnverified || busy) return;
    _unverifiedUsername = null;
    _pendingDocument = null;
    error = null;
    message = null;
    // The document fingerprint remains blocked for this controller session.
  }

  /// La búsqueda se envía al servidor tras una pausa breve; vuelve al primer
  /// grupo. Las respuestas tardías se descartan en [load].
  void query(String value) {
    if (!_alive) return;
    ++_listGeneration;
    _set(
      state.copyWith(
        search: value,
        group: 0,
        users: [],
        total: null,
        error: null,
        loading: false,
      ),
    );
    _searchTimer?.cancel();
    _searchTimer = Timer(searchDebounce, load);
  }

  /// Cambia de grupo: cada grupo es una página del servidor.
  Future<void> showGroup(int value) async {
    if (!_alive) return;
    final next = value.clamp(0, max(0, _view.groupCount - 1)).toInt();
    if (next == _view.group) return;
    group = next;
    await load();
  }

  Future<void> initialize() async {
    if (!_alive || busy) return;
    loading = true;
    catalogsReady = false;
    try {
      final result = await Future.wait([
        service.catalog('proyecto'),
        service.catalog('rol'),
        service.catalog('permiso'),
      ]);
      if (!_alive) return;
      projects = result[0];
      if (_view.projectFilter != allUsersFilter &&
          !_view.projects.any((p) => p.id == _view.projectFilter)) {
        _set(state.copyWith(projectFilter: allUsersFilter, group: 0));
      }
      roles = result[1];
      permissions = result[2];
      catalogsReady =
          roles.isNotEmpty &&
          roles.every((r) => r.getStringValue('nombre_rol').isNotEmpty) &&
          permissions.every(
            (p) => p.getStringValue('nombre_permiso').isNotEmpty,
          );
      if (!catalogsReady) {
        error = 'Catálogo incompleto; no se pueden editar permisos.';
      }
    } catch (_) {
      if (_alive) {
        error = 'No se pudieron leer los catálogos. Reintenta la carga.';
      }
    } finally {
      if (_alive) {
        loading = false;
      }
    }
    if (_alive) await load();
  }

  /// Carga la página del servidor, el censo del resumen y las membresías del
  /// alcance; una respuesta tardía de otra carga se descarta.
  Future<void> load({
    List<RecordModel>? knownAssignments,
    bool preserveError = false,
  }) async {
    if (!_alive) return;
    final generation = ++_listGeneration;
    _searchTimer?.cancel();
    final project = _view.projectFilter;
    final scope = project == null || project == allUsersFilter ? null : project;
    loading = true;
    try {
      // Keep memberships of other projects to report current-project status.
      final memberships = knownAssignments == null
          ? service.allAssignments()
          : Future.value(knownAssignments);
      final page = memberships.then(
        (list) => service.pageUsers(
          memberIds: scope == null
              ? null
              : {
                  for (final m in list)
                    if (m.getStringValue('proyecto') == scope)
                      m.getStringValue('usuario'),
                },
          search: _view.search,
          page: _view.group + 1,
        ),
      );
      final results = await Future.wait<Object>([
        page,
        service.census(),
        memberships,
      ]);
      if (!_alive || generation != _listGeneration) return;
      final pageResult = results[0] as ResultList<RecordModel>;
      final censusUsers = results[1] as List<RecordModel>;
      final assignmentList = results[2] as List<RecordModel>;
      _set(
        state.copyWith(
          users: pageResult.items,
          total: pageResult.totalItems,
          census: censusUsers,
          assignments: assignmentList,
          error: preserveError ? _view.error : null,
        ),
      );
      // An unrelated existing relation cannot confirm an uncertain POST.
      for (final entry in _confirmedAssignments.entries) {
        final verified = _view.assignments
            .where((m) => m.getStringValue('proyecto') == entry.key)
            .map((m) => m.getStringValue('usuario'))
            .toSet()
            .intersection(entry.value);
        _unverifiedAssignments[entry.key]?.removeAll(verified);
        entry.value.removeAll(verified);
      }
      if (_view.group > 0 && _view.group >= _view.groupCount) {
        group = 0;
        await load(
          knownAssignments: knownAssignments,
          preserveError: preserveError,
        );
      }
    } catch (failure) {
      if (_alive && generation == _listGeneration) {
        // Un filtro rechazado es un error visible, nunca una lista vacía.
        _set(state.copyWith(users: [], total: null));
        if (!preserveError || _view.error == null) {
          error = failure is ClientException && failure.statusCode == 400
              ? 'El servidor rechazó la búsqueda. No se pudo cargar la lista de usuarios.'
              : 'No se pudo cargar la lista de usuarios.';
        }
      }
    } finally {
      if (_alive && generation == _listGeneration) {
        loading = false;
      }
    }
  }

  Future<void> select(RecordModel user) async {
    if (!_alive || saving) return;
    final generation = ++_detailGeneration;
    _set(
      state.copyWith(
        selected: null,
        membership: null,
        memberships: <RecordModel>[],
        draft: <String, String>{},
        fieldErrors: <String, String>{},
        grants: <String>{},
        denials: <String>{},
        role: '',
        editable: false,
        own: false,
        error: null,
        message: null,
        loading: true,
        revision: revision + 1,
      ),
    );
    try {
      final detail = await service.user(user.id);
      if (!_alive || generation != _detailGeneration) return;
      final entries = await service.memberships(user.id);
      if (!_alive || generation != _detailGeneration) return;
      final allowed = await service.canEdit(detail);
      if (!_alive || generation != _detailGeneration) return;
      selected = detail;
      memberships = entries;
      editable = allowed;
      own = detail.id == service.client.authStore.record?.id;
      draft = {
        for (final f in [
          ...identityFields,
          'carnet_identidad',
          'nombre_usuario',
        ])
          f: detail.getStringValue(f),
        'rol_principal': detail.getStringValue('rol'),
      };
      fieldErrors = {};
      revision++;
    } catch (_) {
      if (_alive && generation == _detailGeneration) {
        error = 'No se pudo leer la cuenta o sus membresías.';
      }
    } finally {
      if (_alive && generation == _detailGeneration) {
        loading = false;
      }
    }
  }

  void selectMembership(String projectId) {
    membership = null;
    final matches = memberships.where(
      (m) => m.getStringValue('proyecto') == projectId,
    );
    if (matches.length == 1) membership = matches.single;
    role = membership?.getStringValue('rol') ?? '';
    _set(
      state.copyWith(
        disponible: membership?.data['disponible'] is bool
            ? membership!.data['disponible'] as bool
            : null,
      ),
    );
    grants = relationIds(membership, 'permisos_adicionales');
    denials = relationIds(membership, 'permisos_revocados');
    error = null;
    message = null;
    revision++;
  }

  void changeRole(String value) {
    role = value;
  }

  void setOverride(String id, PermissionOverride value) {
    final nextGrants = {...grants}..remove(id);
    final nextDenials = {...denials}..remove(id);
    if (value == PermissionOverride.allow) {
      nextGrants.add(id);
    }
    if (value == PermissionOverride.deny) nextDenials.add(id);
    _set(state.copyWith(grants: nextGrants, denials: nextDenials));
  }

  void restore() {
    _set(state.copyWith(grants: <String>{}, denials: <String>{}));
  }

  Future<void> saveIdentity({String? principalRole}) async {
    if (!_alive || busy || selected == null || !editable || own) return;
    final errors = <String, String>{};
    for (final f in identityFields) {
      if ((draft[f]?.trim().isEmpty ?? true) && f != 'segundo_nombre') {
        errors[f] = 'Campo requerido.';
      } else if ((draft[f]?.trim().length ?? 0) > 100) {
        errors[f] = 'Máximo 100 caracteres.';
      }
    }
    fieldErrors = errors;
    if (fieldErrors.isNotEmpty) {
      return;
    }
    final original = selected!;
    final values = Map<String, String>.of(draft);
    await _save(() async {
      final saved = await service.saveIdentity(
        original,
        values,
        principalRole: principalRole ?? (own ? null : values['rol_principal']),
      );
      if (_alive) {
        selected = saved;
        users = [
          for (final u in users)
            if (u.id == saved.id) saved else u,
        ];
        census = [
          for (final u in census)
            if (u.id == saved.id) saved else u,
        ];
        draft = {
          for (final f in [
            ...identityFields,
            'carnet_identidad',
            'nombre_usuario',
          ])
            f: saved.getStringValue(f),
          'rol_principal': saved.getStringValue('rol'),
        };
        revision++;
      }
    });
  }

  void acceptOwnIdentity(RecordModel saved) {
    if (!_alive || !own || selected?.id != saved.id) return;
    selected = saved;
    users = [for (final u in users) if (u.id == saved.id) saved else u];
    census = [for (final u in census) if (u.id == saved.id) saved else u];
    draft = {
      for (final f in [
        ...identityFields,
        'carnet_identidad',
        'nombre_usuario',
      ])
        f: saved.getStringValue(f),
      'rol_principal': saved.getStringValue('rol'),
    };
    error = null;
    fieldErrors = {};
    revision++;
  }

  void reportOwnIdentityFailure(Object failure) {
    if (failure is FormatException) {
      error = failure.message;
    } else {
      error = 'No se pudo guardar. El borrador se conserva.';
    }
  }

  Future<bool> unassignMembership() async {
    final target = membership, user = selected;
    if (!_alive ||
        busy ||
        own ||
        target == null ||
        user == null ||
        service.canWrite?.call() == false) {
      return false;
    }
    if (_uncertainRemovals.contains(target.id)) {
      error =
          'Resultado anterior sin verificar. Recarga antes de otra operación.';
      return false;
    }
    saving = true;
    error = null;
    var accepted = false;
    try {
      await service.unassignMembership(
        membershipId: target.id,
        userId: user.id,
        projectId: target.getStringValue('proyecto'),
      );
      accepted = true;
    } catch (failure) {
      if (failure is StateError ||
          failure is ClientException &&
              failure.statusCode >= 400 &&
              failure.statusCode < 500 &&
              failure.statusCode != 408 &&
              failure.statusCode != 429) {
        error = 'No se desasignó: membresía ambigua, inexistente o acceso denegado.';
        if (_alive) saving = false;
        return false;
      }
      _uncertainRemovals.add(target.id);
    }
    try {
      final fresh = await service.allAssignments();
      if (!_alive) return false;
      final matches = fresh
          .where(
            (m) =>
                m.getStringValue('usuario') == user.id &&
                m.getStringValue('proyecto') ==
                    target.getStringValue('proyecto'),
          )
          .toList();
      _set(
        state.copyWith(
          assignments: fresh,
          memberships: fresh
              .where((m) => m.getStringValue('usuario') == user.id)
              .toList(),
        ),
      );
      if (matches.isEmpty &&
          (accepted || _uncertainRemovals.contains(target.id))) {
        membership = null;
        role = '';
        grants = {};
        denials = {};
        message = 'Usuario desasignado de este proyecto.';
        ref.read(noticeProvider.notifier).success(message!);
        // Directory and summary are loaded from the server after the modal closes.
        return true;
      }
      error = 'No se confirmó la desasignación. No se reenviará el DELETE en esta sesión.';
    } catch (_) {
      if (_alive) {
        error = accepted
            ? 'Desasignación guardada; no se pudo actualizar el directorio. Recarga.'
            : 'Resultado sin verificar; no repitas la desasignación. Recarga.';
      }
    } finally {
      if (_alive) saving = false;
    }
    return false;
  }

  Future<void> saveMembership() async {
    if (!_alive ||
        busy ||
        membership == null ||
        !catalogsReady ||
        !roleValid ||
        own ||
        service.canWrite?.call() == false) {
      return;
    }
    final draft = state;
    await _save(() async {
      final saved = await service.saveMembership(
        membership: draft.membership!,
        role: draft.role,
        grants: draft.grants,
        denials: draft.denials,
        disponible: draft.disponible,
      );
      if (!_alive) return;
      if (draft.disponible != null &&
          draft.membership!.data['disponible'] != draft.disponible &&
          saved.data['disponible'] != draft.disponible) {
        throw StateError('Membership update not confirmed');
      }
      membership = saved;
      memberships = [
        for (final m in memberships)
          if (m.id == saved.id) saved else m,
      ];
    });
  }

  Future<void> assignMembership(String projectId) async {
    if (!_alive || busy || selected == null || !catalogsReady || !roleValid) {
      return;
    }
    final userId = selected!.id, selectedRole = role;
    if (ref
            .read(importedAssignmentLocksProvider)[projectId]
            ?.contains(userId) ??
        false) {
      error = 'La asociación tiene un resultado incierto. Revisa manualmente; no reintentes en esta sesión.';
      return;
    }
    final pending = _unverifiedAssignments.putIfAbsent(
      projectId,
      () => <String>{},
    );
    if (pending.contains(userId)) {
      try {
      final fresh = await service.allAssignments();
      if (!_alive) return;
        _set(state.copyWith(assignments: fresh));
        final matches = fresh.where(
          (m) =>
              m.getStringValue('usuario') == userId &&
              m.getStringValue('proyecto') == projectId,
        );
        if (matches.length == 1) {
          memberships = fresh
              .where((m) => m.getStringValue('usuario') == userId)
              .toList();
          selectMembership(projectId);
          pending.remove(userId);
          message = 'La membresía ya existía; se ha seleccionado.';
          error = null;
        } else {
          error = 'La membresía se guardó, pero no se pudo verificar la asignación. Recarga antes de reintentar.';
        }
      } catch (_) {
        if (_alive) {
          error = 'La membresía se guardó, pero no se pudo actualizar el directorio. Recarga antes de reintentar.';
        }
      }
      return;
    }
    var savedRemotely = false;
    await _save(() async {
      final (saved, created) = await service.assignMembership(
        userId: userId,
        projectId: projectId,
        role: selectedRole,
      );
      if (!_alive) return;
      savedRemotely = true;
      if (created) pending.add(userId);
      memberships = [
        for (final m in memberships)
          if (m.id != saved.id) m,
        saved,
      ];
      selectMembership(projectId);
      try {
        final fresh = await service.allAssignments();
        if (!_alive) return;
        _set(state.copyWith(assignments: fresh));
        if (created) {
          if (!fresh.any(
            (m) =>
                m.getStringValue('usuario') == userId &&
                m.getStringValue('proyecto') == projectId,
          )) {
            error = 'La membresía se guardó, pero no se pudo verificar la asignación. Recarga antes de reintentar.';
            return;
          }
          pending.remove(userId);
        }
      } catch (_) {
        if (_alive) {
          error = 'La membresía se guardó, pero no se pudo actualizar el directorio. Recarga antes de reintentar.';
        }
        return;
      }
      message = created
          ? 'Usuario asignado al proyecto.'
          : 'La membresía ya existía; se ha seleccionado.';
    });
    if (_alive && error != null && !savedRemotely) {
      error = 'No se pudo asignar. La selección se conserva. Comprueba las reglas API y los campos requeridos del servidor.';
    }
  }

  /// Contraseñas de otra cuenta; la contraseña solo pasa como argumento y
  /// nunca entra en el estado ni en los avisos.
  Future<void> changePassword(
    RecordModel user,
    String password,
    String confirm,
  ) => _save(() async {
    await service.changePassword(user, password, confirm);
    if (_alive) message = 'Contraseña cambiada.';
  });

  Future<void> resetPassword(RecordModel user) => _save(() async {
    await service.resetPassword(user);
    if (_alive) message = 'Contraseña restablecida al CI.';
  });

  Future<void> _save(Future<void> Function() action) async {
    saving = true;
    error = null;
    message = null;
    try {
      await action();
      if (_alive && error == null) {
        message ??= 'Cambios guardados.';
        ref.read(noticeProvider.notifier).success(message!);
      }
    } on FormatException catch (e) {
      if (_alive) error = e.message;
    } on ClientException catch (e) {
      if (!_alive) return;
      final data = e.response['data'];
      if (data is Map) {
        fieldErrors = {
          for (final f in [
            ...identityFields,
            'carnet_identidad',
            'nombre_usuario',
            'rol',
            'disponible',
            'permisos_adicionales',
            'permisos_revocados',
          ])
            if (data.containsKey(f)) f: 'Valor rechazado por el servidor.',
        };
      }
      error = 'No se pudo guardar. El borrador se conserva.';
    } catch (_) {
      if (_alive) error = 'No se pudo guardar. El borrador se conserva.';
    } finally {
      if (_alive) {
        saving = false;
      }
    }
  }
}
