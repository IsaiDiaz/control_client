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
    required this.onGroup,
    required this.onSelect,
    required this.onOpen,
  });
  final UsersState state;
  final ValueChanged<int> onGroup;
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
            if (state.busy) const Center(child: MosaicLoader()),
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
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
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

  Widget _table(BuildContext context) {
    final state = widget.state;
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
                  showCheckboxColumn: false,
                  horizontalMargin: 12,
                  columnSpacing: 20,
                  headingRowHeight: 44,
                  dataRowMinHeight: 56,
                  dataRowMaxHeight: 100,
                  headingRowColor: WidgetStatePropertyAll(
                    Theme.of(context).colorScheme.primaryContainer,
                  ),
                  columns: const [
                    DataColumn(label: Text('#')),
                    DataColumn(
                      label: SizedBox(
                        width: 230,
                        child: Text('Nombre completo'),
                      ),
                    ),
                    DataColumn(label: SizedBox(width: 160, child: Text('CI'))),
                    DataColumn(
                      label: SizedBox(width: 130, child: Text('Usuario')),
                    ),
                    DataColumn(label: SizedBox(width: 150, child: Text('Rol'))),
                    DataColumn(label: Text('Proyecto')),
                    DataColumn(label: Text('Ocupado')),
                    DataColumn(label: Text('Habilitado')),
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
                                  const Padding(
                                    padding: EdgeInsets.only(left: 6),
                                    child: Icon(
                                      Icons.check_circle_outline,
                                      size: 16,
                                      semanticLabel: 'Cuenta seleccionada',
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          DataCell(
                            SizedBox(
                              width: 230,
                              child: Tooltip(
                                message: fullName(user),
                                child: Text(
                                  fullName(user).isEmpty
                                      ? 'No disponible'
                                      : fullName(user),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ),
                          DataCell(
                            SizedBox(
                              width: 160,
                              child:
                                  state.duplicateDocuments.contains(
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
                              width: 130,
                              child: Text(
                                user.getStringValue('nombre_usuario'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          DataCell(
                            SizedBox(
                              width: 150,
                              child: Text(
                                state
                                        .roleName(user.getStringValue('rol'))
                                        .isEmpty
                                    ? 'No disponible'
                                    : state.roleName(
                                        user.getStringValue('rol'),
                                      ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          DataCell(
                            SizedBox(
                              width: 180,
                              child: Text(switch (state.assignedToCurrent(
                                user.id,
                              )) {
                                true => 'Asignado al actual',
                                false => 'No asignado al actual',
                                null => '—',
                              }),
                            ),
                          ),
                          DataCell(
                            _stateCell(
                              context,
                              stateLabel(
                                state
                                    .assignmentFor(user.id)
                                    ?.data['disponible'],
                                yes: 'LIBRE',
                                no: 'OCUPADO',
                              ),
                              state
                                      .assignmentFor(user.id)
                                      ?.data['disponible'] ==
                                  false,
                            ),
                          ),
                          DataCell(
                            _stateCell(
                              context,
                              stateLabel(
                                state.assignmentFor(user.id)?.data['incluido'],
                                yes: 'HABILITADO',
                                no: 'INHABILITADO',
                              ),
                              state.assignmentFor(user.id)?.data['incluido'] ==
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
