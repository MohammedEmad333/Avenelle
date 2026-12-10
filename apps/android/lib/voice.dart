import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum VoicePhase {
  idle,
  permission,
  starting,
  listening,
  transcribing,
  speaking,
  stopped,
  offline,
  denied,
  error,
}

enum VoiceEventType {
  listening,
  transcribing,
  partial,
  finalText,
  speechStarted,
  speechDone,
  interrupted,
  error,
}

class VoiceEvent {
  const VoiceEvent(this.id, this.type, [this.value = '']);
  final int id;
  final VoiceEventType type;
  final String value;
}

class VoiceFailure implements Exception {
  const VoiceFailure(this.code);
  final String code;
}

class InstalledVoice {
  const InstalledVoice(this.id, this.language, this.label);
  final String id;
  final String language;
  final String label;
}

class VoiceSettings {
  const VoiceSettings({
    this.language = 'en-US',
    this.autoSpeak = false,
    this.voiceId,
    this.rate = 1,
    this.pitch = 1,
  });

  final String language;
  final bool autoSpeak;
  final String? voiceId;
  final double rate;
  final double pitch;
}

abstract interface class SpeechRecognition {
  Future<bool> requestPermission();
  Future<void> listen(int id, String language);
  Future<void> finishListening();
  Future<void> cancelRecognition();
}

abstract interface class SpeechSynthesis {
  Future<void> speak(int id, String text, VoiceSettings settings);
  Future<void> stopSpeech();
}

abstract interface class VoiceDiscovery {
  Future<bool> supportsOnDeviceRecognition();
  Future<List<InstalledVoice>> installedVoices(String language);
}

class VoiceServices {
  const VoiceServices(
    this.recognition,
    this.synthesis,
    this.discovery,
    this.events, {
    this.release,
  });

  factory VoiceServices.android() {
    final bridge = _AndroidVoice();
    return VoiceServices(
      bridge,
      bridge,
      bridge,
      bridge.events.stream,
      release: bridge.dispose,
    );
  }

  final SpeechRecognition recognition;
  final SpeechSynthesis synthesis;
  final VoiceDiscovery discovery;
  final Stream<VoiceEvent> events;
  final VoidCallback? release;
}

/// Coordinates foreground audio and ignores callbacks from invalidated sessions.
class VoiceController extends ChangeNotifier {
  VoiceController(this.services, this.onTranscript) {
    _events = services.events.listen(_handleEvent);
  }

  final VoiceServices services;
  final ValueChanged<String> onTranscript;
  late final StreamSubscription<VoiceEvent> _events;
  VoiceSettings settings = const VoiceSettings();
  VoicePhase phase = VoicePhase.idle;
  String partial = '';
  String? failure;
  int _serial = 0;
  int? _active;
  bool _foreground = true;
  bool _disposed = false;
  Timer? _deadline;

  bool get recognizing =>
      phase == VoicePhase.permission ||
      phase == VoicePhase.starting ||
      phase == VoicePhase.listening ||
      phase == VoicePhase.transcribing;
  bool get active => _active != null;

  bool _playbackActive = false;
  bool get playbackActive => _playbackActive;
  bool get microphoneActive => active && phase == VoicePhase.listening;

  void configure(VoiceSettings value) {
    settings = value;
    notifyListeners();
  }

  void setForeground(bool value) {
    _foreground = value;
    if (!value && active && phase != VoicePhase.permission) unawaited(cancel());
  }

  Future<void> start() async {
    if (active || !_foreground) return;
    final id = _begin(VoicePhase.permission);
    try {
      final available = await services.discovery.supportsOnDeviceRecognition();
      if (_active != id) return;
      if (!_foreground) {
        _finish(VoicePhase.stopped);
        return;
      }
      if (!available) {
        _fail(const VoiceFailure('voiceUnsupported'));
        return;
      }
      final allowed = await services.recognition.requestPermission();
      if (_active != id) return;
      if (!allowed) {
        _finish(VoicePhase.denied);
        return;
      }
      if (!_foreground) {
        _finish(VoicePhase.stopped);
        return;
      }
      phase = VoicePhase.starting;
      notifyListeners();
      _arm(id, const Duration(seconds: 10));
      await services.recognition.listen(id, settings.language);
    } catch (error) {
      if (_active == id) _fail(error);
    }
  }

  Future<void> finishListening() async {
    final id = _active;
    if (id == null || phase != VoicePhase.listening) return;
    phase = VoicePhase.transcribing;
    notifyListeners();
    _arm(id, const Duration(seconds: 8));
    try {
      await services.recognition.finishListening();
    } catch (error) {
      if (_active == id) _fail(error);
    }
  }

  Future<void> play(String text) async {
    if (active || !_foreground || text.trim().isEmpty) return;
    final id = _begin(VoicePhase.speaking);
    _arm(id, const Duration(seconds: 10));
    try {
      await services.synthesis.speak(id, text, settings);
      if (_active == id) _arm(id, const Duration(minutes: 2));
    } catch (error) {
      if (_active == id) _fail(error);
    }
  }

  Future<void> cancel({bool reset = false}) async {
    final wasRecognizing = recognizing;
    final wasSpeaking = phase == VoicePhase.speaking;
    if (active || reset) _finish(reset ? VoicePhase.idle : VoicePhase.stopped);
    await _release(wasRecognizing, wasSpeaking);
  }

  int _begin(VoicePhase next) {
    final id = ++_serial;
    _active = id;
    phase = next;
    failure = null;
    partial = '';
    notifyListeners();
    return id;
  }

  void _arm(int id, Duration duration) {
    _deadline?.cancel();
    _deadline = Timer(duration, () {
      if (_active == id) _fail(const VoiceFailure('voiceTimeout'));
    });
  }

  void _finish(VoicePhase next, {String? code}) {
    _deadline?.cancel();
    _active = null;
    _playbackActive = false;
    partial = '';
    failure = code;
    phase = next;
    if (!_disposed) notifyListeners();
  }

  void _fail(Object error) {
    final wasRecognizing = recognizing;
    final wasSpeaking = phase == VoicePhase.speaking;
    final code = error is VoiceFailure ? error.code : 'voiceError';
    _finish(switch (code) {
      'voiceOffline' => VoicePhase.offline,
      'voiceDenied' => VoicePhase.denied,
      'voiceInterrupted' => VoicePhase.stopped,
      _ => VoicePhase.error,
    }, code: code);
    unawaited(_release(wasRecognizing, wasSpeaking));
  }

  Future<void> _release(bool recognition, bool synthesis) async {
    try {
      if (recognition) await services.recognition.cancelRecognition();
      if (synthesis) await services.synthesis.stopSpeech();
    } on Object {
      // Native lifecycle cleanup also runs independently of the Flutter view.
    }
  }

  void _handleEvent(VoiceEvent event) {
    if (event.id != _active) return;
    switch (event.type) {
      case VoiceEventType.listening:
        phase = VoicePhase.listening;
        _arm(event.id, const Duration(seconds: 45));
        notifyListeners();
      case VoiceEventType.transcribing:
        phase = VoicePhase.transcribing;
        _arm(event.id, const Duration(seconds: 8));
        notifyListeners();
      case VoiceEventType.partial:
        partial = event.value;
        notifyListeners();
      case VoiceEventType.finalText:
        onTranscript(event.value);
        _finish(VoicePhase.idle);
      case VoiceEventType.speechStarted:
        if (phase != VoicePhase.speaking) return;
        _playbackActive = true;
        notifyListeners();
      case VoiceEventType.speechDone:
        _finish(VoicePhase.idle);
      case VoiceEventType.interrupted:
        _finish(VoicePhase.stopped);
      case VoiceEventType.error:
        _fail(VoiceFailure(event.value));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _deadline?.cancel();
    unawaited(_release(recognizing, phase == VoicePhase.speaking));
    _active = null;
    unawaited(_events.cancel());
    services.release?.call();
    super.dispose();
  }
}

class _AndroidVoice
    implements SpeechRecognition, SpeechSynthesis, VoiceDiscovery {
  _AndroidVoice() {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'voiceEvent') return;
      final args = Map<Object?, Object?>.from(call.arguments as Map);
      events.add(
        VoiceEvent(
          args['id'] as int,
          VoiceEventType.values.byName(args['type'] as String),
          args['value'] as String? ?? '',
        ),
      );
    });
  }

  static const _channel = MethodChannel('avenelle/voice');
  final events = StreamController<VoiceEvent>.broadcast();

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (error) {
      throw VoiceFailure(error.code);
    } on MissingPluginException {
      throw const VoiceFailure('voiceUnsupported');
    }
  }

  @override
  Future<bool> requestPermission() async =>
      await _call<bool>('permission') ?? false;

  @override
  Future<bool> supportsOnDeviceRecognition() async =>
      await _call<bool>('supportsRecognition') ?? false;

  @override
  Future<void> listen(int id, String language) =>
      _call<void>('listen', {'id': id, 'language': language});

  @override
  Future<void> finishListening() => _call<void>('finishListening');

  @override
  Future<void> cancelRecognition() => _call<void>('cancelRecognition');

  @override
  Future<List<InstalledVoice>> installedVoices(String language) async {
    final values =
        await _call<List<Object?>>('voices', {'language': language}) ?? [];
    return values
        .map((value) {
          final map = value as Map<Object?, Object?>;
          return InstalledVoice(
            map['id'] as String,
            map['language'] as String,
            map['label'] as String,
          );
        })
        .toList(growable: false);
  }

  @override
  Future<void> speak(int id, String text, VoiceSettings settings) =>
      _call<void>('speak', {
        'id': id,
        'text': text,
        'language': settings.language,
        'voice': settings.voiceId,
        'rate': settings.rate,
        'pitch': settings.pitch,
      });

  @override
  Future<void> stopSpeech() => _call<void>('stopSpeech');

  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(events.close());
  }
}
