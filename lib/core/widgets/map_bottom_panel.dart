import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Keeps a map panel above Android's navigation area and lets it scroll when
/// the available height shrinks (small screens, large text or the keyboard).
class MapBottomPanel extends StatelessWidget {
  static const wideMinWidth = 840.0;
  static const widePanelWidth = 440.0;

  static double sideInsetOf(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= wideMinWidth ? widePanelWidth : 0;

  const MapBottomPanel({
    super.key,
    required this.child,
    this.horizontalMargin = 0,
    this.bottomMargin = 0,
    this.includeSystemBottomInset = true,
  });

  final Widget child;
  final double horizontalMargin;
  final double bottomMargin;
  final bool includeSystemBottomInset;

  @override
  Widget build(BuildContext context) {
    final systemBottomInset = includeSystemBottomInset
        ? MediaQuery.viewPaddingOf(context).bottom
        : 0.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= wideMinWidth;
        final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
        final maxHeight = !constraints.hasBoundedHeight || wide || keyboardOpen
            ? constraints.maxHeight
            : constraints.maxHeight -
                math.min(100.0, constraints.maxHeight * .23);
        return Align(
          alignment: wide ? Alignment.bottomRight : Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: wide ? widePanelWidth : 560,
              maxHeight: maxHeight,
            ),
            child: SizedBox(
              width: constraints.maxWidth,
              child: SingleChildScrollView(
                reverse: true,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                  horizontalMargin,
                  0,
                  horizontalMargin,
                  bottomMargin + systemBottomInset,
                ),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}
