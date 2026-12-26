import 'dart:convert';
import 'dart:math' as math;

import 'dart:ui';

import 'package:flutter/services.dart' show AssetBundle;

import 'avatar_state.dart';

class AvatarFrame {
  const AvatarFrame({
    required this.activity,
    required this.expression,
    this.phase = 0,
    this.previous,
    this.blend = 1,
  });

  final AvatarActivity activity;
  final AvatarExpression expression;
  final double phase;

  /// The activity being left while [blend] rises from 0 to 1.
  final AvatarActivity? previous;
  final double blend;
}

/// Load only bundled assets. A renderer releases its resources on dispose.
abstract interface class AvatarRenderer {
  Future<void> initialize(AssetBundle bundle);
  void paint(Canvas canvas, Size size, AvatarFrame frame);
  void dispose();
}

class VectorAvatarRenderer implements AvatarRenderer {
  static const asset = 'assets/avatar/prototype.json';
  static const _maxBytes = 2048;
  static const _roles = [
    'halo',
    'hair',
    'hairLight',
    'skin',
    'shadow',
    'suit',
    'accent',
    'ink',
  ];

  Map<String, Color>? _colors;
  bool _disposed = false;

  @override
  Future<void> initialize(AssetBundle bundle) async {
    final data = await bundle.load(asset);
    if (data.lengthInBytes > _maxBytes) {
      throw const FormatException('Palette size');
    }
    final json = jsonDecode(
      utf8.decode(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      ),
    );
    if (json is! Map<String, dynamic> ||
        json['version'] != 1 ||
        json.length != _roles.length + 1) {
      throw const FormatException('Palette schema');
    }
    final hex = RegExp(r'^[A-Fa-f0-9]{6}$');
    final colors = <String, Color>{};
    for (final role in _roles) {
      final value = json[role];
      if (value is! String || !hex.hasMatch(value)) {
        throw const FormatException('Palette color');
      }
      colors[role] = Color(0xFF000000 | int.parse(value, radix: 16));
    }
    if (!_disposed) _colors = colors;
  }

  @override
  void dispose() {
    _disposed = true;
    _colors = null;
  }

  @override
  void paint(Canvas canvas, Size size, AvatarFrame frame) {
    final colors = _colors;
    if (colors == null) return;
    final scale = size.shortestSide / 120;
    final brush = Paint();
    Paint fill(String key) => brush
      ..style = PaintingStyle.fill
      ..color = colors[key]!;
    void line(Path path, String key, double width) {
      canvas.drawPath(
        path,
        fill(key)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = width,
      );
    }

    final activity = frame.activity;
    // A speech cycle holds four of this portrait's mouth movements.
    final phase = activity == AvatarActivity.speaking
        ? frame.phase * 4 % 1
        : frame.phase;
    final pulse = math.sin(phase * math.pi);
    canvas.save();
    canvas.translate(
      (size.width - scale * 120) / 2,
      (size.height - scale * 120) / 2,
    );
    canvas.scale(scale);
    const center = Offset(60, 60);
    canvas.drawCircle(center, 58, fill('halo'));
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: 57)),
    );
    final active = switch (activity) {
      AvatarActivity.listening ||
      AvatarActivity.speaking ||
      AvatarActivity.thinking => true,
      _ => false,
    };
    canvas.drawArc(
      const Rect.fromLTWH(6, 6, 108, 108),
      -math.pi * .88,
      math.pi * (active ? 1.55 : 1.24),
      false,
      fill(active ? 'accent' : 'hairLight')
        ..style = PaintingStyle.stroke
        ..strokeWidth = active ? 1.5 + pulse : 1.5,
    );

    canvas.translate(0, activity == AvatarActivity.idle ? -.9 * pulse : 0);
    canvas.drawPath(
      Path()
        ..moveTo(30, 91)
        ..cubicTo(20, 67, 25, 29, 43, 20)
        ..cubicTo(63, 8, 87, 22, 92, 46)
        ..cubicTo(96, 64, 88, 84, 94, 99)
        ..quadraticBezierTo(56, 110, 30, 91)
        ..close(),
      fill('hair'),
    );
    canvas.drawPath(
      Path()
        ..moveTo(16, 120)
        ..quadraticBezierTo(17, 101, 35, 96)
        ..lineTo(49, 90)
        ..lineTo(72, 90)
        ..lineTo(86, 96)
        ..quadraticBezierTo(103, 101, 105, 120)
        ..close(),
      fill('suit'),
    );
    canvas.drawPath(
      Path()
        ..moveTo(51, 77)
        ..lineTo(69, 77)
        ..lineTo(71, 91)
        ..quadraticBezierTo(60, 103, 49, 92)
        ..close(),
      fill('shadow'),
    );
    canvas.drawPath(
      Path()
        ..moveTo(37, 48)
        ..quadraticBezierTo(36, 29, 59, 29)
        ..quadraticBezierTo(82, 28, 84, 50)
        ..lineTo(81, 69)
        ..quadraticBezierTo(75, 85, 62, 88)
        ..quadraticBezierTo(47, 86, 40, 71)
        ..close(),
      fill('skin'),
    );
    canvas.drawPath(
      Path()
        ..moveTo(31, 61)
        ..quadraticBezierTo(28, 23, 56, 20)
        ..quadraticBezierTo(86, 16, 88, 55)
        ..quadraticBezierTo(73, 51, 68, 37)
        ..quadraticBezierTo(52, 50, 38, 51)
        ..lineTo(37, 66)
        ..close(),
      fill('hair'),
    );
    line(
      Path()
        ..moveTo(34, 42)
        ..quadraticBezierTo(43, 21, 63, 24)
        ..quadraticBezierTo(72, 24, 78, 33),
      'hairLight',
      2,
    );
    for (final x in [49.0, 72.0]) {
      line(
        Path()
          ..moveTo(x - 4, 53)
          ..quadraticBezierTo(x, 51, x + 4, 53),
        'hair',
        1.3,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x, 59),
          width: 6.5,
          height: activity == AvatarActivity.idle
              ? 5.2 - 4.2 * math.pow(pulse, 8)
              : 5.2,
        ),
        fill('ink'),
      );
    }
    line(
      Path()
        ..moveTo(60, 62)
        ..quadraticBezierTo(57, 70, 61, 70),
      'shadow',
      1.4,
    );

    if (activity == AvatarActivity.speaking && phase != 0) {
      final opening = (math.sin(phase * math.pi * 4).abs() * .7 + pulse * .3);
      canvas.drawOval(
        Rect.fromCenter(
          center: const Offset(61, 77),
          width: 9,
          height: 1.4 + 5 * opening,
        ),
        fill('ink'),
      );
    } else {
      line(
        Path()
          ..moveTo(56.5, 76.5)
          ..quadraticBezierTo(
            61,
            frame.expression == AvatarExpression.cheerful ? 82 : 78.5,
            65.5,
            76.5,
          ),
        'ink',
        1.5,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(81, 54, 9, 16),
        const Radius.circular(4),
      ),
      fill('accent'),
    );
    line(
      Path()
        ..moveTo(42, 98)
        ..lineTo(58, 111)
        ..lineTo(79, 97),
      'hairLight',
      2,
    );
    canvas.drawCircle(const Offset(59, 110), 2.4, fill('accent'));
    canvas.restore();
  }
}
