import 'dart:async';

import 'package:flutter/material.dart';

/// The last view is a read-only reference, never an authorization cache.
class SyncBarrier extends StatelessWidget {
  const SyncBarrier({
    super.key,
    required this.blocked,
    required this.child,
    this.status,
    this.immediate = false,
    this.connectionLost = false,
  });

  final bool blocked, immediate, connectionLost;
  final Widget child;
  final Widget? status;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ExcludeSemantics(
        excluding: blocked,
        child: ExcludeFocus(
          excluding: blocked,
          child: AbsorbPointer(absorbing: blocked, child: child),
        ),
      ),
      if (blocked)
        Positioned(
          right: 8,
          bottom: 8,
          child: Semantics(
            label: 'Datos sin verificar',
            child: DelayedStatus(
              immediate: connectionLost || immediate,
              placeholder: const SizedBox.square(dimension: 32),
              child: const Material(
                type: MaterialType.circle,
                color: Colors.white,
                child: Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.sync),
                ),
              ),
            ),
          ),
        ),
      if (status != null) DelayedStatus(immediate: immediate, child: status!),
    ],
  );
}

class DelayedStatus extends StatefulWidget {
  const DelayedStatus({
    super.key,
    this.immediate = false,
    this.placeholder = const SizedBox.shrink(),
    required this.child,
  });
  final bool immediate;
  final Widget child, placeholder;

  @override
  State<DelayedStatus> createState() => _DelayedStatusState();
}

class _DelayedStatusState extends State<DelayedStatus> {
  late final Timer timer;

  @override
  void initState() {
    super.initState();
    timer = Timer(const Duration(seconds: 1), () => setState(() {}));
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.immediate || !timer.isActive ? widget.child : widget.placeholder;
}
