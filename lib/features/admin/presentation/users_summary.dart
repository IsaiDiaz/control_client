import 'package:flutter/material.dart';

import '../application/users_controller.dart';

class UsersSummary extends StatefulWidget {
  const UsersSummary({super.key, required this.state});
  final UsersState state;

  @override
  State<UsersSummary> createState() => _UsersSummaryState();
}

class _UsersSummaryState extends State<UsersSummary> {
  bool? _expanded;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final theme = Theme.of(context);
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final fade = reduced ? Duration.zero : const Duration(milliseconds: 200);
    final counts = state.roleCounts;

    Widget count(int value) => AnimatedSwitcher(
      duration: fade,
      child: Text(
        '$value',
        key: ValueKey(value),
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
    );

    Widget details(bool expanded, Widget roles) {
      const empty = SizedBox(width: double.infinity);
      if (reduced) return expanded ? roles : empty;
      return AnimatedCrossFade(
        duration: const Duration(milliseconds: 300),
        firstCurve: const Interval(0, 2 / 3),
        secondCurve: const Interval(1 / 3, 1),
        sizeCurve: Curves.easeInOut,
        crossFadeState: expanded
            ? CrossFadeState.showSecond
            : CrossFadeState.showFirst,
        firstChild: empty,
        secondChild: roles,
      );
    }

    return Card(
      key: const Key('users-summary'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final expanded = _expanded ?? constraints.maxWidth >= 1024;
            return Row(
              children: [
                DefaultTextStyle(
                  style: theme.textTheme.titleMedium!.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                  child: Row(
                    spacing: 8,
                    children: [
                      const Text('Total'),
                      count(state.projectUsers.length),
                    ],
                  ),
                ),
                Expanded(
                  child: details(
                    expanded,
                    Wrap(
                      runSpacing: 8,
                      children: [
                        for (final role in state.orderedRoles)
                          Container(
                            key: ValueKey('summary-role-${role.id}'),
                            margin: const EdgeInsets.only(left: 16),
                            padding: const EdgeInsets.only(left: 16),
                            decoration: BoxDecoration(
                              border: Border(
                                left: BorderSide(
                                  color: theme.colorScheme.outlineVariant,
                                ),
                              ),
                            ),
                            child: Wrap(
                              spacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  role
                                      .getStringValue('nombre_rol')
                                      .toUpperCase(),
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                count(counts[role.id]!),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Semantics(
                  expanded: expanded,
                  child: IconButton(
                    tooltip: expanded ? 'Ocultar roles' : 'Mostrar roles',
                    onPressed: () => setState(() => _expanded = !expanded),
                    icon: Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
