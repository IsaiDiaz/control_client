import 'package:flutter/material.dart';

import '../../core/feedback.dart';
import '../../core/theme/app_theme.dart';

export '../../core/feedback.dart';

/// Resultado en línea, sobre el contenido al que se refiere. `null` no pinta
/// nada. El aviso incierto nunca se puede cerrar: la persona debe comprobar.
class FeedbackBand extends StatelessWidget {
  const FeedbackBand(
    this.feedback, {
    super.key,
    this.onDismiss,
    this.padding = 0,
  });

  final AppFeedback? feedback;
  final VoidCallback? onDismiss;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final current = feedback;
    final band = current == null
        ? null
        : Padding(
            key: ValueKey(current),
            padding: EdgeInsets.symmetric(vertical: padding),
            child: _Band(
              current,
              onDismiss: current.kind == FeedbackKind.uncertain
                  ? null
                  : onDismiss,
            ),
          );
    if (MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context)) {
      return band ?? const SizedBox.shrink();
    }
    return ClipRect(
      child: AnimatedSize(
        alignment: Alignment.topLeft,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          switchInCurve: Curves.easeInOut,
          switchOutCurve: Curves.easeInOut,
          transitionBuilder: (child, opacity) => FadeTransition(
            opacity: opacity,
            alwaysIncludeSemantics: true,
            child: child,
          ),
          // Only the current band sets the target height, even during fade-out.
          layoutBuilder: (current, previous) => Stack(
            clipBehavior: Clip.none,
            fit: StackFit.passthrough,
            children: [
              if (previous.isNotEmpty)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: ExcludeSemantics(child: previous.last),
                ),
              current ?? const SizedBox.shrink(),
            ],
          ),
          child: band,
        ),
      ),
    );
  }
}

class _Band extends StatelessWidget {
  const _Band(this.feedback, {this.onDismiss});

  final AppFeedback feedback;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final (accent, container, icon, iconColor, label) = switch (feedback.kind) {
      FeedbackKind.success => (
        FeedbackColors.success,
        FeedbackColors.successContainer,
        Icons.check_circle_outline,
        FeedbackColors.success,
        'Hecho',
      ),
      FeedbackKind.error => (
        FeedbackColors.error,
        FeedbackColors.errorContainer,
        Icons.error_outline,
        FeedbackColors.error,
        'No aplicado',
      ),
      FeedbackKind.uncertain => (
        FeedbackColors.uncertain,
        FeedbackColors.uncertainContainer,
        Icons.help_outline,
        FeedbackColors.onContainer,
        'Resultado por verificar',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: Container(
        decoration: BoxDecoration(
          color: container,
          borderRadius: BorderRadius.circular(8),
          border: Border(left: BorderSide(color: accent, width: 4)),
        ),
        padding: EdgeInsets.fromLTRB(12, 10, onDismiss == null ? 12 : 0, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(icon, size: 20, color: iconColor, semanticLabel: label),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                feedback.text,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: FeedbackColors.onContainer,
                ),
              ),
            ),
            if (onDismiss != null)
              IconButton(
                tooltip: 'Cerrar aviso',
                onPressed: onDismiss,
                icon: const Icon(Icons.close),
                color: FeedbackColors.onContainer,
              ),
          ],
        ),
      ),
    );
  }
}
