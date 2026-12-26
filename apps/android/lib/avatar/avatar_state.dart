import '../voice.dart';
import '../voice_dialogue.dart';

enum AvatarActivity {
  idle,
  listening,
  transcribing,
  thinking,
  speaking,
  interrupted,
  muted,
  offline,
  error,
}

enum AvatarExpression { neutral, cheerful }

class AvatarPreferences {
  const AvatarPreferences({
    this.visible = true,
    this.animate = true,
    this.reducedMotion = false,
    this.large = false,
    this.threeD = true,
  });

  final bool visible;
  final bool animate;
  final bool reducedMotion;
  final bool large;

  /// Whether to use the 3D character where the app has room for her.
  final bool threeD;

  AvatarPreferences withChanges({
    bool? visible,
    bool? animate,
    bool? reducedMotion,
    bool? large,
    bool? threeD,
  }) => AvatarPreferences(
    visible: visible ?? this.visible,
    animate: animate ?? this.animate,
    reducedMotion: reducedMotion ?? this.reducedMotion,
    large: large ?? this.large,
    threeD: threeD ?? this.threeD,
  );
}

/// A read-only projection of interaction and native audio signals.
AvatarActivity avatarActivity({
  VoicePhase audio = VoicePhase.idle,
  bool playing = false,
  bool generating = false,
  bool muted = false,
  bool interrupted = false,
  bool offline = false,
  bool failed = false,
}) {
  if (playing) return AvatarActivity.speaking;
  if (audio == VoicePhase.listening && !muted) return AvatarActivity.listening;
  if (audio == VoicePhase.transcribing && !muted) {
    return AvatarActivity.transcribing;
  }
  if (offline || audio == VoicePhase.offline) return AvatarActivity.offline;
  if (failed || audio == VoicePhase.denied || audio == VoicePhase.error) {
    return AvatarActivity.error;
  }
  if (generating) return AvatarActivity.thinking;
  if (interrupted || audio == VoicePhase.stopped) {
    return AvatarActivity.interrupted;
  }
  if (muted) return AvatarActivity.muted;
  return AvatarActivity.idle;
}

AvatarActivity dialogueAvatarActivity(VoiceDialogue dialogue) {
  final phase = dialogue.phase;
  final audio = switch (phase) {
    DialoguePhase.listening || DialoguePhase.speaking => dialogue.voice.phase,
    _ => VoicePhase.idle,
  };
  return avatarActivity(
    audio: audio,
    playing: phase == DialoguePhase.speaking && dialogue.voice.playbackActive,
    generating: phase == DialoguePhase.thinking,
    muted: dialogue.muted && dialogue.hasSession,
    interrupted: dialogue.error == 'voiceInterrupted',
    offline: phase == DialoguePhase.offline,
    failed: phase == DialoguePhase.error || dialogue.error == 'dialogueExpired',
  );
}

extension AvatarActivityLabel on AvatarActivity {
  String get labelKey => switch (this) {
    AvatarActivity.idle => 'avatarReady',
    AvatarActivity.listening => 'voiceListening',
    AvatarActivity.transcribing => 'voiceTranscribing',
    AvatarActivity.thinking => 'thinking',
    AvatarActivity.speaking => 'voiceSpeaking',
    AvatarActivity.interrupted => 'voiceInterrupted',
    AvatarActivity.muted => 'avatarMuted',
    AvatarActivity.offline => 'offline',
    AvatarActivity.error => 'avatarError',
  };
}
