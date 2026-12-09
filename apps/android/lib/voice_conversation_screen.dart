import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'strings.dart';
import 'voice.dart';
import 'voice_dialogue.dart';

class VoiceConversationScreen extends StatelessWidget {
  const VoiceConversationScreen({
    super.key,
    required this.dialogue,
    required this.arabic,
    required this.onSignOut,
  });

  final VoiceDialogue dialogue;
  final bool arabic;
  final VoidCallback onSignOut;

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
    final colors = theme.colorScheme;
    final phase = dialogue.phase;
    final voice = dialogue.voice;
    final audioActive = dialogue.micActive || phase == DialoguePhase.speaking;
    final span = dialogue.duration.inSeconds;
    final phaseLabel = tr(switch (phase) {
      DialoguePhase.ready => 'dialogueReady',
      DialoguePhase.connecting => 'dialogueConnecting',
      DialoguePhase.listening =>
        voice.phase == VoicePhase.permission
            ? 'voicePermission'
            : voice.phase == VoicePhase.transcribing
            ? 'voiceTranscribing'
            : voice.phase == VoicePhase.starting
            ? 'voiceStarting'
            : 'voiceListening',
      DialoguePhase.thinking => 'thinking',
      DialoguePhase.speaking => 'voiceSpeaking',
      DialoguePhase.paused => 'dialoguePaused',
      DialoguePhase.offline => 'offline',
      DialoguePhase.error => 'voiceError',
      DialoguePhase.stopped => 'voiceStopped',
    });
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 650),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('dialogueProcessing'), textAlign: TextAlign.center),
              const SizedBox(height: 26),
              Semantics(
                liveRegion: true,
                label: phaseLabel,
                excludeSemantics: true,
                child: Center(
                  child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 260),
                    width: audioActive ? 112 : 92,
                    height: audioActive ? 112 : 92,
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      shape: BoxShape.circle,
                      border: Border.all(
                        width: audioActive ? 4 : 2,
                        color: dialogue.micActive
                            ? colors.secondary
                            : colors.primary,
                      ),
                    ),
                    child: Icon(
                      dialogue.micActive ? Icons.mic : Icons.graphic_eq,
                      color: colors.secondary,
                      size: 35,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                phaseLabel,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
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
                SelectableText(
                  voice.partial.isEmpty ? dialogue.transcript : voice.partial,
                ),
              ],
              if (dialogue.response.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('Avenelle', style: theme.textTheme.titleMedium),
                SelectableText(dialogue.response),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
