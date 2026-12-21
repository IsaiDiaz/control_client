import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:toastification/toastification.dart';

import 'theme/app_theme.dart';

/// Aviso de éxito pendiente; nunca transporta contraseñas ni CI. Los
/// problemas no van aquí: se muestran en línea con `FeedbackBand`.
class Notice {
  const Notice(this.id, this.text);
  final int id;
  final String text;
}

/// Punto de acceso único: los controladores anuncian el aviso desde su sesión
/// y solo [NoticeHost] habla con toastification.
final noticeProvider = NotifierProvider<NoticeController, Notice?>(
  NoticeController.new,
);

class NoticeController extends Notifier<Notice?> {
  @override
  Notice? build() => null;

  void success(String text) => state = Notice((state?.id ?? 0) + 1, text);
}

/// Muestra los avisos desde la raíz de la app, que no se cierra con la ventana
/// desde la que se originaron.
class NoticeHost extends ConsumerStatefulWidget {
  const NoticeHost({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<NoticeHost> createState() => _NoticeHostState();
}

class _NoticeHostState extends ConsumerState<NoticeHost> {
  @override
  Widget build(BuildContext context) {
    ref.listen(noticeProvider, (_, next) {
      if (next == null || !mounted) return;
      toastification.show(
        context: context,
        alignment: Alignment.topRight,
        type: ToastificationType.success,
        style: ToastificationStyle.flat,
        primaryColor: Theme.of(context).colorScheme.primary,
        // The package cuts the title at two lines; the description is whole.
        description: Semantics(
          liveRegion: true,
          child: Text(
            next.text,
            style: const TextStyle(color: FeedbackColors.onContainer),
          ),
        ),
        autoCloseDuration: const Duration(seconds: 3),
        showProgressBar: false,
      );
    });
    return widget.child;
  }
}
