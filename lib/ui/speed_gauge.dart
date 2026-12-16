import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models.dart';
import '../units.dart';
import 'theme.dart';

Color stateColor(SpeedState s) {
  switch (s) {
    case SpeedState.ok:
      return AppColors.accent;
    case SpeedState.near:
      return AppColors.warn;
    case SpeedState.over:
      return AppColors.danger;
  }
}

/// Đồng hồ tốc độ dạng cung 270° có vạch giới hạn.
class SpeedGauge extends StatelessWidget {
  const SpeedGauge({
    super.key,
    required this.size,
    required this.speed,
    required this.units,
    required this.limit,
    required this.state,
    required this.hasFix,
  });

  final double size;
  final double speed;
  final Units units;
  final int? limit;
  final SpeedState state;
  final bool hasFix;

  @override
  Widget build(BuildContext context) {
    final color = stateColor(state);
    final maxValue = units.mph ? 120.0 : 200.0;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween<double>(end: speed),
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOut,
            builder: (context, v, _) => CustomPaint(
              size: Size.square(size),
              painter: _GaugePainter(
                value: v,
                maxValue: maxValue,
                limit: limit,
                color: color,
              ),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                hasFix ? speed.round().toString() : '--',
                style: TextStyle(
                  fontSize: size * 0.36,
                  fontWeight: FontWeight.w800,
                  height: 1,
                  color: state == SpeedState.ok ? Colors.white : color,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                units.speedLabel,
                style: TextStyle(
                  fontSize: size * 0.085,
                  color: AppColors.textDim,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
          Positioned(
            left: size * 0.20,
            bottom: size * 0.07,
            child: Text('0', style: _scaleStyle(size)),
          ),
          Positioned(
            right: size * 0.16,
            bottom: size * 0.07,
            child: Text(maxValue.round().toString(), style: _scaleStyle(size)),
          ),
        ],
      ),
    );
  }

  TextStyle _scaleStyle(double size) =>
      TextStyle(fontSize: size * 0.055, color: AppColors.textDim);
}

class _GaugePainter extends CustomPainter {
  _GaugePainter({
    required this.value,
    required this.maxValue,
    required this.limit,
    required this.color,
  });

  final double value;
  final double maxValue;
  final int? limit;
  final Color color;

  static const double _start = 0.75 * math.pi;
  static const double _sweep = 1.5 * math.pi;

  double _frac(double v) {
    final f = v / maxValue;
    if (f < 0) return 0.0;
    if (f > 1) return 1.0;
    return f;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.07;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - stroke * 1.2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = AppColors.border;
    canvas.drawArc(rect, _start, _sweep, false, track);

    final f = _frac(value);
    if (f > 0.003) {
      final glow = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke * 1.5
        ..strokeCap = StrokeCap.round
        ..color = color.withAlpha(70)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
      canvas.drawArc(rect, _start, _sweep * f, false, glow);

      final prog = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color;
      canvas.drawArc(rect, _start, _sweep * f, false, prog);
    }

    final l = limit;
    if (l != null) {
      final a = _start + _sweep * _frac(l.toDouble());
      final dir = Offset(math.cos(a), math.sin(a));
      final tick = Paint()
        ..color = Colors.white
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        center + dir * (radius - stroke * 0.95),
        center + dir * (radius + stroke * 0.95),
        tick,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GaugePainter old) =>
      old.value != value ||
      old.maxValue != maxValue ||
      old.limit != limit ||
      old.color != color;
}

/// Biển giới hạn tốc độ: kiểu Mỹ (chữ nhật) cho mph, kiểu châu Âu/VN (tròn viền đỏ) cho km/h.
class LimitSign extends StatelessWidget {
  const LimitSign({
    super.key,
    required this.limit,
    required this.mph,
    required this.width,
    this.estimated = false,
  });

  final int? limit;
  final bool mph;
  final double width;
  final bool estimated; // true: giá trị ước tính, hiển thị kèm dấu ~

  @override
  Widget build(BuildContext context) {
    final text = limit == null ? '--' : (estimated ? '~$limit' : '$limit');
    if (mph) {
      return Container(
        width: width,
        padding: EdgeInsets.symmetric(vertical: width * 0.07),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(width * 0.12),
          border: Border.all(color: Colors.black, width: 3),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'SPEED\nLIMIT',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.black,
                fontSize: width * 0.14,
                fontWeight: FontWeight.w800,
                height: 1.0,
              ),
            ),
            Text(
              text,
              style: TextStyle(
                color: Colors.black,
                fontSize: width * 0.5,
                fontWeight: FontWeight.w800,
                height: 1.15,
              ),
            ),
          ],
        ),
      );
    }
    return Container(
      width: width,
      height: width,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFD32F2F), width: width * 0.09),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: Colors.black,
          fontSize: width * 0.4,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
