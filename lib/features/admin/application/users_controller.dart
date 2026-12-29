import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../account/application/account_controller.dart';
import '../data/user_service.dart';
import '../../../core/app_providers.dart';
import '../../../core/feedback.dart';
import '../../../core/notices.dart';
import 'users_order.dart';

export 'users_order.dart' show UsersColumn, UsersOrder;

enum PermissionOverride { inherit, allow, deny }

enum CreationCheck { detected, uncertain, unavailable }

/// Each Usuarios surface owns one feedback slot, so a result is never painted
/// on another surface nor overwrites another surface's uncertain warning.
enum UsersSurface {
  directory,
  account,
  membership,
  create,
  picker,
  credentials,
}

final usersProvider = NotifierProvider.autoDispose
    .family<UsersController, UsersState, SessionKey>(UsersController.new);

// Una lectura por proyecto visible, sin compartir el canal de acceso.
final occupancyProvider = FutureProvider.autoDispose
    .family<Set<String>?, (SessionKey, String)>((ref, scope) async {
      final service = ref.watch(userServiceProvider(scope.$1));
      try {
        return await service.occupiedMemberships(scope.$2);
      } on AppError {
        return null;
      } finally {
        if (ref.mounted) {
          final timer = Timer(const Duration(seconds: 10), ref.invalidateSelf);
          ref.onDispose(timer.cancel);
        }
      }
    });

// In-memory only; a new admitted session discards the previous session's locks.
final importedAssignmentLocksProvider = Provider<Map<String, Set<String>>>((
  ref,
) {
  ref.watch(currentSessionProvider);
  return {};
});

// Keep only the IDs needed for retry protection and reconciliation across pickers.
final _assignmentAttemptsProvider = Provider((ref) {
  ref.watch(currentSessionProvider);
  return (
    unverified: <String, Set<String>>{},
    confirmed: <String, Set<String>>{},
    answered: <String, Set<String>>{},
  );
});

const _unchanged = Object();
const _assignmentExists =
    'La asignación ya existía. Se ha seleccionado el proyecto.';
const _assignmentUnverified =
    'Se guardó la asignación, pero no se pudo verificar. Recarga y comprueba el proyecto. No repitas la asignación.';
const _assignmentLocked =
    'Puede que se haya guardado; para no duplicarla no se volverá a enviar en esta sesión. Pulsa Recargar en Usuarios y revisa si ya pertenece al proyecto. Si no aparece, cierra sesión y vuelve a entrar para intentarlo de nuevo.';
const _directoryOutdated =
    'La asignación se guardó, pero no se pudo actualizar el directorio. Recarga la lista. No repitas la asignación.';
const _saveUnconfirmed =
    'No se pudo confirmar el cambio. Comprueba los datos antes de continuar.';
/// Shown while a create has no definite answer; the create dialog repeats it
/// so the pending state always explains itself.
const creationUnverifiedMessage =
    'Resultado sin verificar. Usa Comprobar resultado; no repitas esta alta.';

/// Usuarios por grupo del directorio.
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
String fullName(User user) => [
  user.firstSurname,
  user.secondSurname,
  user.firstName,
  user.middleName,
].where((s) => s.isNotEmpty).join(' ');

/// Datos de la cuenta que edita su página, tal como están guardados.
Map<String, String> _identityDraft(User user) => {
  for (final f in accountFieldLabels.keys) f: user.accountValue(f),
  'rol_principal': user.roleId,
};

/// Estados del original: solo un booleano recibido define el estado.
String stateLabel(Object? value, {required String yes, required String no}) =>
    value is bool ? (value ? yes : no) : '—';

class UsersState {
  UsersState({
    List<User> users = const [],
    List<User> census = const [],
    this.total,
    List<Project> projects = const [],
    List<Role> roles = const [],
    List<Permission> permissions = const [],
    List<Membership> memberships = const [],
    List<Membership> assignments = const [],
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
    this.order,
    this.listError,
    Map<UsersSurface, AppFeedback> feedback = const {},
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
       denials = Set.unmodifiable(denials),
       feedback = Map.unmodifiable(feedback);
  final List<User> users;
  final List<User> census;
  final int? total;
  final List<Project> projects;
  final List<Role> roles;
  final List<Permission> permissions;
  final List<Membership> memberships, assignments;
  final Set<String> bulkSelection;
  final String? projectFilter;
  final User? selected;
  final Membership? membership;
  final Map<String, String> draft, fieldErrors;
  final Set<String> grants, denials;
  final String role, search;

  /// Disponibilidad de la membresía; nula si el servidor no la envió.
  final bool? disponible;

  /// The directory's own load problem; written only by initialize and load.
  final String? listError;

  /// One problem (or the create result) per surface; see [UsersSurface].
  final Map<UsersSurface, AppFeedback> feedback;
  final int group, revision;
  final UsersOrder? order;
  final bool loading, saving, editable, catalogsReady;

  /// La cuenta abierta es la del administrador de esta sesión.
  final bool own;
  bool get busy => loading || saving;

  /// Vista «Todos los usuarios»: ningún proyecto concreto.
  bool get allUsers => projectFilter == null || projectFilter == allUsersFilter;

  UsersState copyWith({
    List<User>? users,
    List<User>? census,
    Object? total = _unchanged,
    List<Project>? projects,
    List<Role>? roles,
    List<Permission>? permissions,
    List<Membership>? memberships,
    List<Membership>? assignments,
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
    Object? order = _unchanged,
    Object? listError = _unchanged,
    Map<UsersSurface, AppFeedback>? feedback,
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
        : selected as User?,
    membership: identical(membership, _unchanged)
        ? this.membership
        : membership as Membership?,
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
    order: identical(order, _unchanged) ? this.order : order as UsersOrder?,
    listError: identical(listError, _unchanged)
        ? this.listError
        : listError as String?,
    feedback: feedback ?? this.feedback,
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
          .map((r) => r.name)
          .firstOrNull ??
      '';

  String membershipRoleLabel(Membership membership) {
    final alternate = membership.roleId;
    final name = roleName(
      alternate.isEmpty ? selected?.roleId ?? '' : alternate,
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
        if (m.projectId == projectFilter)
          m.userId,
  };

  /// Usuarios del alcance del resumen: miembros del proyecto o todos.
  late final List<User> projectUsers = _projectUsers();
  List<User> _projectUsers() {
    if (allUsers) return census;
    final ids = memberIds;
    return List.unmodifiable(census.where((u) => ids.contains(u.id)));
  }

  /// Candidatos a asignar: del censo, los que aún no son miembros.
  List<User> get eligibleUsers {
    if (allUsers) return [];
    final ids = memberIds;
    return census.where((u) => !ids.contains(u.id)).toList();
  }

  List<User> eligibleUsersFor(String projectId) {
    final assigned = assignments
        .where((m) => m.projectId == projectId)
        .map((m) => m.userId)
        .toSet();
    return census.where((u) => !assigned.contains(u.id)).toList();
  }

  bool? assignedToSelectedProject(String userId) {
    if (selectedStatusProject == null) return null;
    return assignments.any(
      (m) =>
          m.userId == userId &&
          m.projectId == selectedStatusProject,
    );
  }

  late final _byUser = _indexAssignments();

  Map<String, List<Membership>> _indexAssignments() {
    final index = <String, List<Membership>>{};
    for (final m in assignments) {
      (index[m.userId] ??= []).add(m);
    }
    return index;
  }

  Membership? assignmentFor(String userId) {
    final projectId = statusProject;
    if (projectId == null) return null;
    final matches = (_byUser[userId] ?? const <Membership>[]).where(
      (m) => m.projectId == projectId,
    );
    return matches.length == 1 ? matches.single : null;
  }

  List<Project> projectsFor(String userId) {
    final ids = assignments
        .where((m) => m.userId == userId)
        .map((m) => m.projectId)
        .where((id) => id.isNotEmpty)
        .toSet();
    return [
      for (final id in ids)
        projects.where((p) => p.id == id).firstOrNull ??
            Project(id: id, name: 'No disponible'),
    ];
  }

  String scopeLabel(String id) {
    if (!allUsers) {
      return stateLabel(
        assignmentFor(id)?.available,
        yes: 'SIN PAUSA',
        no: 'EN PAUSA',
      );
    }
    final ids = _byUser[id]?.map((m) => m.projectId).toSet();
    if (ids == null) return '—';
    final names = projects
        .where((p) => ids.contains(p.id))
        .map((p) => p.name)
        .where((name) => name.isNotEmpty)
        .join(', ');
    return names.isEmpty ? '—' : names;
  }

  bool? occupied(String userId, Set<String>? ids) {
    final id = assignmentFor(userId)?.id;
    if (id == null || id.isEmpty || id.trim() != id) return null;
    return ids?.contains(id);
  }

  String directoryLabel(User user, UsersColumn column) {
    final text = switch (column) {
      UsersColumn.name => fullName(user),
      UsersColumn.document => user.document,
      UsersColumn.username => user.username,
      UsersColumn.role => roleName(user.roleId),
      UsersColumn.scope => scopeLabel(user.id),
    };
    return text.isEmpty &&
            (column == UsersColumn.name || column == UsersColumn.role)
        ? 'No disponible'
        : text;
  }

  List<User> orderedMatches(Set<String>? matches) => orderUsers(
    projectUsers.where((u) => matches == null || matches.contains(u.id)),
    order!,
    (u) => order!.column == UsersColumn.scope && !allUsers
        ? stateLabel(assignmentFor(u.id)?.available, yes: '0', no: '1')
        : directoryLabel(u, order!.column),
  );

  int _rank(User user) {
    final known = legacyRoleOrder.indexOf(
      roleName(user.roleId).toUpperCase(),
    );
    if (known >= 0) return known;
    // Roles no previstos en el original: después de los conocidos, por catálogo.
    final position = roles.indexWhere(
      (r) => r.id == user.roleId,
    );
    return legacyRoleOrder.length + (position < 0 ? roles.length : position);
  }

  /// Conteo de miembros del proyecto seleccionado por rol.
  Map<String, int> get roleCounts => {
    for (final role in roles)
      role.id: projectUsers
          .where((u) => u.roleId == role.id)
          .length,
  };

  /// Catálogo de roles: orden conocido del resumen y el resto al final.
  List<Role> get orderedRoles {
    int rank(Role role) {
      final known = summaryRoleOrder.indexOf(
        role.name.toUpperCase(),
      );
      return known < 0 ? summaryRoleOrder.length + roles.indexOf(role) : known;
    }

    return [...roles]..sort((a, b) => rank(a).compareTo(rank(b)));
  }

  /// Orden del original dentro de la página: por rol y luego por usuario.
  List<User> get sortedUsers {
    if (order != null) return users;
    return List.of(users)..sort((a, b) {
      final byRole = _rank(a).compareTo(_rank(b));
      return byRole != 0
          ? byRole
          : a
                .username
                .compareTo(b.username);
    });
  }

  /// Grupos según el total filtrado, no según la página mostrada.
  int get groupCount => ((total ?? users.length) / usersGroupSize).ceil();

  List<User> get filteredUsers => sortedUsers;

  List<User> get visibleUsers => sortedUsers;

  /// CI repetidos en la lista completa; un CI vacío no cuenta como repetido.
  Set<String> get duplicateDocuments {
    final seen = <String>{}, duplicates = <String>{};
    for (final user in projectUsers) {
      final document = user.document;
      if (document.isNotEmpty && !seen.add(document)) duplicates.add(document);
    }
    return duplicates;
  }

  Set<String> get inherited {
    final id = role.isEmpty ? selected?.roleId : role;
    final matches = roles.where((r) => r.id == id);
    return matches.length == 1 ? matches.single.permissionIds : {};
  }

  bool get roleValid {
    final id = role.isEmpty ? selected?.roleId : role;
    return roles.any(
      (r) =>
          r.id == id &&
          (role.isEmpty || r.name != 'ADMINISTRADOR'),
    );
  }

  Set<String> get effective => effectivePermissions(inherited, grants, denials);

  /// Hay datos personales editados y sin guardar.
  bool get identityEdited {
    final user = selected;
    if (user == null) return false;
    final saved = _identityDraft(user);
    return draft.entries.any((e) => fieldEdited(e.value, saved[e.key]));
  }

  /// Hay rol, permisos o pausa del proyecto editados y sin guardar.
  bool get membershipEdited =>
      role != (membership?.roleId ?? '') ||
      membership != null &&
          (!setEquals(grants, membership!.grants) ||
              !setEquals(denials, membership!.denials) ||
              disponible != membership!.available);

  bool get accountEdited => identityEdited || membershipEdited;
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
  Map<String, Set<String>> get _unverifiedAssignments =>
      ref.read(_assignmentAttemptsProvider).unverified;
  Map<String, Set<String>> get _confirmedAssignments =>
      ref.read(_assignmentAttemptsProvider).confirmed;
  // Rechazadas por el propio servidor: la siguiente lectura decide, así que es
  // seguro reintentar.
  Map<String, Set<String>> get _answeredAssignments =>
      ref.read(_assignmentAttemptsProvider).answered;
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

  List<User> get users => _view.users;
  Set<String> get bulkSelection => _view.bulkSelection;
  set users(List<User> value) => _set(state.copyWith(users: value));
  List<User> get census => _view.census;
  set census(List<User> value) => _set(state.copyWith(census: value));
  set total(int? value) => _set(state.copyWith(total: value));
  bool get own => _view.own;
  set own(bool value) => _set(state.copyWith(own: value));
  List<Project> get projects => _view.projects;
  set projects(List<Project> value) =>
      _set(state.copyWith(projects: value));
  List<Role> get roles => _view.roles;
  set roles(List<Role> value) => _set(state.copyWith(roles: value));
  List<Permission> get permissions => _view.permissions;
  set permissions(List<Permission> value) =>
      _set(state.copyWith(permissions: value));
  List<Membership> get memberships => _view.memberships;
  set memberships(List<Membership> value) =>
      _set(state.copyWith(memberships: value));
  void filterProject(String? id) {
    if (!_alive) return;
    ++_listGeneration;
    final changesColumn =
        state.allUsers != (id == null || id == allUsersFilter);
    _set(
      state.copyWith(
        projectFilter: id,
        order: changesColumn && state.order?.column == UsersColumn.scope
            ? null
            : state.order,
        group: 0,
        users: [],
        total: null,
        bulkSelection: <String>{},
      ),
    );
    dismissFeedback(UsersSurface.directory);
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

  /// Agrega o quita exactamente [ids], las personas en pantalla; el resto de la
  /// selección no cambia.
  void setBulk(
    Set<String> ids, {
    required bool selected,
    required String targetProjectId,
  }) {
    if (!_alive || busy) return;
    final eligible = _view.eligibleUsersFor(targetProjectId).map((u) => u.id);
    _set(
      state.copyWith(
        bulkSelection: selected
            ? {..._view.bulkSelection, ...eligible.where(ids.contains)}
            : _view.bulkSelection.difference(ids),
      ),
    );
  }

  void _report(UsersSurface surface, AppFeedback? value) {
    if (!_alive || _view.feedback[surface] == value) return;
    final next = {..._view.feedback};
    if (value == null) {
      next.remove(surface);
    } else {
      next[surface] = value;
    }
    _set(state.copyWith(feedback: next));
  }

  void _notify(String text) {
    if (_alive) ref.read(noticeProvider.notifier).success(text);
  }

  /// Closes a surface's band, except an uncertain one: it stays until the
  /// person checks the result (Recargar, Comprobar resultado). The directory
  /// also calls it when the view changes (filter, search, sort, group).
  void dismissFeedback(UsersSurface surface) {
    if (_view.feedback[surface]?.kind != FeedbackKind.uncertain) {
      _report(surface, null);
    }
  }

  /// A problem of the directory view itself (file picker, export).
  void report(AppFeedback value) => _report(UsersSurface.directory, value);

  /// Recargar is the verification step, so it also clears an uncertain band.
  Future<void> reload() async {
    if (!_alive || busy) return;
    final project = _view.statusProject;
    if (project != null) ref.invalidate(occupancyProvider((session, project)));
    _report(UsersSurface.directory, null);
    await initialize();
  }

  void clearBulk() {
    if (!_alive || busy) return;
    _set(state.copyWith(bulkSelection: <String>{}));
  }

  /// Agregar personas empieza de nuevo: sin selección ni aviso de un proyecto
  /// anterior, incluido el incierto (su texto nombra usuarios, no el proyecto).
  /// `_unverifiedAssignments` sigue impidiendo repetir a ciegas con ellos.
  void openPicker() {
    clearBulk();
    _report(UsersSurface.picker, null);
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
    final answered = _answeredAssignments.putIfAbsent(
      projectId,
      () => <String>{},
    );
    final selectedIds = _view.bulkSelection;
    List<Membership>? latestAssignments;
    var completed = false;
    _report(UsersSurface.picker, null);
    saving = true;
    try {
      final existing = await service
          .projectAssignments(projectId)
          .timeout(requestTimeout);
      if (!_alive) return false;
      pending.removeAll(answered);
      answered.clear();
      final assigned = existing.map((m) => m.userId).toSet();
      final targets = _view.census
          .where((u) => selectedIds.contains(u.id) && !assigned.contains(u.id))
          .toList();
      final createdIds = <String, String>{};
      final failed = <String, String>{};
      final failedIds = <String>{};
      var skipped = selectedIds.intersection(assigned).length;
      var revoked = false, silent = false;
      for (final user in targets) {
        if (!_alive || service.canWrite?.call() == false) {
          revoked = true;
          break;
        }
        if (locked.contains(user.id)) {
          failedIds.add(user.id);
          continue;
        }
        if (pending.contains(user.id)) continue;
        // Basta una solicitud sin respuesta: no se espera por cada persona.
        if (silent) {
          failed[user.id] = user.username;
          failedIds.add(user.id);
          continue;
        }
        // Only this operation's immediate readback may reconcile an uncertain
        // POST; a later generic load cannot attribute a relation to this attempt.
        confirmedAttempts.add(user.id);
        var sent = false;
        try {
          final (_, created) = await service.assignMembership(
            userId: user.id,
            projectId: projectId,
            role: '',
            onSend: () => sent = true,
          );
          if (created) {
            createdIds[user.id] = user.username;
            pending.add(user.id);
          } else {
            skipped++;
          }
          assigned.add(user.id);
        } catch (failure) {
          failed[user.id] = user.username;
          failedIds.add(user.id);
          silent = failure is AppError && failure.cause is TimeoutException;
          // A timeout or server error after POST may hide a committed create.
          if (!sent || failure is AppError && failure.definite) {
            confirmedAttempts.remove(user.id);
          } else {
            pending.add(user.id);
            if (failure is AppError && serverAnswered(failure)) {
              answered.add(user.id);
            }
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
        final fresh = await service.allAssignments().timeout(requestTimeout);
        latestAssignments = fresh;
        if (!_alive) return false;
        final verified = fresh
            .where((m) => m.projectId == projectId)
            .map((m) => m.userId)
            .toSet();
        final confirmedReadback = verified.intersection(confirmedAttempts);
        pending
          ..removeAll(confirmedReadback)
          ..removeAll(answered);
        answered.clear();
        confirmedAttempts.clear();
        final unverified = targets
            .where(
              (u) =>
                  pending.contains(u.id) ||
                  locked.contains(u.id) && !verified.contains(u.id),
            )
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
                      .where((m) => m.userId == selected!.id)
                      .toList(),
            bulkSelection: failedIds,
          ),
        );
        final complete = rejected.isEmpty && unverified.isEmpty && !revoked;
        completed = complete;
        if (complete) {
          _notify('Asignación completada.');
        } else {
          // One band: what went wrong first, then the summary.
          final summary =
              'Asignados: ${confirmed.isEmpty ? "ninguno" : confirmed.join(", ")}. '
              'Ya asignados: $skipped. '
              'Fallidos: ${rejected.isEmpty ? "ninguno" : rejected.join(", ")}.'
              '${revoked ? " Acceso revocado; resto sin procesar." : ""}';
          _report(
            UsersSurface.picker,
            unverified.isNotEmpty
                ? AppFeedback.uncertain(
                    'No se pudo verificar asignación: ${unverified.map((u) => u.username).join(", ")}. $_assignmentLocked $summary',
                  )
                : AppFeedback.error(
                    rejected.isNotEmpty
                        ? 'No se pudieron asignar: ${rejected.join(", ")}. $summary'
                        : summary,
                  ),
          );
        }
      } catch (_) {
        failedIds.addAll(targets.map((u) => u.id).where(pending.contains));
        _set(state.copyWith(bulkSelection: failedIds));
        _report(
          UsersSurface.picker,
          AppFeedback.uncertain(
            'Resultado sin verificar: ${createdIds.length} asignaciones aceptadas, '
            '${failed.length} fallidas o no verificadas, $skipped ya asignadas. '
            'No se pudieron actualizar las asignaciones. Recarga y comprueba los resultados antes de continuar.',
          ),
        );
      }
    } catch (_) {
      _report(
        UsersSurface.picker,
        const AppFeedback.error(
          'No se pudieron comprobar las asignaciones. No se asignó a nadie.',
        ),
      );
    } finally {
      if (_alive) saving = false;
    }
    if (_alive) {
      await load(
        knownAssignments: latestAssignments,
      ).timeout(requestTimeout, onTimeout: () {});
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
      // The import result dialog shows this outcome as uncertain.
      locks.addAll(userIds);
      return ProjectAssignmentOutcome(
        assigned: const [],
        failed: const [],
        uncertain: userIds.toList(),
      );
    } finally {
      if (_alive) saving = false;
    }
  }

  User? get selected => _view.selected;
  set selected(User? value) => _set(state.copyWith(selected: value));
  Membership? get membership => _view.membership;
  set membership(Membership? value) =>
      _set(state.copyWith(membership: value));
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
  String? get listError => _view.listError;
  set listError(String? value) => _set(state.copyWith(listError: value));
  Map<UsersSurface, AppFeedback> get feedback => _view.feedback;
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

  /// Returns the created account (the dialog shows it as the result step), or
  /// null and, for a server rejection, its field codes so the dialog can mark
  /// the field (server field name to PocketBase code).
  Future<(User?, Map<String, String>)> createGlobal({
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
      return (null, const <String, String>{});
    }
    if (_blockedDocuments.contains(_documentKey(ci))) {
      _report(
        UsersSurface.create,
        const AppFeedback.uncertain(
          'Este CI pertenece a un intento sin respuesta definitiva. No repitas esa alta en esta sesión.',
        ),
      );
      return (null, const <String, String>{});
    }
    _report(UsersSurface.create, null);
    saving = true;
    try {
      final created = await service.createGlobal(
        names: names,
        ci: ci,
        role: role,
        password: password,
        passwordConfirm: passwordConfirm,
      );
      if (!_alive) return (created, const <String, String>{});
      saving = false;
      await load();
      // The account exists but the list is stale: block a repeat of this CI.
      if (_alive && listError != null) _blockedDocuments.add(_documentKey(ci));
      return (created, const <String, String>{});
    } on UnverifiedUserCreation catch (e) {
      _unverifiedUsername = e.username;
      _pendingDocument = _documentKey(ci);
      _blockedDocuments.add(_pendingDocument!);
      _report(
        UsersSurface.create,
        const AppFeedback.uncertain(creationUnverifiedMessage),
      );
    } catch (e) {
      _report(
        UsersSurface.create,
        AppFeedback.failure(
          e,
          notApplied: 'No se creó la cuenta.',
          uncertain:
              'No se pudo confirmar la creación. Comprueba si la cuenta ya existe antes de continuar.',
        ),
      );
      if (e is ValidationError) return (null, e.fields);
    } finally {
      if (_alive) saving = false;
    }
    return (null, const <String, String>{});
  }

  /// Looks for the unverified account; a detected one is returned so the
  /// dialog can show it as the result step.
  Future<(CreationCheck, User?)> checkCreation() async {
    if (!_alive || !creationUnverified || busy) {
      return (CreationCheck.unavailable, null);
    }
    loading = true;
    try {
      final fresh = await service.listAll();
      if (!_alive) return (CreationCheck.unavailable, null);
      final found = fresh
          .where(
            (u) =>
                u.username == _unverifiedUsername &&
                _documentKey(u.document) == _pendingDocument,
          )
          .firstOrNull;
      if (found != null) {
        // La comprobación necesita la lista completa; la tabla recarga su página.
        _unverifiedUsername = null;
        _pendingDocument = null;
        _report(UsersSurface.create, null);
        await load();
        return (CreationCheck.detected, found);
      }
      _report(
        UsersSurface.create,
        const AppFeedback.uncertain(
          'La cuenta aún no aparece. Es posible que se haya creado. No repitas el alta.',
        ),
      );
      return (CreationCheck.uncertain, null);
    } catch (_) {
      _report(
        UsersSurface.create,
        const AppFeedback.uncertain(
          'No se pudo comprobar el resultado. No se sabe si la cuenta fue creada; no la repitas.',
        ),
      );
      return (CreationCheck.unavailable, null);
    } finally {
      if (_alive) loading = false;
    }
  }

  void startDifferentCreation() {
    if (!_alive || !creationUnverified || busy) return;
    _unverifiedUsername = null;
    _pendingDocument = null;
    // The person decided: the uncertain band goes, the document stays blocked
    // for this controller session.
    _report(UsersSurface.create, null);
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
        loading: false,
      ),
    );
    dismissFeedback(UsersSurface.directory);
    _searchTimer?.cancel();
    _searchTimer = Timer(searchDebounce, load);
  }

  Future<void> sortBy(UsersColumn column, bool ascending) async {
    if (!_alive || busy) return;
    _set(
      state.copyWith(
        order: (column: column, ascending: ascending),
        group: 0,
      ),
    );
    dismissFeedback(UsersSurface.directory);
    await load();
  }

  Future<void> showGroup(int value) async {
    if (!_alive) return;
    final next = value.clamp(0, max(0, _view.groupCount - 1)).toInt();
    if (next == _view.group) return;
    _set(state.copyWith(group: next));
    dismissFeedback(UsersSurface.directory);
    await load();
  }

  Future<void> initialize() async {
    if (!_alive || busy) return;
    loading = true;
    catalogsReady = false;
    try {
      final (loadedProjects, loadedRoles, loadedPermissions) = await (
        service.projects(),
        service.roles(),
        service.permissions(),
      ).wait;
      if (!_alive) return;
      projects = loadedProjects;
      if (_view.projectFilter != allUsersFilter &&
          !_view.projects.any((p) => p.id == _view.projectFilter)) {
        _set(
          state.copyWith(
            projectFilter: allUsersFilter,
            group: 0,
            order: !state.allUsers && state.order?.column == UsersColumn.scope
                ? null
                : state.order,
          ),
        );
      }
      roles = loadedRoles;
      permissions = loadedPermissions;
      catalogsReady =
          roles.isNotEmpty &&
          roles.every((r) => r.name.isNotEmpty) &&
          permissions.every(
            (p) => p.name.isNotEmpty,
          );
      if (!catalogsReady) {
        listError = 'Faltan roles o permisos. Recarga la lista antes de editar.';
      }
    } catch (_) {
      if (_alive) {
        listError = 'No se pudieron cargar los roles y permisos. Pulsa Recargar.';
      }
    } finally {
      if (_alive) {
        loading = false;
      }
    }
    if (_alive) await load();
  }

  /// Sin orden explícito conservamos los cortes de PocketBase. Con orden,
  /// intersectamos el censo con la búsqueda y el proyecto antes de paginar.
  Future<void> load({List<Membership>? knownAssignments}) async {
    if (!_alive) return;
    final generation = ++_listGeneration;
    _searchTimer?.cancel();
    final request = _view;
    final project = request.projectFilter;
    final scope = project == null || project == allUsersFilter ? null : project;
    loading = true;
    try {
      // Keep memberships of other projects to report current-project status.
      final memberships = knownAssignments == null
          ? service.allAssignments()
          : Future.value(knownAssignments);
      final page = request.order != null
          ? null
          : memberships.then(
              (list) => service.pageUsers(
                memberIds: scope == null
                    ? null
                    : {
                        for (final m in list)
                          if (m.projectId == scope)
                            m.userId,
                      },
                search: request.search,
                page: request.group + 1,
              ),
            );
      final results = await Future.wait<Object>([
        service.census(),
        memberships,
        if (page != null)
          page
        else if (request.search.trim().isNotEmpty)
          service.matchingIds(request.search),
      ]);
      if (!_alive || generation != _listGeneration) return;
      final fresh = state.copyWith(
        census: results[0] as List<User>,
        assignments: results[1] as List<Membership>,
      );
      final List<User> rows;
      final int count;
      if (page != null) {
        final result = results[2] as UserListPage;
        rows = result.items;
        count = result.totalItems;
      } else {
        // El censo solo alimenta la tabla. select() siempre lee la ficha por ID.
        final matches = results.length > 2 ? results[2] as Set<String> : null;
        final ordered = fresh.orderedMatches(matches);
        rows = ordered
            .skip(request.group * usersGroupSize)
            .take(usersGroupSize)
            .toList();
        count = ordered.length;
      }
      _set(
        fresh.copyWith(
          users: rows,
          total: count,
          // While the catalogs are missing, their warning must stay visible.
          listError: _view.catalogsReady ? null : _view.listError,
        ),
      );
      // An unrelated existing relation cannot confirm an uncertain POST.
      for (final entry in _confirmedAssignments.entries) {
        final verified = _view.assignments
            .where((m) => m.projectId == entry.key)
            .map((m) => m.userId)
            .toSet()
            .intersection(entry.value);
        _unverifiedAssignments[entry.key]?.removeAll(verified);
        entry.value.removeAll(verified);
      }
      if (_view.group > 0 && _view.group >= _view.groupCount) {
        group = 0;
        await load(knownAssignments: knownAssignments);
      }
    } catch (failure) {
      if (_alive && generation == _listGeneration) {
        // Un filtro rechazado es un error visible, nunca una lista vacía.
        _set(
          state.copyWith(
            users: [],
            total: null,
            listError: failure is ValidationError
                ? 'No se pudo realizar la búsqueda. Revisa el texto de búsqueda.'
                : 'No se pudo cargar la lista de usuarios.',
          ),
        );
      }
    } finally {
      if (_alive && generation == _listGeneration) {
        loading = false;
      }
    }
  }

  Future<void> select(User user) async {
    if (!_alive || saving) return;
    final generation = ++_detailGeneration;
    _set(
      state.copyWith(
        selected: null,
        membership: null,
        memberships: <Membership>[],
        draft: <String, String>{},
        fieldErrors: <String, String>{},
        grants: <String>{},
        denials: <String>{},
        role: '',
        editable: false,
        own: false,
        // Another person: results about the previous one must not follow.
        feedback: {...state.feedback}
          ..remove(UsersSurface.account)
          ..remove(UsersSurface.membership)
          ..remove(UsersSurface.credentials),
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
      own = detail.id == service.currentUserId;
      draft = _identityDraft(detail);
      fieldErrors = {};
      revision++;
    } catch (_) {
      if (_alive && generation == _detailGeneration) {
        _report(
          UsersSurface.directory,
          const AppFeedback.error(
            'No se pudo cargar la cuenta o sus proyectos. Pulsa Recargar.',
          ),
        );
      }
    } finally {
      if (_alive && generation == _detailGeneration) {
        loading = false;
      }
    }
  }

  /// Vuelve a lo guardado: se salió de la cuenta sin guardar.
  void discardAccountDraft() {
    final user = selected;
    if (!_alive || user == null) return;
    draft = _identityDraft(user);
    fieldErrors = {};
    selectMembership(membership?.projectId ?? '');
  }

  /// Al abrir la cuenta se ve un proyecto suyo: el del filtro o el primero.
  /// Un borrador conservado se deja como estaba.
  void showMembership() {
    if (!_alive || membership != null || state.membershipEdited) return;
    final shown =
        memberships
            .where((m) => m.projectId == _view.statusProject)
            .firstOrNull ??
        memberships.firstOrNull;
    if (shown != null) selectMembership(shown.projectId);
  }

  void selectMembership(String projectId) {
    membership = null;
    final matches = memberships.where(
      (m) => m.projectId == projectId,
    );
    if (matches.length == 1) membership = matches.single;
    role = membership?.roleId ?? '';
    _set(
      state.copyWith(
        disponible: membership?.available,
      ),
    );
    grants = membership?.grants ?? {};
    denials = membership?.denials ?? {};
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
    await _save(UsersSurface.account, () async {
      final saved = await service.saveIdentity(
        original,
        values,
        principalRole: principalRole ?? (own ? null : values['rol_principal']),
      );
      if (_alive) {
        _storeIdentity(saved);
        if (state.order != null) await load();
      }
      return null;
    });
  }

  /// Guarda los datos propios con [account], que escribe como la propia persona.
  /// Devuelve lo guardado, aunque la página se haya cerrado antes; nulo si
  /// falló.
  Future<User?> saveOwnIdentity(AccountController account) async {
    final original = selected;
    if (!_alive || busy || !own || original == null) return null;
    saving = true;
    try {
      final saved = await account.saveIdentity(original, draft);
      if (_alive && own && selected?.id == saved.id) {
        _storeIdentity(saved);
        _report(UsersSurface.account, null);
        _notify('Cambios guardados.');
        if (state.order != null) unawaited(load());
      }
      return saved;
    } catch (error) {
      _report(
        UsersSurface.account,
        AppFeedback.failure(
          error,
          notApplied: 'No se guardó el cambio.',
          uncertain:
              'No se pudo confirmar el cambio. Comprueba el perfil antes de continuar.',
        ),
      );
      return null;
    } finally {
      if (_alive) saving = false;
    }
  }

  /// Pone la cuenta guardada en la ficha y en las listas; el borrador la sigue.
  void _storeIdentity(User saved) {
    selected = saved;
    users = [
      for (final u in users)
        if (u.id == saved.id) saved else u,
    ];
    census = [
      for (final u in census)
        if (u.id == saved.id) saved else u,
    ];
    draft = _identityDraft(saved);
    fieldErrors = {};
    revision++;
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
      _report(
        UsersSurface.membership,
        const AppFeedback.uncertain(
          'Resultado anterior sin verificar. Recarga antes de otra operación.',
        ),
      );
      return false;
    }
    _report(UsersSurface.membership, null);
    saving = true;
    var accepted = false;
    try {
      await service.unassignMembership(
        membershipId: target.id,
        userId: user.id,
        projectId: target.projectId,
      );
      accepted = true;
    } catch (failure) {
      if (failure is AppError && failure.definite) {
        _report(
          UsersSurface.membership,
          AppFeedback.failure(
            failure,
            notApplied: 'No se desasignó al usuario.',
          ),
        );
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
                m.userId == user.id &&
                m.projectId ==
                    target.projectId,
          )
          .toList();
      _set(
        state.copyWith(
          assignments: fresh,
          memberships: fresh
              .where((m) => m.userId == user.id)
              .toList(),
        ),
      );
      if (matches.isEmpty &&
          (accepted || _uncertainRemovals.contains(target.id))) {
        membership = null;
        role = '';
        grants = {};
        denials = {};
        _notify('Usuario desasignado de este proyecto.');
        // La página de la cuenta carga el directorio y el resumen desde el
        // servidor.
        return true;
      }
      _report(
        UsersSurface.membership,
        const AppFeedback.uncertain(
          'No se confirmó la desasignación. Recarga y verifica el proyecto. No podrás repetirla en esta sesión.',
        ),
      );
    } catch (_) {
      _report(
        UsersSurface.membership,
        AppFeedback.uncertain(
          accepted
              ? 'Desasignación guardada; no se pudo actualizar el directorio. Recarga.'
              : 'Resultado sin verificar; no repitas la desasignación. Recarga.',
        ),
      );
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
    await _save(UsersSurface.membership, () async {
      final saved = await service.saveMembership(
        membership: draft.membership!,
        role: draft.role,
        grants: draft.grants,
        denials: draft.denials,
        disponible: draft.disponible,
      );
      if (!_alive) return null;
      if (draft.disponible != null &&
          draft.membership!.available != draft.disponible &&
          saved.available != draft.disponible) {
        throw const UnconfirmedError();
      }
      // El borrador sigue al registro guardado: es posible que se haya
      // descartado, al salir de la cuenta, mientras este guardado estaba en
      // camino.
      _set(
        state.copyWith(
          membership: saved,
          memberships: [
            for (final m in memberships)
              if (m.id == saved.id) saved else m,
          ],
          role: saved.roleId,
          grants: saved.grants,
          denials: saved.denials,
          disponible: saved.available,
          revision: revision + 1,
        ),
      );
      if (state.order?.column == UsersColumn.scope && !state.allUsers) {
        await load();
      }
      return null;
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
      _report(
        UsersSurface.membership,
        const AppFeedback.uncertain(
          'La asociación tiene un resultado incierto. Revisa manualmente; no reintentes en esta sesión.',
        ),
      );
      return;
    }
    final pending = _unverifiedAssignments.putIfAbsent(
      projectId,
      () => <String>{},
    );
    if (pending.contains(userId)) {
      _report(UsersSurface.membership, null);
      try {
        final fresh = await service.allAssignments();
        if (!_alive) return;
        _set(state.copyWith(assignments: fresh));
        final matches = fresh.where(
          (m) =>
              m.userId == userId &&
              m.projectId == projectId,
        );
        if (matches.length == 1) {
          memberships = fresh
              .where((m) => m.userId == userId)
              .toList();
          selectMembership(projectId);
          pending.remove(userId);
          _notify(_assignmentExists);
          if (state.order != null) await load(knownAssignments: fresh);
        } else {
          _report(
            UsersSurface.membership,
            const AppFeedback.uncertain(
              'No se pudo verificar la asignación. $_assignmentLocked',
            ),
          );
        }
      } catch (_) {
        _report(
          UsersSurface.membership,
          const AppFeedback.uncertain(
            'No se pudo verificar la asignación. $_assignmentLocked',
          ),
        );
      }
      return;
    }
    await _save(UsersSurface.membership, () async {
      final (saved, created) = await service.assignMembership(
        userId: userId,
        projectId: projectId,
        role: selectedRole,
      );
      if (!_alive) return null;
      if (created) pending.add(userId);
      memberships = [
        for (final m in memberships)
          if (m.id != saved.id) m,
        saved,
      ];
      selectMembership(projectId);
      try {
        final fresh = await service.allAssignments();
        if (!_alive) return null;
        _set(state.copyWith(assignments: fresh));
        if (created) {
          if (!fresh.any(
            (m) =>
                m.userId == userId &&
                m.projectId == projectId,
          )) {
            return const AppFeedback.uncertain(_assignmentUnverified);
          }
          pending.remove(userId);
        }
        if (state.order != null) await load(knownAssignments: fresh);
      } catch (_) {
        return const AppFeedback.uncertain(_directoryOutdated);
      }
      return AppFeedback.success(
        created ? 'Usuario asignado al proyecto.' : _assignmentExists,
      );
    });
  }

  /// Contraseñas de otra cuenta; la contraseña solo pasa como argumento y
  /// nunca entra en el estado ni en los avisos. True when it was changed.
  Future<bool> changePassword(
    User user,
    String password,
    String confirm,
  ) => _save(UsersSurface.credentials, () async {
    await service.changePassword(user, password, confirm);
    return null;
  }, notice: 'Contraseña cambiada.');

  Future<bool> resetPassword(User user) =>
      _save(UsersSurface.credentials, () async {
        await service.resetPassword(user);
        return null;
      }, notice: 'Contraseña restablecida al CI.');

  /// Runs a write for [surface]. The action returns null on plain success
  /// ([notice] is shown), a success feedback to show a different notice, or a
  /// problem when the write was accepted but needs attention. True only when
  /// it ended in a notice.
  Future<bool> _save(
    UsersSurface surface,
    Future<AppFeedback?> Function() action, {
    String notice = 'Cambios guardados.',
  }) async {
    _report(surface, null);
    saving = true;
    try {
      final result = await action();
      if (!_alive) return false;
      if (result == null || result.kind == FeedbackKind.success) {
        _notify(result?.text ?? notice);
        return true;
      }
      _report(surface, result);
      return false;
    } catch (e) {
      if (!_alive) return false;
      if (e is ValidationError && e.fields.isNotEmpty) {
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
            if (e.fields[f] case final code?)
              f: fieldReason(f, code) ?? 'Revisa este valor.',
        };
      }
      _report(
        surface,
        AppFeedback.failure(
          e,
          notApplied: 'No se guardó el cambio.',
          uncertain: _saveUnconfirmed,
        ),
      );
      return false;
    } finally {
      if (_alive) saving = false;
    }
  }
}
