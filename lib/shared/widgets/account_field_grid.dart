import 'package:flutter/material.dart';

/// Account fields in pairs from 540 of content width (scaled with the text),
/// stacked below that.
class AccountFieldGrid extends StatelessWidget {
  const AccountFieldGrid({super.key, required this.children});

  final List<Widget> children;

  static double _scale(BuildContext context) =>
      (MediaQuery.textScalerOf(context).scale(16) / 16).clamp(1.0, 4.0);

  /// Content width of a dialog built around this grid. It grows with the text
  /// scale, like the pairing threshold, so the fields stay paired whenever the
  /// screen has room (1280×720 up to about 1.3) and stack on narrow screens.
  static double dialogWidth(BuildContext context) => 600 * _scale(context);

  /// Dialog constraints matching [dialogWidth] plus the dialog's own padding.
  static BoxConstraints dialogConstraints(BuildContext context) =>
      BoxConstraints(maxWidth: dialogWidth(context) + 80);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final paired = constraints.maxWidth >= 540 * _scale(context);
      return Wrap(
        spacing: 20,
        runSpacing: 20,
        children: [
          for (final field in children)
            SizedBox(
              width: paired
                  ? (constraints.maxWidth - 20) / 2
                  : constraints.maxWidth,
              child: field,
            ),
        ],
      );
    },
  );
}
