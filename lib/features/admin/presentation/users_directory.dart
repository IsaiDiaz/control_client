import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../../shared/widgets/cube_mark.dart';
import '../../../shared/widgets/mosaic_loader.dart';
import '../application/users_controller.dart';
import '../data/user_service.dart';

class UsersDirectory extends StatefulWidget {
  const UsersDirectory({
    super.key,
    required this.state,
    required this.onQuery,
    required this.onFilter,
    required this.onPage,
    required this.onSelect,
    required this.scope,
  });
  final UsersState state;
  final ValueChanged<String> onQuery;
  final ValueChanged<String?> onFilter;
  final ValueChanged<int> onPage;
  final ValueChanged<RecordModel> onSelect;
  final String scope;

  @override
  State<UsersDirectory> createState() => _UsersDirectoryState();
}

class _UsersDirectoryState extends State<UsersDirectory> {
  final _horizontal = ScrollController();
  final _vertical = ScrollController();
  late final _search = TextEditingController(text: c.search);
  UsersState get c => widget.state;

  @override
  void dispose() {
    _horizontal.dispose();
    _vertical.dispose();
    _search.dispose();
    super.dispose();
  }

  String _name(RecordModel user) {
    final name = identityFields
        .map(user.getStringValue)
        .where((s) => s.isNotEmpty)
        .join(' ');
    return name.isEmpty ? 'No disponible' : name;
  }

  Widget _filters() => LayoutBuilder(
    builder: (context, constraints) {
      final search = TextField(
        controller: _search,
        decoration: const InputDecoration(
          labelText: 'Buscar nombres, apellidos, CI o usuario',
          prefixIcon: Icon(Icons.search),
        ),
        onChanged: widget.onQuery,
      );
      final filter = DropdownButtonFormField<String>(
        initialValue: c.projectFilter ?? '',
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Proyecto (filtro opcional)',
        ),
        items: [
          const DropdownMenuItem(value: '', child: Text('Todos los usuarios')),
          for (final p in c.projects)
            DropdownMenuItem(
              value: p.id,
              child: Text(
                p.getStringValue('nombre_proyecto'),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: c.saving ? null : (v) => widget.onFilter(v == '' ? null : v),
      );
      return constraints.maxWidth >= 540
          ? Row(
              children: [
                Expanded(flex: 3, child: search),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: filter),
              ],
            )
          : Column(children: [search, const SizedBox(height: 12), filter]);
    },
  );

  Widget _table() => LayoutBuilder(
    builder: (context, constraints) => Scrollbar(
      controller: _horizontal,
      thumbVisibility: true,
      notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
      child: SingleChildScrollView(
        controller: _horizontal,
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: constraints.maxWidth < 960 ? 960 : constraints.maxWidth,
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
                dataRowMinHeight: 64,
                dataRowMaxHeight: 72,
                headingRowColor: WidgetStatePropertyAll(
                  Theme.of(context).colorScheme.primaryContainer,
                ),
                columns: const [
                  DataColumn(label: Text('#')),
                  DataColumn(
                    label: SizedBox(
                      width: 230,
                      child: Text('Nombres y apellidos'),
                    ),
                  ),
                  DataColumn(label: SizedBox(width: 120, child: Text('CI'))),
                  DataColumn(
                    label: SizedBox(width: 130, child: Text('Usuario')),
                  ),
                  DataColumn(
                    label: SizedBox(width: 150, child: Text('Rol principal')),
                  ),
                  DataColumn(label: Text('Abrir')),
                ],
                rows: [
                  for (final (index, user) in c.users.indexed)
                    DataRow(
                      key: ValueKey('user-row-${user.id}'),
                      selected: c.selected?.id == user.id,
                      color: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.selected)
                            ? Theme.of(context).colorScheme.primaryContainer
                            : states.contains(WidgetState.hovered)
                            ? Theme.of(context).colorScheme.surfaceContainerLow
                            : null,
                      ),
                      onSelectChanged: c.busy
                          ? null
                          : (_) => widget.onSelect(user),
                      cells: [
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('${(c.page - 1) * 20 + index + 1}'),
                              if (c.selected?.id == user.id)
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
                              message: _name(user),
                              child: Text(
                                _name(user),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          onTap: c.busy ? null : () => widget.onSelect(user),
                        ),
                        DataCell(
                          SizedBox(
                            width: 120,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  user
                                          .getStringValue('carnet_identidad')
                                          .isEmpty
                                      ? 'No disponible'
                                      : user.getStringValue('carnet_identidad'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (c.duplicateDocumentsOnPage.contains(
                                  user.getStringValue('carnet_identidad'),
                                ))
                                  Text(
                                    'CI repetido · página',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .error,
                                    ),
                                  ),
                              ],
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
                          onTap: c.busy ? null : () => widget.onSelect(user),
                        ),
                        DataCell(
                          SizedBox(
                            width: 150,
                            child: Text(
                              c.roles
                                      .where(
                                        (r) =>
                                            r.id == user.getStringValue('rol'),
                                      )
                                      .map(
                                        (r) => r.getStringValue('nombre_rol'),
                                      )
                                      .where((name) => name.isNotEmpty)
                                      .firstOrNull ??
                                  'No disponible',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        DataCell(
                          IconButton(
                            tooltip:
                                'Abrir cuenta ${user.getStringValue('nombre_usuario')}',
                            onPressed: c.busy
                                ? null
                                : () => widget.onSelect(user),
                            icon: CubeMark(
                              size: 22,
                              color: c.selected?.id == user.id
                                  ? Theme.of(context).colorScheme.primary
                                  : Theme.of(context).colorScheme.outline,
                            ),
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

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const CubeMark(size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Directorio',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      '${widget.scope} · selección local',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _filters(),
          const SizedBox(height: 12),
          if (c.busy) const Center(child: MosaicLoader()),
          Expanded(
            child: c.users.isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CubeMark(size: 48),
                          const SizedBox(height: 12),
                          Text(
                            c.loading
                                ? 'Cargando directorio…'
                                : 'Sin resultados.',
                          ),
                          const Text(
                            'Busca otra cuenta o consulta todos los usuarios.',
                          ),
                        ],
                      ),
                    ),
                  )
                : _table(),
          ),
          const Divider(),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Text(
                  'Roles principales · página:  ',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (c.users.isEmpty) const Text('Sin datos'),
                for (final entry in c.principalRoleCountsOnPage.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Text(
                      '${c.roles.where((r) => r.id == entry.key).map((r) => r.getStringValue('nombre_rol')).where((name) => name.isNotEmpty).firstOrNull ?? 'No disponible'}: ${entry.value}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Text(
                c.totalItems == null
                    ? 'Paginación: Sin datos'
                    : c.totalItems == 0
                    ? 'Sin páginas de resultados'
                    : 'Página ${c.page} de ${c.totalPages}',
              ),
              TextButton(
                onPressed: c.busy || c.page <= 1
                    ? null
                    : () => widget.onPage(c.page - 1),
                child: const Text('Anterior'),
              ),
              TextButton(
                onPressed: c.busy || c.page >= c.totalPages
                    ? null
                    : () => widget.onPage(c.page + 1),
                child: const Text('Siguiente'),
              ),
            ],
          ),
          Text(
            'Última lectura · recuentos por consulta. Desliza la tabla para ver todas las columnas.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );
}
