const categories = {
  'SOBRES': 'Sobres',
  'ORIGINAL': 'Original',
  'COPIA': 'Copia',
  'PREGUNTAS': 'Preguntas',
};

class PrintPerson {
  PrintPerson.fromJson(Map<String, dynamic> data)
    : name = data['nombre'] as String,
      role = data['rol'] as String,
      identity = data['identidad'] as String? ?? '',
      occupied = data['ocupado'] as bool? ?? false,
      eligible = data['elegible'] as bool;
  final String name, role, identity;
  final bool eligible, occupied;
}

class PrintBlock {
  PrintBlock.fromJson(Map<String, dynamic> data)
    : id = data['id'] as String,
      version = data['version'] as String,
      category = data['categoria'] as String,
      department = data['departamento'] as String,
      turn = data['turno'] as int,
      first = data['primera'] as int,
      last = data['ultima'] as int,
      state = data['estado'] as String,
      worker = data['personal'] as String,
      laptop = data['laptop'] as String,
      printer = data['impresora'] as int,
      suggestion = data['sugerencia'] as int,
      generated = data['generado'] as String,
      generator = data['generado_por'] as String,
      start = data['inicio'] as String,
      end = data['fin'] as String,
      executor = data['fin_por'] as String,
      closed = data['cierre'] as String,
      closer = data['cerrado_por'] as String,
      history = [
        for (final e in data['historial_carga'] as List? ?? const [])
          (
            action: e['accion'] as String,
            date: e['fecha'] as String,
            author: e['autor'] as String,
            laptop: e['laptop'] as String,
          ),
      ];
  final List<({String action, String date, String author, String laptop})>
  history;
  final String id, version, category, department, state, worker, laptop;
  final String generated, generator, start, end, executor, closed, closer;
  final int turn, first, last, printer, suggestion;
  bool get complete => state == 'COMPLETADO';
  // Carga omite los tiempos y la impresora, pero conserva el estado.
  bool get inProgress => state == 'EN_PROCESO';
  String get label =>
      '${categories[category]} · $department · Turno $turn · $first–$last';
}

class PrintBoard {
  PrintBoard.fromJson(Map<String, dynamic> data, {bool distribution = false})
    : project = data['proyecto'] as String,
      copyColor = data['color_copia'] as String?,
      actor = data['miembro'] as String,
      role = data['rol'] as String,
      printers = data['impresoras'] as int,
      people = (data['personas'] as Map<String, dynamic>).map(
        (id, p) => MapEntry(id, PrintPerson.fromJson(p)),
      ),
      receipts = Map<String, String>.from(data['operaciones']),
      progress = {
        for (final e in (data['avance'] as Map? ?? const {}).entries)
          e.key as String: (
            total: e.value['total'] as int,
            done: e.value['completados'] as int,
          ),
      },
      blocks = [
        for (final row in data['bloques'] as List)
          if (data['rol'] != 'LAPTOP' ||
              distribution ||
              (row['laptop'] == data['miembro'] && row['laptop'] != ''))
            PrintBlock.fromJson(row),
      ];
  final Map<String, ({int total, int done})> progress;
  final String project, actor, role;
  final String? copyColor;
  final int printers;
  final Map<String, PrintPerson> people;
  final Map<String, String> receipts;
  final List<PrintBlock> blocks;
  late final byId = {for (final b in blocks) b.id: b};
  bool get manages => role == 'ADMINISTRADOR' || role == 'LAPTOP';
  bool get canSupervise => role == 'ADMINISTRADOR';
  bool get staff => role == 'IMPRESOR' || role == 'SUPERVISOR';
  bool blocked(PrintBlock b) =>
      b.generated.isEmpty && people[b.worker]?.occupied == true;
  late final materials = {
    for (final category in categories.keys)
      category: blocks.where((b) => b.category == category).toList()
        ..sort((a, b) {
          final byTurn = a.turn.compareTo(b.turn);
          if (byTurn != 0) return byTurn;
          final byRange = a.first.compareTo(b.first);
          return byRange != 0 ? byRange : a.id.compareTo(b.id);
        }),
  };

  Map<int, List<PrintBlock>> turns(String category) {
    final groups = <int, List<PrintBlock>>{};
    for (final b in materials[category]!) {
      (groups[b.turn] ??= []).add(b);
    }
    return groups;
  }

  bool offers(PrintBlock b, String action) {
    if (b.complete) return false;
    return switch (action) {
      'personal' => manages && b.worker.isEmpty,
      'laptop' => manages,
      'retirar_laptop' => manages && b.laptop.isNotEmpty,
      'generado' =>
        manages && b.laptop.isNotEmpty && b.generated.isEmpty && !blocked(b),
      'impresora' => manages && b.generated.isNotEmpty,
      'fin' =>
        (manages || staff && actor == b.worker && b.worker.isNotEmpty) &&
            b.start.isNotEmpty &&
            b.end.isEmpty,
      'cerrar' =>
        manages ||
            (role == 'IMPRESOR' &&
                actor == b.worker &&
                b.worker.isNotEmpty &&
                people[b.laptop]?.role == 'LAPTOP' &&
                b.generated.isNotEmpty &&
                b.printer > 0 &&
                b.printer <= printers &&
                b.start.isNotEmpty &&
                b.end.isNotEmpty),
      _ => false,
    };
  }

  String name(String id) => people[id]?.name ?? 'No disponible';
  Map<String, String> candidates({
    required bool laptop,
    bool generated = false,
  }) => {
    for (final entry in people.entries)
      if (entry.value.eligible &&
          entry.value.identity.isNotEmpty &&
          (laptop || !generated || !entry.value.occupied) &&
          (laptop
              ? entry.value.role == 'LAPTOP'
              : const {'IMPRESOR', 'SUPERVISOR'}.contains(entry.value.role)))
        entry.key:
            '${entry.value.name} · ${entry.value.role}${!laptop && entry.value.occupied ? " · Ocupado" : ""}',
  };
}
