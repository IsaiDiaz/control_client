import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../application/printing_controller.dart';
import '../data/printing_models.dart';
import 'printing_mosaics.dart';
import 'printing_motion.dart';

class PrintingSupervision extends StatelessWidget {
  const PrintingSupervision(this.c, {super.key});
  final PrintingController c;

  @override
  Widget build(BuildContext context) {
    final blocks = c.board!.materials[c.category]!;
    if (blocks.isEmpty) {
      return const Center(child: Text('Sin tareas visibles.'));
    }
    final groups = c.board!.turns(c.category);
    final selected =
        blocks.where((b) => b.id == c.activeBlock).firstOrNull ?? blocks.first;
    final hidden = c.hiddenBy(selected);
    final theme = Theme.of(context);
    Widget fact(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        Text(value, style: theme.textTheme.titleMedium),
      ],
    );
    final facts = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 16,
            runSpacing: 16,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              fact('Rango de butacas', '${selected.first}–${selected.last}'),
              fact('Departamento', selected.department),
              fact('Turno', '${selected.turn}'),
              fact('Etapa', stages[selected.state] ?? selected.state),
              FilledButton.icon(
                onPressed: hidden.isEmpty
                    ? () => c.showSupervision(false, locate: selected.id)
                    : null,
                label: const Text('Localizar en planilla'),
                icon: const Icon(Icons.arrow_forward),
                iconAlignment: IconAlignment.end,
              ),
            ],
          ),
          if (hidden.isNotEmpty)
            Semantics(
              liveRegion: true,
              child: Text(
                'No se ve en la planilla por: ${hidden.join(' y ')}.',
              ),
            ),
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, size) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final columns = (size.maxWidth / (290 * scale)).floor().clamp(
          1,
          groups.length,
        );
        final turns = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final group in groups.entries)
                SizedBox(
                  key: ValueKey(group.key),
                  width: (size.maxWidth - 24 - 12 * (columns - 1)) / columns,
                  child: _Turn(group.value, selected.id, c.select),
                ),
            ],
          ),
        );
        return Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: turns,
              ),
            ),
            const Divider(height: 1),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: size.maxHeight * .48),
              child: SingleChildScrollView(
                primary: false,
                child: reducedMotion(context)
                    ? facts
                    : AnimatedSize(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeInOut,
                        alignment: Alignment.bottomCenter,
                        child: facts,
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Turn extends StatelessWidget {
  const _Turn(this.blocks, this.selected, this.select);
  final List<PrintBlock> blocks;
  final String selected;
  final ValueChanged<String> select;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final done = blocks.where((b) => b.complete).length;
    return Material(
      color: theme.colorScheme.primary,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: EdgeInsets.all(
          MediaQuery.sizeOf(context).height < 700 ? 8 : 12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  'Turno ${blocks.first.turn}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: Colors.white,
                  ),
                ),
                Text(
                  '$done de ${blocks.length} completados',
                  style: const TextStyle(color: Colors.white),
                ),
              ],
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final columns = math.max(1, (width / 48).floor());
                final rows = (blocks.length / columns).ceil();
                final side = math.min(
                  76.0,
                  width / (blocks.length / rows).ceil(),
                );
                return Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    for (final b in blocks)
                      Semantics(
                        key: ValueKey(b.id),
                        selected: b.id == selected,
                        button: true,
                        child: Tooltip(
                          message: '${b.label} · ${stages[b.state] ?? b.state}',
                          child: InkWell(
                            onTap: () => select(b.id),
                            focusColor: Colors.white54,
                            hoverColor: Colors.white24,
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              width: side,
                              height: side,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                border: b.id == selected
                                    ? Border.all(color: Colors.white, width: 2)
                                    : null,
                              ),
                              child: StageSquare(b.state, side * .78),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
