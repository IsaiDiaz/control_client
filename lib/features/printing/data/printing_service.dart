import 'dart:async';
import 'dart:io' show SocketException;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/data/app_errors.dart';
import '../../access/data/access_service.dart';
import 'printing_models.dart';

enum PrintReadFailure {
  forbidden,
  stale,
  invalid,
  incompatible,
  temporary,
  unknown;

  static PrintReadFailure classify(Object error) {
    final failure = toAppError(error);
    if (failure is ForbiddenError) return forbidden;
    if (failure is StaleError) return stale;
    if (failure is ValidationError) return invalid;
    final cause = failure.cause;
    if (cause is ClientException && cause.statusCode != 0) {
      return const {408, 429, 500, 502, 503, 504}.contains(cause.statusCode)
          ? temporary
          : unknown;
    }
    return switch (cause is ClientException ? cause.originalError : cause) {
      TimeoutException() ||
      SocketException() ||
      http.ClientException() => temporary,
      FormatException() || TypeError() => incompatible,
      _ => unknown,
    };
  }
}

extension PrintingConflict on StaleError {
  String reasonFor(String action) {
    const fallback = 'Los datos cambiaron.';
    final error = cause;
    if (error is! ClientException || error.statusCode != 409) return fallback;
    if (error.response['motivo'] == 'PERSONAL_OCUPADO') {
      return 'La persona ya tiene una impresión en proceso. El fin individual no la libera: cierra o revierte ese trabajo antes de iniciar otro.';
    }
    return switch ((action, error.response['mensaje'])) {
      (
        'personal' || 'generado',
        'El personal ya tiene otro bloque de impresión sin cerrar.',
      ) =>
        'La persona seleccionada tiene otro bloque de impresión sin cerrar.',
      (
        'personal',
        'Elige un impresor o supervisor disponible de este proyecto.',
      ) =>
        'La persona seleccionada ya no está disponible.',
      ('laptop', 'Selecciona una laptop disponible del proyecto.') =>
        'La laptop seleccionada ya no está disponible.',
      _ => fallback,
    };
  }
}

class PrintingService {
  PrintingService(this.access, this.project, this.user);
  final AccessService access;
  final String project, user;
  PocketBase get client => access.client;
  String get _path =>
      '/api/control/proyectos/${Uri.encodeComponent(project)}/impresion';
  String get _prefix => 'print:${client.baseURL}:$user:$project:';

  Future<PrintBoard> request([
    Map<String, dynamic>? command,
    bool distribution = false,
  ]) async {
    final method = command == null ? 'GET' : 'POST';
    if (kDebugMode) debugPrint('[printing] $method start');
    try {
      final response = await client
          .send<Map<String, dynamic>>(
            distribution ? '$_path/carga' : _path,
            method: method,
            body: command ?? const {},
          )
          .timeout(const Duration(seconds: 30));
      final board = PrintBoard.fromJson(response, distribution: distribution);
      if (command != null) {
        for (final item in command['bloques'] as List? ?? [command]) {
          if (board.receipts[item['operacion']] != item['bloque']) {
            throw const UnconfirmedError();
          }
        }
      }
      if (kDebugMode) debugPrint('[printing] $method success');
      return board;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[printing] $method failed ${error.runtimeType}');
      }
      if (error is ClientException &&
          error.statusCode == 400 &&
          error.response['message'] is String) {
        throw ValidationError(error.response['message'] as String);
      }
      throw toAppError(error);
    }
  }

  Future<List<UnsubscribeFunc>> watch(
    VoidCallback changed, {
    VoidCallback? reconnected,
  }) async {
    if (kDebugMode) debugPrint('[printing] subscribe start');
    final subscriptions = <UnsubscribeFunc>[];
    try {
      final scope = client.filter('proyecto = {:p}', {'p': project});
      final topics = <String, String?>{
        'PB_CONNECT': null,
        'proyecto/$project': null,
        'proyecto_usuario/*': scope,
        'bloque/*': scope,
        'bloque_evento/*': client.filter('bloque.proyecto = {:p}', {
          'p': project,
        }),
      };
      // Register before the SDK opens SSE; wait for late successes to clean up too.
      await Future.wait(
        topics.entries.map((entry) async {
          subscriptions.add(
            await access.watch(
              entry.key,
              entry.key == 'PB_CONNECT'
                  ? () {
                      if (subscriptions.length == topics.length) {
                        (reconnected ?? changed)();
                      }
                    }
                  : changed,
              filter: entry.value,
              fields: entry.key == 'proyecto_usuario/*' ? 'id' : null,
            ),
          );
        }),
      );
      if (kDebugMode) debugPrint('[printing] subscribe success');
      return subscriptions;
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[printing] subscribe failed ${error.runtimeType}');
      }
      await stop(subscriptions);
      rethrow;
    }
  }

  Future<void> stop(List<UnsubscribeFunc> subscriptions) async {
    for (final unsubscribe in subscriptions) {
      try {
        await unsubscribe();
      } catch (error) {
        if (kDebugMode) {
          debugPrint('[printing] unsubscribe failed ${error.runtimeType}');
        }
      }
    }
  }

  // Only needed when the store rejects both removal and the durable marker.
  static final _cleanup = <String>{};

  // Keep only opaque operation and block IDs, never the command or credentials.
  Future<Map<String, String>> pending() async {
    final prefs = await SharedPreferences.getInstance();
    final result = <String, String>{};
    for (final key
        in prefs
            .getKeys()
            .union(_cleanup)
            .where((k) => k.startsWith(_prefix))) {
      final id = key.substring(_prefix.length);
      final block = prefs.getString(key);
      if (block == '' || _cleanup.contains(key)) {
        await finish(id);
      } else if (block != null) {
        result[id] = block;
      }
    }
    return result;
  }

  Future<String> begin(String block) async {
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final prefs = await SharedPreferences.getInstance();
    try {
      if (!await prefs.setString('$_prefix$id', block)) {
        throw StateError('Operation not saved');
      }
    } catch (_) {
      // SharedPreferences updates its in-memory cache before writing to disk.
      await finish(id);
      rethrow;
    }
    return id;
  }

  Future<void> resolve(String id) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.remove('$_prefix$id')) {
      throw StateError('Receipt not saved');
    }
  }

  // A known outcome never becomes uncertain because local cleanup failed.
  Future<void> finish(String id) async {
    final key = '$_prefix$id';
    try {
      await resolve(id);
      _cleanup.remove(key);
    } catch (_) {
      _cleanup.add(key);
      try {
        final prefs = await SharedPreferences.getInstance();
        // Empty block ID means cleanup only, including after a restart.
        if (await prefs.setString(key, '')) _cleanup.remove(key);
      } catch (_) {
        if (kDebugMode) debugPrint('[printing] cleanup deferred');
      }
    }
  }
}
