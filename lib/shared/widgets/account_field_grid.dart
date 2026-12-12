import 'package:flutter/material.dart';

class AccountFieldGrid extends StatelessWidget {
  const AccountFieldGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final paired =
          constraints.maxWidth >=
          540 * MediaQuery.textScalerOf(context).scale(16) / 16;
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
