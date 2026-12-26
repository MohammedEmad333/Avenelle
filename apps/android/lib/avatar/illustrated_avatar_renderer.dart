import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter/services.dart' show AssetBundle;

import 'avatar_renderer.dart';
import 'avatar_state.dart';

/// Eye tiles, in the order they are stacked in the face image.
enum AvatarEyes { neutral, smile, blink, listening, thinking, concerned }

/// Mouth tiles, in the order they are stacked in the face image.
enum AvatarMouth { neutral, smile, listening, concerned, ah, ee, oo }

/// Draws the approved Avenelle portrait from bundled images. The face tiles
/// are laid over one base portrait, so only the eyes and mouth change.
class IllustratedAvatarRenderer implements AvatarRenderer {
  static const portraitAsset = 'assets/avatar/portrait.webp';
  static const facesAsset = 'assets/avatar/faces.webp';

  static const _portraitSize = 512;
  static const _facesWidth = 384;
  static const _facesHeight = 630;
  static const _maxBytes = 128 * 1024;

  // Positions in the 512 px portrait. They match the script that builds it.
  static const _eyes = Rect.fromLTRB(148, 208, 382, 306);
  static const _mouth = Rect.fromLTRB(184, 350, 330, 436);
  static const _tileGap = 4.0;

  static const _backdropLight = Color(0xFFFBE3DA);
  static const _backdropShade = Color(0xFFE5AFA8);
  static const _ringIdle = Color(0xFFD79A92);
  static const _ringActive = Color(0xFF2F9A92);

  /// Android reports no mouth shapes, so speech follows a fixed pattern.
  static const _speech = [
    AvatarMouth.neutral,
    AvatarMouth.ah,
    AvatarMouth.ee,
    AvatarMouth.neutral,
    AvatarMouth.oo,
    AvatarMouth.ah,
    AvatarMouth.neutral,
    AvatarMouth.ee,
    AvatarMouth.ah,
    AvatarMouth.oo,
    AvatarMouth.ee,
    AvatarMouth.neutral,
    AvatarMouth.ah,
    AvatarMouth.oo,
    AvatarMouth.neutral,
    AvatarMouth.ee,
    AvatarMouth.ah,
    AvatarMouth.neutral,
    AvatarMouth.ah,
    AvatarMouth.ee,
    AvatarMouth.oo,
    AvatarMouth.neutral,
    AvatarMouth.ee,
    AvatarMouth.neutral,
  ];

  /// The provisional portrait, used only when the images cannot be loaded.
  VectorAvatarRenderer? _fallback;
  ui.Image? _portrait;
  ui.Image? _faces;
  bool _disposed = false;

  @override
  Future<void> initialize(AssetBundle bundle) async {
    ui.Image? portrait;
    ui.Image? faces;
    try {
      portrait = await _decode(
        bundle,
        portraitAsset,
        _portraitSize,
        _portraitSize,
      );
      faces = await _decode(bundle, facesAsset, _facesWidth, _facesHeight);
    } on Object {
      portrait?.dispose();
      if (_disposed) return;
      final fallback = VectorAvatarRenderer();
      await fallback.initialize(bundle);
      if (!_disposed) _fallback = fallback;
      return;
    }
    if (_disposed) {
      portrait.dispose();
      faces.dispose();
      return;
    }
    _portrait = portrait;
    _faces = faces;
  }

  static Future<ui.Image> _decode(
    AssetBundle bundle,
    String asset,
    int width,
    int height,
  ) async {
    final data = await bundle.load(asset);
    if (data.lengthInBytes > _maxBytes) {
      throw const FormatException('Portrait size');
    }
    final codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    try {
      final image = (await codec.getNextFrame()).image;
      if (image.width != width || image.height != height) {
        image.dispose();
        throw const FormatException('Portrait dimensions');
      }
      return image;
    } finally {
      codec.dispose();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _portrait?.dispose();
    _faces?.dispose();
    _fallback?.dispose();
    _portrait = null;
    _faces = null;
    _fallback = null;
  }

  static (AvatarEyes, AvatarMouth) faceFor(AvatarActivity activity) =>
      switch (activity) {
        AvatarActivity.idle ||
        AvatarActivity.speaking => (AvatarEyes.smile, AvatarMouth.smile),
        AvatarActivity.listening || AvatarActivity.transcribing => (
          AvatarEyes.listening,
          AvatarMouth.listening,
        ),
        AvatarActivity.thinking => (AvatarEyes.thinking, AvatarMouth.neutral),
        AvatarActivity.offline ||
        AvatarActivity.error => (AvatarEyes.concerned, AvatarMouth.concerned),
        AvatarActivity.interrupted ||
        AvatarActivity.muted => (AvatarEyes.neutral, AvatarMouth.neutral),
      };

  /// The mouth being left, the mouth being formed, and how far along it is.
  static (AvatarMouth, AvatarMouth, double) speechAt(double phase) {
    final position = phase.clamp(0.0, 1.0) * _speech.length;
    final step = position.floor() % _speech.length;
    final from = _speech[(step - 1) % _speech.length];
    return (from, _speech[step], ((position % 1) / .5).clamp(0.0, 1.0));
  }

  /// How closed the eyes are, from 0 to 1.
  static double blinkAt(AvatarActivity activity, double phase) {
    final progress = switch (activity) {
      AvatarActivity.idle => phase,
      // One 300 ms blink in each 3.6 s speech cycle.
      AvatarActivity.speaking => (phase - .6) * 12,
      _ => 0.0,
    };
    if (progress <= 0 || progress >= 1) return 0;
    return ((math.sin(progress * math.pi) - .3) * 2.5).clamp(0.0, 1.0);
  }

  @override
  void paint(Canvas canvas, Size size, AvatarFrame frame) {
    final portrait = _portrait;
    final faces = _faces;
    if (portrait == null || faces == null) {
      _fallback?.paint(canvas, size, frame);
      return;
    }
    final side = size.shortestSide;
    final origin = Offset((size.width - side) / 2, (size.height - side) / 2);
    final bounds = origin & Size.square(side);
    final activity = frame.activity;
    final phase = frame.phase;

    final active = switch (activity) {
      AvatarActivity.listening ||
      AvatarActivity.thinking ||
      AvatarActivity.speaking => true,
      _ => false,
    };
    final beats = activity == AvatarActivity.speaking ? 4 : 1;
    final pulse = active ? math.sin(phase * beats * math.pi).abs() : 0.0;
    final maxRing = side * .036;
    final ring = side * (active ? .024 + .012 * pulse : .016);
    final face = bounds.deflate(maxRing);

    canvas.drawOval(
      face,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -.3),
          radius: .75,
          colors: [_backdropLight, _backdropShade],
        ).createShader(face),
    );
    canvas.save();
    canvas.clipPath(Path()..addOval(face));
    canvas.translate(face.left, face.top);
    canvas.scale(face.width / _portraitSize);
    canvas.drawImage(
      portrait,
      Offset.zero,
      Paint()..filterQuality = FilterQuality.medium,
    );

    final (eyes, mouth) = faceFor(activity);
    final previous = frame.previous;
    final blend = previous == null ? 1.0 : frame.blend.clamp(0.0, 1.0);
    if (previous != null && blend < 1) {
      final (oldEyes, oldMouth) = faceFor(previous);
      _drawEyes(canvas, faces, oldEyes, 1);
      _drawMouth(canvas, faces, oldMouth, 1);
    }
    _drawEyes(canvas, faces, eyes, blend);
    _drawEyes(canvas, faces, AvatarEyes.blink, blinkAt(activity, phase));
    if (activity == AvatarActivity.speaking && phase != 0) {
      final (from, to, progress) = speechAt(phase);
      _drawMouth(canvas, faces, from, blend);
      _drawMouth(canvas, faces, to, blend * progress);
    } else {
      _drawMouth(canvas, faces, mouth, blend);
    }
    canvas.restore();

    canvas.drawOval(
      bounds.deflate(maxRing - ring / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = ring
        ..color = active ? _ringActive : _ringIdle,
    );
  }

  static void _drawEyes(
    Canvas canvas,
    ui.Image faces,
    AvatarEyes eyes,
    double opacity,
  ) => _drawTile(canvas, faces, _eyes, 0, eyes.index, opacity);

  static void _drawMouth(
    Canvas canvas,
    ui.Image faces,
    AvatarMouth mouth,
    double opacity,
  ) => _drawTile(
    canvas,
    faces,
    _mouth,
    _eyes.width + _tileGap,
    mouth.index,
    opacity,
  );

  static void _drawTile(
    Canvas canvas,
    ui.Image faces,
    Rect target,
    double left,
    int row,
    double opacity,
  ) {
    if (opacity <= 0) return;
    canvas.drawImageRect(
      faces,
      Offset(left, row * (target.height + _tileGap)) & target.size,
      target,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, opacity),
    );
  }
}
