import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../../core/app_error.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/feedback_band.dart';
import '../data/users_import_service.dart';

typedef UsersImportFile = ({Uint8List bytes, String filename});

/// Explica el formato y elige el archivo. Devuelve el archivo confirmado; la
/// subida es de quien abre el diálogo.
class UsersImportDialog extends StatefulWidget {
  const UsersImportDialog({
    super.key,
    required this.canAct,
    required this.touch,
    required this.saveTemplate,
  });

  final bool Function() canAct;

  /// Pantalla táctil: el recuadro se toca y no recibe archivos arrastrados.
  final bool touch;

  /// Guarda la plantilla y devuelve el problema, si lo hubo. Nulo donde no se
  /// pueden guardar archivos.
  final Future<AppFeedback?> Function()? saveTemplate;

  @override
  State<UsersImportDialog> createState() => _UsersImportDialogState();
}

class _UsersImportDialogState extends State<UsersImportDialog> {
  UsersImportFile? _file;
  AppFeedback? _feedback;
  bool _busy = false, _dragging = false;

  Future<void> _run(Future<AppFeedback?> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _feedback = null;
    });
    AppFeedback? problem;
    try {
      problem = await action();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _feedback = problem;
        });
      }
    }
  }

  Future<AppFeedback?> _pick() async {
    final XFile? picked;
    try {
      picked = await openFile(
        acceptedTypeGroups: [
          const XTypeGroup(label: 'Excel', extensions: ['xlsx']),
        ],
      );
    } catch (_) {
      return const AppFeedback.error(
        'No se pudo abrir el selector de archivos.',
      );
    }
    return picked == null ? null : _accept([picked]);
  }

  void _drop(List<XFile> files) {
    if (_busy) {
      setState(
        () => _feedback = const AppFeedback.error(
          'Espera a que termine la acción en curso y vuelve a soltar el archivo.',
        ),
      );
      return;
    }
    _run(() => _accept(files));
  }

  /// Única entrada de un archivo, elegido o arrastrado. Un rechazo conserva el
  /// archivo elegido antes.
  Future<AppFeedback?> _accept(List<XFile> files) async {
    if (!widget.canAct()) {
      return AppFeedback.error(
        'No se puede importar. ${appErrorReason(const ForbiddenError())}',
      );
    }
    if (files.length > 1) {
      return const AppFeedback.error('Elige un solo archivo.');
    }
    final file = files.firstOrNull;
    if (file == null) {
      return const AppFeedback.error('No se pudo leer el archivo.');
    }
    if (!file.name.toLowerCase().endsWith('.xlsx')) {
      return const AppFeedback.error('Elige un archivo .xlsx.');
    }
    try {
      if (await file.length() > maxImportBytes) {
        return const AppFeedback.error(
          'El archivo supera el límite de 100 MB.',
        );
      }
      final bytes = await file.readAsBytes();
      if (mounted) setState(() => _file = (bytes: bytes, filename: file.name));
      return null;
    } catch (_) {
      return const AppFeedback.error('No se pudo leer el archivo.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final file = _file;
    final hint = switch ((widget.touch, file == null)) {
      (true, true) => 'Toca aquí para elegir el archivo',
      (true, false) => 'Toca aquí para elegir otro',
      (false, true) => 'Suelta el archivo aquí o haz clic para elegirlo',
      (false, false) => 'Suelta otro archivo aquí o haz clic para cambiarlo',
    };
    return AlertDialog(
      key: const Key('users-import-dialog'),
      scrollable: true,
      title: const Text('Importar usuarios'),
      content: SizedBox(
        width: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            Text(
              'Columnas, en este orden: ${importColumns.join(' · ')}',
              style: text.titleSmall,
            ),
            const Text('Archivo .xlsx, hasta $maxImportRows filas y 100 MB.'),
            Align(
              alignment: Alignment.centerLeft,
              child: Tooltip(
                message: widget.saveTemplate == null
                    ? 'Guardar Excel no está disponible en Android'
                    : 'Guardar un Excel vacío con estas columnas',
                child: OutlinedButton.icon(
                  onPressed: _busy || widget.saveTemplate == null
                      ? null
                      : () => _run(widget.saveTemplate!),
                  icon: const Icon(Icons.file_download_outlined),
                  label: const Text('Descargar plantilla'),
                ),
              ),
            ),
            DropTarget(
              enable: !widget.touch,
              onDragEntered: (_) => setState(() => _dragging = true),
              onDragExited: (_) => setState(() => _dragging = false),
              onDragDone: (details) => _drop(details.files),
              child: Material(
                color: colors.primaryContainer,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: colors.primary,
                    width: _dragging ? 3 : 1,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const Key('users-import-box'),
                  onTap: _busy ? null : () => _run(_pick),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 32,
                    ),
                    child: Column(
                      spacing: 8,
                      children: [
                        Icon(
                          file == null
                              ? Icons.upload_file_outlined
                              : Icons.description_outlined,
                          size: 40,
                          color: colors.primary,
                        ),
                        if (file != null)
                          Text(
                            file.filename,
                            textAlign: TextAlign.center,
                            style: text.titleMedium,
                          ),
                        Text(hint, textAlign: TextAlign.center),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            FeedbackBand(
              _feedback,
              onDismiss: () => setState(() => _feedback = null),
            ),
            const Text(
              'Se crearán cuentas con el CI como contraseña inicial. '
              'No se asignarán a ningún proyecto automáticamente.',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          style: ActionStyles.cancel,
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: _busy || file == null || !widget.canAct()
              ? null
              : () => Navigator.pop(context, file),
          child: const Text('Importar'),
        ),
      ],
    );
  }
}
