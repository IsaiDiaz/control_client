import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

const mosaicColors = [
  Color(0xFFFFFFFF),
  Color(0xFFE6BD36),
  Color(0xFFC43B42),
  Color(0xFFF5F3ED),
];

const _onLight = [Color(0xFF24569A), Color(0xFFAD8200), Color(0xFFC43B42)];
const _onDark = [Color(0xFF83CAFF), Color(0xFFE6BD36), Color(0xFFFF9696)];

class MosaicLoader extends StatefulWidget {
  const MosaicLoader({super.key, this.background});
  final Color? background;
  @override
  State<MosaicLoader> createState() => _MosaicLoaderState();
}

class _MosaicLoaderState extends State<MosaicLoader> {
  static const _frame = Duration(milliseconds: 16);
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animate =
        !MediaQuery.disableAnimationsOf(context) &&
        !MediaQuery.accessibleNavigationOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (animate) {
      // Request individual frames so an indefinite loader can still settle.
      _timer ??= Timer.periodic(_frame, (_) => setState(() {}));
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final background =
        widget.background ?? Theme.of(context).scaffoldBackgroundColor;
    final brightness = ThemeData.estimateBrightnessForColor(background);
    final colors = brightness == Brightness.dark ? _onDark : _onLight;
    final elapsed = (_timer?.tick ?? 0) * _frame.inMilliseconds;
    final step = elapsed ~/ 400;
    final progress = elapsed % 400 / 400;
    final blend = (1 - math.cos(math.pi * progress)) / 2;
    return Semantics(
      label: 'Cargando',
      liveRegion: true,
      child: ExcludeSemantics(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: 66,
            height: 28,
            child: Row(
              textDirection: TextDirection.ltr,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(colors.length, (index) {
                final wave = step % colors.length == index
                    ? (1 - math.cos(2 * math.pi * progress)) / 2
                    : 0.0;
                return Transform.translate(
                  offset: Offset(0, -6 * wave),
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: Color.lerp(
                        colors[(index - step) % colors.length],
                        colors[(index - step - 1) % colors.length],
                        blend,
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

class MosaicOverlay extends StatelessWidget {
  const MosaicOverlay({
    super.key,
    required this.active,
    required this.child,
    this.message,
  });

  final bool active;
  final Widget child;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    return PopScope(
      canPop: !active,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeFocus(
            excluding: active,
            child: AbsorbPointer(absorbing: active, child: child),
          ),
          if (active)
            BlockSemantics(
              child: ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
                  child: ColoredBox(
                    color: Colors.black38,
                    child: Center(
                      child: Material(
                        color: surface,
                        borderRadius: BorderRadius.circular(12),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              MosaicLoader(background: surface),
                              if (message != null) ...[
                                const SizedBox(height: 12),
                                Text(message!, textAlign: TextAlign.center),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
