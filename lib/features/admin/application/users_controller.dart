import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocketbase/pocketbase.dart';

import '../data/user_service.dart';
import '../../../core/app_providers.dart';

enum PermissionOverride { inherit, allow, deny }

final usersProvider = NotifierProvider.autoDispose
    .family<UsersController, UsersState, SessionKey>(UsersController.new);

const _unchanged = Object();

class UsersState {
  UsersState({
    List<RecordModel> users = const [],
    projects = const [],
    roles = const [],
    permissions = const [],
    memberships = const [],
    this.selected,
    this.membership,
    Map<String, String> draft = const {},
    fieldErrors = const {},
    Set<String> grants = const <String>{},
    denials = const <String>{},
    this.role = '',
    this.search = '',
    this.projectFilter,
    this.error,
    this.message,
    this.page = 1,
    this.totalPages = 0,
    this.revision = 0,
    this.totalItems,
    this.loading = false,
    this.saving = false,
    this.editable = false,
    this.catalogsReady = false,
  }) : users = List.unmodifiable(users),
       projects = List.unmodifiable(projects),
       roles = List.unmodifiable(roles),
       permissions = List.unmodifiable(permissions),
       memberships = List.unmodifiable(memberships),
       draft = Map.unmodifiable(draft),
       fieldErrors = Map.unmodifiable(fieldErrors),
       grants = Set.unmodifiable(grants),
       denials = Set.unmodifiable(denials);
  final List<RecordModel> users, projects, roles, permissions, memberships;
  final RecordModel? selected, membership;
  final Map<String, String> draft, fieldErrors;
  final Set<String> grants, denials;
  final String role, search;
  final String? projectFilter, error, message;
  final int page, totalPages, revision;
  final int? totalItems;
  final bool loading, saving, editable, catalogsReady;
  bool get busy => loading || saving;

  UsersState copyWith({
    List<RecordModel>? users,
    projects,
    roles,
    permissions,
    memberships,
    Object? selected = _unchanged,
    membership = _unchanged,
    Map<String, String>? draft,
    fieldErrors,
    Set<String>? grants,
    denials,
    String? role,
    search,
    Object? projectFilter = _unchanged,
    error = _unchanged,
    message = _unchanged,
    int? page,
    totalPages,
    revision,
    Object? totalItems = _unchanged,
    bool? loading,
    saving,
    editable,
    catalogsReady,
  }) => UsersState(
    users: users ?? this.users,
    projects: projects ?? this.projects,
    roles: roles ?? this.roles,
    permissions: permissions ?? this.permissions,
    memberships: memberships ?? this.memberships,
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
    search: search ?? this.search,
    projectFilter: identical(projectFilter, _unchanged)
        ? this.projectFilter
        : projectFilter as String?,
    error: identical(error, _unchanged) ? this.error : error as String?,
    message: identical(message, _unchanged) ? this.message : message as String?,
    page: page ?? this.page,
    totalPages: totalPages ?? this.totalPages,
    revision: revision ?? this.revision,
    totalItems: identical(totalItems, _unchanged)
        ? this.totalItems
        : totalItems as int?,
    loading: loading ?? this.loading,
    saving: saving ?? this.saving,
    editable: editable ?? this.editable,
    catalogsReady: catalogsReady ?? this.catalogsReady,
  );

  Map<String, int> get principalRoleCountsOnPage {
    final counts = <String, int>{};
    for (final user in users) {
      counts.update(
        user.getStringValue('rol'),
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }
    return counts;
  }

  Set<String> get duplicateDocumentsOnPage {
    final seen = <String>{}, duplicates = <String>{};
    for (final user in users) {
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
  Timer? _debounce;
  UsersState _snapshot = UsersState();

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
      ++_listGeneration;
      ++_detailGeneration;
      _debounce?.cancel();
    });
    return _snapshot = UsersState();
  }

  List<RecordModel> get users => _view.users;
  set users(List<RecordModel> value) => _set(state.copyWith(users: value));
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
  String get search => _view.search;
  set search(String value) => _set(state.copyWith(search: value));
  String? get projectFilter => _view.projectFilter;
  set projectFilter(String? value) =>
      _set(state.copyWith(projectFilter: value));
  String? get error => _view.error;
  set error(String? value) => _set(state.copyWith(error: value));
  String? get message => _view.message;
  set message(String? value) => _set(state.copyWith(message: value));
  int get page => _view.page;
  set page(int value) => _set(state.copyWith(page: value));
  int get totalPages => _view.totalPages;
  set totalPages(int value) => _set(state.copyWith(totalPages: value));
  int get revision => _view.revision;
  set revision(int value) => _set(state.copyWith(revision: value));
  int? get totalItems => _view.totalItems;
  set totalItems(int? value) => _set(state.copyWith(totalItems: value));
  bool get loading => _view.loading;
  set loading(bool value) => _set(state.copyWith(loading: value));
  bool get saving => _view.saving;
  set saving(bool value) => _set(state.copyWith(saving: value));
  bool get editable => _view.editable;
  set editable(bool value) => _set(state.copyWith(editable: value));
  bool get catalogsReady => _view.catalogsReady;
  set catalogsReady(bool value) => _set(state.copyWith(catalogsReady: value));
  bool get busy => _view.busy;
  Map<String, int> get principalRoleCountsOnPage =>
      _view.principalRoleCountsOnPage;
  Set<String> get duplicateDocumentsOnPage => _view.duplicateDocumentsOnPage;
  Set<String> get inherited => _view.inherited;
  bool get roleValid => _view.roleValid;
  Set<String> get effective => _view.effective;
  void editIdentity(String field, String value) =>
      draft = {...draft, field: value};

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

  void query(String value) {
    if (!_alive) return;
    search = value;
    ++_listGeneration;
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 350),
      () => load(targetPage: 1),
    );
  }

  Future<void> filter(String? value) async {
    projectFilter = value;
    await load(targetPage: 1);
  }

  Future<void> load({int? targetPage}) async {
    if (!_alive) return;
    final generation = ++_listGeneration;
    loading = true;
    try {
      final result = await service.list(
        targetPage ?? page,
        search,
        projectFilter,
      );
      if (!_alive || generation != _listGeneration) return;
      users = result.items;
      page = result.page;
      totalPages = result.totalPages;
      totalItems = result.totalItems;
    } catch (_) {
      if (_alive && generation == _listGeneration) {
        error = 'No se pudo cargar la lista de usuarios.';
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
    selected = null;
    membership = null;
    editable = false;
    error = null;
    message = null;
    loading = true;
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
      draft = {for (final f in identityFields) f: detail.getStringValue(f)};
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

  Future<void> saveIdentity() async {
    if (!_alive || busy || selected == null || !editable) return;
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
      final saved = await service.saveIdentity(original, values);
      if (_alive) {
        selected = saved;
        users = [
          for (final u in users)
            if (u.id == saved.id) saved else u,
        ];
      }
    });
  }

  Future<void> saveMembership() async {
    if (!_alive || busy || membership == null || !catalogsReady || !roleValid) {
      return;
    }
    final draft = state;
    await _save(() async {
      final saved = await service.saveMembership(
        membership: draft.membership!,
        role: draft.role,
        grants: draft.grants,
        denials: draft.denials,
      );
      if (!_alive) return;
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
    await _save(() async {
      final (saved, created) = await service.assignMembership(
        userId: userId,
        projectId: projectId,
        role: selectedRole,
      );
      if (!_alive) return;
      memberships = [
        for (final m in memberships)
          if (m.id != saved.id) m,
        saved,
      ];
      selectMembership(projectId);
      message = created
          ? 'Usuario asignado al proyecto.'
          : 'La membresía ya existía; se ha seleccionado.';
    });
    if (_alive && error != null) {
      error = 'No se pudo asignar. La selección se conserva. Comprueba las reglas API y los campos requeridos del servidor.';
    }
  }

  Future<void> _save(Future<void> Function() action) async {
    saving = true;
    error = null;
    message = null;
    try {
      await action();
      if (_alive) message ??= 'Cambios guardados.';
    } on ClientException catch (e) {
      if (!_alive) return;
      final data = e.response['data'];
      if (data is Map) {
        fieldErrors = {
          for (final f in [
            ...identityFields,
            'rol',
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
