import 'dart:async';

import 'package:avenelle/chat_api.dart';
import 'package:avenelle/voice.dart';
import 'package:avenelle/voice_dialogue.dart';
import 'package:flutter_test/flutter_test.dart';

import 'voice_fakes.dart';

class MockVoiceDialogueApi implements VoiceDialogueApi {
  int opens = 0;
  int aborts = 0;
  int closes = 0;
  Duration lifetime = const Duration(minutes: 5);
  StreamController<ChatEvent>? events;
  Completer<VoiceLease>? pending;
  final turns = <String>[];

  @override
  Future<VoiceLease> openVoice(String conversation) async {
    opens++;
    if (pending case final task?) return task.future;
    return VoiceLease('mock-lease', lifetime);
  }

  @override
  Stream<ChatEvent> voiceTurn(
    String conversation,
    String lease,
    String id,
    String text,
    String tone,
  ) {
    turns.add(text);
    events = StreamController<ChatEvent>();
    return events!.stream;
  }

  @override
  Future<void> abortVoiceTurn(String conversation, String id) async {
    aborts++;
    unawaited(events?.close());
  }

  @override
  Future<void> closeVoice(String lease) async {
    closes++;
  }

  void reply(String text) {
    final stream = events!;
    stream.add(const ChatEvent('started'));
    stream.add(ChatEvent('delta', text));
    stream.add(const ChatEvent('done', 'completed'));
    unawaited(stream.close());
  }
}

void main() {
  late MockVoiceDialogueApi api;
  late FakeVoice device;
  late VoiceController voice;
  late VoiceDialogue dialogue;

  setUp(() {
    api = MockVoiceDialogueApi();
    device = FakeVoice();
    voice = VoiceController(
      device.ports,
      (text) => dialogue.acceptTranscript(text),
    );
    dialogue = VoiceDialogue(
      voice: voice,
      api: api,
      resolveConversation: () async => 'chat',
      tone: 'balanced',
    );
  });

  tearDown(() async {
    await dialogue.stop();
    dialogue.dispose();
    voice.dispose();
    await device.events.close();
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test(
    'explicit start, local Arabic turn, SSE and playback before relistening',
    () async {
      expect(device.starts, 0);
      voice.configure(const VoiceSettings(language: 'ar-SA'));
      await dialogue.start();
      expect(dialogue.micActive, isTrue);
      expect(device.language, 'ar-SA');
      device.emit(VoiceEventType.partial, 'مرحبا');
      expect(api.turns, isEmpty);
      device.emit(VoiceEventType.finalText, 'كيف حالك؟');
      expect(api.turns, ['كيف حالك؟']);
      expect(dialogue.phase, DialoguePhase.thinking);
      expect(dialogue.micActive, isFalse);
      api.reply('أهلاً');
      await settle();
      expect(device.spoken, 'أهلاً');
      expect(dialogue.phase, DialoguePhase.speaking);
      expect(device.starts, 1);
      device.emit(VoiceEventType.speechDone);
      await settle();
      expect(dialogue.phase, DialoguePhase.listening);
      expect(device.starts, 2);
    },
  );

  test(
    'mute discards late transcripts and interrupt cancels a pending HTTP turn',
    () async {
      await dialogue.start();
      final stale = device.id!;
      await dialogue.toggleMute();
      expect(device.cancels, 1);
      device.events.add(VoiceEvent(stale, VoiceEventType.finalText, 'Private'));
      expect(api.turns, isEmpty);
      await dialogue.resume();
      device.emit(VoiceEventType.finalText, 'Send');
      await dialogue.interrupt();
      expect(api.aborts, 1);
      expect(dialogue.phase, DialoguePhase.paused);
      expect(dialogue.micActive, isFalse);
      expect(device.spoken, isNull);
    },
  );

  test(
    'playback focus loss pauses without automatically opening microphone',
    () async {
      await dialogue.start();
      device.emit(VoiceEventType.finalText, 'Send');
      api.reply('Reply');
      await settle();
      device.emit(VoiceEventType.interrupted);
      await settle();
      expect(dialogue.phase, DialoguePhase.paused);
      expect(device.starts, 1);
    },
  );

  test('silence pauses with a no-speech notice instead of an error', () async {
    await dialogue.start();
    device.emit(VoiceEventType.error, 'voiceNoMatch');
    await settle();
    expect(dialogue.phase, DialoguePhase.paused);
    expect(dialogue.error, 'voiceNoMatch');
    expect(dialogue.canResume, isTrue);
    await dialogue.resume();
    expect(dialogue.phase, DialoguePhase.listening);
    expect(device.starts, 2);
  });

  test('permission denial or revocation requires explicit recovery', () async {
    device.permission = false;
    await dialogue.start();
    expect(dialogue.error, 'voiceDenied');
    expect(device.starts, 0);
    device.permission = true;
    await dialogue.resume();
    device.emit(VoiceEventType.error, 'voiceDenied');
    expect(dialogue.phase, DialoguePhase.error);
    expect(dialogue.error, 'voiceDenied');
    expect(device.starts, 1);
  });

  test(
    'duplicate start and stopped pending consent do not open capture',
    () async {
      api.pending = Completer<VoiceLease>();
      final pending = dialogue.start();
      await dialogue.start();
      expect(api.opens, 1);
      await dialogue.stop();
      api.pending!.complete(const VoiceLease('late', Duration(minutes: 1)));
      await pending;
      expect(api.closes, 1);
      expect(device.starts, 0);
    },
  );

  test(
    'malformed events and network loss never replay the prior turn',
    () async {
      await dialogue.start();
      device.emit(VoiceEventType.finalText, 'One');
      api.events!.add(const ChatEvent('delta', 'Before start'));
      await settle();
      expect(dialogue.phase, DialoguePhase.error);
      expect(device.spoken, isNull);
      await dialogue.resume();
      device.emit(VoiceEventType.finalText, 'Two');
      api.events!.addError(const ApiFailure('offline'));
      await settle();
      expect(dialogue.phase, DialoguePhase.offline);
      expect(api.turns, ['One', 'Two']);
      expect(dialogue.micActive, isFalse);
    },
  );

  test(
    'session expiration releases the microphone and revokes the lease',
    () async {
      api.lifetime = const Duration(milliseconds: 80);
      await dialogue.start();
      expect(dialogue.micActive, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(dialogue.phase, DialoguePhase.stopped);
      expect(dialogue.error, 'dialogueExpired');
      expect(device.cancels, 1);
      expect(api.closes, 1);
    },
  );
}
