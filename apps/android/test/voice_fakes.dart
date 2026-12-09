import 'dart:async';

import 'package:avenelle/voice.dart';

class FakeVoice implements SpeechRecognition, SpeechSynthesis, VoiceDiscovery {
  final events = StreamController<VoiceEvent>.broadcast(sync: true);
  late final ports = VoiceServices(this, this, this, events.stream);
  bool permission = true;
  bool recognitionSupported = true;
  Completer<bool>? deferredPermission;
  String? failure;
  int permissionRequests = 0;
  int starts = 0;
  int finishes = 0;
  int cancels = 0;
  int speechStops = 0;
  int? id;
  String? language;
  String? spoken;
  VoiceSettings? spokenSettings;
  final queriedLanguages = <String>[];

  void emit(VoiceEventType kind, [String value = '']) =>
      events.add(VoiceEvent(id!, kind, value));

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return deferredPermission == null ? permission : deferredPermission!.future;
  }

  @override
  Future<void> listen(int id, String language) async {
    starts++;
    this.id = id;
    this.language = language;
    if (failure case final code?) throw VoiceFailure(code);
    emit(VoiceEventType.listening);
  }

  @override
  Future<void> finishListening() async {
    finishes++;
  }

  @override
  Future<void> cancelRecognition() async {
    cancels++;
  }

  @override
  Future<void> speak(int id, String text, VoiceSettings settings) async {
    this.id = id;
    if (failure case final code?) throw VoiceFailure(code);
    spoken = text;
    spokenSettings = settings;
  }

  @override
  Future<void> stopSpeech() async {
    speechStops++;
  }

  @override
  Future<List<InstalledVoice>> installedVoices(String language) async {
    queriedLanguages.add(language);
    return [
      InstalledVoice('local-$language', language, 'Device voice $language'),
    ];
  }

  @override
  Future<bool> supportsOnDeviceRecognition() async => recognitionSupported;
}
