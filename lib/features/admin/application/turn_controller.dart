import '../../../core/feedback.dart';
import '../data/turn_service.dart';

class TurnDraft {
  TurnDraft(
    this.order,
    this.start,
    this.end, {
    this.id = '',
    this.locked = false,
  });
  final String id;
  final bool locked;
  final int order;
  String start, end;
  TurnDraft? _follows;
  Turn? get value {
    final a = int.tryParse(start, radix: 10);
    final b = int.tryParse(end, radix: 10);
    const maxSafe = (1 << 53) - 1; // Same exact integer range as BASE.
    if (a == null || b == null || a > b || a < -maxSafe || b > maxSafe) {
      return null;
    }
    return (id: id, order: order, start: a, end: b, locked: locked);
  }
}

class TurnController {
  TurnController(this.service);
  final TurnService service;
  TurnSnapshot? saved;
  final rows = <TurnDraft>[];
  bool busy = false, dirty = false;
  AppFeedback? notice;
  AppFeedback? blockError;
  bool generating = false;
  int revision = 0;

  void cancel() {
    rows.clear();
    for (final r in saved!.turns) {
      rows.add(
        TurnDraft(
          r.order,
          '${r.start}',
          '${r.end}',
          id: r.id,
          locked: r.locked,
        ),
      );
    }
    dirty = false;
    notice = null;
    revision++;
  }

  void changed() {
    blockError = null;
    dirty = true;
    notice = null;
  }

  void add(int order) {
    final seats = saved!.seats;
    final previous = rows.lastOrNull;
    final next = TurnDraft(order, '', '');
    if (previous == null) {
      next.start = '${seats.first}';
      next.end = '${seats.last}';
    } else if (order > previous.order) {
      final cut = int.tryParse(previous.end, radix: 10);
      if (!previous.locked && cut == seats.last) previous.end = '';
      if (previous.end.isEmpty || cut == null || cut < seats.last) {
        next.end = '${seats.last}';
      }
      next._follows = previous;
    }
    rows.add(next);
    rows.sort((a, b) => a.order.compareTo(b.order));
    _syncStarts();
    changed();
  }

  void edit(TurnDraft row, {required bool start, required String value}) {
    if (row.locked) return;
    if (start) {
      row._follows = null;
      row.start = value;
    } else {
      row.end = value;
    }
    _syncStarts();
    changed();
  }

  void remove(TurnDraft row) {
    if (row.locked) return;
    rows.remove(row);
    _syncStarts();
    changed();
  }

  void _syncStarts() {
    final seats = saved!.seats;
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final previous = row._follows;
      if (previous == null || row.locked) continue;
      // Inserting or removing a neighbour must not rebind an existing range.
      if (i == 0 || rows[i - 1] != previous) {
        row._follows = null;
        continue;
      }
      // Cuts can be entered out of order, before this range has its start.
      final cut = previous.start.isEmpty
          ? int.tryParse(previous.end, radix: 10)
          : previous.value?.end;
      row.start = cut == null || cut >= seats.last
          ? ''
          : '${(cut + 1).clamp(seats.first, seats.last)}';
    }
  }

  String? get validation {
    int? last;
    for (final row in rows) {
      final v = row.value;
      if (v == null) return 'Turno ${row.order}: revisa inicio y fin.';
      if (last != null && v.start <= last) {
        return 'Turno ${row.order}: fuera de orden o solapado.';
      }
      last = v.end;
    }
    return null;
  }

  ({Map<int, int> counts, List<int> missing}) get coverage {
    final missing = <int>[];
    final counts = <int, int>{};
    final ranges = rows.map((r) => r.value).whereType<Turn>().toList();
    for (final n in saved!.seats) {
      var covered = false;
      for (final r in ranges) {
        if (n >= r.start && n <= r.end) {
          counts[r.order] = (counts[r.order] ?? 0) + 1;
          covered = true;
        }
      }
      if (!covered) missing.add(n);
    }
    return (counts: counts, missing: missing);
  }

  Future<void> load({bool propose = false, bool conflict = false}) async {
    busy = true;
    notice = null;
    try {
      final current = await service.request();
      saved = current;
      cancel();
      if (conflict) {
        notice = const AppFeedback.error(
          'La BASE o los turnos cambiaron. Revisa los datos actualizados.',
        );
      }
      if (propose && rows.isEmpty && current.seats.isNotEmpty) {
        rows.add(
          TurnDraft(1, '${current.seats.first}', '${current.seats.last}'),
        );
        changed();
      }
    } catch (_) {
      saved = null;
      rows.clear();
      dirty = false;
      notice = const AppFeedback.error('No se pudieron consultar los turnos.');
    } finally {
      busy = false;
    }
  }

  Future<bool> save() async {
    if (busy || !dirty || validation != null) return false;
    busy = true;
    try {
      saved = await service.request(
        version: saved!.version,
        turns: [for (final row in rows) row.value!],
      );
      cancel();
      return true;
    } catch (error) {
      if (error is StaleError) {
        await load(conflict: true);
      } else {
        notice = AppFeedback.failure(
          error,
          notApplied: 'No se guardaron los turnos.',
          uncertain:
              'No se pudo confirmar el guardado. Comprueba los turnos antes '
              'de repetir.',
        );
      }
      return false;
    } finally {
      busy = false;
    }
  }

  Future<bool> generate(Future<bool> Function(BlockPreview) confirm) async {
    if (dirty || busy) return false;
    generating = busy = true;
    blockError = null;
    var submitted = false;
    try {
      final preview = await service.blocks();
      if (preview.total == 0) {
        blockError = const AppFeedback.error(
          'No hay bloques nuevos para generar.',
        );
        await load();
        return false;
      }
      if (!await confirm(preview)) return false;
      submitted = true;
      await service.blocks(version: preview.version);
      await load();
      if (saved == null) {
        blockError = const AppFeedback.uncertain(
          'Vuelve a abrir Turnos para comprobar los bloqueos.',
        );
      }
      return true;
    } catch (error) {
      final definite = error is AppError && error.definite;
      // A definite rejection may come from changed data: show the current turns.
      if (definite) await load();
      blockError = definite || submitted
          ? AppFeedback.failure(
              error,
              notApplied: 'No se generaron los bloques.',
              uncertain:
                  'Resultado por verificar. Comprueba los turnos antes de '
                  'repetir.',
            )
          : const AppFeedback.error(
              'No se pudo consultar la generación. Revisa la conexión.',
            );
      return false;
    } finally {
      generating = busy = false;
    }
  }
}
