import 'package:material_ui/material_ui.dart';

import 'chat_api.dart';
import 'strings.dart';

class ProviderSettings extends StatefulWidget {
  const ProviderSettings({super.key, required this.api, required this.arabic});

  final ProviderStatusApi api;
  final bool arabic;

  @override
  State<ProviderSettings> createState() => _ProviderSettingsState();
}

class _ProviderSettingsState extends State<ProviderSettings> {
  late final Future<List<ProviderStatus>> _providers = widget.api.providers();

  String tr(String key) => label(key, widget.arabic);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Divider(),
      Text(
        tr('providerHeading'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      Text(tr('providerPrivacy')),
      FutureBuilder<List<ProviderStatus>>(
        future: _providers,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Text(tr('providerUnavailable'));
          final providers = snapshot.data;
          if (providers == null) return const LinearProgressIndicator();
          final models = providers
              .where((provider) => provider.eligibility == 'mock')
              .map((provider) => provider.model)
              .whereType<String>()
              .toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (models.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: models.first,
                  decoration: InputDecoration(labelText: tr('providerModel')),
                  items: [
                    for (final model in models)
                      DropdownMenuItem(value: model, child: Text(model)),
                  ],
                  // The only eligible model is the one used by the chat API.
                  onChanged: null,
                ),
              for (final provider in providers)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    provider.target == 'cloud'
                        ? Icons.cloud_outlined
                        : Icons.science_outlined,
                  ),
                  title: Text(switch (provider.id) {
                    'gemini' => 'Google Gemini',
                    'openrouter' => 'OpenRouter',
                    _ => tr('mock'),
                  }),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(
                          provider.target == 'cloud'
                              ? 'providerDisabled'
                              : 'mockDetail',
                        ),
                      ),
                      if (provider.textStreaming) Text(tr('providerText')),
                      if (provider.target == 'cloud')
                        Text(
                          tr(
                            provider.credentialConfigured
                                ? 'providerKeyStored'
                                : 'providerKeyMissing',
                          ),
                        ),
                      if (provider.dailyRequests case final int limit)
                        Text('${tr('providerDailyLimit')} $limit'),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}
