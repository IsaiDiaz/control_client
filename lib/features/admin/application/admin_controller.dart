import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../../core/app_providers.dart';
import '../../../core/notices.dart';
import '../data/base_import_service.dart';
import '../data/project_service.dart';

final adminProvider = NotifierProvider.autoDispose
    .family<AdminController, AdminState, SessionKey>(AdminController.new);

class AdminState {
  AdminState({
    List<RecordModel> projects = const [],
    this.selectedId,
    this.name = '',
    this.color = 'AMARILLO',
    this.printers = '0',
    this.laptops = '0',
    this.error,
    this.message,
    this.loading = false,
    this.saving = false,
    this.formRevision = 0,
  }) : projects = List.unmodifiable(projects);
  final List<RecordModel> projects;
  final String? selectedId, error, message;
  final String name, color, printers, laptops;
  final bool loading, saving;
  final int formRevision;
  bool get busy => loading || saving;

  AdminState copyWith({
    List<RecordModel>? projects,
    String? selectedId,
    name,
    color,
    printers,
    laptops,
    error,
    message,
    bool? loading,
    saving,
    int? formRevision,
    bool clearSelection = false,
    clearError = false,
    clearMessage = false,
  }) => AdminState(
    projects: projects ?? this.projects,
    selectedId: clearSelection ? null : selectedId ?? this.selectedId,
    name: name ?? this.name,
    color: color ?? this.color,
    printers: printers ?? this.printers,
    laptops: laptops ?? this.laptops,
    error: clearError ? null : error ?? this.error,
    message: clearMessage ? null : message ?? this.message,
    loading: loading ?? this.loading,
    saving: saving ?? this.saving,
    formRevision: formRevision ?? this.formRevision,
  );
}

class AdminController extends Notifier<AdminState> {
  AdminController(this.session);
  final SessionKey session;
  late ProjectService service;
  bool _disposed = false;
  bool get _alive => !_disposed && ref.read(currentSessionProvider) == session;

  @override
  AdminState build() {
    service = ref.watch(projectServiceProvider(session));
    ref.onDispose(() => _disposed = true);
    return AdminState();
  }

  List<RecordModel> get projects => state.projects;
  set projects(List<RecordModel> value) =>
      state = state.copyWith(projects: value);
  String? get selectedId => state.selectedId;
  set selectedId(String? value) =>
      state = state.copyWith(selectedId: value, clearSelection: value == null);
  String get name => state.name;
  set name(String value) => state = state.copyWith(name: value);
  String get color => state.color;
  set color(String value) => state = state.copyWith(color: value);
  String get printers => state.printers;
  set printers(String value) => state = state.copyWith(printers: value);
  String get laptops => state.laptops;
  set laptops(String value) => state = state.copyWith(laptops: value);
  String? get error => state.error;
  set error(String? value) =>
      state = state.copyWith(error: value, clearError: value == null);
  String? get message => state.message;
  set message(String? value) =>
      state = state.copyWith(message: value, clearMessage: value == null);
  bool get loading => state.loading;
  set loading(bool value) => state = state.copyWith(loading: value);
  bool get saving => state.saving;
  set saving(bool value) => state = state.copyWith(saving: value);
  int get formRevision => state.formRevision;
  set formRevision(int value) => state = state.copyWith(formRevision: value);
  bool get busy => state.busy;

  Future<void> reload() async {
    if (!_alive || busy) return;
    loading = true;
    error = null;
    message = null;
    try {
      final result = await service.list();
      if (!_alive) return;
      projects = result;
      // Keep the local selection and draft, including when a record disappears.
    } catch (_) {
      if (_alive) {
        error = 'No se pudieron cargar los proyectos. Inténtalo de nuevo.';
      }
    } finally {
      if (_alive) loading = false;
    }
  }

  void select(RecordModel? project) {
    if (busy) return;
    selectedId = project?.id;
    name = project?.getStringValue('nombre_proyecto') ?? '';
    color = project?.getStringValue('color_pagina_preguntas') ?? 'AMARILLO';
    printers = (project?.getIntValue('cantidad_impresora') ?? 0).toString();
    laptops = (project?.getIntValue('cantidad_laptops') ?? 0).toString();
    error = null;
    message = null;
    formRevision++;
  }

  Future<void> save() async {
    if (!_alive || busy) return;
    final draft = state;
    saving = true;
    error = null;
    message = null;
    try {
      if (!_alive) return;
      final saved = await service.save(
        id: draft.selectedId,
        name: draft.name,
        color: draft.color,
        printers: draft.printers,
        laptops: draft.laptops,
      );
      if (!_alive) return;
      selectedId = saved.id;
      projects =
          [
            for (final project in projects)
              if (project.id != saved.id) project,
            saved,
          ]..sort(
            (a, b) => a
                .getStringValue('nombre_proyecto')
                .compareTo(b.getStringValue('nombre_proyecto')),
          );
      message = 'Proyecto guardado.';
      try {
        // reload() intentionally skips while busy; refresh directly after saving.
        final result = await service.list();
        if (_alive) {
          projects = result;
          if (result.any((project) => project.id == saved.id)) {
            ref.read(noticeProvider.notifier).success('Proyecto guardado.');
          } else {
            message = 'Guardado; no se pudo verificar en la lista.';
          }
        }
      } catch (_) {
        if (_alive) message = 'Guardado; no se pudo actualizar la lista';
      }
    } on FormatException catch (failure) {
      if (_alive) error = failure.message;
    } catch (_) {
      if (_alive) {
        error = 'No se pudo guardar el proyecto. Tus cambios se conservan.';
      }
    } finally {
      if (_alive) saving = false;
    }
  }

  Future<BaseImportResult> importBase({
    required String mode,
    required Uint8List bytes,
    required String filename,
  }) async {
    final projectId = state.selectedId;
    if (!_alive || busy || projectId == null) {
      throw StateError('Select a project before importing BASE');
    }
    saving = true;
    error = null;
    message = null;
    try {
      final result =
          await BaseImportService(
            service.client,
            canWrite: service.canWrite,
          ).upload(
            projectId: projectId,
            mode: mode,
            bytes: bytes,
            filename: filename,
          );
      if (_alive) {
        message =
            'BASE cargada. Creadas: ${result.created}. Omitidas: ${result.omitted}.';
      }
      return result;
    } finally {
      if (_alive) saving = false;
    }
  }

  Future<void> resetProject({required String confirmation}) async {
    final draft = state;
    if (!_alive || busy || draft.selectedId == null) return;
    saving = true;
    error = null;
    message = null;
    try {
      await service.reset(id: draft.selectedId!, confirmation: confirmation);
      if (_alive) {
        message = 'El proyecto se reinició.';
        await reloadAfterReset();
      }
    } catch (_) {
      if (_alive) error = 'No se pudo reiniciar el proyecto.';
    } finally {
      if (_alive) saving = false;
    }
  }

  Future<void> reloadAfterReset() async {
    try {
      projects = await service.list();
    } catch (_) {
      // El reinicio se confirmó; conservar el mensaje de éxito.
    }
  }
}
