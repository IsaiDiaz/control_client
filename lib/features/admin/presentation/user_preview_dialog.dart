import 'package:flutter/material.dart';
import 'package:pocketbase/pocketbase.dart';

import '../../../shared/widgets/cube_mark.dart';

enum UserPreview {
  create('Alta de usuario', Icons.person_add_alt_1_outlined),
  editor('Editor completo', Icons.manage_accounts_outlined),
  importExcel('Importar Excel', Icons.upload_file_outlined),
  exportExcel('Exportar Excel', Icons.file_download_outlined),
  states('Estados y disponibilidad', Icons.tune),
  credentials('Credenciales', Icons.key_outlined),
  notifications('Mensajes de alerta', Icons.notifications_outlined),
  integrity('Revisión de datos', Icons.fact_check_outlined);

  const UserPreview(this.title, this.icon);
  final String title;
  final IconData icon;
}

/// Presentation only. Deliberately receives no service or write callbacks.
class UserPreviewDialog extends StatelessWidget {
  const UserPreviewDialog({
    super.key,
    required this.preview,
    required this.roles,
    required this.users,
    required this.duplicateDocuments,
    required this.scope,
    required this.pageLoaded,
    this.user,
    this.membership,
  });
  final UserPreview preview;
  final List<RecordModel> roles, users;
  final Set<String> duplicateDocuments;
  final String scope;
  final bool pageLoaded;
  final RecordModel? user, membership;

  String _value(RecordModel? record, String field) {
    final value = record?.data[field];
    if (value is bool) return value ? 'Sí' : 'No';
    return value == null || value.toString().isEmpty
        ? 'No disponible'
        : value.toString();
  }

  Widget _section(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 12),
    child: Row(
      children: [
        const CubeMark(size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
      ],
    ),
  );

  Widget _field(
    String label, {
    bool secret = false,
    bool enabled = true,
    String? value,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      initialValue: secret ? null : value,
      enabled: enabled,
      obscureText: secret,
      autocorrect: !secret,
      enableSuggestions: !secret,
      decoration: InputDecoration(labelText: label),
    ),
  );

  Widget _table(List<String> headers, List<List<String>> rows) =>
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 44,
          columns: [
            for (final header in headers) DataColumn(label: Text(header)),
          ],
          rows: [
            for (final row in rows)
              DataRow(cells: [for (final value in row) DataCell(Text(value))]),
          ],
        ),
      );

  Widget _content(BuildContext context) {
    switch (preview) {
      case UserPreview.create:
      case UserPreview.editor:
        final editing = preview == UserPreview.editor;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              editing
                  ? 'Vista del editor completo del legado. Los cambios de CI y rol principal no están conectados. Para guardar solo nombres y apellidos, usa el inspector real.'
                  : 'Crear una cuenta global, no una asignación de proyecto. La asignación de cuentas existentes ya está disponible en el inspector.',
            ),
            _section(
              context,
              editing
                  ? 'Identidad de la cuenta · vista previa'
                  : 'Identidad de la nueva cuenta',
            ),
            for (final entry in const {
              'primer_nombre': 'Primer nombre',
              'segundo_nombre': 'Segundo nombre',
              'primer_apellido': 'Primer apellido',
              'segundo_apellido': 'Segundo apellido',
              'carnet_identidad': 'CI',
            }.entries)
              _field(
                entry.value,
                value: editing ? user?.getStringValue(entry.key) : null,
              ),
            _field(
              editing
                  ? 'Usuario · solo lectura'
                  : 'Usuario · generación pendiente',
              enabled: false,
              value: editing ? user?.getStringValue('nombre_usuario') : null,
            ),
            DropdownButtonFormField<String>(
              initialValue:
                  editing &&
                      roles.any((r) => r.id == user?.getStringValue('rol'))
                  ? user?.getStringValue('rol')
                  : null,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Rol principal propuesto · borrador local',
              ),
              items: [
                for (final role in roles)
                  DropdownMenuItem(
                    value: role.id,
                    child: Text(role.getStringValue('nombre_rol')),
                  ),
              ],
              onChanged: (_) {},
            ),
            if (!editing) ...[
              _section(context, 'Credencial inicial'),
              _field('Nueva contraseña · no enviada', secret: true),
              _field('Repetir nueva contraseña · no enviada', secret: true),
              const Text(
                'Sin contraseña predeterminada y nunca basada en el documento. La validación, el alta y la generación de usuario están pendientes.',
              ),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text(
                  'Las credenciales tienen su propia vista previa. Ninguna contraseña existente se carga en este editor.',
                ),
              ),
          ],
        );
      case UserPreview.importExcel:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _section(context, '01 · Archivo de origen'),
            const OutlinedButton(
              onPressed: null,
              child: Text('Seleccionar archivo .xlsx · Pendiente'),
            ),
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'No se ha leído ningún archivo. La selección y el análisis de Excel aún no están conectados.',
              ),
            ),
            _section(context, '02 · Columnas de referencia'),
            const Text(
              'Orden observado en el gestor Java; no constituye todavía el contrato de importación v2.',
            ),
            _table(
              ['Columna', 'Referencia del legado'],
              [
                ['1', 'Nº'],
                ['2', 'Apellido paterno'],
                ['3', 'Apellido materno'],
                ['4', 'Nombre 1'],
                ['5', 'Nombre 2'],
                ['6', 'CI'],
                ['7', 'Rol'],
              ],
            ),
            _section(context, '03 · Revisión antes de importar'),
            const Text(
              'Filas: Sin datos\nDuplicados: Sin datos\nErrores: Sin datos',
            ),
            const SizedBox(height: 12),
            const Text(
              'No se crearán cuentas, contraseñas ni estados por defecto. La deduplicación de una importación completa está pendiente.',
            ),
          ],
        );
      case UserPreview.exportExcel:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _section(context, 'Alcance del listado'),
            Text('Consulta visible: $scope'),
            Text(
              'Registros cargados en esta página: ${pageLoaded ? users.length : 'Sin datos'}',
            ),
            const Text(
              'Total exportable: No disponible. No se ha generado ningún archivo.',
            ),
            _section(context, 'Contenido de referencia'),
            _table(
              ['Dato', 'Salida prevista'],
              [
                ['Nº, nombres y apellidos', 'Referencia del listado Java'],
                ['CI y rol', 'Sujeto a autorización de exportación'],
                ['Contraseñas y secretos', 'Nunca se exportan'],
              ],
            ),
            _section(context, 'Destino'),
            _field('Nombre del archivo · borrador local'),
            const OutlinedButton(
              onPressed: null,
              child: Text('Elegir destino · Pendiente'),
            ),
            const Text(
              'El formato y la consulta completa del servidor aún no están conectados; no se aplican exclusiones silenciosas del legado.',
            ),
          ],
        );
      case UserPreview.states:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Cuenta: ${_value(user, 'nombre_usuario')}'),
            Text(
              'Membresía: ${membership?.id ?? 'No disponible · selecciona un proyecto en el inspector'}',
            ),
            _section(context, 'Datos actuales · solo lectura'),
            _table(
              ['Campo de membresía', 'Valor recibido'],
              [
                ['incluido', _value(membership, 'incluido')],
                ['habilitado', _value(membership, 'habilitado')],
                ['disponible', _value(membership, 'disponible')],
              ],
            ),
            const Text(
              'No equivalen automáticamente al acceso de cuenta. Un campo ausente no se interpreta como “No”.',
            ),
            _section(context, 'Propuesta local · no se aplica'),
            for (final field in [
              'Inclusión en proyecto',
              'Disponibilidad para asignación',
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DropdownButtonFormField<String>(
                  initialValue: 'unchanged',
                  isExpanded: true,
                  decoration: InputDecoration(labelText: field),
                  items: const [
                    DropdownMenuItem(
                      value: 'unchanged',
                      child: Text('Sin cambios'),
                    ),
                    DropdownMenuItem(
                      value: 'yes',
                      child: Text('Sí · propuesta'),
                    ),
                    DropdownMenuItem(
                      value: 'no',
                      child: Text('No · propuesta'),
                    ),
                  ],
                  onChanged: (_) {},
                ),
              ),
            const Text(
              'La modificación y las comprobaciones de tareas pendientes no están implementadas. El contrato de estados de acceso sigue sin resolverse.',
            ),
          ],
        );
      case UserPreview.credentials:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Usuario: ${_value(user, 'nombre_usuario')}'),
            _section(context, 'Cambiar credencial'),
            const Text(
              'La contraseña actual nunca se consulta ni se muestra. No hay restauración a CI ni contraseña débil predeterminada.',
            ),
            const SizedBox(height: 16),
            _field('Nueva contraseña · no enviada', secret: true),
            _field('Repetir nueva contraseña · no enviada', secret: true),
            const Text(
              'La validación, la confirmación y el cambio de credencial están pendientes. Cerrar esta vista descarta lo escrito.',
            ),
          ],
        );
      case UserPreview.notifications:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Plantillas del gestor original. Editarlas aquí no envía avisos ni modifica las operaciones reales de permisos.',
            ),
            _section(context, 'Aviso por cambio de área'),
            TextFormField(
              initialValue: r'Se ha modificado el acceso al área: {$}.',
              minLines: 2,
              maxLines: 4,
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: 'Plantilla por área · borrador local',
              ),
            ),
            const Text(
              r'{$} es la referencia de área del legado; su correspondencia con el catálogo v2 no está definida.',
            ),
            _section(context, 'Aviso por restauración'),
            TextFormField(
              initialValue: 'Los accesos del sistema han sido restaurados.',
              minLines: 2,
              maxLines: 4,
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: 'Plantilla de restauración · borrador local',
              ),
            ),
            const Text(
              'Persistencia, destinatarios y envío pendientes. Restaurar herencia en el inspector no enviará estas plantillas.',
            ),
          ],
        );
      case UserPreview.integrity:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Lectura local de la página cargada. No es una validación global ni una comprobación de unicidad en servidor.',
            ),
            _section(context, 'Documentos repetidos en esta página'),
            Text(
              'Documentos repetidos observados: ${pageLoaded ? duplicateDocuments.length : 'Sin datos'}',
            ),
            if (pageLoaded && duplicateDocuments.isEmpty)
              const Text(
                'No se observan repeticiones en los registros cargados. Otras páginas no se han revisado.',
              ),
            if (duplicateDocuments.isNotEmpty)
              _table(
                ['Usuario', 'CI repetido'],
                [
                  for (final record in users.where(
                    (u) => duplicateDocuments.contains(
                      u.getStringValue('carnet_identidad'),
                    ),
                  ))
                    [
                      record.getStringValue('nombre_usuario'),
                      record.getStringValue('carnet_identidad'),
                    ],
                ],
              ),
            _section(context, 'Información de rol'),
            _table(
              ['Usuario', 'Rol principal recibido'],
              [
                for (final record in users)
                  [
                    record.getStringValue('nombre_usuario'),
                    roles
                            .where((r) => r.id == record.getStringValue('rol'))
                            .map((r) => r.getStringValue('nombre_rol'))
                            .firstOrNull ??
                        'No disponible',
                  ],
              ],
            ),
            const Text(
              'Un rol principal ausente no determina el rol efectivo de cada proyecto. La revisión global y la resolución de duplicados están pendientes.',
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    constraints: const BoxConstraints(maxWidth: 780),
    title: Row(
      children: [
        const CubeMark(size: 32),
        const SizedBox(width: 12),
        Expanded(child: Text(preview.title)),
      ],
    ),
    content: SizedBox(
      width: 680,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.secondary
                    .withValues(alpha: .2),
                border: Border.all(
                  color: Theme.of(context).colorScheme.secondary,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'VISTA PREVIA · Pendiente de implementar\nNingún cambio se guardará. Los borradores locales se descartan al cerrar.',
              ),
            ),
            const SizedBox(height: 16),
            _content(context),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cerrar vista previa'),
      ),
      FilledButton(
        onPressed: null,
        child: Text(switch (preview) {
          UserPreview.create => 'Crear cuenta · Pendiente',
          UserPreview.editor => 'Aplicar edición completa · Pendiente',
          UserPreview.importExcel => 'Importar · Pendiente',
          UserPreview.exportExcel => 'Exportar · Pendiente',
          UserPreview.states => 'Aplicar estados · Pendiente',
          UserPreview.credentials => 'Cambiar credencial · Pendiente',
          UserPreview.notifications => 'Guardar y enviar · Pendiente',
          UserPreview.integrity => 'Revisar todas las cuentas · Pendiente',
        }),
      ),
    ],
  );
}
