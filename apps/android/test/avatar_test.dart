import 'dart:convert';
import 'dart:ui' show PictureRecorder;

import 'package:avenelle/avatar/avatar_renderer.dart';
import 'package:avenelle/avatar/avatar_state.dart';
import 'package:avenelle/avatar/avatar_view.dart';
import 'package:avenelle/avatar/illustrated_avatar_renderer.dart';
import 'package:avenelle/voice.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'voice_fakes.dart';

class TestRenderer implements AvatarRenderer {
  final frames = <AvatarFrame>[];
  bool disposed = false;

  @override
  Future<void> initialize(AssetBundle bundle) async {}

  @override
  void dispose() => disposed = true;

  @override
  void paint(Canvas canvas, Size size, AvatarFrame frame) => frames.add(frame);
}

class TestAssetBundle extends CachingAssetBundle {
  TestAssetBundle(this.data);
  final String? data;

  @override
  Future<ByteData> load(String key) async {
    if (data == null) throw FlutterError('Missing asset');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(data!)));
  }
}

Future<List<int>> pixels(AvatarRenderer renderer, AvatarFrame frame) async {
  final recorder = PictureRecorder();
  renderer.paint(Canvas(recorder), const Size.square(118), frame);
  final picture = recorder.endRecording();
  final image = await picture.toImage(118, 118);
  final data = await image.toByteData();
  picture.dispose();
  image.dispose();
  return data!.buffer.asUint8List();
}

Widget scene(
  Widget child, {
  bool platformReducedMotion = false,
  TextDirection direction = TextDirection.ltr,
}) => MediaQuery(
  data: MediaQueryData(disableAnimations: platformReducedMotion),
  child: Directionality(
    textDirection: direction,
    child: Center(child: child),
  ),
);

void main() {
  test('activity reflects capture, recognition, interaction and failures', () {
    expect(avatarActivity(audio: VoicePhase.permission), AvatarActivity.idle);
    expect(avatarActivity(audio: VoicePhase.starting), AvatarActivity.idle);
    expect(
      avatarActivity(audio: VoicePhase.listening),
      AvatarActivity.listening,
    );
    expect(
      avatarActivity(audio: VoicePhase.listening, muted: true),
      AvatarActivity.muted,
    );
    expect(
      avatarActivity(audio: VoicePhase.transcribing),
      AvatarActivity.transcribing,
    );
    expect(avatarActivity(generating: true), AvatarActivity.thinking);
    expect(avatarActivity(interrupted: true), AvatarActivity.interrupted);
    expect(avatarActivity(offline: true), AvatarActivity.offline);
    expect(avatarActivity(failed: true), AvatarActivity.error);
  });

  testWidgets(
    'playing requires a current native start and resets on stop, end, or failure',
    (tester) async {
      final platform = FakeVoice();
      final voice = VoiceController(platform.ports, (_) {});
      AvatarActivity current() =>
          avatarActivity(audio: voice.phase, playing: voice.playbackActive);
      await voice.play('First');
      final first = platform.id!;
      expect(current(), AvatarActivity.idle);
      platform.emit(VoiceEventType.speechStarted);
      await tester.pump();
      expect(current(), AvatarActivity.speaking);
      await voice.cancel();
      expect(current(), AvatarActivity.interrupted);

      await voice.play('Second');
      platform.events.add(VoiceEvent(first, VoiceEventType.speechStarted));
      await tester.pump();
      expect(current(), AvatarActivity.idle);
      platform.emit(VoiceEventType.speechStarted);
      await tester.pump();
      expect(current(), AvatarActivity.speaking);
      platform.emit(VoiceEventType.speechDone);
      await tester.pump();
      expect(current(), AvatarActivity.idle);

      await voice.play('Third');
      platform.emit(VoiceEventType.speechStarted);
      await tester.pump();
      platform.emit(VoiceEventType.error, 'voiceError');
      await tester.pump();
      expect(current(), AvatarActivity.error);
      expect(voice.playbackActive, isFalse);
      voice.dispose();
      await platform.events.close();
    },
  );

  testWidgets(
    'background freezes motion, resume restarts, and removal disposes',
    (tester) async {
      final renderer = TestRenderer();
      await tester.pumpWidget(
        scene(
          AvatarView(
            activity: AvatarActivity.speaking,
            preferences: const AvatarPreferences(),
            renderer: () => renderer,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(renderer.frames.last.phase, greaterThan(0));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      final pausedFrames = renderer.frames.length;
      await tester.pump(const Duration(seconds: 1));
      expect(renderer.frames.length, pausedFrames);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(renderer.frames.last.phase, greaterThan(0));
      await tester.pumpWidget(const SizedBox());
      expect(renderer.disposed, isTrue);
    },
  );

  testWidgets('idle avoids continuous repaint between blinks', (tester) async {
    final renderer = TestRenderer();
    await tester.pumpWidget(
      scene(
        AvatarView(
          activity: AvatarActivity.idle,
          preferences: const AvatarPreferences(),
          renderer: () => renderer,
        ),
      ),
    );
    await tester.pump();
    final initialPaints = renderer.frames.length;
    await tester.pump(const Duration(seconds: 4));
    expect(renderer.frames.length, initialPaints);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 140));
    expect(renderer.frames.last.phase, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('valid palette paints the real vector renderer', (tester) async {
    const palette =
        '{"version":1,"halo":"211A38","hair":"35204F",'
        '"hairLight":"654884","skin":"CC907C","shadow":"9D5E62",'
        '"suit":"352C53","accent":"5EE1CA","ink":"251831"}';
    await tester.pumpWidget(
      scene(
        DefaultAssetBundle(
          bundle: TestAssetBundle(palette),
          child: const AvatarView(
            renderer: VectorAvatarRenderer.new,
            activity: AvatarActivity.idle,
            expression: AvatarExpression.cheerful,
            preferences: AvatarPreferences(reducedMotion: true),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('avatar-portrait')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final data in [null, '{}', 'x' * 2049]) {
    testWidgets(
      'missing or invalid palette falls back (${data?.length ?? "missing"})',
      (tester) async {
        await tester.pumpWidget(
          scene(
            DefaultAssetBundle(
              bundle: TestAssetBundle(data),
              child: const AvatarView(
                activity: AvatarActivity.offline,
                preferences: AvatarPreferences(),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byKey(const ValueKey('avatar-fallback')), findsOneWidget);
        expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
      },
    );
  }

  for (final platform in [false, true]) {
    testWidgets('reduced motion is static (platform=$platform) in RTL', (
      tester,
    ) async {
      final renderer = TestRenderer();
      await tester.pumpWidget(
        scene(
          AvatarView(
            activity: AvatarActivity.speaking,
            preferences: AvatarPreferences(
              reducedMotion: !platform,
              large: true,
            ),
            renderer: () => renderer,
          ),
          direction: TextDirection.rtl,
          platformReducedMotion: platform,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(renderer.frames.last.phase, 0);
      expect(
        tester.getSize(find.byKey(const ValueKey('avatar-portrait'))).width,
        88,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'hidden portrait retains a lightweight fallback and skips initialization',
    (tester) async {
      await tester.pumpWidget(
        scene(
          AvatarView(
            activity: AvatarActivity.listening,
            preferences: const AvatarPreferences(visible: false),
            renderer: () => throw StateError('Hidden avatar initialized'),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('avatar-fallback')), findsOneWidget);
      expect(find.byIcon(Icons.mic_none), findsOneWidget);
    },
  );

  testWidgets('changing activity blends once, and not in reduced motion', (
    tester,
  ) async {
    for (final reduced in [false, true]) {
      final renderer = TestRenderer();
      AvatarRenderer create() => renderer;
      Widget view(AvatarActivity activity) => scene(
        AvatarView(
          activity: activity,
          preferences: AvatarPreferences(reducedMotion: reduced),
          renderer: create,
        ),
      );
      await tester.pumpWidget(view(AvatarActivity.idle));
      await tester.pump();
      expect(renderer.frames.last.previous, isNull);
      await tester.pumpWidget(view(AvatarActivity.error));
      if (reduced) {
        expect(renderer.frames.last.previous, isNull);
        expect(renderer.frames.last.blend, 1);
      } else {
        expect(renderer.frames.last.previous, AvatarActivity.idle);
        expect(renderer.frames.last.blend, lessThan(1));
      }
      expect(renderer.frames.last.activity, AvatarActivity.error);
      await tester.pump(const Duration(milliseconds: 200));
      expect(renderer.frames.last.previous, isNull);
      final settled = renderer.frames.length;
      await tester.pump(const Duration(seconds: 2));
      expect(renderer.frames.length, settled);
      await tester.pumpWidget(const SizedBox());
    }
  });

  test('speech ends each cycle where it began and blinks once', () {
    final (before, first, _) = IllustratedAvatarRenderer.speechAt(0);
    expect(before, AvatarMouth.neutral);
    expect(first, AvatarMouth.neutral);
    expect(IllustratedAvatarRenderer.speechAt(1).$2, first);
    var blinks = 0;
    var closed = false;
    final mouths = <AvatarMouth>{};
    for (var i = 0; i <= 1000; i++) {
      mouths.add(IllustratedAvatarRenderer.speechAt(i / 1000).$2);
      final now =
          IllustratedAvatarRenderer.blinkAt(AvatarActivity.speaking, i / 1000) >
          .9;
      if (now && !closed) blinks++;
      closed = now;
    }
    expect(blinks, 1);
    expect(mouths, {
      AvatarMouth.neutral,
      AvatarMouth.ah,
      AvatarMouth.ee,
      AvatarMouth.oo,
    });
    expect(IllustratedAvatarRenderer.blinkAt(AvatarActivity.error, .5), 0);
  });

  testWidgets('bundled portrait loads and draws every activity', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final renderer = IllustratedAvatarRenderer();
      await renderer.initialize(rootBundle);
      final pictures = <AvatarActivity, List<int>>{};
      for (final activity in AvatarActivity.values) {
        pictures[activity] = await pixels(
          renderer,
          AvatarFrame(activity: activity, expression: AvatarExpression.neutral),
        );
      }
      expect(
        pictures[AvatarActivity.idle],
        isNot(pictures[AvatarActivity.error]),
      );
      expect(
        pictures[AvatarActivity.listening],
        isNot(pictures[AvatarActivity.thinking]),
      );
      final blink = await pixels(
        renderer,
        const AvatarFrame(
          activity: AvatarActivity.idle,
          expression: AvatarExpression.neutral,
          phase: .5,
        ),
      );
      expect(blink, isNot(pictures[AvatarActivity.idle]));
      renderer.dispose();
    });
  });

  testWidgets('unreadable images fall back to the vector portrait', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final palette = await rootBundle.loadString(VectorAvatarRenderer.asset);
      const frame = AvatarFrame(
        activity: AvatarActivity.idle,
        expression: AvatarExpression.neutral,
      );
      final vector = VectorAvatarRenderer();
      await vector.initialize(TestAssetBundle(palette));
      final illustrated = IllustratedAvatarRenderer();
      await illustrated.initialize(TestAssetBundle(palette));
      expect(await pixels(illustrated, frame), await pixels(vector, frame));
      vector.dispose();
      illustrated.dispose();
    });
  });

  testWidgets('disposing during loading draws nothing', (tester) async {
    await tester.runAsync(() async {
      final renderer = IllustratedAvatarRenderer();
      final loading = renderer.initialize(rootBundle);
      renderer.dispose();
      await loading;
      final drawn = await pixels(
        renderer,
        const AvatarFrame(
          activity: AvatarActivity.idle,
          expression: AvatarExpression.neutral,
        ),
      );
      expect(drawn.every((value) => value == 0), isTrue);
    });
  });
}
