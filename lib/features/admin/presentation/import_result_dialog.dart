import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../application/users_controller.dart';
import '../data/users_import_service.dart';

/// Traduce los motivos conocidos del servidor; el rango del CI se toma del
/// propio mensaje para no duplicar límites del campo.
String importReason(String? reason) {
  final text = reason?.trim() ?? '';
  if (text.startsWith('CI cannot be used as initial password')) {
    final range = RegExp(r'\((\d+)[–-](\d+)').firstMatch(text);
    if (range == null) {
      return 'El CI no puede usarse como contraseña inicial. Revisa la longitud permitida.';
    }
    return 'El CI no puede usarse como contraseña inicial '
        '(${range.group(1)}–${range.group(2)} caracteres).';
  }
  return const {
        'CI already exists.': 'El CI ya existe.',
        'Required field missing.': 'Falta un campo obligatorio.',
        'Empty row.': 'Fila vacía.',
        'Unexpected column.': 'Columna inesperada.',
        'Field exceeds 100 characters.': 'Un campo supera 100 caracteres.',
        'ADMINISTRADOR cannot be imported.':
            'No se puede importar un administrador.',
        'Unknown role.': 'Rol desconocido.',
        'Generated username exceeds 100 characters.':
            'El nombre de usuario generado supera 100 caracteres.',
        'Username unavailable.': 'No se pudo asignar un nombre de usuario.',
      }[text] ??
      'No se pudo importar esta fila. Revisa los datos.';
}

/// Resumen de la importación y asociación opcional de los usuarios creados.
class ImportResultDialog extends ConsumerStatefulWidget {
  const ImportResultDialog({
    super.key,
    required this.session,
    required this.result,
    required this.names,
    required this.canAct,
  });

  final SessionKey session;
  final ImportResult result;
  final Map<String, String> names;
  final bool Function() canAct;

  @override
  ConsumerState<ImportResultDialog> createState() => _ImportResultDialogState();
}

class _ImportResultDialogState extends ConsumerState<ImportResultDialog> {
  String? _projectId;
  bool _assigning = false, _associated = false;
  String? _assignmentError;
  Set<String>? _lastAttempt;
  final _assigned = <String>{}, _failed = <String>{}, _uncertain = <String>{};

  Future<void> _assign(Set<String> ids) async {
    final projectId = _projectId;
    if (_assigning || projectId == null || ids.isEmpty || !widget.canAct()) {
      return;
    }
    setState(() {
      _assigning = true;
      _associated = true;
      _assignmentError = null;
      _lastAttempt = ids;
    });
    final outcome = await ref
        .read(usersProvider(widget.session).notifier)
        .assignImportedUsers(userIds: ids, projectId: projectId);
    if (!mounted) return;
    setState(() {
      _assigning = false;
      if (outcome == null) {
        _assignmentError = 'No se pudo iniciar la asociación.';
        return;
      }
      _assigned.addAll(outcome.assigned);
      _failed
        ..removeAll(outcome.assigned)
        ..addAll(outcome.failed);
      _uncertain.addAll(outcome.uncertain);
      _failed.removeAll(_uncertain);
    });
  }

  @override
  Widget build(BuildContext context) {
    final projects = ref.watch(usersProvider(widget.session)).projects;
    final created = widget.result.created;
    final createdIds = widget.result.createdUserIds;
    final failedRows = widget.result.failedRows;
    final locked = _projectId == null
        ? <String>{}
        : createdIds.intersection(
            ref.read(importedAssignmentLocksProvider)[_projectId] ?? {},
          );
    return AlertDialog(
      backgroundColor: Theme.of(context).colorScheme.surface,
      elevation: 0,
      shape: Theme.of(context).cardTheme.shape,
      title: const Text('Resultado de importación'),
      content: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.6,
        ),
        child: SizedBox(
          width: 620,
          child: ListView(
            shrinkWrap: true,
            children: [
              Text(
                'Creados: $created. Errores: ${widget.result.errors}.',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (failedRows.isNotEmpty) ...[
                const Divider(height: 24),
                for (final row in failedRows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text('Fila ${row.row}: ${importReason(row.reason)}'),
                  ),
              ],
              if (created > 0) ...[
                const Divider(height: 24),
                const Text(
                  'Las cuentas creadas no pertenecen a ningún proyecto hasta que las asignes.',
                ),
                const SizedBox(height: 8),
                const Text(
                  'Si otro administrador asigna al mismo usuario a la vez, la asignación puede duplicarse.',
                ),
                if (projects.isNotEmpty &&
                    !_associated &&
                    createdIds.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String?>(
                    key: const Key('import-project'),
                    initialValue: _projectId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Proyecto'),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('No asignar'),
                      ),
                      for (final project in projects)
                        DropdownMenuItem<String?>(
                          value: project.id,
                          child: Text(
                            project.getStringValue('nombre_proyecto'),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) => setState(() => _projectId = value),
                  ),
                  const SizedBox(height: 12),
                  if (locked.isNotEmpty)
                    Text(
                      'Asignaciones sin confirmar: ${locked.length}. No se repetirán en esta sesión.',
                    ),
                  FilledButton(
                    onPressed:
                        _projectId != null &&
                            locked.length < createdIds.length &&
                            widget.canAct()
                        ? () => _assign(createdIds)
                        : null,
                    child: const Text('Asociar a proyecto'),
                  ),
                ],
                if (_associated) ...[
                  const SizedBox(height: 16),
                  if (_assigning)
                    const Text('Asociando usuarios…')
                  else if (_assignmentError != null) ...[
                    Text(
                      _assignmentError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: widget.canAct() && _lastAttempt != null
                          ? () => _assign(_lastAttempt!)
                          : null,
                      child: const Text('Reintentar'),
                    ),
                  ] else ...[
                    Text(
                      'Confirmados: ${_assigned.length}. Rechazados: ${_failed.length}. Inciertos: ${_uncertain.length}.',
                    ),
                    if (_uncertain.isNotEmpty) ...[
                      const Text(
                        'Hay asignaciones sin confirmar o duplicadas. Revisa los proyectos de cada usuario. No repitas la asignación mientras pueda seguir en curso. Esta protección termina al cambiar de sesión o cerrar la aplicación.',
                      ),
                      for (final id in _uncertain) Text('• ${_userLabel(id)}'),
                    ],
                    if (_failed.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      for (final id in _failed) Text('• ${_userLabel(id)}'),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: widget.canAct()
                            ? () => _assign(_failed.toSet())
                            : null,
                        child: const Text('Reintentar fallidos'),
                      ),
                    ],
                  ],
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _assigning ? null : () => Navigator.pop(context),
          child: Text(
            'Cerrar',
            style: TextStyle(
              color: _assigning
                  ? Theme.of(context).colorScheme.onSurface
                        .withValues(alpha: .38)
                  : Theme.of(context).colorScheme.error,
            ),
          ),
        ),
      ],
    );
  }

  String _userLabel(String id) {
    final name = widget.names[id];
    if (name != null && name.isNotEmpty) return name;
    final row = widget.result.rows.where((row) => row.userId == id).firstOrNull;
    return row == null ? 'Nombre no disponible' : 'Fila ${row.row}';
  }
}
