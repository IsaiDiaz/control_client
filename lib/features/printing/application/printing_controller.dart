import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart' show UnsubscribeFunc;

import '../../../core/app_error.dart';
import '../../../core/app_platform.dart';
import '../../../core/feedback.dart';
import '../data/printing_models.dart';
import '../data/printing_service.dart';

enum PrintView { sheet, distribution, supervision }

class PrintingController extends ChangeNotifier {
  PrintingController(
    this.service,
    this.success, {
    this.platform = AppPlatform.unsupported,
    this.lateProblem,
  }) {
    service.access.onDisconnect(_disconnected);
  }
  final PrintingService service;
  final AppPlatform platform;
  bool get canDistribute =>
      board?.manages == true &&
      const {
        AppPlatform.windowsDesktop,
        AppPlatform.macosDesktopDev,
        AppPlatform.linuxDesktopDev,
      }.contains(platform);
  final ValueChanged<String> success;

  /// Un rechazo que llega después de dispose, cuando ninguna pantalla muestra
  /// [feedback].
  final ValueChanged<String>? lateProblem;
  PrintBoard? board;
  AppFeedback? feedback;
  String? feedbackBlock;
  final _selected = <String, String>{};
  String? get activeBlock => _selected[category];
  bool supervising = false;
  String? anchor;
  bool distributing = false;
  int grantRevision = 0;
  (String, String)? _grant;
  String? _sheetCategory;
  bool _sheetHidden = false;

  PrintView get view => distributing
      ? PrintView.distribution
      : supervising
      ? PrintView.supervision
      : PrintView.sheet;

  void show(PrintView next) {
    final load = next == PrintView.distribution;
    if (load != distributing) {
      if (busy) return;
      distribution(load);
    }
    final supervision = next == PrintView.supervision;
    // showSupervision descarta la fila localizada, así que solo ante un cambio
    // real.
    if (supervision != supervising) showSupervision(supervision);
  }

  void distribution(bool open) {
    if (busy || open == distributing || open && !canDistribute) return;
    if (open) {
      _sheetCategory = category;
      _sheetHidden = hideCompleted;
      hideCompleted = false;
    } else {
      category = _sheetCategory!;
      hideCompleted = _sheetHidden;
    }
    distributing = open;
    supervising = false;
    board = null;
    feedbackBlock = null;
    feedback = null;
    unawaited(refresh());
  }

  void _publish(PrintBoard result) {
    final grant = (result.actor, result.role);
    if (distributing && (!result.manages || _grant != grant)) {
      board = null;
      distributing = false;
      _queued = true;
      return;
    }
    if (!distributing &&
        result.role == 'LAPTOP' &&
        board != null &&
        activeBlock != null &&
        !result.byId.containsKey(activeBlock)) {
      grantRevision++;
    }
    board = result;
    if (_grant != grant) {
      _grant = grant;
      mine = result.staff;
      _selected.clear();
      anchor = null;
      if (result.role == 'LAPTOP') {
        final first = result.blocks.where((b) => !b.complete).firstOrNull;
        if (first != null) category = first.category;
      }
    }
    if (!distributing && result.role == 'LAPTOP') _locatePending();
  }

  void _locatePending() {
    final rows = visible;
    if (rows.any((b) => b.id == activeBlock && !b.complete)) return;
    anchor = rows.where((b) => !b.complete).firstOrNull?.id;
    if (anchor != null) {
      _selected[category] = anchor!;
    } else {
      _selected.remove(category);
    }
  }

  void showSupervision(bool value, {String? locate}) {
    supervising = value;
    anchor = locate;
    if (locate != null) _selected[category] = locate;
    notifyListeners();
  }

  void select(String id) {
    if (activeBlock == id) return;
    _selected[category] = id;
    notifyListeners();
  }

  bool mine = false, hideCompleted = false, busy = false, online = false;
  String category = 'SOBRES';
  bool _disposed = false, _queued = false, _watching = false;
  bool stale = false, syncFailed = false, connectionLost = false;
  bool _reconnecting = false;
  bool get synchronizing => _reconnecting || busy;
  Stopwatch? _outage;
  AppFeedback? get visibleFeedback =>
      stale && feedbackBlock == null ? null : feedback;
  String get _task => board == null ? 'cargar' : 'sincronizar';
  String get syncMessage {
    if (syncFailed && feedback != null) return feedback!.text;
    if (!connectionLost) return 'Verificando el acceso a Impresión…';
    return 'No se pudo $_task Impresión. Se perdió la conexión. '
        'Al recuperarla se actualizarán los datos.';
  }

  int _channelGeneration = 0;
  List<UnsubscribeFunc> _subscriptions = [];
  Timer? _timer;
  static const _delays = [1, 3];
  Map<String, String> pending = {};

  List<String> hiddenBy(PrintBlock b) => [
    if (hideCompleted && b.complete) 'Ocultar completados',
    if (!distributing &&
        board!.role != 'LAPTOP' &&
        mine &&
        b.worker != board!.actor)
      'Mis trabajos',
  ];

  List<PrintBlock> get visible => [
    for (final b in board?.blocks ?? const <PrintBlock>[])
      if (b.category == category && hiddenBy(b).isEmpty) b,
  ];

  void filter({String? category, bool? mine, bool? hideCompleted}) {
    anchor = null;
    this.category = category ?? this.category;
    this.mine = mine ?? this.mine;
    this.hideCompleted = hideCompleted ?? this.hideCompleted;
    if (!distributing && board?.role == 'LAPTOP') _locatePending();
    notifyListeners();
  }

  void connection(bool active, {bool lost = false}) {
    if (_disposed || active && online) return;
    online = active;
    if (active) {
      if (busy) {
        _queued = true;
      } else {
        unawaited(refresh());
      }
    } else {
      _timer?.cancel();
      _queued = false;
      _channelGeneration++;
      if (lost) connectionLost = true;
      stale = true;
      notifyListeners();
    }
  }

  void _changed() {
    // A failed GET owns the next attempt; events must not reset its budget.
    if (_disposed ||
        !online ||
        (syncFailed && !busy) ||
        _timer?.isActive == true) {
      return;
    }
    _timer = Timer(const Duration(milliseconds: 200), () {
      if (busy) {
        _queued = true;
      } else {
        unawaited(refresh());
      }
    });
  }

  void _disconnected() {
    if (_disposed) return;
    // The initial rejected subscription is reported by watch itself.
    if (_subscriptions.isEmpty && service.access.subscriptionsLost) return;
    _timer?.cancel();
    _queued = syncFailed = false;
    if (kDebugMode) _outage ??= Stopwatch()..start();
    _channelGeneration++;
    _watching = false;
    _reconnecting = false;
    connectionLost = true;
    stale = true;
    if (service.access.subscriptionsLost && feedbackBlock == null) {
      feedback = AppFeedback.error(syncMessage);
    }
    notifyListeners();
    // A rejected reconnect POST removes even PB_CONNECT from the SDK.
    if (service.access.subscriptionsLost && _subscriptions.isNotEmpty) {
      _changed();
    }
  }

  void _done() {
    busy = false;
    if (_disposed) return;
    if (_queued) {
      _queued = false;
      if (online) {
        unawaited(refresh());
        return;
      }
    }
    notifyListeners();
  }

  Future<void> refresh() => _read(0);

  Future<void> _read(int attempt) async {
    if (_disposed || !online || busy) return;
    _timer?.cancel();
    busy = true;
    final generation = _channelGeneration;
    var reading = false;
    notifyListeners();
    try {
      pending = await service.pending();
      if (_disposed || !online || generation != _channelGeneration) return;
      if (service.access.subscriptionsLost) {
        // The SDK already removed these topics; stale removers would cancel new ones.
        _subscriptions = [];
        _watching = false;
      }
      if (_subscriptions.isEmpty) {
        final subs = await service.watch(
          _changed,
          reconnected: () {
            if (_disposed || !online || syncFailed) return;
            if (kDebugMode && _outage != null) {
              debugPrint(
                '[printing] PB_CONNECT +${_outage!.elapsedMilliseconds}ms',
              );
            }
            if (stale) {
              _reconnecting = true;
              notifyListeners();
            }
            _changed();
          },
        );
        if (_disposed) {
          await service.stop(subs);
          return;
        }
        _subscriptions = subs;
      } else if (!_watching && service.access.connected) {
        // On a normal reconnect the SDK retained the topics. Join its POST.
        await service.access.resumeRequiredTopics();
      }
      if (_disposed || !online || generation != _channelGeneration) return;
      if (!service.access.connected || service.access.subscriptionsLost) {
        _disconnected();
        return;
      }
      _watching = true;
      reading = true;
      final result = await service.request(null, distributing);
      reading = false;
      if (_disposed || !online || generation != _channelGeneration) return;
      _publish(result);
      stale = syncFailed = _reconnecting = connectionLost = false;
      if (kDebugMode && _outage != null) {
        debugPrint(
          '[printing] synchronized +${_outage!.elapsedMilliseconds}ms',
        );
        _outage = null;
      }
      var confirmed = false;
      for (final entry in pending.entries.toList()) {
        // Absence is not a rejection: the original POST might still be running.
        if (result.receipts[entry.key] != entry.value) continue;
        await service.finish(entry.key);
        pending.remove(entry.key);
        confirmed = true;
      }
      if (confirmed &&
          !_disposed &&
          online &&
          generation == _channelGeneration) {
        success('Operación de impresión confirmada.');
      }
      if (generation == _channelGeneration && feedbackBlock == null) {
        feedback = null;
      }
    } catch (error) {
      if (_disposed || !online || generation != _channelGeneration) return;
      _timer?.cancel();
      _queued = _reconnecting = false;
      stale = syncFailed = true;
      final failure = PrintReadFailure.classify(error);
      final task = _task;
      if (failure == PrintReadFailure.forbidden ||
          failure == PrintReadFailure.stale) {
        board = null;
        distributing = false;
      }
      feedbackBlock = null;
      final retry =
          reading &&
          failure == PrintReadFailure.temporary &&
          attempt < _delays.length;
      final next = retry
          ? 'Se reintentará en ${_delays[attempt]} s.'
          : 'Actualiza más tarde.';
      final reason = switch (failure) {
        PrintReadFailure.forbidden => 'Sin acceso a Impresión. Revisa tu participación y permisos en el proyecto.',
        PrintReadFailure.stale => 'Los datos cambiaron o ya no existen. Revisa el proyecto y actualiza.',
        PrintReadFailure.invalid =>
          'No se aceptó la consulta. Revisa el proyecto y actualiza.',
        PrintReadFailure.incompatible => 'Los datos de Impresión son incompatibles. Revisa la versión de la aplicación.',
        PrintReadFailure.temporary =>
          'Servicio temporalmente no disponible. $next',
        PrintReadFailure.unknown => 'Revisa el proyecto y actualiza.',
      };
      feedback = AppFeedback.error(
        failure == PrintReadFailure.forbidden
            ? reason
            : 'No se pudo $task Impresión. $reason',
      );
      if (retry) {
        _timer = Timer(Duration(seconds: _delays[attempt]), () {
          if (generation == _channelGeneration && _channelReady) {
            unawaited(_read(attempt + 1));
          }
        });
      }
    } finally {
      _done();
    }
  }

  bool get _channelReady =>
      _watching &&
      service.access.connected &&
      !service.access.subscriptionsLost;

  bool canAct(PrintBlock b) =>
      online &&
      !stale &&
      _channelReady &&
      !busy &&
      board != null &&
      !b.complete &&
      !pending.containsValue(b.id);

  bool current(PrintBlock block) {
    final row = board?.byId[block.id];
    return row != null &&
        row.version == block.version &&
        row.worker == block.worker &&
        row.laptop == block.laptop &&
        row.category == block.category;
  }

  bool validPrinter(int number) =>
      number > 0 && number <= (board?.printers ?? 0);

  bool validMember(
    String action,
    String member,
    String identity,
    Iterable<PrintBlock> blocks,
  ) {
    if (action != 'personal' && action != 'laptop') return true;
    final person = board?.people[member];
    return person != null &&
        person.identity == identity &&
        board!
            .candidates(
              laptop: action == 'laptop',
              generated: blocks.any((b) => b.inProgress),
            )
            .containsKey(member);
  }

  List<PrintBlock> compatible(Iterable<PrintBlock> rows, String action) => [
    for (final b in rows)
      if (b.category == category &&
          board!.offers(b, action) &&
          (action != 'laptop' || b.laptop.isEmpty) &&
          (action != 'personal' || b.laptop.isNotEmpty) &&
          !pending.containsValue(b.id))
        b,
  ];

  Future<bool> submitBatch(
    List<PrintBlock> rows,
    String action, {
    String member = '',
    String identity = '',
  }) async {
    if (_disposed ||
        !distributing ||
        board?.manages != true ||
        rows.isEmpty ||
        !const {'laptop', 'retirar_laptop', 'personal'}.contains(action) ||
        rows.map((b) => b.id).toSet().length != rows.length ||
        !rows.every((b) => current(b) && canAct(b)) ||
        compatible(rows, action).length != rows.length ||
        !validMember(action, member, identity, rows) ||
        action == 'personal' && rows.where((b) => b.inProgress).length > 1) {
      return false;
    }
    return _send(
      rows,
      action,
      action == 'retirar_laptop' ? '' : member,
      action == 'retirar_laptop' ? '' : identity,
      0,
    );
  }

  Future<void> submit(
    PrintBlock block,
    String action, {
    String member = '',
    String identity = '',
    int printer = 0,
  }) async {
    if (_disposed || distributing || !canAct(block)) return;
    feedbackBlock = block.id;
    if (action == 'impresora' &&
        (!validPrinter(printer) || printer == board!.byId[block.id]?.printer)) {
      feedback = const AppFeedback.error(
        'Selecciona otra impresora dentro del rango vigente.',
      );
      notifyListeners();
      return;
    }
    if (!current(block) ||
        !board!.offers(block, action) ||
        !validMember(action, member, identity, [block])) {
      feedback = AppFeedback.error(
        'El bloque cambió. Revisa ${block.label} antes de decidir de nuevo.',
      );
      notifyListeners();
      return;
    }
    await _send([block], action, member, identity, printer);
  }

  Future<bool> _send(
    List<PrintBlock> rows,
    String action,
    String member,
    String identity,
    int printer,
  ) async {
    final generation = _channelGeneration;
    final batch = distributing;
    final block = rows.first;
    final origin =
        '${board!.project} · ${rows.length == 1 ? block.label : '${rows.length} bloques'}';
    feedbackBlock = block.id;
    busy = true;
    feedback = null;
    notifyListeners();
    final operations = <String, String>{};
    var sent = false;
    Future<void> clear() async {
      for (final op in operations.keys) {
        await service.finish(op);
      }
      operations.clear();
    }

    try {
      final items = <Map<String, String>>[];
      for (final row in rows) {
        final op = await service.begin(row.id);
        operations[op] = row.id;
        items.add({'bloque': row.id, 'version': row.version, 'operacion': op});
      }
      if (_disposed ||
          !online ||
          generation != _channelGeneration ||
          !_channelReady) {
        await clear();
        if (_disposed) {
          lateProblem?.call('$origin: no se envió la acción.');
        } else if (online) {
          feedbackBlock = block.id;
          feedback = const AppFeedback.error(
            'No se envió la acción. Revisa el bloque al recuperar la conexión.',
          );
          if (service.access.connected) _queued = true;
        }
        return false;
      }
      sent = true;
      final result = await service.request({
        if (batch) 'bloques': items else ...items.single,
        'accion': action,
        'miembro': member,
        if (batch || member.isNotEmpty) 'identidad': identity,
        if (!batch) 'impresora': printer,
      }, batch);
      // If this screen lost authority, let its next verified snapshot announce the receipt.
      if (_disposed || !online) return false;
      await clear();
      if (_disposed || !online) return false;
      // The receipt confirms the write, not the freshness of the returned board.
      if (generation == _channelGeneration && _channelReady) {
        _publish(result);
      } else {
        _queued = true;
      }
      success('Operación de impresión confirmada.');
      return generation == _channelGeneration && board == result;
    } catch (error) {
      if (!sent) {
        await clear();
        feedback = const AppFeedback.error(
          'No se pudo guardar la identificación. No se envió la operación.',
        );
      } else if (error is AppError && error.definite) {
        await clear();
        feedback = error is StaleError
            ? AppFeedback.error(
                'No se aplicó la acción. ${error.reasonFor(action)} Revisa ${batch
                    ? "los bloques seleccionados"
                    : board?.role == "LAPTOP"
                    ? "tus trabajos"
                    : block.label} y decide de nuevo.',
              )
            : AppFeedback.failure(error, notApplied: 'No se aplicó la acción.');
        if (error is ForbiddenError) {
          board = null;
          distributing = false;
        }
        if (error is StaleError || error is ForbiddenError) _queued = true;
      } else {
        pending.addAll(operations);
        return false;
      }
      if (_disposed) lateProblem?.call('$origin. ${feedback!.text}');
      return false;
    } finally {
      _done();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    online = false;
    board = null;
    _timer?.cancel();
    service.access.close();
    unawaited(service.stop(_subscriptions));
    super.dispose();
  }
}
