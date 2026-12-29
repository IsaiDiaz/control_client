import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:toastification/toastification.dart';

import 'app_providers.dart';
import 'theme/app_theme.dart';

/// Aviso pendiente; nunca transporta contraseñas ni CI. Los problemas se
/// muestran en línea con `FeedbackBand`; solo llega aquí, con [problem], el de
/// una acción cuya pantalla ya se cerró.
class Notice {
  const Notice(this.id, this.text, {this.problem = false});
  final int id;
  final String text;
  final bool problem;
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

  /// Un rechazo que llegó cuando su pantalla ya no estaba. Permanece hasta que
  /// se cierra y nunca llega a una sesión distinta de [session].
  void problem(String text, {SessionKey? session}) {
    if (!ref.mounted ||
        session != null && ref.read(currentSessionProvider) != session) {
      return;
    }
    state = Notice((state?.id ?? 0) + 1, text, problem: true);
  }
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
  final _problems = <ToastificationItem>[];

  @override
  Widget build(BuildContext context) {
    ref.listen(noticeProvider, (_, next) {
      if (next == null || !mounted) return;
      final toast = toastification.show(
        context: context,
        alignment: Alignment.topRight,
        type: next.problem
            ? ToastificationType.error
            : ToastificationType.success,
        style: ToastificationStyle.flat,
        primaryColor: next.problem
            ? FeedbackColors.error
            : Theme.of(context).colorScheme.primary,
        // The package cuts the title at two lines; the description is whole.
        description: Semantics(
          liveRegion: true,
          child: Text(
            next.text,
            style: const TextStyle(color: FeedbackColors.onContainer),
          ),
        ),
        autoCloseDuration: next.problem ? null : const Duration(seconds: 3),
        showProgressBar: false,
      );
      if (next.problem) _problems.add(toast);
    });
    // Un problema nombra el trabajo de una persona: se va con su sesión.
    ref.listen(currentSessionProvider, (_, _) {
      _problems
        ..forEach(toastification.dismiss)
        ..clear();
    });
    return widget.child;
  }
}
