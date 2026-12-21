import 'package:flutter/material.dart';

import 'mosaic_loader.dart';

/// Motivo estático de cuadrados planos del login; decorativo, sin animación.
class MosaicMark extends StatelessWidget {
  const MosaicMark({super.key, this.size = 56});
  final double size;

  @override
  Widget build(BuildContext context) {
    const pattern = [0, 1, 0, 2, 0, 0, 0, 1, 0];
    final gap = size * .1;
    Widget square(int index, int row, int column) => Padding(
      padding: EdgeInsets.only(
        right: column == 2 ? 0 : gap,
        bottom: row == 2 ? 0 : gap,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: mosaicColors[pattern[index]],
          borderRadius: BorderRadius.circular(size * .05),
        ),
      ),
    );
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: Column(
          children: [
            for (var row = 0; row < 3; row++)
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var column = 0; column < 3; column++)
                      Expanded(child: square(row * 3 + column, row, column)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
