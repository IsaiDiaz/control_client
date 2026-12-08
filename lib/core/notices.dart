import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:toastification/toastification.dart';

/// Aviso corto pendiente; nunca transporta contraseñas ni CI.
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
        title: Text(next.text),
        autoCloseDuration: const Duration(seconds: 3),
        showProgressBar: false,
      );
    });
    return widget.child;
  }
}
