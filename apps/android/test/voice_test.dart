import 'dart:async';

import 'package:avenelle/voice.dart';
import 'package:flutter_test/flutter_test.dart';

import 'voice_fakes.dart';

void main() {
  late FakeVoice platform;
  late List<String> drafts;
  late VoiceController controller;

  setUp(() {
    platform = FakeVoice();
    drafts = [];
    controller = VoiceController(platform.ports, drafts.add);
  });

  tearDown(() async {
    controller.dispose();
    await platform.events.close();
  });

  test('denial never starts recognition', () async {
    platform.permission = false;
    await controller.start();
    expect(platform.permissionRequests, 1);
    expect(platform.starts, 0);
    expect(controller.phase, VoicePhase.denied);
  });

  test('unsupported devices do not prompt for microphone permission', () async {
    platform.recognitionSupported = false;
    await controller.start();
    expect(platform.permissionRequests, 0);
    expect(platform.starts, 0);
    expect(controller.failure, 'voiceUnsupported');
  });

  test('one session yields partial and final Arabic drafts', () async {
    platform.deferredPermission = Completer<bool>();
    controller.configure(const VoiceSettings(language: 'ar-SA'));
    final opening = controller.start();
    await controller.start();
    expect(platform.permissionRequests, 1);
    platform.deferredPermission!.complete(true);
    await opening;
    expect(platform.language, 'ar-SA');
    expect(platform.starts, 1);
    platform.emit(VoiceEventType.partial, 'مرحبا');
    expect(controller.partial, 'مرحبا');
    expect(drafts, isEmpty);
    await controller.finishListening();
    expect(platform.finishes, 1);
    expect(controller.phase, VoicePhase.transcribing);
    platform.emit(VoiceEventType.finalText, 'مرحبا أفينيل');
    expect(drafts, ['مرحبا أفينيل']);
    expect(controller.phase, VoicePhase.idle);
  });

  test('cancellation discards stale speech callbacks', () async {
    await controller.start();
    final stale = platform.id!;
    await controller.cancel();
    await controller.start();
    platform.events.add(VoiceEvent(stale, VoiceEventType.finalText, 'discard'));
    expect(drafts, isEmpty);
    expect(platform.cancels, 1);
    expect(controller.phase, VoicePhase.listening);
  });

  test('a permission result cannot start capture while backgrounded', () async {
    platform.deferredPermission = Completer<bool>();
    final result = controller.start();
    await Future<void>.value();
    expect(platform.permissionRequests, 1);
    controller.setForeground(false);
    platform.deferredPermission!.complete(true);
    await result;
    expect(platform.starts, 0);
    expect(controller.phase, VoicePhase.stopped);
  });

  test('leaving the foreground releases capture and stops speech', () async {
    await controller.start();
    controller.setForeground(false);
    expect(platform.cancels, 1);
    await controller.play('No background playback');
    expect(platform.spoken, isNull);
    controller.setForeground(true);
    await controller.play('Hello');
    expect(platform.spoken, 'Hello');
    controller.setForeground(false);
    expect(platform.speechStops, 1);
    expect(controller.phase, VoicePhase.stopped);
  });

  test(
    'playback settings reach the synthesizer, with overlap and focus handled',
    () async {
      const settings = VoiceSettings(
        voiceId: 'selected',
        rate: 0.8,
        pitch: 1.2,
      );
      controller.configure(settings);
      await controller.play('A reply');
      expect(platform.spokenSettings, settings);
      await controller.start();
      expect(platform.permissionRequests, 0);
      platform.emit(VoiceEventType.interrupted);
      expect(controller.phase, VoicePhase.stopped);
      await controller.play('Next reply');
      await controller.cancel();
      expect(platform.speechStops, 1);
    },
  );

  test(
    'recognition and synthesis errors distinguish language and network',
    () async {
      platform.failure = 'voiceLanguage';
      await controller.start();
      expect(controller.phase, VoicePhase.error);
      expect(controller.failure, 'voiceLanguage');
      platform.failure = 'voiceOffline';
      await controller.play('Text');
      expect(controller.phase, VoicePhase.offline);
      expect(controller.failure, 'voiceOffline');
    },
  );
}
