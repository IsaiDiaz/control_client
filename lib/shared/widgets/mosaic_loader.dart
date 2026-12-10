import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

const mosaicColors = [
  Color(0xFFFFFFFF),
  Color(0xFFE6BD36),
  Color(0xFFC43B42),
  Color(0xFFF5F3ED),
];

const _loaderColors = [
  Color(0xFF24569A),
  Color(0xFFE6BD36),
  Color(0xFFC43B42),
  Color(0xFFF5F3ED),
];

class MosaicLoader extends StatefulWidget {
  const MosaicLoader({super.key});
  @override
  State<MosaicLoader> createState() => _MosaicLoaderState();
}

class _MosaicLoaderState extends State<MosaicLoader>
    with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..addStatusListener(_onStatus);
  Timer? _pause;
  bool _animate = false;

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _animate) {
      // A short rest separates waves rather than scheduling frames forever.
      _pause = Timer(const Duration(milliseconds: 200), () {
        if (mounted && _animate) _animation.forward(from: 0);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animate =
        !MediaQuery.disableAnimationsOf(context) &&
        !MediaQuery.accessibleNavigationOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (animate == _animate) return;
    _animate = animate;
    _pause?.cancel();
    if (animate) {
      _animation.forward(from: 0);
    } else {
      _animation.stop();
      _animation.value = 0;
    }
  }

  @override
  void dispose() {
    _pause?.cancel();
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Cargando',
    liveRegion: true,
    child: ExcludeSemantics(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: 66,
          height: 28,
          child: AnimatedBuilder(
            animation: _animation,
            builder: (context, _) => Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(4, (index) {
                final phase = ((_animation.value - index * .14) / .58).clamp(
                  0.0,
                  1.0,
                );
                final wave = _animate ? math.sin(phase * math.pi) : 0.0;
                return Transform.translate(
                  offset: Offset(0, -6 * wave),
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: Color.lerp(
                        _loaderColors[index],
                        _loaderColors[(index + 1) % 4],
                        wave,
                      ),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: const Color(0xFFD7DDE1)),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    ),
  );
}
