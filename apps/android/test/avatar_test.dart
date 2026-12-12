import 'dart:convert';

import 'package:avenelle/avatar/avatar_renderer.dart';
import 'package:avenelle/avatar/avatar_state.dart';
import 'package:avenelle/avatar/avatar_view.dart';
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
}
