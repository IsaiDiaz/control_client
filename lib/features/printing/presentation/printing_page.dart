import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notices.dart';
import '../../../core/app_providers.dart';
import '../../../shared/widgets/feedback_band.dart';
import '../../../shared/widgets/mosaic_loader.dart';
import '../../../shared/widgets/sync_barrier.dart';
import '../../access/application/access_controller.dart';
import '../application/printing_controller.dart';
import '../data/printing_models.dart';
import '../data/printing_service.dart';
import 'printing_row.dart';
import 'load_assignment_page.dart';
import 'printing_mosaics.dart';
import 'printing_motion.dart';
import 'printing_supervision.dart';

class PrintingPage extends ConsumerStatefulWidget {
  const PrintingPage({
    super.key,
    required this.service,
    required this.active,
    this.session,
  });
  final PrintingService service;
  final SessionKey? session;
  final bool active;
  @override
  ConsumerState<PrintingPage> createState() => _PrintingPageState();
}

class _PrintingPageState extends ConsumerState<PrintingPage> {
  late PrintingController c;

  void _start() {
    // Outlives this page: a late answer may come after it is gone.
    final notices = ref.read(noticeProvider.notifier);
    final session = widget.session;
    c = PrintingController(
      widget.service,
      (message) {
        if (mounted && widget.active) notices.success(message);
      },
      platform: ref.read(platformProvider),
      lateProblem: (message) => notices.problem(message, session: session),
    )..addListener(_checkView);
    c.connection(widget.active);
  }

  void _checkView() {
    if (c.board?.canSupervise != true) c.supervising = false;
  }

  @override
  void initState() {
    super.initState();
    _start();
    final session = widget.session;
    if (session != null) {
      // Invalidate even a submit awaiting local storage before the next frame.
      ref.listenManual(accessProvider(session), (_, access) {
        if (!access.known &&
            (c.online || access.disconnected && !c.connectionLost)) {
          c.connection(false, lost: access.disconnected);
        }
      });
    }
  }

  @override
  void didUpdateWidget(PrintingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (c.service.project != widget.service.project ||
        c.service.user != widget.service.user ||
        c.service.client != widget.service.client) {
      c.dispose();
      _start();
    } else if (c.online != widget.active) {
      c.connection(widget.active);
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      if (!widget.active && widget.session == null) {
        return const SizedBox.shrink();
      }
      final board = c.board;
      if (board == null) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (c.distributing)
              BackButton(onPressed: () => c.distribution(false)),
            _Refresh(c),
            if (c.synchronizing)
              Semantics(
                liveRegion: true,
                child: const Text('Cargando Impresión…'),
              )
            else if (widget.active && c.stale && !c.syncFailed)
              DelayedStatus(child: Text(c.syncMessage))
            else
              FeedbackBand(c.feedback, padding: 8),
          ],
        );
      }
      final paused = widget.active && c.stale;
      return SyncBarrier(
        blocked: paused,
        connectionLost: c.connectionLost,
        immediate: c.syncFailed,
        status: paused
            ? Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: c.synchronizing
                        ? const _SyncProgress()
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Semantics(
                                liveRegion: true,
                                child: Text(c.syncMessage),
                              ),
                              _Refresh(c),
                            ],
                          ),
                  ),
                ),
              )
            : null,
        child: _PrintingScope(
          key: ValueKey((
            c,
            board.actor,
            board.role,
            c.distributing,
            c.grantRevision,
          )),
          child: _Sheet(c, board),
        ),
      );
    },
  );
}

// The dialog and its dropdown belong to this grant, never the app navigator.
class _PrintingScope extends StatefulWidget {
  const _PrintingScope({super.key, required this.child});
  final Widget child;

  @override
  State<_PrintingScope> createState() => _PrintingScopeState();
}

class _PrintingScopeState extends State<_PrintingScope> {
  final navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) => NavigatorPopHandler<Object?>(
    onPopWithResult: (result) => navigator.currentState?.pop(result),
    child: Navigator(
      key: navigator,
      pages: [
        MaterialPage<void>(
          child: Material(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: FocusTraversalGroup(
              policy: WidgetOrderTraversalPolicy(),
              child: widget.child,
            ),
          ),
        ),
      ],
      onDidRemovePage: (_) {},
    ),
  );
}

class _SyncProgress extends StatelessWidget {
  const _SyncProgress();

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: const Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      children: [MosaicLoader(), Text('Sincronizando Impresión…')],
    ),
  );
}

class _Refresh extends StatelessWidget {
  const _Refresh(this.c, {this.compact = false});
  final PrintingController c;
  final bool compact;

  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    runSpacing: 16,
    children: [
      if (compact)
        IconButton.outlined(
          style: IconButton.styleFrom(
            minimumSize: const Size.square(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          tooltip: 'Actualizar',
          onPressed: c.busy ? null : c.refresh,
          icon: const Icon(Icons.refresh),
        )
      else
        OutlinedButton.icon(
          onPressed: c.busy ? null : c.refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('Actualizar'),
        ),
      if (c.busy && c.board == null)
        const MosaicLoader()
      else if (c.busy && !c.stale)
        DelayedStatus(
          immediate: c.feedbackBlock != null,
          child: c.feedbackBlock == null
              ? const _SyncProgress()
              : const MosaicLoader(),
        ),
    ],
  );
}

class _Navigation extends StatelessWidget {
  const _Navigation(this.c, this.board);
  final PrintingController c;
  final PrintBoard board;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final blue = theme.colorScheme.primary;
    final destination = OutlinedButton.styleFrom(foregroundColor: blue)
        .copyWith(
          side: WidgetStateBorderSide.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? null
                : BorderSide(color: blue),
          ),
        );
    Widget current(String title) => Semantics(
      container: true,
      header: true,
      liveRegion: true,
      child: Text(title, style: theme.textTheme.titleMedium),
    );
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 16,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(board.project, style: theme.textTheme.titleLarge),
            ),
            const SizedBox(width: 12),
            SizedBox(
              height: 28,
              child: VerticalDivider(
                width: 1,
                color: theme.colorScheme.outline,
              ),
            ),
          ],
        ),
        if (c.distributing || c.supervising) ...[
          TextButton.icon(
            style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
            onPressed: c.distributing
                ? c.busy
                      ? null
                      : () => c.distribution(false)
                : () => c.showSupervision(false),
            icon: const Icon(Icons.arrow_back),
            label: const Text('Planilla'),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.chevron_right),
              Flexible(
                child: current(
                  c.distributing ? 'Asignador de carga' : 'Supervisión',
                ),
              ),
            ],
          ),
        ] else ...[
          current('Planilla'),
          if (c.canDistribute)
            OutlinedButton.icon(
              style: destination,
              onPressed: c.busy ? null : () => c.distribution(true),
              icon: const Icon(Icons.laptop),
              label: const Text('Asignador de carga'),
            ),
          if (board.canSupervise)
            OutlinedButton.icon(
              style: destination,
              onPressed: () => c.showSupervision(true),
              icon: const Icon(Icons.grid_view),
              label: const Text('Supervisión'),
            ),
        ],
      ],
    );
  }
}

class _Filters extends StatelessWidget {
  const _Filters(this.c, this.compact);
  final PrintingController c;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget filter(String label, bool selected, VoidCallback toggle) =>
        Semantics(
          checked: selected,
          child: TextButton.icon(
            style: TextButton.styleFrom(
              minimumSize: const Size(64, 48),
              foregroundColor: selected ? colors.primary : colors.onSurface,
              backgroundColor: selected ? colors.primaryContainer : null,
            ),
            icon: Icon(
              selected ? Icons.check_box : Icons.check_box_outline_blank,
            ),
            label: Text(label),
            onPressed: toggle,
          ),
        );
    return Wrap(
      spacing: 8,
      runSpacing: 16,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        filter(
          'Ocultar completados',
          c.hideCompleted,
          () => c.filter(hideCompleted: !c.hideCompleted),
        ),
        if (!c.distributing && c.board!.role != 'LAPTOP')
          filter('Mis trabajos', c.mine, () => c.filter(mine: !c.mine)),
        _Refresh(c, compact: compact),
      ],
    );
  }
}

class _Sheet extends StatefulWidget {
  const _Sheet(this.c, this.board);
  final PrintingController c;
  final PrintBoard board;

  @override
  State<_Sheet> createState() => _SheetState();
}

class _SheetState extends State<_Sheet> {
  PrintingController get c => widget.c;
  PrintBoard get board => widget.board;
  final _header = ScrollController();
  final _list = ScrollController();

  @override
  void dispose() {
    _header.dispose();
    _list.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = c.visible;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    Widget scroll(ScrollController controller, Widget child) {
      if (scale <= 1.25) return child;
      return ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: Scrollbar(
          controller: controller,
          thumbVisibility: true,
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: child,
          ),
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1720),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: MediaQuery.sizeOf(context).width < 1150 ? 16 : 24,
            vertical: MediaQuery.sizeOf(context).height < 700 ? 6 : 10,
          ),
          child: LayoutBuilder(
            builder: (context, size) {
              final wide = size.maxWidth >= 960 * scale;
              final compact = size.maxWidth < 1100 * scale;
              final controls = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 24,
                    runSpacing: 16,
                    children: [_Navigation(c, board), _Filters(c, compact)],
                  ),
                  SizedBox(height: compact ? 6 : 10),
                  MaterialSelectors(c),
                  const SizedBox(height: 6),
                ],
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: size.maxHeight * (scale > 1.25 ? .40 : .61),
                    ),
                    child: scroll(
                      _header,
                      SingleChildScrollView(
                        controller: _header,
                        child: controls,
                      ),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: size.maxHeight * .22,
                    ),
                    child: SingleChildScrollView(
                      key: ValueKey(c.visibleFeedback),
                      primary: false,
                      child: Column(
                        children: [
                          FeedbackBand(c.visibleFeedback, padding: 8),
                          for (final entry in c.pending.entries)
                            _uncertain(entry.key, entry.value),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Card(
                      clipBehavior: Clip.antiAlias,
                      // Solo entra la vista vigente: nunca retener la anterior.
                      child: TweenAnimationBuilder<double>(
                        key: ValueKey((c.supervising, c.category)),
                        tween: Tween(begin: 0.0, end: 1.0),
                        curve: Curves.easeInOut,
                        duration: reducedMotion(context)
                            ? Duration.zero
                            : printingFade,
                        builder: (context, opacity, child) => Opacity(
                          opacity: reducedMotion(context) ? 1 : opacity,
                          child: child,
                        ),
                        child: c.distributing
                            ? LoadAssignmentPage(
                                key: ValueKey((c.category, c.hideCompleted)),
                                controller: c,
                              )
                            : c.supervising
                            ? PrintingSupervision(c)
                            : Column(
                                children: [
                                  if (wide && size.maxHeight > 480 * scale)
                                    const PrintingHeader(),
                                  Expanded(
                                    child: rows.isEmpty
                                        ? const Center(
                                            child: Text('Sin tareas visibles.'),
                                          )
                                        : scroll(_list, _rows(rows, wide)),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _rows(List<PrintBlock> rows, bool wide) {
    Widget row(int i) => PrintingRow(
      key: ValueKey(rows[i].id),
      controller: c,
      board: board,
      block: rows[i],
      wide: wide,
    );
    final index = rows.indexWhere((b) => b.id == c.anchor);
    if (index < 0) {
      return ListView.builder(
        controller: _list,
        key: PageStorageKey(c.category),
        itemCount: rows.length,
        itemBuilder: (_, i) => row(i),
      );
    }
    // Anchor the viewport to the actual row; preceding rows grow upwards at their own heights.
    const center = ValueKey('located');
    return CustomScrollView(
      controller: _list,
      key: ValueKey(c.anchor),
      center: center,
      slivers: [
        SliverList.builder(
          itemCount: index,
          itemBuilder: (_, i) => row(index - i - 1),
        ),
        SliverList.builder(
          key: center,
          itemCount: rows.length - index,
          itemBuilder: (_, i) => row(index + i),
        ),
      ],
    );
  }

  Widget _uncertain(String operation, String block) {
    final row = board.byId[block];
    return FeedbackBand(
      AppFeedback.uncertain(
        'Resultado por verificar · ${row?.label ?? board.project} · $operation. Actualiza o solicita revisión administrativa. No repitas la acción.',
      ),
      padding: 8,
    );
  }
}
