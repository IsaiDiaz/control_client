import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

import '../data/project_service.dart';

class AdminController extends ChangeNotifier {
  AdminController(this.service);

  final ProjectService service;
  List<RecordModel> projects = [];
  String? selectedId;
  String name = '';
  String color = 'AMARILLO';
  String printers = '0';
  String laptops = '0';
  bool current = false;
  String? error;
  String? message;
  bool loading = false;
  bool saving = false;
  int formRevision = 0;
  bool _disposed = false;
  bool get busy => loading || saving;

  void _refresh() {
    if (!_disposed) notifyListeners();
  }

  Future<void> reload() async {
    if (busy) return;
    loading = true;
    error = null;
    message = null;
    _refresh();
    try {
      projects = await service.list();
      // Keep the local selection and draft, including when a record disappears.
    } catch (_) {
      error = 'No se pudieron cargar los proyectos. Inténtalo de nuevo.';
    } finally {
      loading = false;
      _refresh();
    }
  }

  void select(RecordModel? project) {
    if (busy) return;
    selectedId = project?.id;
    name = project?.getStringValue('nombre_proyecto') ?? '';
    color = project?.getStringValue('color_pagina_preguntas') ?? 'AMARILLO';
    printers = (project?.getIntValue('cantidad_impresora') ?? 0).toString();
    laptops = (project?.getIntValue('cantidad_laptops') ?? 0).toString();
    current = project?.getBoolValue('proyecto_actual') ?? false;
    error = null;
    message = null;
    formRevision++;
    _refresh();
  }

  void setCurrent(bool value) {
    if (busy) return;
    current = value;
    _refresh();
  }

  Future<void> save({
    Future<bool> Function(RecordModel previous)? confirmChange,
  }) async {
    if (busy) return;
    saving = true;
    error = null;
    message = null;
    _refresh();
    try {
      if (current) {
        // Query before confirming rather than trusting a potentially stale list.
        final latest = await service.list();
        for (final project in latest) {
          if (project.id != selectedId &&
              project.getBoolValue('proyecto_actual')) {
            if (confirmChange == null || !await confirmChange(project)) return;
            break;
          }
        }
      }
      if (_disposed) return;
      final saved = await service.save(
        id: selectedId,
        name: name,
        color: color,
        printers: printers,
        laptops: laptops,
        current: current,
      );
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
        projects = await service.list();
      } catch (_) {
        message = 'Guardado; no se pudo actualizar la lista';
      }
    } on FormatException catch (failure) {
      error = failure.message;
    } catch (_) {
      error = 'No se pudo guardar el proyecto. Tus cambios se conservan.';
    } finally {
      saving = false;
      _refresh();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
