import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../application/printing_controller.dart';
import '../data/printing_models.dart';
import 'printing_paper.dart';

const stages = {
  'NUEVO': 'Nuevo',
  'EN_ESPERA': 'En espera',
  'ASIGNADO': 'Asignado',
  'EN_PROCESO': 'En proceso',
  'COMPLETADO': 'Completado',
};

class StageSquare extends StatelessWidget {
  const StageSquare(this.stage, this.side, {super.key});
  final String stage;
  final double side;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final color = switch (stage) {
      'NUEVO' => colors.primary,
      'EN_ESPERA' || 'EN_PROCESO' => colors.secondary,
      _ => Colors.white,
    };
    final symbol = switch (stage) {
      'EN_ESPERA' => Icons.remove,
      'EN_PROCESO' => Icons.play_arrow,
      'ASIGNADO' => Icons.circle,
      'NUEVO' || 'COMPLETADO' => null,
      _ => Icons.question_mark,
    };
    return AnimatedContainer(
      key: ValueKey((side, reduced)),
      width: side,
      height: side,
      duration: reduced ? Duration.zero : const Duration(milliseconds: 600),
      curve: Curves.easeInOut,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: stage == 'NUEVO' ? const Color(0xffc2dcff) : color,
          width: side > 20 ? 2 : 1,
        ),
      ),
      alignment: Alignment.center,
      child: symbol == null
          ? null
          : Icon(
              symbol,
              size: side * (stage == 'ASIGNADO' ? .4 : .85),
              color: colors.primary,
            ),
    );
  }
}

class MaterialSelectors extends StatelessWidget {
  const MaterialSelectors(this.c, {super.key});
  final PrintingController c;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final columns = size.maxWidth >= 730 * scale
          ? 4
          : size.maxWidth >= 380 * scale
          ? 2
          : 1;
      final width = (size.maxWidth - 12 * (columns - 1)) / columns;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final key in categories.keys)
                SizedBox(width: width, child: _MaterialCard(c, key, width)),
            ],
          ),
          const SizedBox(height: 6),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Wrap(
                spacing: 18,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${categories[c.category]}:',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  PaperSample(paperFor(c.category, c.board!.copyColor)),
                  for (final s in stages.entries)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: StageSquare(s.key, 18),
                        ),
                        const SizedBox(width: 6),
                        Text(s.value),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _MaterialCard extends StatelessWidget {
  const _MaterialCard(this.c, this.category, this.width);
  final PrintingController c;
  final String category;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blue = theme.colorScheme.primary;
    final selected = c.category == category;
    final board = c.board!;
    final paper = paperFor(category, board.copyColor);
    final blocks = board.materials[category]!;
    final progress = board.role == 'LAPTOP' ? board.progress[category] : null;
    final done = progress?.done ?? blocks.where((b) => b.complete).length;
    final total = progress?.total ?? blocks.length;
    final percent = total == 0 ? 0 : done * 100 ~/ total;
    final compact = width < 280;
    final small = width < 220;
    final double art = small ? 32 : 44;
    final double side = small ? 12 : 14;
    final gap = side * 2 / 9;
    final cols = math.min(
      ((width - 24 + gap) / (side + gap)).floor(),
      (blocks.length / 2).ceil(),
    );
    final scroll = blocks.length > cols * 2;
    Widget grid() => Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        for (final b in blocks)
          StageSquare(b.state, side, key: ValueKey(('mini', b.id))),
      ],
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: selected
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: blue, width: 3),
              )
            : null,
        child: InkWell(
          onTap: () => c.filter(category: category),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        CustomPaint(
                          size: Size(art, art * 7 / 8),
                          painter: PaperArt(category, paper.color),
                        ),
                        SizedBox(width: small ? 4 : 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                categories[category]!,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontSize: small
                                      ? 15
                                      : compact
                                      ? 17
                                      : 19,
                                ),
                              ),
                              PaperSample(paper),
                            ],
                          ),
                        ),
                        Icon(
                          selected ? Icons.check_circle : Icons.circle_outlined,
                          color: selected ? blue : Colors.blueGrey,
                          size: small ? 18 : 24,
                        ),
                      ],
                    ),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      children: [
                        Text(
                          '$percent %',
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: blue,
                            fontSize: small
                                ? 18
                                : compact
                                ? 21
                                : 24,
                          ),
                        ),
                        Text(
                          '$done de $total completados',
                          style: small ? theme.textTheme.bodySmall : null,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (!c.supervising)
                ExcludeSemantics(
                  excluding: !scroll,
                  child: ColoredBox(
                    color: blue,
                    child: SizedBox(
                      height: side * 2 + gap + 12,
                      child: Center(
                        child: SizedBox(
                          width:
                              math.max(0, cols * (side + gap) - gap + .01) +
                              (scroll ? 16 : 0),
                          height: side * 2 + gap + .01,
                          child: scroll ? _ScrollableGrid(grid()) : grid(),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScrollableGrid extends StatefulWidget {
  const _ScrollableGrid(this.grid);
  final Widget grid;
  @override
  State<_ScrollableGrid> createState() => _ScrollableGridState();
}

class _ScrollableGridState extends State<_ScrollableGrid> {
  final controller = ScrollController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawScrollbar(
    controller: controller,
    thumbVisibility: true,
    thumbColor: Colors.white,
    thickness: 4,
    child: ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: SingleChildScrollView(
        controller: controller,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Focus(child: widget.grid),
      ),
    ),
  );
}
