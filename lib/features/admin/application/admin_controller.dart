import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/feedback.dart';
import '../../../core/notices.dart';
import '../data/base_import_service.dart';
import '../data/project_service.dart';
import 'base_import_messages.dart';

final adminProvider = NotifierProvider.autoDispose
    .family<AdminController, AdminState, SessionKey>(AdminController.new);

class AdminState {
  AdminState({
    List<Project> projects = const [],
    this.selectedId,
    this.name = '',
    this.color = 'AMARILLO',
    this.printers = '0',
    this.laptops = '0',
    this.feedback,
    this.loading = false,
    this.saving = false,
    this.turnDraft = false,
    this.formRevision = 0,
  }) : projects = List.unmodifiable(projects);
  final List<Project> projects;
  final String? selectedId;
  final AppFeedback? feedback;
  final String name, color, printers, laptops;
  final bool loading, saving;

  /// Turnos tiene cambios sin guardar o una solicitud en curso.
  final bool turnDraft;
  final int formRevision;
  bool get busy => loading || saving;

  /// El proyecto seleccionado no se puede cambiar mientras tenga trabajo
  /// pendiente.
  bool get selectionLocked => busy || turnDraft;

  /// El formulario de Proyectos difiere del registro guardado, comparado tal
  /// como se guardaría. Un registro seleccionado que falta en la lista cuenta
  /// como editado.
  bool get projectEdited {
    final saved = projects.where((p) => p.id == selectedId).firstOrNull;
    if (saved == null && selectedId != null) return true;
    return name.trim() != (saved?.name ?? '').trim() ||
        color != (saved?.color ?? 'AMARILLO') ||
        int.tryParse(printers.trim()) != (saved?.printers ?? 0) ||
        int.tryParse(laptops.trim()) != (saved?.laptops ?? 0);
  }

  AdminState copyWith({
    List<Project>? projects,
    String? selectedId,
    name,
    color,
    printers,
    laptops,
    AppFeedback? feedback,
    bool? loading,
    saving,
    turnDraft,
    int? formRevision,
    bool clearSelection = false,
    clearFeedback = false,
  }) => AdminState(
    projects: projects ?? this.projects,
    selectedId: clearSelection ? null : selectedId ?? this.selectedId,
    name: name ?? this.name,
    color: color ?? this.color,
    printers: printers ?? this.printers,
    laptops: laptops ?? this.laptops,
    feedback: clearFeedback ? null : feedback ?? this.feedback,
    loading: loading ?? this.loading,
    saving: saving ?? this.saving,
    turnDraft: turnDraft ?? this.turnDraft,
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

  List<Project> get projects => state.projects;
  set projects(List<Project> value) =>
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
  /// The one problem shown on Proyectos. It lives until the next action, the
  /// person closes it (not when uncertain) or a new one replaces it.
  AppFeedback? get feedback => state.feedback;
  void _report(AppFeedback? value) =>
      state = state.copyWith(feedback: value, clearFeedback: value == null);

  /// Shows a problem that belongs to the page, not to a controller action.
  void report(AppFeedback value) => _report(value);

  /// Closes the band; an uncertain one stays until it is checked.
  void dismissFeedback() {
    if (feedback?.kind != FeedbackKind.uncertain) _report(null);
  }

  void _notify(String text) => ref.read(noticeProvider.notifier).success(text);

  bool get loading => state.loading;
  set loading(bool value) => state = state.copyWith(loading: value);
  bool get saving => state.saving;
  set saving(bool value) => state = state.copyWith(saving: value);
  bool get turnDraft => state.turnDraft;
  set turnDraft(bool value) {
    if (_alive && value != turnDraft) state = state.copyWith(turnDraft: value);
  }

  int get formRevision => state.formRevision;
  set formRevision(int value) => state = state.copyWith(formRevision: value);
  bool get busy => state.busy;

  Future<void> reload() async {
    if (!_alive || busy) return;
    loading = true;
    _report(null);
    try {
      final result = await service.list();
      if (!_alive) return;
      projects = result;
      // Keep the local selection and draft, including when a record disappears.
    } catch (_) {
      if (_alive) {
        _report(
          const AppFeedback.error(
            'No se pudieron cargar los proyectos. Inténtalo de nuevo.',
          ),
        );
      }
    } finally {
      if (_alive) loading = false;
    }
  }

  void select(Project? project) {
    if (state.selectionLocked) return;
    selectedId = project?.id;
    name = project?.name ?? '';
    color = project?.color ?? 'AMARILLO';
    printers = (project?.printers ?? 0).toString();
    laptops = (project?.laptops ?? 0).toString();
    _report(null);
    formRevision++;
  }

  Future<void> save() async {
    if (!_alive || busy) return;
    final draft = state;
    saving = true;
    _report(null);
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
          ]..sort((a, b) => a.name.compareTo(b.name));
      _notify('Proyecto guardado.');
      try {
        // reload() intentionally skips while busy; refresh directly after saving.
        final result = await service.list();
        if (_alive) {
          projects = result;
          if (!result.any((project) => project.id == saved.id)) {
            _report(
              const AppFeedback.uncertain(
                'Proyecto guardado, pero no aparece en la lista. Pulsa '
                'Recargar y compruébalo.',
              ),
            );
          }
        }
      } catch (_) {
        if (_alive) {
          _report(
            const AppFeedback.uncertain(
              'Proyecto guardado, pero no se pudo actualizar la lista. Pulsa '
              'Recargar.',
            ),
          );
        }
      }
    } catch (e) {
      if (_alive) {
        _report(
          AppFeedback.failure(
            e,
            notApplied: 'No se guardó el proyecto. Tus cambios se conservan.',
            uncertain:
                'No se pudo confirmar el guardado. Tus cambios se conservan. '
                'Comprueba la lista antes de volver a guardar.',
          ),
        );
      }
    } finally {
      if (_alive) saving = false;
    }
  }

  static String importSummary(String mode, BaseImportResult result) =>
      mode == 'completar_recintos'
      ? 'Completadas: ${result.updated}. Omitidas: ${result.omitted}.'
      : 'Creadas: ${result.created}. Omitidas: ${result.omitted}.';

  static List<String> importDetails(
    List<BaseImportRow> rows, {
    String? successMode,
    String? message,
  }) {
    final details = <String>[
      if (message == 'Importación procesada.') 'Importación procesada.',
    ];
    for (var i = 0; i < rows.length; i++) {
      final first = rows[i];
      final omitted = first.status == 'omitted';
      if (successMode != null &&
          first.status != 'error' &&
          !omitted) {
        continue;
      }
      while (i + 1 < rows.length) {
        final next = rows[i + 1];
        if (next.row != rows[i].row + 1 ||
            next.status != first.status ||
            next.reason != first.reason) {
          break;
        }
        i++;
      }
      final last = rows[i].row;
      final label = first.row == last
          ? 'Fila $last'
          : 'Filas ${first.row} a $last';
      final fallback = omitted ? 'Omitida.' : 'Revisa los datos de esta fila.';
      final text = baseDetail(first.reason) ?? fallback;
      details.add('$label: $text');
    }
    return details;
  }

  Future<BaseImportResult> importBase({
    required String mode,
    required Uint8List bytes,
    required String filename,
  }) async {
    final projectId = state.selectedId;
    if (!_alive || busy || projectId == null) {
      throw const StaleError();
    }
    saving = true;
    _report(null);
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
      // The result dialog is the only sink for the report.
      return result;
    } finally {
      if (_alive) saving = false;
    }
  }

  Future<void> resetProject({required String confirmation}) async {
    final draft = state;
    if (!_alive || busy || draft.selectedId == null) return;
    saving = true;
    _report(null);
    try {
      await service.reset(id: draft.selectedId!, confirmation: confirmation);
      if (_alive) {
        _notify('El proyecto se reinició.');
        await reloadAfterReset();
      }
    } catch (e) {
      if (_alive) {
        _report(
          AppFeedback.failure(
            e,
            notApplied: 'No se reinició el proyecto.',
            uncertain:
                'No se pudo confirmar el reinicio. No lo repitas sin '
                'comprobar el estado del proyecto.',
          ),
        );
      }
    } finally {
      if (_alive) saving = false;
    }
  }

  Future<void> reloadAfterReset() async {
    try {
      projects = await service.list();
    } catch (_) {
      // El reinicio se confirmó; el aviso de éxito ya salió.
    }
  }
}
