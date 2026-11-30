import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// "Liquid glass" surface: the content behind is blurred and made more
/// vivid, a thin milky tint keeps text readable, a light rim catches the
/// light on the top-left edge and a soft highlight sits on the top half.
class LiquidGlass extends StatelessWidget {
  const LiquidGlass({
    super.key,
    required this.radius,
    required this.child,
    this.tint = const Color(0x8CFFFFFF),
    this.blur = 14,
    this.saturation = 1.8,
    this.shadow = true,
  });

  final double radius;
  final Widget child;

  /// Fill laid over the blurred backdrop; its alpha sets how frosted it looks.
  final Color tint;
  final double blur;

  /// 1 keeps backdrop colours as they are; higher makes them glow through.
  final double saturation;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: shadow
            ? const [
                BoxShadow(color: Color(0x1F1F1A17), blurRadius: 30, offset: Offset(0, 12)),
                BoxShadow(color: Color(0x0F1F1A17), blurRadius: 4, offset: Offset(0, 1)),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ImageFilter.compose(
            outer: ColorFilter.matrix(_saturationMatrix(saturation)),
            inner: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          ),
          child: CustomPaint(
            painter: _GlassPainter(radius: radius, tint: tint),
            foregroundPainter: _RimPainter(radius: radius),
            child: child,
          ),
        ),
      ),
    );
  }

  static List<double> _saturationMatrix(double s) {
    const r = .2126, g = .7152, b = .0722;
    final i = 1 - s;
    return [
      r * i + s, g * i, b * i, 0, 0, //
      r * i, g * i + s, b * i, 0, 0, //
      r * i, g * i, b * i + s, 0, 0, //
      0, 0, 0, 1, 0,
    ];
  }
}

/// Tint plus a highlight over the top half, like light on a curved lens.
class _GlassPainter extends CustomPainter {
  const _GlassPainter({required this.radius, required this.tint});

  final double radius;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    canvas.drawRRect(rrect, Paint()..color = tint);
    final sheen = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x66FFFFFF), Color(0x00FFFFFF), Color(0x00FFFFFF), Color(0x1AFFFFFF)],
        stops: [0, .5, .8, 1],
      ).createShader(Offset.zero & size);
    canvas.drawRRect(rrect, sheen);
  }

  @override
  bool shouldRepaint(_GlassPainter old) => old.radius != radius || old.tint != tint;
}

/// Thin edge: bright where light hits (top-left), faint on the far side.
class _RimPainter extends CustomPainter {
  const _RimPainter({required this.radius});

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(.6);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xE6FFFFFF), Color(0x33FFFFFF), Color(0x14FFFFFF), Color(0x80FFFFFF)],
        stops: [0, .35, .7, 1],
      ).createShader(rect);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius - .6)), paint);
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.radius != radius;
}
