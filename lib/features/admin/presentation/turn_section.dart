import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notices.dart';
import '../../../shared/widgets/confirmation_dialog.dart';
import '../../../shared/widgets/mosaic_loader.dart';
import '../application/turn_controller.dart';
import '../data/turn_service.dart';
import 'inline_notice.dart';

class TurnSection extends StatefulWidget {
  const TurnSection({
    super.key,
    required this.service,
    required this.onDraft,
    required this.enabled,
    this.allowGeneration = false,
    this.afterImport,
  });
  final TurnService service;
  final ValueChanged<bool> onDraft;
  final bool enabled;
  final bool allowGeneration;
  final String? afterImport;

  @override
  State<TurnSection> createState() => _TurnSectionState();
}

class _TurnSectionState extends State<TurnSection> {
  static const _numbers = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
  );
  late final c = TurnController(widget.service);
  late bool open = widget.afterImport != null;
  static const _resize = Duration(milliseconds: 300);
  static const _fade = Duration(milliseconds: 200);
  bool get _reduced =>
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.accessibleNavigationOf(context);

  @override
  void initState() {
    super.initState();
    if (open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _run(c.load(propose: widget.afterImport == 'cargar'));
        Scrollable.ensureVisible(context);
      });
    }
  }

  void _update() {
    setState(() {});
    widget.onDraft(c.dirty || c.busy);
  }

  Future<void> _run(Future<void> operation) async {
    _update();
    await operation;
    if (mounted) _update();
  }

  Future<void> _save() async {
    final confirmed = await c.save();
    if (!confirmed || !mounted || widget.service.project != c.service.project) {
      return;
    }
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(noticeProvider.notifier).success('Turnos guardados.');
  }

  bool get _current =>
      mounted &&
      widget.enabled &&
      widget.allowGeneration &&
      widget.service.project == c.service.project &&
      widget.service.canWrite?.call() != false;

  Future<void> _generate() async {
    if (!_current || c.busy || c.dirty) return;
    final confirmed = await c.generate((preview) async {
      if (!_current) return false;
      const labels = {
        'IMPRESION_SOBRES': 'Sobres',
        'IMPRESION_ORIGINAL': 'Original',
        'IMPRESION_COPIA': 'Copia',
        'IMPRESION_PREGUNTAS': 'Preguntas',
      };
      final accepted = await showConfirmationDialog(
        context: context,
        title: 'Generar bloques',
        content: [
          'Proyecto: ${preview.project}',
          'Turnos: ${preview.turns.join(', ')}',
          '',
          for (final entry in preview.counts.entries)
            '${labels[entry.key] ?? entry.key}: ${entry.value}',
          'Total de bloques nuevos: ${preview.total}',
          '',
          'Los turnos con bloques ya no se podrán editar.',
        ].join('\n'),
        cancelLabel: 'Cancelar',
        confirmLabel: 'Confirmar',
      );
      return accepted == true && _current;
    });
    if (!confirmed || !mounted || !_current) return;
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(noticeProvider.notifier).success('Bloques generados.');
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled && !c.busy;
    final theme = Theme.of(context);
    return FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 32),
          Semantics(
            expanded: open,
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: !enabled
                  ? null
                  : () {
                      setState(() => open = !open);
                      if (open && !c.dirty) _run(c.load());
                    },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.dirty ? 'Turnos · Sin guardar' : 'Turnos',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    Icon(
                      open ? Icons.expand_less : Icons.expand_more,
                      color: theme.colorScheme.primary,
                    ),
                  ],
                ),
              ),
            ),
          ),
          _body(enabled),
          if (widget.allowGeneration) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: enabled && !c.dirty ? () => _run(_generate()) : null,
              icon: const Icon(Icons.play_arrow),
              label: const Text('Generar bloques'),
            ),
            if (c.generating && !open) const Center(child: MosaicLoader()),
            InlineNotice(
              c.blockError,
              padding: 8,
              error: c.blockError != TurnController.noNewBlocks,
            ),
          ],
        ],
      ),
    );
  }

  Widget _body(bool enabled) {
    final theme = Theme.of(context);
    if (!open && (_reduced || c.saved == null && c.notice == null)) {
      return const SizedBox.shrink();
    }
    final body = Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (c.busy) const Center(child: MosaicLoader()),
          if (c.notice != null)
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  c.notice!,
                  style: TextStyle(
                    color: c.saved == null
                        ? theme.colorScheme.error
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          if (c.saved case final saved?)
            if (saved.seats.isEmpty)
              const Text('Carga la BASE para definir turnos.')
            else
              ..._editor(saved, enabled),
        ],
      ),
    );
    if (_reduced) return body;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: open ? 1 : 0),
      duration: _resize,
      curve: Curves.easeInOut,
      child: ExcludeFocus(
        excluding: !open,
        child: ExcludeSemantics(
          excluding: !open,
          child: IgnorePointer(
            ignoring: !open,
            child: AnimatedOpacity(
              opacity: open ? 1 : 0,
              duration: _fade,
              curve: Curves.easeInOut,
              child: body,
            ),
          ),
        ),
      ),
      builder: (_, height, child) => height == 0 && !open
          ? const SizedBox.shrink()
          : ClipRect(
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: height,
                child: child,
              ),
            ),
    );
  }

  List<Widget> _editor(TurnSnapshot saved, bool enabled) {
    final coverage = c.coverage;
    final byOrder = {for (final row in c.rows) row.order: row};
    final free = [
      for (var n = 1; n <= saved.limit; n++)
        if (!byOrder.containsKey(n)) n,
    ];
    final theme = Theme.of(context);
    final error = theme.colorScheme.error;
    return [
      DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 16,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text('Butacas: ${saved.seats.first} – ${saved.seats.last}'),
              Text('Turnos: ${c.rows.length}/${saved.limit}'),
            ],
          ),
        ),
      ),
      for (var n = 1; n <= saved.limit; n++)
        _slot(n, byOrder[n], coverage.counts[n] ?? 0, enabled),
      const SizedBox(height: 16),
      if (c.validation case final message?)
        Semantics(
          liveRegion: true,
          child: Text(message, style: TextStyle(color: error)),
        )
      else if (coverage.missing.isNotEmpty) ...[
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(width: 4, color: theme.colorScheme.secondary),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sin cobertura: ${coverage.missing.length}. No se podrá generar hasta cubrirlas.',
                ),
                const SizedBox(height: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 100),
                  child: SingleChildScrollView(
                    primary: false,
                    child: SelectableText(coverage.missing.join(', ')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
      if (c.validation != null || coverage.missing.isNotEmpty)
        const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        runSpacing: 16,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (free.length > 1 && free.first <= (c.rows.lastOrNull?.order ?? 0))
            PopupMenuButton<int>(
              enabled: enabled,
              onSelected: (n) {
                c.add(n);
                _update();
              },
              itemBuilder: (_) => [
                for (final n in free)
                  PopupMenuItem(value: n, child: Text('Turno $n')),
              ],
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  border: Border.all(color: theme.colorScheme.outline),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text('Añadir turno'),
              ),
            )
          else
            OutlinedButton(
              onPressed: !enabled || free.isEmpty
                  ? null
                  : () {
                      c.add(free.first);
                      _update();
                    },
              child: const Text('Añadir turno'),
            ),
          TextButton(
            onPressed: !enabled || !c.dirty
                ? null
                : () {
                    c.cancel();
                    _update();
                  },
            style: TextButton.styleFrom(
              foregroundColor: error,
              minimumSize: const Size(64, 48),
            ),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: !enabled || !c.dirty || c.validation != null
                ? null
                : () => _run(_save()),
            child: const Text('Guardar turnos'),
          ),
        ],
      ),
    ];
  }

  Widget _slot(int order, TurnDraft? row, int count, bool enabled) {
    final child = row == null
        ? const SizedBox.shrink()
        : _row(row, count, enabled);
    if (_reduced) return child;
    return AnimatedSize(
      key: ValueKey(order),
      duration: _resize,
      alignment: Alignment.topCenter,
      curve: Curves.easeInOut,
      child: row == null
          ? child
          : TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: _fade,
              curve: Curves.easeInOut,
              builder: (_, opacity, child) =>
                  Opacity(opacity: opacity, child: child),
              child: child,
            ),
    );
  }

  Widget _row(TurnDraft row, int count, bool enabled) {
    final theme = Theme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return LayoutBuilder(
      key: ObjectKey(row),
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 520 * scale;
        final stacked = constraints.maxWidth < 268 * scale;
        final order = Text(
          'Turno ${row.order}',
          style: theme.textTheme.titleSmall,
        );
        final status = Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              count == 1 ? '1 butaca' : '$count butacas',
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium,
            ),
            Text(
              row.locked ? 'Con bloques' : 'Editable',
              textAlign: TextAlign.end,
              style: theme.textTheme.bodySmall,
            ),
          ],
        );
        final remove = IconButton(
          tooltip: 'Eliminar turno ${row.order}',
          color: theme.colorScheme.error,
          icon: const Icon(Icons.delete_outline),
          onPressed: !enabled || row.locked
              ? null
              : () {
                  c.remove(row);
                  _update();
                },
        );
        final fields = Flex(
          direction: stacked ? Axis.vertical : Axis.horizontal,
          crossAxisAlignment: stacked
              ? CrossAxisAlignment.stretch
              : CrossAxisAlignment.center,
          spacing: 16,
          children: [
            for (final start in [true, false])
              if (stacked)
                _field(row, start, enabled)
              else
                Expanded(child: _field(row, start, enabled)),
          ],
        );
        return Column(
          children: [
            const SizedBox(height: 12),
            if (wide)
              Row(
                spacing: 8,
                children: [
                  SizedBox(width: 72 * scale, child: order),
                  Expanded(child: fields),
                  SizedBox(width: 108 * scale, child: status),
                  remove,
                ],
              )
            else ...[
              Row(
                spacing: 8,
                children: [
                  Expanded(child: order),
                  Expanded(child: status),
                  remove,
                ],
              ),
              const SizedBox(height: 8),
              fields,
            ],
            const SizedBox(height: 12),
            const Divider(height: 1),
          ],
        );
      },
    );
  }

  Widget _field(TurnDraft row, bool start, bool enabled) {
    final value = start ? row.start : row.end;
    final label = start ? 'Inicio' : 'Final';
    final decoration = InputDecoration(
      labelText: label,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    );
    return Semantics(
      label: 'Turno ${row.order}',
      child: row.locked
          ? InputDecorator(
              decoration: decoration.copyWith(
                fillColor: Theme.of(context).scaffoldBackgroundColor,
              ),
              child: Text(value, textAlign: TextAlign.end, style: _numbers),
            )
          : _TurnInput(
              key: ValueKey((row, start, c.revision)),
              value: value,
              enabled: enabled,
              decoration: decoration,
              onChanged: (s) {
                c.edit(row, start: start, value: s);
                _update();
              },
            ),
    );
  }
}

class _TurnInput extends StatefulWidget {
  const _TurnInput({
    super.key,
    required this.value,
    required this.enabled,
    required this.decoration,
    required this.onChanged,
  });
  final String value;
  final bool enabled;
  final InputDecoration decoration;
  final ValueChanged<String> onChanged;

  @override
  State<_TurnInput> createState() => _TurnInputState();
}

class _TurnInputState extends State<_TurnInput> {
  late final controller = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(_TurnInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only a programmatic cut changes the text outside this field's editor.
    if (controller.text != widget.value) {
      controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    enabled: widget.enabled,
    decoration: widget.decoration,
    style: _TurnSectionState._numbers,
    textAlign: TextAlign.end,
    textInputAction: TextInputAction.next,
    keyboardType: const TextInputType.numberWithOptions(signed: true),
    onChanged: widget.onChanged,
  );
}
