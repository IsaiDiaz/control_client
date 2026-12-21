import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/feedback_band.dart';
import '../application/printing_controller.dart';
import '../data/printing_models.dart';
import 'printing_actions.dart';
import 'printing_motion.dart';
import 'printing_row.dart';

class LoadAssignmentPage extends StatefulWidget {
  const LoadAssignmentPage({super.key, required this.controller});
  final PrintingController controller;

  @override
  State<LoadAssignmentPage> createState() => _LoadAssignmentPageState();
}

class _LoadAssignmentPageState extends State<LoadAssignmentPage> {
  PrintingController get c => widget.controller;
  final selected = <String, PrintBlock>{};

  Future<void> _confirm(String action, List<PrintBlock> selection) async {
    final board = c.board!;
    final removing = action == 'retirar_laptop';
    final staff = action == 'personal';
    final rows = c.compatible(selection, action);
    final choices = board.candidates(
      laptop: !staff,
      generated: rows.any((b) => b.inProgress),
    );
    String? member = !staff && !removing && choices.containsKey(board.actor)
        ? board.actor
        : null;
    final accepted = await showPrintingDialog<bool>(
      context: context,
      builder: (dialog) => ListenableBuilder(
        listenable: c,
        builder: (context, _) => StatefulBuilder(
          builder: (context, update) {
            final changed =
                !selection.every(c.current) ||
                member != null &&
                    !c.validMember(
                      action,
                      member!,
                      board.people[member]!.identity,
                      rows,
                    );
            return AlertDialog(
              scrollable: true,
              title: Text(
                removing
                    ? 'Retirar laptop'
                    : staff
                    ? 'Asignar personal'
                    : 'Asignar laptop',
              ),
              content: SizedBox(
                width: 520,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(
                          board.project,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        for (final b in rows)
                          Text(
                            '${b.label}${removing ? " · ${board.name(b.laptop)}" : ""}',
                          ),
                      ],
                    ),
                    if (changed)
                      const FeedbackBand(
                        AppFeedback.error(
                          'Cambió un bloque o destinatario. Cancela y revisa la selección.',
                        ),
                        padding: 8,
                      ),
                    if (staff)
                      const Text(
                        'El reparto ya está confirmado. Cancelar conserva las laptops asignadas.',
                      ),
                    if (rows.length != selection.length)
                      Text(
                        'Se omiten ${selection.length - rows.length} bloques completados, incompatibles o por verificar.',
                      ),
                    if (rows.isEmpty) const Text('No hay bloques compatibles.'),
                    if (removing && rows.any((b) => b.inProgress))
                      const Text(
                        'Se revertirán Generado y la impresora. La etapa actual terminará.',
                      ),
                    if (!removing && rows.isNotEmpty)
                      if (choices.isEmpty)
                        Text(
                          staff
                              ? 'No hay personal disponible.'
                              : 'No hay laptops disponibles.',
                        )
                      else
                        DropdownButtonFormField<String>(
                          initialValue: member,
                          isExpanded: true,
                          itemHeight: null,
                          decoration: InputDecoration(
                            labelText: staff ? 'Personal' : 'Laptop',
                          ),
                          items: [
                            for (final e in choices.entries)
                              DropdownMenuItem(
                                value: e.key,
                                child: Text(e.value),
                              ),
                          ],
                          onChanged: (v) => update(() => member = v),
                        ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  style: ActionStyles.cancel,
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  style: removing
                      ? ActionStyles.destructiveFilled
                      : printingButtonStyle(context),
                  onPressed:
                      changed ||
                          rows.isEmpty ||
                          !rows.every(c.canAct) ||
                          !removing && member == null
                      ? null
                      : () => Navigator.pop(dialog, true),
                  child: const Text('Confirmar'),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (!mounted || accepted != true) return;
    final confirmed = await c.submitBatch(
      rows,
      action,
      member: member ?? '',
      identity: board.people[member]?.identity ?? '',
    );
    if (!mounted) return;
    setState(selected.clear);
    if (!confirmed || removing || staff || c.board == null) return;
    final ids = rows.map((b) => b.id).toSet();
    final assigned = c.board!.blocks.where(
      (b) => ids.contains(b.id) && b.laptop == member,
    );
    final eligible = c.compatible(assigned, 'personal');
    if (eligible.isNotEmpty) await _confirm('personal', eligible);
  }

  void _history(PrintBlock block) {
    final project = c.board!.project;
    showPrintingDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Historial de carga'),
        scrollable: true,
        content: SizedBox(
          width: 520,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Text(
                '$project · ${block.label}',
                style: Theme.of(dialog).textTheme.titleSmall,
              ),
              if (block.history.isEmpty) const Text('Sin asignaciones.'),
              for (final entry in block.history)
                Text(
                  '${entry.action == "laptop" ? "Asignación" : "Retirada"} · ${entry.laptop}\n${entry.date} · ${entry.author}',
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            style: ActionStyles.cancel,
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = c.visible;
    final board = c.board!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final stale = !selected.values.every(c.current);
    final enabled = !stale && !c.busy && selected.isNotEmpty;
    return LayoutBuilder(
      builder: (context, size) => Column(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: size.maxHeight * .45),
            child: SingleChildScrollView(
              primary: false,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 16,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Seleccionados: ${selected.length}',
                      style: theme.textTheme.titleSmall,
                    ),
                    FilledButton(
                      style: printingButtonStyle(context),
                      onPressed: enabled
                          ? () => _confirm('laptop', selected.values.toList())
                          : null,
                      child: const Text('Asignar laptop'),
                    ),
                    OutlinedButton(
                      style: ActionStyles.destructiveOutlined,
                      onPressed: enabled
                          ? () => _confirm(
                              'retirar_laptop',
                              selected.values.toList(),
                            )
                          : null,
                      child: const Text('Retirar laptop'),
                    ),
                    if (stale)
                      TextButton(
                        onPressed: () => setState(selected.clear),
                        child: const Text(
                          'Cambió la selección. Limpiar y revisar',
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: rows.isEmpty
                ? const Center(child: Text('Sin tareas visibles.'))
                : ListView.separated(
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final b = rows[i];
                      final checked = selected.containsKey(b.id);
                      return Material(
                        key: ValueKey(b.id),
                        color: checked
                            ? colors.primaryContainer
                            : colors.surface,
                        shape: Border(
                          left: BorderSide(
                            width: 4,
                            color: checked
                                ? colors.primary
                                : Colors.transparent,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: CheckboxListTile(
                                value: checked,
                                selected: checked,
                                activeColor: colors.primary,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                onChanged: c.busy
                                    ? null
                                    : (value) => setState(() {
                                        if (value == true) {
                                          selected[b.id] = b;
                                        } else {
                                          selected.remove(b.id);
                                        }
                                      }),
                                title: _LoadDetails(board, b),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Historial de carga',
                              icon: const Icon(Icons.history),
                              onPressed: () => _history(b),
                            ),
                            const SizedBox(width: 12),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _LoadDetails extends StatelessWidget {
  const _LoadDetails(this.board, this.block);
  final PrintBoard board;
  final PrintBlock block;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      block.label,
      style: Theme.of(context).textTheme.titleMedium,
    );
    final laptop = Text(
      block.laptop.isEmpty ? 'Sin laptop' : board.name(block.laptop),
    );
    final worker = Text(
      block.worker.isEmpty ? 'Sin personal' : board.name(block.worker),
    );
    final badge = PrintingStageBadge(block);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth <
            MediaQuery.textScalerOf(context).scale(760)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              label,
              Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [laptop, worker, badge],
              ),
            ],
          );
        }
        return Row(
          spacing: 16,
          children: [
            Expanded(flex: 4, child: label),
            Expanded(flex: 2, child: laptop),
            Expanded(flex: 2, child: worker),
            Expanded(
              flex: 2,
              child: Align(alignment: Alignment.centerLeft, child: badge),
            ),
          ],
        );
      },
    );
  }
}
