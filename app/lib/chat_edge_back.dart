import 'package:flutter/material.dart';

/// A narrow edge hit target for chat displayed inside the inbox route.
class ChatEdgeBack extends StatelessWidget {
  const ChatEdgeBack({required this.onBack, super.key});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    double distance = 0;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onHorizontalDragStart: (_) => distance = 0,
      onHorizontalDragUpdate: (details) => distance += details.delta.dx,
      onHorizontalDragEnd: (details) {
        if (distance >= 64 ||
            (distance >= 20 && (details.primaryVelocity ?? 0) >= 400)) {
          onBack();
        }
      },
    );
  }
}
