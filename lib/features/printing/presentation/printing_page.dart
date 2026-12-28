import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notices.dart';
import '../../../core/app_providers.dart';
import '../../../shared/widgets/feedback_band.dart';
import '../../../shared/widgets/mosaic_loader.dart';
import '../../../shared/widgets/section_nav.dart';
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
    this.projectSelector,
  });
  final PrintingService service;

  /// Takes the place of the project name for whoever can change project.
  final Widget? projectSelector;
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
    if (c.board?.canSupervise == false) c.supervising = false;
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
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: c.busy ? null : () => c.show(PrintView.sheet),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Volver a Planilla'),
                ),
              ),
            if (widget.projectSelector case final selector?)
              Align(alignment: Alignment.centerLeft, child: selector),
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
          child: _Sheet(c, board, widget.projectSelector),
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
  const _Navigation(this.c, this.board, this.projectSelector);
  final PrintingController c;
  final PrintBoard board;
  final Widget? projectSelector;

  @override
  Widget build(BuildContext context) {
    SectionNavItem<PrintView> item(PrintView view, String title) =>
        SectionNavItem(
          view,
          title,
          // Entering or leaving the assigner loads another board.
          enabled:
              !c.busy || (view == PrintView.distribution) == c.distributing,
        );
    final items = [
      item(PrintView.sheet, 'Planilla'),
      if (c.canDistribute) item(PrintView.distribution, 'Asignador de carga'),
      if (board.canSupervise) item(PrintView.supervision, 'Supervisión'),
    ];
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 16,
      children: [
        projectSelector ??
            Text(board.project, style: Theme.of(context).textTheme.titleLarge),
        if (items.length > 1)
          IntrinsicWidth(
            child: SectionNav(
              direction: Axis.horizontal,
              selected: c.view,
              onSelect: c.show,
              items: items,
            ),
          ),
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
  const _Sheet(this.c, this.board, this.projectSelector);
  final PrintingController c;
  final PrintBoard board;
  final Widget? projectSelector;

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
                    children: [
                      _Navigation(c, board, widget.projectSelector),
                      _Filters(c, compact),
                    ],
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
