import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 올해(검정)와 작년(회색) 흐름을 겹쳐 그리는 작은 선 그래프.
class Sparkline extends StatelessWidget {
  const Sparkline({
    super.key,
    required this.current,
    required this.previous,
    this.width = 72,
    this.height = 28,
  });

  final List<double> current;
  final List<double> previous;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(width, height),
        painter: _SparklinePainter(current, previous),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter(this.current, this.previous);

  final List<double> current;
  final List<double> previous;

  @override
  void paint(Canvas canvas, Size size) {
    final maxV = [...current, ...previous].fold(0.0, math.max);
    if (maxV <= 0) return;
    final n = math.max(current.length, previous.length);
    if (n < 2) return;
    void line(List<double> values, Color color, double width) {
      if (values.length < 2) return;
      final path = Path();
      for (var i = 0; i < values.length; i++) {
        final x = size.width * i / (n - 1);
        final y = size.height - size.height * (values[i] / maxV);
        i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }

    line(previous, AppColors.muted.withValues(alpha: 0.7), 1.2);
    line(current, AppColors.ink, 1.8);
  }

  @override
  bool shouldRepaint(_SparklinePainter old) =>
      old.current != current || old.previous != previous;
}

/// 그래프 범례 한 칸.
class SparklineLegend extends StatelessWidget {
  const SparklineLegend({super.key, required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 14, height: 2, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: AppColors.muted),
        ),
      ],
    );
  }
}
