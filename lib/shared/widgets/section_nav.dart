import 'package:flutter/material.dart';

class SectionNavItem<T> {
  const SectionNavItem(
    this.value,
    this.title, {
    this.icon,
    this.key,
    this.unsaved = false,
    this.enabled = true,
  });

  final T value;
  final String title;

  /// Solo se muestra en un [SectionNav] vertical.
  final IconData? icon;
  final Key? key;
  final bool unsaved;
  final bool enabled;
}

class SectionNav<T> extends StatelessWidget {
  const SectionNav({
    super.key,
    required this.direction,
    required this.selected,
    required this.onSelect,
    required this.items,
  });

  final Axis direction;
  final T selected;
  final ValueChanged<T> onSelect;
  final List<SectionNavItem<T>> items;

  @override
  Widget build(BuildContext context) {
    final vertical = direction == Axis.vertical;
    final buttons = Flex(
      direction: direction,
      mainAxisSize: vertical ? MainAxisSize.min : MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        for (final item in items)
          if (vertical)
            _item(context, item)
          else
            Expanded(child: _item(context, item)),
      ],
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        // Lado a lado, todos los botones son tan altos como el que salta de
        // línea.
        child: vertical ? buttons : IntrinsicHeight(child: buttons),
      ),
    );
  }

  Widget _item(BuildContext context, SectionNavItem<T> item) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final vertical = direction == Axis.vertical;
    final current = item.value == selected;
    final color = !item.enabled
        ? theme.disabledColor
        : current
        ? colors.onPrimaryContainer
        : colors.onSurface;
    final radius = BorderRadius.circular(8);
    final label = Text(
      item.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: vertical ? TextAlign.start : TextAlign.center,
      style: theme.textTheme.bodyLarge?.copyWith(
        color: color,
        fontWeight: current ? FontWeight.w600 : null,
      ),
    );
    return Semantics(
      button: true,
      enabled: item.enabled,
      selected: current,
      child: Material(
        color: current ? colors.primaryContainer : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          key: item.key,
          borderRadius: radius,
          onTap: item.enabled ? () => onSelect(item.value) : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (vertical) ...[
                    Icon(item.icon, size: 20, color: color),
                    const SizedBox(width: 12),
                    Expanded(child: label),
                  ] else
                    Flexible(child: label),
                  if (item.unsaved) ...[
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'Cambios sin guardar',
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
