import 'dart:math' as math;
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';

/// Keeps the Navigator, including overlays, in the largest usable pane.
class AdaptiveViewport extends StatelessWidget {
  const AdaptiveViewport({required this.child, super.key});

  final Widget child;
  static const double maxWidth = 1200;

  static Rect _pane(MediaQueryData media) {
    final bounds = Offset.zero & media.size;
    var panes = [bounds];
    for (final feature in media.displayFeatures) {
      final split =
          feature.type == DisplayFeatureType.hinge ||
          (feature.type == DisplayFeatureType.fold &&
              feature.state == DisplayFeatureState.postureHalfOpened);
      if (!split) continue;
      final seam = feature.bounds;
      panes = [
        for (final pane in panes)
          if (seam.top <= pane.top &&
              seam.bottom >= pane.bottom &&
              seam.left > pane.left &&
              seam.right < pane.right) ...[
            Rect.fromLTRB(pane.left, pane.top, seam.left, pane.bottom),
            Rect.fromLTRB(seam.right, pane.top, pane.right, pane.bottom),
          ] else if (seam.left <= pane.left &&
              seam.right >= pane.right &&
              seam.top > pane.top &&
              seam.bottom < pane.bottom) ...[
            Rect.fromLTRB(pane.left, pane.top, pane.right, seam.top),
            Rect.fromLTRB(pane.left, seam.bottom, pane.right, pane.bottom),
          ] else
            pane,
      ];
    }
    return panes.reduce(
      (first, next) =>
          next.width * next.height > first.width * first.height ? next : first,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final media = MediaQuery.of(context).copyWith(size: constraints.biggest);
      final pane = _pane(media);
      final left = math.max(pane.left, media.viewPadding.left);
      final right = math.min(
        pane.right,
        media.size.width - media.viewPadding.right,
      );
      final safePane = right > left
          ? Rect.fromLTRB(left, pane.top, right, pane.bottom)
          : pane;
      final width = math.min(safePane.width, maxWidth);
      final rect = Rect.fromCenter(
        center: safePane.center,
        width: width,
        height: pane.height,
      );
      final margins = EdgeInsets.fromLTRB(
        rect.left,
        rect.top,
        media.size.width - rect.right,
        media.size.height - rect.bottom,
      );
      final cropped = media.removeDisplayFeatures(rect);
      return ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Padding(
          padding: margins,
          child: ClipRect(
            child: MediaQuery(
              data: cropped.copyWith(
                size: rect.size,
                displayFeatures: [
                  for (final feature in cropped.displayFeatures)
                    DisplayFeature(
                      bounds: feature.bounds
                          .intersect(rect)
                          .shift(-rect.topLeft),
                      type: feature.type,
                      state: feature.state,
                    ),
                ],
                systemGestureInsets: EdgeInsets.fromLTRB(
                  math.max(0.0, media.systemGestureInsets.left - margins.left),
                  math.max(0.0, media.systemGestureInsets.top - margins.top),
                  math.max(
                    0.0,
                    media.systemGestureInsets.right - margins.right,
                  ),
                  math.max(
                    0.0,
                    media.systemGestureInsets.bottom - margins.bottom,
                  ),
                ),
              ),
              child: child,
            ),
          ),
        ),
      );
    },
  );
}

/// Gives reading and input surfaces a consistent width on larger screens.
class AdaptiveContent extends StatelessWidget {
  const AdaptiveContent({required this.child, this.maxWidth = 760, super.key});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

/// Builds rows lazily. Cards can grow with text scale and wrapping.
class AdaptiveCardSliver extends StatelessWidget {
  const AdaptiveCardSliver({
    required this.itemCount,
    required this.itemBuilder,
    this.maxColumns = 3,
    this.rowSpacing = 14,
    super.key,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final int maxColumns;
  final double rowSpacing;
  static const double _gap = 14;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) {
      final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
      final minCardWidth = 250 * textScale.clamp(1.0, 2.0);
      final columns =
          ((constraints.crossAxisExtent + _gap) / (minCardWidth + _gap))
              .floor()
              .clamp(1, maxColumns);
      return SliverList.builder(
        itemCount: (itemCount + columns - 1) ~/ columns,
        itemBuilder: (context, row) {
          final first = row * columns;
          return Padding(
            padding: EdgeInsets.only(
              bottom: first + columns < itemCount ? rowSpacing : 0,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < columns; i++) ...[
                  if (i != 0) const SizedBox(width: _gap),
                  Expanded(
                    child: first + i < itemCount
                        ? itemBuilder(context, first + i)
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          );
        },
      );
    },
  );
}
