import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../application/printing_controller.dart';
import '../data/printing_models.dart';
import 'printing_actions.dart';

const _columns = {
  'Departamento': 14,
  'Usuario': 18,
  'Rango': 10,
  'Generado': 21,
  'Impresora': 15,
  'Cierre': 14,
};

Widget _line(List<Widget> cells, [Widget? actions]) => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    for (final (i, flex) in _columns.values.indexed)
      Expanded(
        flex: flex,
        child: Padding(padding: const EdgeInsets.all(8), child: cells[i]),
      ),
    Expanded(
      flex: 18,
      child: Padding(padding: const EdgeInsets.all(6), child: actions),
    ),
  ],
);

class PrintingHeader extends StatelessWidget {
  const PrintingHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: _line([
          for (final title in _columns.keys)
            Text(
              title,
              textAlign: title == 'Rango' ? TextAlign.right : TextAlign.left,
              style: Theme.of(context).textTheme.titleSmall,
            ),
        ]),
      ),
    );
  }
}

class PrintingRow extends StatelessWidget {
  const PrintingRow({
    super.key,
    required this.controller,
    required this.board,
    required this.block,
    required this.wide,
  });
  final PrintingController controller;
  final PrintBoard board;
  final PrintBlock block;
  final bool wide;

  String _date(String value) {
    final date = DateTime.tryParse(value)?.toLocal();
    if (date == null) return 'Sin datos';
    return date.toString().split('.').first;
  }

  @override
  Widget build(BuildContext context) {
    final b = block;
    final theme = Theme.of(context);
    final worker = board.people[b.worker];
    final own = board.staff && b.worker == board.actor;
    final active = controller.activeBlock == b.id;
    final status = b.end.isNotEmpty
        ? 'Finalizado'
        : b.start.isNotEmpty
        ? 'En proceso'
        : 'Sin iniciar';
    Widget mark(bool done, String text, {bool highlight = false}) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          done ? Icons.check_circle_outline : Icons.schedule,
          size: 18,
          color: done ? FeedbackColors.success : theme.colorScheme.onSurface,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            text,
            style: highlight
                ? theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.primary,
                  )
                : null,
          ),
        ),
      ],
    );
    final actions = PrintingActions(controller, board, b);
    Widget cell(List<Widget> content) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: content);
    final cells = [
      cell([
        Text(b.department, style: theme.textTheme.titleMedium),
        Row(
          children: [
            if (active) ...[
              Icon(
                Icons.check_circle,
                size: 16,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 4),
            ],
            Flexible(child: Text('Turno ${b.turn}')),
          ],
        ),
        const SizedBox(height: 4),
        PrintingStageBadge(b),
      ]),
      cell([
        if (worker == null)
          const Text('Sin datos')
        else ...[
          Text('${worker.name} · ${worker.role}'),
          mark(b.end.isNotEmpty, status),
          if (b.start.isNotEmpty)
            Text('Inicio: ${_date(b.start)}', style: theme.textTheme.bodySmall),
          if (b.end.isNotEmpty)
            Text(
              'Fin: ${_date(b.end)} · ${board.name(b.executor)}',
              style: theme.textTheme.bodySmall,
            ),
        ],
      ]),
      Text(
        '${b.first}–${b.last}',
        textAlign: TextAlign.right,
        style: theme.textTheme.titleSmall?.copyWith(
          color: own ? theme.colorScheme.primary : null,
          fontSize: own ? 18 : null,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      cell([
        Text('Laptop: ${board.name(b.laptop)}'),
        mark(
          b.generated.isNotEmpty,
          b.generated.isEmpty
              ? 'Sin generar'
              : 'Generado: ${_date(b.generated)} · ${board.name(b.generator)}',
        ),
      ]),
      cell([
        mark(
          b.printer != 0,
          b.printer == 0 ? 'Sin seleccionar' : 'Impresora: ${b.printer}',
          highlight: own,
        ),
      ]),
      cell([
        mark(
          b.complete,
          b.complete
              ? 'Cierre: ${_date(b.closed)} · ${board.name(b.closer)}'
              : 'Sin cerrar',
        ),
      ]),
    ];
    return Semantics(
      selected: active,
      container: true,
      child: Material(
        color: active
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surface,
        child: InkWell(
          onTap: () => controller.select(b.id),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: active
                      ? theme.colorScheme.primary
                      : Colors.transparent,
                  width: 4,
                ),
                bottom: BorderSide(color: theme.dividerTheme.color!),
              ),
            ),
            child: wide
                ? _line(cells, actions)
                : LayoutBuilder(
                    builder: (context, size) {
                      final width = size.maxWidth;
                      final columns =
                          (width / MediaQuery.textScalerOf(context).scale(220))
                              .floor()
                              .clamp(1, 3);
                      return Wrap(
                        children: [
                          for (final (i, title) in _columns.keys.indexed)
                            SizedBox(
                              width: width / columns,
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: cell([
                                  Text(
                                    title,
                                    style: theme.textTheme.titleSmall,
                                  ),
                                  cells[i],
                                ]),
                              ),
                            ),
                          SizedBox(width: width, child: actions),
                        ],
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

class PrintingStageBadge extends StatelessWidget {
  const PrintingStageBadge(this.block, {super.key});
  final PrintBlock block;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // La distribución no incluye los datos de Generado.
    final pending = !block.inProgress;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        color: block.complete
            ? FeedbackColors.successContainer
            : pending
            ? FeedbackColors.uncertainContainer
            : theme.colorScheme.primaryContainer,
      ),
      child: Text(
        block.state.replaceAll('_', ' '),
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.bold,
          color: block.complete
              ? FeedbackColors.success
              : pending
              ? theme.colorScheme.onSurface
              : theme.colorScheme.primary,
        ),
      ),
    );
  }
}
