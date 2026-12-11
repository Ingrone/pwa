import 'package:flutter/material.dart';

class PageIndicatorWidget extends StatelessWidget {
  final int count;
  final int currentIndex;
  final int activeCount;
  final double spacing;
  final double activeSize;
  final double inactiveSize;
  final Color activeColor;
  final Color inactiveColor;

  const PageIndicatorWidget({
    this.count = 1,
    this.currentIndex = 0,
    this.activeCount = 1,
    this.spacing = 2.5,
    this.activeSize = 8,
    this.inactiveSize = 6,
    this.activeColor = Colors.blue,
    this.inactiveColor = Colors.grey,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(
        count,
        (index) {
          final active =
              index >= currentIndex && index < currentIndex + activeCount;
          return Container(
            margin: EdgeInsets.symmetric(horizontal: spacing),
            child: Container(
              width: active ? activeSize : inactiveSize,
              height: active ? activeSize : inactiveSize,
              decoration: BoxDecoration(
                color: active ? activeColor : inactiveColor,
                borderRadius: BorderRadius.circular(6.0),
              ),
            ),
          );
        },
      ),
    );
  }
}
