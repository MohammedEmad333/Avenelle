import 'dart:typed_data';

import 'package:avenelle/native_audio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'raw audio frames are validated, isolated and bounded by backpressure',
    () {
      final bytes = Uint8List.fromList([1, 0, 2, 0]);
      final frame = AudioFrame.pcm16(bytes, sampleRate: 16000);
      bytes[0] = 9;
      expect(frame.bytes.first, 1);
      expect(() => frame.bytes[0] = 8, throwsUnsupportedError);
      expect(
        () => AudioFrame.pcm16(Uint8List(1), sampleRate: 16000),
        throwsFormatException,
      );
      expect(
        () => AudioFrame.pcm16(Uint8List(6400), sampleRate: 16000),
        throwsFormatException,
      );
      expect(
        () => AudioFrame.pcm16(bytes, sampleRate: 1234),
        throwsFormatException,
      );
      final queue = AudioFrameBuffer(1);
      expect(queue.offer(frame), isTrue);
      expect(queue.offer(frame), isFalse);
      expect(queue.take(), frame);
      expect(queue.take(), isNull);
    },
  );

  test('mock raw transport emits typed events and clears frames on interrupt and close', () async {
    final session = MockRealtimeAudioSession(capacity: 1);
    final frame = AudioFrame.pcm16(Uint8List(4), sampleRate: 24000);
    final events = session.events.toList();
    expect(session.offerMicrophone(frame), isTrue);
    expect(session.offerMicrophone(frame), isFalse);
    session.emit(AudioTranscription('Synthetic', isFinal: true));
    expect(session.offerPlayback(frame), isTrue);
    expect(session.offerPlayback(frame), isFalse);
    expect(
      () => AudioTranscription('x' * 4001, isFinal: true),
      throwsFormatException,
    );
    await session.interrupt();
    expect(session.microphone.take(), isNull);
    expect(session.takePlayback(), isNull);
    expect(session.offerMicrophone(frame), isTrue);
    await session.close();
    expect(session.microphone.take(), isNull);
    expect(session.takePlayback(), isNull);
    expect(session.offerMicrophone(frame), isFalse);
    expect(await events, [
      isA<AudioTranscription>(),
      isA<AudioPlayback>(),
      isA<AudioInterrupted>(),
      isA<AudioTerminated>(),
    ]);
  });
}
