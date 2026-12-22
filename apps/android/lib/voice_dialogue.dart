import 'dart:async';

import 'package:flutter/foundation.dart';

import 'chat_api.dart';
import 'voice.dart';

enum DialoguePhase {
  ready,
  connecting,
  listening,
  thinking,
  speaking,
  paused,
  offline,
  error,
  stopped,
}

/// Turn-taking coordinates the existing Android speech ports and a replaceable text transport.
class VoiceDialogue extends ChangeNotifier {
  VoiceDialogue({
    required this.voice,
    required this.api,
    required this.resolveConversation,
    required this.tone,
    this.onSessionExpired,
  }) {
    voice.addListener(_audioChanged);
  }

  final VoiceController voice;
  final VoiceDialogueApi api;
  final Future<String> Function() resolveConversation;
  final String tone;
  final VoidCallback? onSessionExpired;
  final _clock = Stopwatch();
  DialoguePhase phase = DialoguePhase.ready;
  bool muted = false;
  String transcript = '';
  String response = '';
  String? error;
  VoiceLease? _lease;
  String? _conversation;
  String? _turn;
  StreamSubscription<ChatEvent>? _stream;
  Timer? _expires, _ticks;
  int _epoch = 0;
  bool _disposed = false;
  bool _releasing = false;
  bool _draining = false;

  Duration get duration => _clock.elapsed;
  bool get hasSession => _lease != null;
  bool get canStart =>
      !hasSession && !_releasing && phase != DialoguePhase.connecting;
  bool get canResume =>
      hasSession &&
      !_releasing &&
      !_draining &&
      _turn == null &&
      {
        DialoguePhase.paused,
        DialoguePhase.offline,
        DialoguePhase.error,
      }.contains(phase);
  bool get canInterrupt =>
      phase == DialoguePhase.thinking || phase == DialoguePhase.speaking;
  bool get micActive =>
      phase == DialoguePhase.listening && !muted && voice.microphoneActive;

  void _set(DialoguePhase next, {String? failure}) {
    phase = next;
    error = failure;
    if (!_disposed) notifyListeners();
  }

  Future<void> start() async {
    if (_disposed || !canStart) return;
    final epoch = ++_epoch;
    final started = Stopwatch()..start();
    transcript = response = '';
    muted = false;
    _set(DialoguePhase.connecting);
    try {
      final conversation = await resolveConversation();
      if (_epoch != epoch) return;
      final lease = await api.openVoice(conversation);
      if (_epoch != epoch) {
        unawaited(_quiet(api.closeVoice(lease.id)));
        return;
      }
      final remaining = lease.expiresIn - started.elapsed;
      if (remaining <= Duration.zero) {
        unawaited(_quiet(api.closeVoice(lease.id)));
        _set(DialoguePhase.error, failure: 'dialogueExpired');
        return;
      }
      _lease = lease;
      _conversation = conversation;
      _clock
        ..reset()
        ..start();
      _ticks = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!_disposed) notifyListeners();
      });
      _expires = Timer(remaining, () => unawaited(stop(expired: true)));
      await _listen();
    } on Object catch (failure) {
      if (_epoch == epoch) _failed(failure);
    }
  }

  Future<void> _listen() async {
    if (_disposed || !hasSession || muted) return;
    _set(DialoguePhase.listening);
    await voice.start();
    if (phase == DialoguePhase.listening && !voice.active) {
      _set(DialoguePhase.paused, failure: voice.failure);
    }
  }

  Future<void> resume() async {
    if (!canResume) return;
    muted = false;
    await _listen();
  }

  Future<void> toggleMute() async {
    if (!hasSession) return;
    muted = !muted;
    if (muted && phase == DialoguePhase.listening) {
      _set(DialoguePhase.paused);
      await voice.cancel();
    } else if (!muted && phase == DialoguePhase.paused) {
      await resume();
    } else {
      _set(phase, failure: error);
    }
  }

  void acceptTranscript(String text) {
    final lease = _lease;
    final conversation = _conversation;
    if (lease == null ||
        conversation == null ||
        muted ||
        phase != DialoguePhase.listening) {
      return;
    }
    transcript = String.fromCharCodes(text.trim().runes.take(4000));
    if (transcript.isEmpty) {
      _set(DialoguePhase.paused, failure: 'voiceNoMatch');
      return;
    }
    final id = generationId();
    _turn = id;
    response = '';
    _set(DialoguePhase.thinking);
    var started = false;
    _stream = api
        .voiceTurn(conversation, lease.id, id, transcript, tone)
        .listen(
          (event) {
            if (_turn != id) return;
            if (event.kind == 'started' && !started) {
              started = true;
            } else if (event.kind == 'delta' &&
                started &&
                response.length + event.value.length <= 4800) {
              response += event.value;
              _set(DialoguePhase.thinking);
            } else if (event.kind == 'done' &&
                started &&
                event.value == 'completed' &&
                response.trim().isNotEmpty) {
              _turn = null;
              _stream = null;
              _set(DialoguePhase.speaking);
              unawaited(voice.play(response));
            } else if (event.kind == 'done' && event.value == 'cancelled') {
              _turn = null;
              _stream = null;
              _set(DialoguePhase.paused, failure: 'voiceInterrupted');
            } else {
              _streamFailed(id, const ApiFailure('generation_failed'));
            }
          },
          onError: (Object failure) => _streamFailed(id, failure),
          onDone: () => _streamFailed(id, const ApiFailure('offline')),
          cancelOnError: true,
        );
  }

  void _streamFailed(String id, Object failure) {
    if (_turn != id) return;
    unawaited(_drainFailedTurn());
    _failed(failure);
  }

  Future<void> _drainFailedTurn() async {
    _draining = true;
    try {
      await _cancelTurn();
    } finally {
      _draining = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _failed(Object failure) {
    final code = failure is ApiFailure ? failure.code : 'server';
    if (code == 'session' || code == 'not_found') {
      unawaited(stop(expired: true));
      if (code == 'session') onSessionExpired?.call();
      return;
    }
    _set(
      code == 'offline' || code == 'timeout'
          ? DialoguePhase.offline
          : DialoguePhase.error,
      failure: code,
    );
  }

  void _audioChanged() {
    if (!hasSession || _disposed) return;
    final audio = voice.phase;
    if (phase == DialoguePhase.speaking && audio == VoicePhase.idle) {
      _set(DialoguePhase.paused);
      if (!muted) {
        scheduleMicrotask(() {
          if (!muted && phase == DialoguePhase.paused) unawaited(resume());
        });
      }
      return;
    }
    if (phase != DialoguePhase.listening && phase != DialoguePhase.speaking) {
      return;
    }
    switch (audio) {
      case VoicePhase.stopped:
        _set(DialoguePhase.paused, failure: 'voiceInterrupted');
      case VoicePhase.denied:
        _set(DialoguePhase.error, failure: 'voiceDenied');
      case VoicePhase.offline:
        _set(DialoguePhase.offline, failure: voice.failure);
      // Silence is not a fault: pause so the user can resume or type.
      case VoicePhase.error when voice.failure == 'voiceNoMatch':
        _set(DialoguePhase.paused, failure: 'voiceNoMatch');
      case VoicePhase.error:
        _set(DialoguePhase.error, failure: voice.failure);
      default:
        _set(phase);
    }
  }

  Future<void> _cancelTurn() async {
    final turn = _turn;
    final subscription = _stream;
    _turn = null;
    _stream = null;
    if (turn != null) {
      await Future.wait([
        _quiet(api.abortVoiceTurn(_conversation!, turn)),
        if (subscription != null) _quiet(subscription.cancel()),
      ]);
    }
  }

  Future<void> interrupt() async {
    if (!canInterrupt) return;
    _releasing = true;
    _set(DialoguePhase.paused, failure: 'voiceInterrupted');
    try {
      await Future.wait([_cancelTurn(), voice.cancel()]);
    } finally {
      _releasing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> stop({bool expired = false}) async {
    final lease = _lease;
    if (lease == null && phase == DialoguePhase.stopped) return;
    _releasing = true;
    final turn = _cancelTurn();
    _lease = null;
    _epoch++;
    _clock.stop();
    _ticks?.cancel();
    _expires?.cancel();
    _set(DialoguePhase.stopped, failure: expired ? 'dialogueExpired' : null);
    try {
      await Future.wait([
        turn,
        voice.cancel(),
        if (lease != null) _quiet(api.closeVoice(lease.id)),
      ]);
    } finally {
      _releasing = false;
      if (!_disposed) notifyListeners();
    }
  }

  static Future<void> _quiet(Future<void> operation) async {
    try {
      await operation;
    } on Object {
      // Local input and output are already stopped; the server lease expires independently.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    voice.removeListener(_audioChanged);
    if (hasSession || phase == DialoguePhase.connecting) unawaited(stop());
    super.dispose();
  }
}
