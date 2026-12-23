import 'package:material_ui/material_ui.dart';

import 'actions/action_engine.dart';
import 'chat_api.dart';
import 'strings.dart';

class ProviderSettings extends StatefulWidget {
  const ProviderSettings({
    super.key,
    required this.api,
    required this.arabic,
    this.browser,
  });

  final ProviderStatusApi api;
  final bool arabic;

  /// Opens Google sign-in; defaults to the Android HTTPS handoff bridge.
  final DeviceActions? browser;

  @override
  State<ProviderSettings> createState() => _ProviderSettingsState();
}

class _ProviderSettingsState extends State<ProviderSettings>
    with WidgetsBindingObserver {
  late Future<List<ProviderStatus>> _providers = _load();
  bool _busy = false;
  String? _error;
  String? _notice;

  String tr(String key) => label(key, widget.arabic);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The Google check finishes in the browser; refresh when the user returns.
    if (state == AppLifecycleState.resumed && !_busy) {
      // A block body: setState must not return the Future.
      setState(() {
        _notice = null;
        _providers = _load();
      });
    }
  }

  Future<void> _verifyBilling() async {
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final url = await widget.api.startBillingCheck();
      await (widget.browser ?? AndroidDeviceActions()).invoke('web.open', {
        'target': url.toString(),
      });
      _notice = tr('billingCheckOpened');
    } on Exception {
      _error = tr('billingCheckFailed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void didUpdateWidget(ProviderSettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api) {
      _error = null;
      _providers = _load();
    }
  }

  Future<List<ProviderStatus>> _load() async {
    final providers = await widget.api.providers();
    final gemini = providers.where((provider) => provider.id == 'gemini');
    // Stop using a cloud model the server no longer offers.
    if (widget.api.cloudModel != null &&
        !gemini.any((p) => p.available && p.model == widget.api.cloudModel)) {
      widget.api.cloudModel = null;
    }
    final groq = providers.where((provider) => provider.id == 'groq');
    if (widget.api.backupModel != null &&
        !groq.any((p) => p.available && p.model == widget.api.backupModel)) {
      widget.api.backupModel = null;
    }
    return providers;
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiFailure {
      _error = tr('providerSaveFailed');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _providers = _load();
        });
      }
    }
  }

  Future<void> _editKey(String provider) async {
    final result = await showDialog<(String, bool)>(
      context: context,
      builder: (context) =>
          _KeyDialog(arabic: widget.arabic, provider: provider),
    );
    if (result case (final key, final attested)) {
      await _run(
        () => widget.api.saveCredential(
          provider,
          key,
          freeTierAttested: attested,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        tr('providerPrivacy'),
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      // Room for the floating label of the field below.
      const SizedBox(height: 16),
      FutureBuilder<List<ProviderStatus>>(
        future: _providers,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Text(tr('providerUnavailable'));
          final providers = snapshot.data;
          if (providers == null) return const LinearProgressIndicator();
          final active =
              widget.api.cloudModel ??
              providers
                  .where((provider) => provider.eligibility == 'mock')
                  .map((provider) => provider.model)
                  .whereType<String>()
                  .firstOrNull;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (active != null)
                InputDecorator(
                  decoration: InputDecoration(labelText: tr('providerModel')),
                  child: Text(active),
                ),
              for (final provider in providers)
                switch (provider.id) {
                  'gemini' => _gemini(provider),
                  'groq' => _groq(provider),
                  _ => _status(provider),
                },
              if (_error case final String error)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          );
        },
      ),
    ],
  );

  Widget _status(ProviderStatus provider) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(
      provider.target == 'cloud'
          ? Icons.cloud_outlined
          : Icons.science_outlined,
    ),
    title: Text(switch (provider.id) {
      'openrouter' => 'OpenRouter',
      _ => tr('mock'),
    }),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr(provider.target == 'cloud' ? 'providerDisabled' : 'mockDetail'),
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
  );

  Widget _gemini(ProviderStatus provider) {
    final model = provider.model;
    final enabled = provider.available && model != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.cloud_outlined),
          title: const Text('Google Gemini'),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(switch ((enabled, provider.billingStatus)) {
                  (true, 'free') => 'geminiReadyVerified',
                  (true, _) => 'geminiReady',
                  (false, null)
                      when provider.credentialConfigured &&
                          provider.billingCheckAvailable =>
                    'geminiNeedsCheck',
                  _ => 'geminiNeedsKey',
                }),
              ),
              Text(
                tr(
                  provider.credentialConfigured
                      ? 'providerKeyStored'
                      : 'providerKeyMissing',
                ),
              ),
              if (provider.dailyRequests case final int limit)
                Text('${tr('providerDailyLimit')} $limit'),
              if (provider.credentialConfigured)
                Text(switch (provider.billingStatus) {
                  'free' => '${tr('billingFree')} ${_day(provider)}',
                  'billed' => tr('billingBilled'),
                  _ => tr('billingUnchecked'),
                }),
            ],
          ),
        ),
        if (enabled)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('geminiUse')),
            subtitle: Text(tr('geminiDisclosure')),
            value: widget.api.cloudModel == model,
            onChanged: _busy
                ? null
                : (value) => setState(
                    () => widget.api.cloudModel = value ? model : null,
                  ),
          ),
        if (enabled && widget.api.cloudModel == model)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('cloudMemoryUse')),
            subtitle: Text(tr('cloudMemoryDisclosure')),
            value: widget.api.shareMemoryWithCloud,
            onChanged: _busy
                ? null
                : (value) =>
                      setState(() => widget.api.shareMemoryWithCloud = value),
          ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton(
              onPressed: _busy ? null : () => _editKey('gemini'),
              child: Text(
                tr(
                  provider.credentialConfigured ? 'geminiReplace' : 'geminiAdd',
                ),
              ),
            ),
            if (provider.billingCheckAvailable)
              OutlinedButton(
                onPressed: _busy ? null : _verifyBilling,
                child: Text(tr('billingVerify')),
              ),
            if (provider.credentialConfigured)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(() => widget.api.removeCredential('gemini')),
                child: Text(tr('geminiRemove')),
              ),
          ],
        ),
        if (_notice case final String notice) Text(notice),
      ],
    );
  }

  Widget _groq(ProviderStatus provider) {
    final model = provider.model;
    final enabled = provider.available && model != null;
    final geminiOn = widget.api.cloudModel != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.cloud_outlined),
          title: const Text('Groq'),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr(enabled ? 'groqReady' : 'groqNeedsKey')),
              Text(
                tr(
                  provider.credentialConfigured
                      ? 'providerKeyStored'
                      : 'providerKeyMissing',
                ),
              ),
            ],
          ),
        ),
        if (enabled)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('groqUse')),
            subtitle: Text(tr(geminiOn ? 'groqDisclosure' : 'groqNeedsGemini')),
            value: geminiOn && widget.api.backupModel == model,
            onChanged: _busy || !geminiOn
                ? null
                : (value) => setState(
                    () => widget.api.backupModel = value ? model : null,
                  ),
          ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton(
              onPressed: _busy ? null : () => _editKey('groq'),
              child: Text(
                tr(provider.credentialConfigured ? 'geminiReplace' : 'groqAdd'),
              ),
            ),
            if (provider.credentialConfigured)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(() => widget.api.removeCredential('groq')),
                child: Text(tr('geminiRemove')),
              ),
          ],
        ),
      ],
    );
  }

  String _day(ProviderStatus provider) {
    final at = provider.billingCheckedAt?.toLocal();
    if (at == null) return '';
    String two(int value) => value.toString().padLeft(2, '0');
    return '(${at.year}-${two(at.month)}-${two(at.day)})';
  }
}

class _KeyDialog extends StatefulWidget {
  const _KeyDialog({required this.arabic, required this.provider});

  final bool arabic;

  /// gemini or groq; picks the title and the no-billing confirmation.
  final String provider;

  @override
  State<_KeyDialog> createState() => _KeyDialogState();
}

class _KeyDialogState extends State<_KeyDialog> {
  final _key = TextEditingController();
  bool _attested = false;

  String tr(String key) => label(key, widget.arabic);

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final key = _key.text.trim();
    return AlertDialog(
      title: Text(tr('${widget.provider}KeyTitle')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _key,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(labelText: tr('geminiKeyLabel')),
              onChanged: (_) => setState(() {}),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _attested,
              title: Text(tr('${widget.provider}Attest')),
              onChanged: (value) => setState(() => _attested = value ?? false),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('cancel')),
        ),
        FilledButton(
          onPressed: key.length < 8
              ? null
              : () => Navigator.pop(context, (key, _attested)),
          child: Text(tr('save')),
        ),
      ],
    );
  }
}
