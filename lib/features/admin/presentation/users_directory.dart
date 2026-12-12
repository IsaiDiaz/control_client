import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../../shared/widgets/mosaic_loader.dart';
import '../application/users_controller.dart';

/// Estado legible, con verde contrastado para positivos y neutro si falta el dato.
Widget membershipStateBadge(
  BuildContext context,
  String label,
  bool attention,
) => label != '—'
    ? Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: attention ? const Color(0xFFF8DBDE) : const Color(0xFFD8F0DF),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: attention
                ? const Color(0xFF8C1F29)
                : const Color(0xFF16522F),
            fontWeight: FontWeight.bold,
          ),
        ),
      )
    : Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(label),
      );

/// Tabla de usuarios por grupo; la selección abre el panel de la cuenta.
class UsersDirectory extends StatefulWidget {
  const UsersDirectory({
    super.key,
    required this.state,
    this.showLoader = true,
    required this.onGroup,
    required this.onSort,
    required this.onSelect,
    required this.onOpen,
  });
  final UsersState state;
  final bool showLoader;
  final ValueChanged<int> onGroup;
  final void Function(UsersColumn, bool) onSort;
  final ValueChanged<RecordModel> onSelect;
  final ValueChanged<RecordModel> onOpen;

  @override
  State<UsersDirectory> createState() => _UsersDirectoryState();
}

class _UsersDirectoryState extends State<UsersDirectory> {
  final _horizontal = ScrollController();
  final _vertical = ScrollController();

  @override
  void dispose() {
    _horizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (state.busy && widget.showLoader)
              const Center(child: MosaicLoader()),
            Expanded(
              child: state.filteredUsers.isEmpty
                  ? Center(
                      child: Text(
                        state.loading
                            ? 'Cargando usuarios…'
                            : state.error != null
                            ? 'No se pudo cargar la lista.'
                            : 'Sin resultados.',
                      ),
                    )
                  : _table(context),
            ),
            const Divider(),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 16,
              children: [
                Text(
                  state.groupCount == 0
                      ? 'Sin grupos'
                      : 'Grupo ${state.group + 1} de ${state.groupCount}',
                ),
                TextButton(
                  onPressed: state.busy || state.group <= 0
                      ? null
                      : () => widget.onGroup(state.group - 1),
                  child: const Text('Anterior'),
                ),
                TextButton(
                  onPressed: state.busy || state.group + 1 >= state.groupCount
                      ? null
                      : () => widget.onGroup(state.group + 1),
                  child: const Text('Siguiente'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _attentionCell(
    BuildContext context,
    String text, {
    IconData? icon,
    String? semanticLabel,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.secondary.withValues(alpha: .3),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 18, semanticLabel: semanticLabel ?? text),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    ),
  );

  Widget _stateCell(BuildContext context, String label, bool attention) =>
      membershipStateBadge(context, label, attention);

  @override
  void didUpdateWidget(UsersDirectory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_vertical.hasClients &&
        (widget.state.order != oldWidget.state.order ||
            widget.state.group != oldWidget.state.group)) {
      _vertical.jumpTo(0);
    }
  }

  Widget _table(BuildContext context) {
    final state = widget.state;
    final duplicates = state.duplicateDocuments;
    void sort(int index, bool ascending) {
      if (!state.busy) widget.onSort(UsersColumn.values[index - 1], ascending);
    }

    final scale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
      1.0,
      double.infinity,
    );
    return LayoutBuilder(
      builder: (context, constraints) => Scrollbar(
        controller: _horizontal,
        thumbVisibility: true,
        notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
        child: SingleChildScrollView(
          controller: _horizontal,
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: Scrollbar(
              controller: _vertical,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _vertical,
                child: DataTable(
                  key: const Key('users-table'),
                  sortColumnIndex: state.order == null
                      ? null
                      : state.order!.column.index + 1,
                  sortAscending: state.order?.ascending ?? true,
                  showCheckboxColumn: false,
                  horizontalMargin: 12,
                  columnSpacing: 20,
                  headingRowHeight: 48 * scale,
                  dataRowMinHeight: 56,
                  dataRowMaxHeight: 100 * scale,
                  headingRowColor: WidgetStatePropertyAll(
                    Theme.of(context).colorScheme.primaryContainer,
                  ),
                  columns: [
                    DataColumn(label: Text('#')),
                    DataColumn(
                      onSort: sort,
                      label: SizedBox(
                        width: 190 * scale,
                        child: Text('Nombre completo'),
                      ),
                    ),
                    DataColumn(onSort: sort, label: const Text('CI')),
                    DataColumn(onSort: sort, label: const Text('Usuario')),
                    DataColumn(onSort: sort, label: const Text('Rol')),
                    DataColumn(
                      onSort: sort,
                      label: Text(state.allUsers ? 'Proyecto' : 'Disponible'),
                    ),
                    DataColumn(label: Text('Acción')),
                  ],
                  rows: [
                    for (final (index, user) in state.visibleUsers.indexed)
                      DataRow(
                        key: ValueKey('user-row-${user.id}'),
                        selected: state.selected?.id == user.id,
                        color: WidgetStateProperty.resolveWith(
                          (states) => states.contains(WidgetState.selected)
                              ? Theme.of(context).colorScheme.primaryContainer
                              : states.contains(WidgetState.hovered)
                              ? Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerLow
                              : null,
                        ),
                        onSelectChanged: state.busy
                            ? null
                            : (_) => widget.onSelect(user),
                        cells: [
                          DataCell(
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${state.group * usersGroupSize + index + 1}',
                                ),
                                if (state.selected?.id == user.id)
                                  Padding(
                                    padding: EdgeInsets.only(left: 6),
                                    child: TweenAnimationBuilder<double>(
                                      tween: Tween(begin: 0, end: 1),
                                      duration:
                                          MediaQuery.disableAnimationsOf(
                                                context,
                                              ) ||
                                              MediaQuery.accessibleNavigationOf(
                                                context,
                                              )
                                          ? Duration.zero
                                          : const Duration(milliseconds: 150),
                                      builder: (_, opacity, child) => Opacity(
                                        opacity: opacity,
                                        child: child,
                                      ),
                                      child: const Icon(
                                        Icons.check_circle_outline,
                                        size: 16,
                                        semanticLabel: 'Cuenta seleccionada',
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          DataCell(
                            SizedBox(
                              width: 230 * scale,
                              child: Tooltip(
                                message: fullName(user),
                                child: Text(
                                  state.directoryLabel(user, UsersColumn.name),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ),
                          DataCell(
                            SizedBox(
                              width: 160 * scale,
                              child:
                                  duplicates.contains(
                                    user.getStringValue('carnet_identidad'),
                                  )
                                  ? _attentionCell(
                                      context,
                                      user.getStringValue('carnet_identidad'),
                                      icon: Icons.warning_amber,
                                      semanticLabel: 'CI repetido',
                                    )
                                  : Text(
                                      user.getStringValue('carnet_identidad'),
                                    ),
                            ),
                          ),
                          DataCell(
                            SizedBox(
                              width: 130 * scale,
                              child: Text(
                                user.getStringValue('nombre_usuario'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          DataCell(
                            SizedBox(
                              width: 150 * scale,
                              child: Text(
                                state.directoryLabel(user, UsersColumn.role),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          if (state.allUsers)
                            DataCell(
                              SizedBox(
                                width: 180 * scale,
                                child: Text(
                                  state.scopeLabel(user.id),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          if (!state.allUsers)
                            DataCell(
                              _stateCell(
                                context,
                                state.scopeLabel(user.id),
                                state
                                        .assignmentFor(user.id)
                                        ?.data['disponible'] ==
                                    false,
                              ),
                            ),
                          DataCell(
                            IconButton(
                              key: ValueKey('account-${user.id}'),
                              tooltip:
                                  'Abrir cuenta y permisos de ${user.getStringValue('nombre_usuario')}',
                              onPressed: state.busy
                                  ? null
                                  : () => widget.onOpen(user),
                              icon: const Icon(Icons.manage_accounts_outlined),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
