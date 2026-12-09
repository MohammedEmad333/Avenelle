// The hybrid voice screen never opens these raw-audio ports.
import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

final class AudioFrame {
  AudioFrame.pcm16(Uint8List data, {required this.sampleRate})
    : bytes = _validate(data, sampleRate);

  final int sampleRate;
  final Uint8List bytes;

  static Uint8List _validate(Uint8List value, int rate) {
    if (!{16000, 24000, 48000}.contains(rate) ||
        value.isEmpty ||
        value.length.isOdd ||
        value.length > rate * 2 ~/ 25) {
      throw const FormatException('Invalid PCM frame');
    }
    return Uint8List.fromList(value).asUnmodifiableView();
  }
}

final class AudioFrameBuffer {
  AudioFrameBuffer(this.capacity) {
    if (capacity < 1 || capacity > 32) throw RangeError.range(capacity, 1, 32);
  }

  final int capacity;
  final Queue<AudioFrame> _frames = Queue();

  bool offer(AudioFrame frame) {
    if (_frames.length == capacity) return false;
    _frames.addLast(frame);
    return true;
  }

  bool get isEmpty => _frames.isEmpty;

  AudioFrame? take() => _frames.isEmpty ? null : _frames.removeFirst();
  void clear() => _frames.clear();
}

abstract interface class AudioCodec {
  Uint8List encode(AudioFrame frame);
  AudioFrame decode(Uint8List packet);
}

abstract interface class VoiceActivityDetector {
  bool hasSpeech(AudioFrame microphone);
}

abstract interface class EchoProcessor {
  AudioFrame suppress(AudioFrame microphone, AudioFrame playbackReference);
}

sealed class AudioTransportEvent {
  const AudioTransportEvent();
}

final class AudioTranscription extends AudioTransportEvent {
  AudioTranscription(this.text, {required this.isFinal}) {
    if (text.isEmpty || text.length > 4000) {
      throw const FormatException('Invalid transcript');
    }
  }
  final String text;
  final bool isFinal;
}

final class AudioPlayback extends AudioTransportEvent {
  const AudioPlayback();
}

final class AudioInterrupted extends AudioTransportEvent {
  const AudioInterrupted();
}

final class AudioTerminated extends AudioTransportEvent {
  const AudioTerminated();
}

abstract interface class RealtimeAudioSession {
  Stream<AudioTransportEvent> get events;
  bool offerMicrophone(AudioFrame frame);
  AudioFrame? takePlayback();
  Future<void> interrupt();
  Future<void> close();
}

abstract interface class NativeAudioProvider {
  /// Implementations require a separate, short-lived and audio-scoped grant.
  Future<RealtimeAudioSession> connect(String authorizedSession);
}

/// Only in-process synthetic frames may enter this adapter.
final class MockRealtimeAudioSession implements RealtimeAudioSession {
  MockRealtimeAudioSession({int capacity = 4})
    : microphone = AudioFrameBuffer(capacity),
      _playback = AudioFrameBuffer(capacity);

  final AudioFrameBuffer microphone;
  final AudioFrameBuffer _playback;
  final _events = StreamController<AudioTransportEvent>.broadcast();
  bool _closed = false;

  @override
  Stream<AudioTransportEvent> get events => _events.stream;

  @override
  bool offerMicrophone(AudioFrame frame) => !_closed && microphone.offer(frame);

  /// One signal per nonempty playback queue. Audio itself stays in the buffer.
  bool offerPlayback(AudioFrame frame) {
    if (_closed) return false;
    final wasEmpty = _playback.isEmpty;
    if (!_playback.offer(frame)) return false;
    if (wasEmpty) emit(const AudioPlayback());
    return true;
  }

  @override
  AudioFrame? takePlayback() => _playback.take();

  void emit(AudioTransportEvent event) {
    if (_closed) throw StateError('Audio session ended');
    _events.add(event);
  }

  @override
  Future<void> interrupt() async {
    if (_closed) return;
    microphone.clear();
    _playback.clear();
    emit(const AudioInterrupted());
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    microphone.clear();
    _playback.clear();
    emit(const AudioTerminated());
    _closed = true;
    await _events.close();
  }
}
