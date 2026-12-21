import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/feedback_band.dart';
import '../application/printing_controller.dart';
import '../data/printing_models.dart';
import 'printing_motion.dart';

ButtonStyle printingButtonStyle(BuildContext context) => FilledButton.styleFrom(
  disabledForegroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
);

extension on PrintBlock {
  String get nextStep {
    if (worker.isEmpty) return 'personal';
    if (laptop.isEmpty) return 'laptop';
    if (generated.isEmpty) return 'generado';
    if (printer == 0) return 'impresora';
    if (end.isEmpty) return 'fin';
    return 'cerrar';
  }
}

class PrintingActions extends StatelessWidget {
  const PrintingActions(this.controller, this.board, this.block, {super.key});
  final PrintingController controller;
  final PrintBoard board;
  final PrintBlock block;

  @override
  Widget build(BuildContext context) {
    final choices = {
      'personal': 'Asignar personal',
      'laptop': block.laptop.isEmpty ? 'Asignar laptop' : 'Cambiar laptop',
      'retirar_laptop': 'Retirar laptop',
      'generado': 'Marcar Generado',
      'impresora': block.printer == 0
          ? 'Seleccionar impresora'
          : 'Cambiar impresora',
      'fin': 'Finalizar trabajo',
      'cerrar': 'Cerrar bloque',
    }..removeWhere((key, _) => !board.offers(block, key));
    final next = board.staff && choices.isNotEmpty
        ? choices.keys.first
        : block.nextStep;
    final title = choices.remove(next);
    PrintingAction action(String key, String text) => PrintingAction(
      controller: controller,
      board: board,
      block: block,
      action: key,
      title: text,
      primary: key == next,
      rowContext: context,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (board.manages && board.blocked(block))
          const Text(
            'Personal ocupado. Para generar, cierra o revierte el trabajo en proceso.',
          ),
        if (title != null) action(next, title),
        if (choices.isNotEmpty)
          MenuAnchor(
            menuChildren: [
              for (final item in choices.entries) action(item.key, item.value),
            ],
            builder: (context, menu, _) => Semantics(
              label: block.label,
              expanded: menu.isOpen,
              child: TextButton(
                onPressed: !controller.canAct(block)
                    ? null
                    : menu.isOpen
                    ? menu.close
                    : menu.open,
                child: const Text('Más acciones'),
              ),
            ),
          ),
      ],
    );
  }
}

class PrintingAction extends StatelessWidget {
  const PrintingAction({
    super.key,
    required this.controller,
    required this.block,
    required this.board,
    required this.action,
    required this.title,
    required this.primary,
    required this.rowContext,
  });
  final PrintingController controller;
  final PrintBoard board;
  final PrintBlock block;
  final String action, title;
  final bool primary;
  final BuildContext rowContext;

  Future<void> _open(BuildContext context) async {
    if (!context.mounted || !controller.canAct(block)) return;
    controller.select(block.id);
    final b = block;
    final printer = action == 'impresora';
    final pick = action == 'personal' || action == 'laptop';
    final candidates = pick
        ? board.candidates(laptop: action == 'laptop', generated: b.inProgress)
        : const <String, String>{};
    String? member;
    var number = b.printer > 0 ? b.printer : b.suggestion;
    await showPrintingDialog<void>(
      context: context,
      builder: (dialog) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            scrollable: true,
            title: Text(title),
            content: SizedBox(
              width: 520,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!controller.current(b))
                    const FeedbackBand(
                      AppFeedback.error(
                        'El bloque cambió. Cancela y revisa los datos antes de decidir de nuevo.',
                      ),
                      padding: 8,
                    )
                  else if (!controller.board!.offers(b, action) ||
                      member != null &&
                          !controller.validMember(
                            action,
                            member!,
                            board.people[member]!.identity,
                            [b],
                          ))
                    const FeedbackBand(
                      AppFeedback.error(
                        'Cambió la disponibilidad o el titular. Cancela y vuelve a seleccionar.',
                      ),
                      padding: 8,
                    )
                  else if (printer &&
                      number > 0 &&
                      !controller.validPrinter(number))
                    const FeedbackBand(
                      AppFeedback.error(
                        'Impresora fuera del rango vigente. Elige otra.',
                      ),
                      padding: 8,
                    )
                  else if (!controller.stale && !controller.canAct(b))
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        controller.busy
                            ? 'Actualizando. Espera para confirmar.'
                            : 'No se puede confirmar. Revisa la conexión.',
                      ),
                    ),
                  Text(
                    '${board.project} · ${b.label}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 16),
                  if (pick)
                    if (candidates.isEmpty)
                      Text(
                        action == 'personal' && b.generated.isNotEmpty
                            ? 'No hay personal disponible. Un bloque generado requiere personal sin otro trabajo en proceso.'
                            : 'No disponible',
                      )
                    else
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        itemHeight: null,
                        decoration: InputDecoration(
                          labelText: action == 'personal'
                              ? 'Personal'
                              : 'Laptop',
                        ),
                        items: [
                          for (final person in candidates.entries)
                            DropdownMenuItem(
                              value: person.key,
                              child: Text(person.value),
                            ),
                        ],
                        onChanged: (value) => update(() => member = value),
                      ),
                  if (printer)
                    TextFormField(
                      initialValue: number == 0 ? '' : '$number',
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Impresora definitiva',
                        helperText: (controller.board?.printers ?? 0) == 0
                            ? 'No disponible'
                            : '1–${controller.board!.printers}',
                      ),
                      onChanged: (v) => update(
                        () => number = int.tryParse(v, radix: 10) ?? 0,
                      ),
                    ),
                  if (action == 'retirar_laptop')
                    Text('Se retirará la laptop ${board.name(b.laptop)}.'),
                  if ((action == 'laptop' || action == 'retirar_laptop') &&
                      b.generated.isNotEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 16),
                      child: Text(
                        'Se revertirán Generado y la impresora. La etapa actual terminará.',
                      ),
                    ),
                  if (action == 'fin')
                    Text('Finalizar el trabajo de ${board.name(b.worker)}.'),
                  if (action == 'cerrar')
                    const Text(
                      'Tras el cierre no se podrá modificar el bloque.',
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                style: ActionStyles.cancel,
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                style: action == 'retirar_laptop'
                    ? ActionStyles.destructiveFilled
                    : printingButtonStyle(context),
                onPressed:
                    !controller.canAct(b) ||
                        !controller.current(b) ||
                        !controller.board!.offers(b, action) ||
                        member != null &&
                            !controller.validMember(
                              action,
                              member!,
                              board.people[member]!.identity,
                              [b],
                            ) ||
                        pick && (member == null || member == b.laptop) ||
                        printer &&
                            (!controller.validPrinter(number) ||
                                number == b.printer)
                    ? null
                    : () {
                        if (!controller.canAct(b)) return;
                        Navigator.pop(dialog);
                        controller.submit(
                          b,
                          action,
                          member: member ?? '',
                          identity: board.people[member]?.identity ?? '',
                          printer: printer ? number : 0,
                        );
                      },
                child: const Text('Confirmar'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // MenuItemButton invokes its callback after the menu has closed.
    final onPressed = controller.canAct(block) ? () => _open(rowContext) : null;
    return Semantics(
      label: block.label,
      child: primary
          ? FilledButton(
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              onPressed: onPressed,
              child: Text(title, textAlign: TextAlign.center),
            )
          : MenuItemButton(
              style: action == 'retirar_laptop'
                  ? ActionStyles.destructiveText
                  : null,
              onPressed: onPressed,
              child: Text(title),
            ),
    );
  }
}
