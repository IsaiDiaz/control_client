import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../../shared/data/app_errors.dart';
import '../../../shared/data/models.dart';

export '../../../shared/data/app_errors.dart';
export '../../../shared/data/models.dart';

class ProjectService {
  ProjectService(this.client, {this.canWrite});

  final PocketBase client;
  final bool Function()? canWrite;
  static const colors = ['AMARILLO', 'VERDE', 'CELESTE', 'ROSADO'];

  static String? validateName(String? value) {
    if (value == null || value.trim().isEmpty) return 'Introduce el nombre.';
    if (value.trim().length > 100) return 'Usa como máximo 100 caracteres.';
    return null;
  }

  static String? validateQuantity(String? value) {
    final text = value?.trim() ?? '';
    final quantity = int.tryParse(text);
    if (!RegExp(r'^[0-9]+$').hasMatch(text) ||
        quantity == null ||
        quantity < 0) {
      return 'Introduce un entero mayor o igual a 0.';
    }
    return null;
  }

  static String? validateColor(String? value) =>
      colors.contains(value) ? null : 'Selecciona un color válido.';

  Future<List<Project>> list() async {
    if (kDebugMode) debugPrint('[project] List start');
    try {
      final projects = await client
          .collection('proyecto')
          .getFullList(sort: 'nombre_proyecto,id');
      if (kDebugMode) {
        debugPrint('[project] List success count=${projects.length}');
      }
      return projects.map(Project.fromRecord).toList();
    } catch (error, stack) {
      if (kDebugMode) {
        debugPrint(
          '[project] List failure type=${error.runtimeType}'
          ' status=${error is ClientException ? error.statusCode : 'n/a'}',
        );
      }
      Error.throwWithStackTrace(toAppError(error), stack);
    }
  }

  Future<Project> save({
    String? id,
    required String name,
    required String color,
    required String printers,
    required String laptops,
  }) async {
    final operation = id == null ? 'Create' : 'Update';
    if (kDebugMode) {
      debugPrint('[project] $operation start id=${id ?? 'new'}');
    }
    try {
      if (canWrite != null && !canWrite!()) {
        throw const ForbiddenError();
      }
      for (final error in [
        validateName(name),
        validateColor(color),
        validateQuantity(printers),
        validateQuantity(laptops),
      ]) {
        if (error != null) throw ValidationError(error);
      }
      final body = <String, dynamic>{
        'nombre_proyecto': name.trim(),
        'color_pagina_preguntas': color,
        'cantidad_impresora': int.parse(printers.trim()),
        'cantidad_laptops': int.parse(laptops.trim()),
      };
      final collection = client.collection('proyecto');
      final saved = id == null
          ? await collection.create(body: body)
          : await collection.update(id, body: body);
      if (kDebugMode) {
        debugPrint('[project] $operation success id=${saved.id}');
      }
      return Project.fromRecord(saved);
    } catch (error, stack) {
      if (kDebugMode) {
        debugPrint(
          '[project] $operation failure type=${error.runtimeType}'
          ' status=${error is ClientException ? error.statusCode : 'n/a'}',
        );
      }
      Error.throwWithStackTrace(toAppError(error), stack);
    }
  }

  Future<void> reset({required String id, required String confirmation}) async {
    if (kDebugMode) debugPrint('[project] Reset start');
    try {
      if (canWrite != null && !canWrite!()) {
        throw const ForbiddenError();
      }
      final response = await client.send(
        '/api/control/proyectos/${Uri.encodeComponent(id)}/reset',
        method: 'POST',
        body: {'confirmation': confirmation},
      );
      if (response is! Map || response['reset'] != true) {
        throw const UnconfirmedError();
      }
      if (kDebugMode) debugPrint('[project] Reset success');
    } catch (error, stack) {
      if (kDebugMode) {
        debugPrint(
          '[project] Reset failure type=${error.runtimeType}'
          ' status=${error is ClientException ? error.statusCode : 'n/a'}',
        );
      }
      Error.throwWithStackTrace(toAppError(error), stack);
    }
  }
}
