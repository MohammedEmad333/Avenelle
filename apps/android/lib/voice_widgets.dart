import 'package:material_ui/material_ui.dart';

import 'strings.dart';
import 'voice.dart';

class VoiceStatus extends StatelessWidget {
  const VoiceStatus({super.key, required this.voice, required this.arabic});
  final VoiceController voice;
  final bool arabic;

  @override
  Widget build(BuildContext context) {
    final phase = voice.phase;
    if (phase == VoicePhase.idle) return const SizedBox.shrink();
    final key =
        voice.failure ??
        switch (phase) {
          VoicePhase.permission => 'voicePermission',
          VoicePhase.starting => 'voiceStarting',
          VoicePhase.listening => 'voiceListening',
          VoicePhase.transcribing => 'voiceTranscribing',
          VoicePhase.speaking =>
            voice.playbackActive ? 'voiceSpeaking' : 'avatarPreparingSpeech',
          VoicePhase.stopped => 'voiceStopped',
          VoicePhase.offline => 'voiceOffline',
          VoicePhase.denied => 'voiceDenied',
          _ => 'voiceError',
        };
    final color = Theme.of(context).colorScheme.secondary;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            if (voice.active)
              SizedBox.square(
                dimension: 15,
                child: CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation(color),
                  strokeWidth: 2,
                ),
              )
            else
              Icon(Icons.info_outline, size: 17, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label(key, arabic), style: TextStyle(color: color)),
                  if (voice.partial.isNotEmpty)
                    Text(
                      voice.partial,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            if (voice.recognizing)
              IconButton(
                tooltip: label('voiceCancel', arabic),
                onPressed: voice.cancel,
                icon: const Icon(Icons.close),
              ),
          ],
        ),
      ),
    );
  }
}

class VoicePreferences extends StatefulWidget {
  const VoicePreferences({
    super.key,
    required this.voice,
    required this.arabic,
  });
  final VoiceController voice;
  final bool arabic;

  @override
  State<VoicePreferences> createState() => _VoicePreferencesState();
}

class _VoicePreferencesState extends State<VoicePreferences> {
  late Future<List<InstalledVoice>> _voices;
  late Future<bool> _recognitionAvailable;
  String tr(String key) => label(key, widget.arabic);

  @override
  void initState() {
    super.initState();
    _reloadVoices();
    _recognitionAvailable = widget.voice.services.discovery
        .supportsOnDeviceRecognition();
  }

  void _reloadVoices() {
    _voices = widget.voice.services.discovery.installedVoices(
      widget.voice.settings.language,
    );
  }

  void _change({
    String? language,
    String? selection,
    bool changeVoice = false,
    bool? autoSpeak,
    double? rate,
    double? pitch,
  }) {
    final current = widget.voice.settings;
    setState(() {
      widget.voice.configure(
        VoiceSettings(
          language: language ?? current.language,
          voiceId: language != null
              ? null
              : changeVoice
              ? selection
              : current.voiceId,
          autoSpeak: autoSpeak ?? current.autoSpeak,
          rate: rate ?? current.rate,
          pitch: pitch ?? current.pitch,
        ),
      );
      if (language != null) _reloadVoices();
    });
  }

  Widget _slider(String key, double value, ValueChanged<double> onChanged) =>
      Row(
        children: [
          Text(tr(key)),
          Expanded(
            child: Slider(
              min: 0.5,
              max: 1.5,
              divisions: 10,
              value: value,
              label: value.toStringAsFixed(1),
              semanticFormatterCallback: (amount) =>
                  '${tr(key)} ${amount.toStringAsFixed(1)}',
              onChanged: onChanged,
            ),
          ),
          Text(value.toStringAsFixed(1)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final settings = widget.voice.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('voicePrivacy'),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: settings.language,
          decoration: InputDecoration(labelText: tr('voiceLanguageLabel')),
          items: const [
            DropdownMenuItem(value: 'en-US', child: Text('English')),
            DropdownMenuItem(value: 'ar-SA', child: Text('العربية')),
          ],
          onChanged: (code) {
            if (code != null) _change(language: code);
          },
        ),
        FutureBuilder<bool>(
          future: _recognitionAvailable,
          builder: (context, snapshot) =>
              snapshot.hasError || snapshot.data == false
              ? Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(tr('voiceUnsupported')),
                )
              : const SizedBox.shrink(),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('voiceAuto')),
          value: settings.autoSpeak,
          onChanged: (enabled) => _change(autoSpeak: enabled),
        ),
        const SizedBox(height: 12),
        FutureBuilder<List<InstalledVoice>>(
          future: _voices,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            final voices = snapshot.data ?? [];
            if (voices.isEmpty) return Text(tr('voiceNoVoices'));
            final selected = voices.any((voice) => voice.id == settings.voiceId)
                ? settings.voiceId!
                : '';
            return DropdownButtonFormField<String>(
              key: ValueKey(settings.language),
              initialValue: selected,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('voiceChoice')),
              items: [
                DropdownMenuItem(value: '', child: Text(tr('voiceDefault'))),
                for (final voice in voices)
                  DropdownMenuItem(
                    value: voice.id,
                    child: Text(voice.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (id) =>
                  _change(selection: id == '' ? null : id, changeVoice: true),
            );
          },
        ),
        _slider('voiceRate', settings.rate, (rate) => _change(rate: rate)),
        _slider('voicePitch', settings.pitch, (pitch) => _change(pitch: pitch)),
      ],
    );
  }
}
