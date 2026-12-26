import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'avatar/avatar_state.dart';
import 'avatar/avatar_view.dart';
import 'strings.dart';
import 'voice.dart';
import 'voice_dialogue.dart';
import 'text_direction.dart';

class VoiceConversationScreen extends StatelessWidget {
  const VoiceConversationScreen({
    super.key,
    required this.dialogue,
    required this.arabic,
    required this.onSignOut,
    this.avatar = const AvatarPreferences(),
    this.cloud = false,
    this.backup = false,
  });

  final VoiceDialogue dialogue;
  final bool arabic;
  final AvatarPreferences avatar;
  final VoidCallback onSignOut;

  /// Whether transcripts go to a cloud model instead of the mock provider.
  final bool cloud;

  /// Whether the backup provider may answer when the cloud model is busy.
  final bool backup;

  String tr(String key) => label(key, arabic);

  @override
  Widget build(BuildContext context) => PopScope<void>(
    onPopInvokedWithResult: (popped, _) {
      if (popped) unawaited(dialogue.stop());
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(tr('dialogueTitle')),
        actions: [
          IconButton(
            tooltip: tr('signOut'),
            onPressed: () {
              unawaited(dialogue.stop());
              onSignOut();
              Navigator.of(context).pop();
            },
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: dialogue,
          builder: (context, _) => _body(context),
        ),
      ),
    ),
  );

  Widget _body(BuildContext context) {
    final theme = Theme.of(context);
    final phase = dialogue.phase;
    final voice = dialogue.voice;
    final activity = dialogueAvatarActivity(dialogue);
    final span = dialogue.duration.inSeconds;
    final phaseLabel = tr(
      activity == AvatarActivity.idle
          ? switch (phase) {
              DialoguePhase.ready => 'dialogueReady',
              DialoguePhase.connecting => 'dialogueConnecting',
              DialoguePhase.listening =>
                voice.phase == VoicePhase.permission
                    ? 'voicePermission'
                    : 'voiceStarting',
              DialoguePhase.speaking => 'avatarPreparingSpeech',
              DialoguePhase.stopped => 'voiceStopped',
              _ => 'dialoguePaused',
            }
          : activity.labelKey,
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 650),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(switch ((cloud, backup)) {
                  (true, true) => 'dialogueProcessingBackup',
                  (true, false) => 'dialogueProcessingCloud',
                  _ => 'dialogueProcessing',
                }),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 26),
              Center(
                // A soft warm glow behind Avenelle.
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        Theme.of(context).colorScheme.primary
                            .withValues(alpha: .28),
                        Theme.of(context).colorScheme.primary
                            .withValues(alpha: 0),
                      ],
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: AvatarView(
                      activity: activity,
                      preferences: avatar,
                      compactSize: 176,
                      largeSize: 208,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Semantics(
                liveRegion: true,
                child: Text(
                  phaseLabel,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              Text(
                '${span ~/ 60}:${(span % 60).toString().padLeft(2, '0')} · '
                '${tr(dialogue.micActive ? 'dialogueMicOn' : 'dialogueMicOff')}',
                textAlign: TextAlign.center,
              ),
              if (dialogue.error case final code?) ...[
                const SizedBox(height: 8),
                Text(tr(code), textAlign: TextAlign.center),
              ],
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                // Lets the menu shrink on narrow screens with large text.
                isExpanded: true,
                initialValue: voice.settings.language,
                decoration: InputDecoration(
                  labelText: tr('voiceLanguageLabel'),
                ),
                items: const [
                  DropdownMenuItem(value: 'en-US', child: Text('English')),
                  DropdownMenuItem(value: 'ar-SA', child: Text('العربية')),
                ],
                onChanged: dialogue.canStart
                    ? (language) {
                        if (language == null) return;
                        final current = voice.settings;
                        voice.configure(
                          VoiceSettings(
                            language: language,
                            rate: current.rate,
                            pitch: current.pitch,
                            voiceId: current.language == language
                                ? current.voiceId
                                : null,
                            autoSpeak: current.autoSpeak,
                          ),
                        );
                      }
                    : null,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  if (dialogue.canStart)
                    FilledButton.icon(
                      onPressed: dialogue.start,
                      icon: const Icon(Icons.mic_none),
                      label: Text(tr('dialogueStart')),
                    ),
                  if (dialogue.canResume)
                    FilledButton.tonal(
                      onPressed: dialogue.resume,
                      child: Text(tr('dialogueResume')),
                    ),
                  if (dialogue.hasSession) ...[
                    OutlinedButton(
                      onPressed: dialogue.toggleMute,
                      child: Text(
                        tr(dialogue.muted ? 'dialogueUnmute' : 'dialogueMute'),
                      ),
                    ),
                    if (phase == DialoguePhase.listening &&
                        voice.phase == VoicePhase.listening)
                      TextButton(
                        onPressed: voice.finishListening,
                        child: Text(tr('voiceFinish')),
                      ),
                    if (dialogue.canInterrupt)
                      OutlinedButton(
                        onPressed: dialogue.interrupt,
                        child: Text(tr('dialogueInterrupt')),
                      ),
                  ],
                  if (dialogue.hasSession || phase == DialoguePhase.connecting)
                    FilledButton.tonalIcon(
                      onPressed: dialogue.stop,
                      icon: const Icon(Icons.stop),
                      label: Text(tr('dialogueStop')),
                    ),
                ],
              ),
              if (voice.partial.isNotEmpty ||
                  dialogue.transcript.isNotEmpty) ...[
                const SizedBox(height: 22),
                Text(
                  tr('dialogueTranscript'),
                  style: theme.textTheme.titleMedium,
                ),
                Builder(
                  builder: (context) {
                    final heard = voice.partial.isEmpty
                        ? dialogue.transcript
                        : voice.partial;
                    return SelectableText(
                      heard,
                      textDirection: contentDirection(heard),
                    );
                  },
                ),
              ],
              if (dialogue.response.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('Avenelle', style: theme.textTheme.titleMedium),
                SelectableText(
                  dialogue.response,
                  textDirection: contentDirection(dialogue.response),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
