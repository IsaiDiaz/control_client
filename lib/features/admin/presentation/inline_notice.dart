import 'package:flutter/material.dart';

class InlineNotice extends StatelessWidget {
  const InlineNotice(
    this.text, {
    super.key,
    this.error = false,
    this.padding = 0,
  });

  final String? text;
  final bool error;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final notice = text == null
        ? null
        : Padding(
            key: ValueKey(text),
            padding: EdgeInsets.symmetric(vertical: padding),
            child: Semantics(
              liveRegion: true,
              child: Text(
                text!,
                style: error
                    ? TextStyle(color: Theme.of(context).colorScheme.error)
                    : null,
              ),
            ),
          );
    if (MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context)) {
      return notice ?? const SizedBox.shrink();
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
          // Only the current notice sets the target height, even during fade-out.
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
          child: notice,
        ),
      ),
    );
  }
}
