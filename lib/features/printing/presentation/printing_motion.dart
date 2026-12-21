import 'package:flutter/material.dart';

bool reducedMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    MediaQuery.accessibleNavigationOf(context);

const printingFade = Duration(milliseconds: 200);

Future<T?> showPrintingDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showDialog<T>(
  context: context,
  useRootNavigator: false,
  animationStyle: reducedMotion(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: printingFade,
          curve: Curves.easeInOut,
          reverseCurve: Curves.easeInOut,
        ),
  builder: builder,
);
