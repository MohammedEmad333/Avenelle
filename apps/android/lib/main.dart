import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'avatar/avatar_3d_view.dart';
import 'avatar/avatar_state.dart';
import 'avatar/avatar_view.dart';
import 'chat_api.dart';
import 'device_preferences.dart';
import 'actions/action_card.dart';
import 'actions/action_engine.dart';
import 'actions/action_list_screen.dart';
import 'actions/action_request.dart';
import 'memory_repository.dart';
import 'memory_screen.dart';
import 'provider_settings.dart';
import 'strings.dart';
import 'voice.dart';
import 'voice_conversation_screen.dart';
import 'voice_dialogue.dart';
import 'voice_widgets.dart';
import 'text_direction.dart';
import 'theme.dart';

void main() => runApp(const AvenelleApp());

class AvenelleApp extends StatefulWidget {
  const AvenelleApp({
    super.key,
    this.api,
    this.voiceServices,
    this.actionPorts,
    this.preferences = const AndroidPreferenceStore(),
    this.openRegistration = const bool.fromEnvironment(
      'AVENELLE_OPEN_REGISTRATION',
      defaultValue: true,
    ),
  });
  final ChatApi? api;
  final VoiceServices? voiceServices;

  /// Where notes are kept and phone actions run; null uses Android.
  final ActionPorts? actionPorts;

  /// Where language, tone and avatar choices are kept; null keeps nothing.
  final PreferenceStore? preferences;

  /// Off for builds that talk to a server with sign-up disabled.
  final bool openRegistration;

  @override
  State<AvenelleApp> createState() => _AvenelleAppState();
}

class _AvenelleAppState extends State<AvenelleApp> with WidgetsBindingObserver {
  late final ChatApi _api = widget.api ?? HttpChatApi.fromEnvironment();
  late final VoiceController _voice;
  VoiceDialogue? _dialogue;
  MemoryRepository? _memory;
  AvatarPreferences _avatar = const AvatarPreferences();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _message = TextEditingController();
  final _conversations = <Conversation>[];
  final _messages = <ChatMessage>[];
  Conversation? _selected;
  bool _arabic = false;
  bool _appResumed = true;
  bool _drawerOpen = false;
  bool _settingsOpen = false;

  bool get _cloudChat => switch (_api) {
    ProviderStatusApi(:final cloudModel?) => cloudModel.isNotEmpty,
    _ => false,
  };

  bool get _cloudBackup => switch (_api) {
    ProviderStatusApi(:final backupModel?) => backupModel.isNotEmpty,
    _ => false,
  };
  bool _signedIn = false;
  bool _restoring = false;
  bool _register = false;
  bool _loading = false;
  bool _moreMessages = false;
  bool _moreChats = false;
  bool _stopping = false;
  ActionEngine? _actions;
  bool _itemsOpen = false;

  /// Requests handled on this phone, shown among the chat messages.
  final _cards = <ActionItem>[];
  int _sessionVersion = 0;
  String _tone = 'balanced';
  String _address = 'unspecified';
  ({String? conversation, String text})? _failedTurn;
  String? _notice;
  String? _error;
  String? _turn;
  String? _pending;
  String _delta = '';

  String tr(String key) => label(key, _arabic);
  bool get _busy => _loading || _turn != null;

  @override
  void initState() {
    super.initState();
    _voice = VoiceController(
      widget.voiceServices ?? VoiceServices.android(),
      _insertTranscript,
    );
    _voice.addListener(_refreshVoice);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadPreferences());
    unawaited(_checkThreeD());
    if (_api is RememberedSession) {
      _restoring = true;
      unawaited(_restoreSession());
    }
  }

  /// Whether this build and phone can show the 3D character.
  bool _threeD = false;

  Future<void> _checkThreeD() async {
    final available = await Avatar3DView.available();
    if (mounted && available) setState(() => _threeD = true);
  }

  bool _preferencesChanged = false;

  Future<void> _loadPreferences() async {
    final store = widget.preferences;
    if (store == null) return;
    try {
      final data = await store.read();
      // A choice made while loading wins over the saved one.
      if (data == null || !mounted || _preferencesChanged) return;
      final saved = DevicePreferences.decode(data);
      setState(() {
        _arabic = saved.arabic;
        _tone = saved.tone;
        _avatar = saved.avatar;
      });
    } on Object {
      // Unreadable: keep the defaults; the next change saves new ones.
    }
  }

  Future<void> _savePreferences() async {
    _preferencesChanged = true;
    try {
      await widget.preferences?.write(
        DevicePreferences(
          arabic: _arabic,
          tone: _tone,
          avatar: _avatar,
        ).encode(),
      );
    } on Object {
      // Not saved this time; the choice still applies until the app closes.
    }
  }

  /// Signs a remembered device back in without asking for the password.
  Future<void> _restoreSession() async {
    final version = _sessionVersion;
    try {
      final restored = await (_api as RememberedSession).restore();
      if (!mounted || !restored || version != _sessionVersion) return;
      setState(() {
        _restoring = false;
        _signedIn = true;
      });
      unawaited(_loadAddress());
      await _reloadConversations();
    } catch (failure) {
      if (mounted) _showError(failure);
    } finally {
      if (mounted && _restoring) setState(() => _restoring = false);
    }
  }

  void _refreshVoice() {
    if (mounted) setState(() {});
  }

  void _insertTranscript(String text) {
    if (!mounted || !_signedIn) return;
    if (_dialogue case final dialogue?) {
      dialogue.acceptTranscript(text);
      return;
    }
    final existing = _message.text;
    final separator = existing.isEmpty || existing.endsWith(' ') ? '' : ' ';
    final available = 4000 - existing.runes.length - separator.length;
    if (available <= 0) return;
    final combined =
        existing + separator + String.fromCharCodes(text.runes.take(available));
    _message.value = TextEditingValue(
      text: combined,
      selection: TextSelection.collapsed(offset: combined.length),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appResumed = state == AppLifecycleState.resumed;
    if (_appResumed) {
      for (final card in _cards) {
        unawaited(card.recheck());
      }
    }
    _updateVoiceForeground();
    // The Android mic permission prompt can make the app temporarily inactive.
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (_dialogue case final dialogue?) unawaited(dialogue.stop());
      unawaited(_voice.cancel());
    }
  }

  void _updateVoiceForeground() =>
      _voice.setForeground(_appResumed && !_drawerOpen && !_settingsOpen);

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _actions?.close();
    _clearCards();
    _memory?.close();
    _dialogue?.dispose();
    _dialogue = null;
    _voice.removeListener(_refreshVoice);
    _voice.dispose();
    _email.dispose();
    _password.dispose();
    _message.dispose();
    super.dispose();
  }

  void _showError(Object failure) {
    final code = failure is ApiFailure ? failure.code : 'server';
    if (code == 'session') _clearSession();
    setState(() => _error = code);
  }

  Future<void> _loadAddress() async {
    if (_api case final AccountApi account) {
      final version = _sessionVersion;
      try {
        final address = await account.address();
        if (mounted && _sessionVersion == version) {
          setState(() => _address = address);
        }
      } on Object {
        // Keep the default; Settings can set it again.
      }
    }
  }

  Future<void> _chooseAddress(String address, VoidCallback refresh) async {
    if (_api case final AccountApi account) {
      final previous = _address;
      setState(() => _address = address);
      refresh();
      try {
        await account.setAddress(address);
      } on Object catch (failure) {
        if (!mounted) return;
        setState(() => _address = previous);
        refresh();
        _showError(failure);
      }
    }
  }

  void _clearSession() {
    _address = 'unspecified';
    _failedTurn = null;
    _sessionVersion++;
    _actions?.close();
    _actions = null;
    _clearCards();
    _memory?.close();
    _memory = null;
    if (_dialogue case final dialogue?) unawaited(dialogue.stop());
    _drawerOpen = false;
    _updateVoiceForeground();
    unawaited(_voice.cancel(reset: true));
    _voice.configure(const VoiceSettings());
    _password.clear();
    _message.clear();
    setState(() {
      _signedIn = false;
      _register = false;
      _selected = null;
      _loading = false;
      _turn = null;
      _pending = null;
      _delta = '';
      _stopping = false;
      _moreChats = false;
      _moreMessages = false;
      _conversations.clear();
      _messages.clear();
    });
  }

  Future<void> _authenticate() async {
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty ||
        password.runes.length < 15 ||
        password.runes.length > 128) {
      setState(() => _error = 'invalid');
      return;
    }
    setState(() {
      _loading = true;
      _notice = _error = null;
    });
    try {
      await _api.authenticate(email, password, register: _register);
      if (!mounted) return;
      _password.clear();
      if (_register) {
        setState(() {
          _register = false;
          _notice = 'registered';
        });
      } else {
        setState(() => _signedIn = true);
        unawaited(_loadAddress());
        await _reloadConversations();
      }
    } catch (failure) {
      if (mounted) _showError(failure);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reloadConversations({bool append = false}) async {
    final version = _sessionVersion;
    final page = await _api.conversations(
      offset: append ? _conversations.length : 0,
    );
    if (!mounted || version != _sessionVersion) return;
    setState(() {
      if (!append) _conversations.clear();
      _conversations.addAll(
        page.where((chat) => !_conversations.any((item) => item.id == chat.id)),
      );
      _moreChats = page.length == 50;
    });
  }

  Future<void> _loadHistory(Conversation chat, {bool append = false}) async {
    final version = _sessionVersion;
    final page = await _api.history(
      chat.id,
      before: append ? _messages.first.id : null,
    );
    if (!mounted || version != _sessionVersion || _selected?.id != chat.id) {
      return;
    }
    setState(() {
      if (!append) {
        _messages.clear();
        // The saved messages replace the turn that was on screen.
        _pending = null;
        _delta = '';
      }
      _messages.insertAll(0, page);
      _moreMessages = page.length == 50;
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    final version = _sessionVersion;
    setState(() {
      _loading = true;
      _notice = _error = null;
    });
    try {
      await action();
    } catch (failure) {
      if (mounted && version == _sessionVersion) _showError(failure);
    } finally {
      if (mounted && version == _sessionVersion) {
        setState(() => _loading = false);
      }
    }
  }

  Future<Conversation> _create() async {
    final version = _sessionVersion;
    final chat = await _api.create(tr('new'));
    if (mounted && _signedIn && version == _sessionVersion) {
      setState(() {
        _selected = chat;
        _messages.clear();
        _moreMessages = false;
        _conversations.insert(0, chat);
      });
    }
    return chat;
  }

  void _select(Conversation chat) {
    _run(() async {
      setState(() {
        _selected = chat;
        _clearCards();
        _messages.clear();
        _moreMessages = false;
      });
      await _loadHistory(chat);
    });
  }

  void _clearCards() {
    for (final card in _cards) {
      card.dispose();
    }
    _cards.clear();
  }

  /// The signed-in account's notes and reminders, opened once per session.
  Future<ActionEngine> _actionEngine(MemoryCloud api) async {
    if (_actions case final ready?) return ready;
    final version = _sessionVersion;
    final owner = await api.memoryAccount();
    final engine = ActionEngine(
      owner,
      widget.actionPorts?.store ?? AndroidActionStore(),
      widget.actionPorts?.device ?? AndroidDeviceActions(),
    );
    await engine.open();
    if (!mounted || version != _sessionVersion || !_signedIn) {
      engine.close();
      throw const ActionException('session');
    }
    // Two requests may have opened it at once; keep the first.
    return _actions ??= engine;
  }

  Future<void> _openItems(BuildContext context, MemoryCloud api) async {
    if (_itemsOpen) return;
    _itemsOpen = true;
    final navigator = Navigator.of(context);
    final version = _sessionVersion;
    try {
      final engine = await _actionEngine(api);
      if (!mounted || version != _sessionVersion) return;
      await navigator.push<void>(
        MaterialPageRoute(
          builder: (_) => ActionListScreen(engine: engine, arabic: _arabic),
        ),
      );
    } on Object catch (failure) {
      if (mounted && version == _sessionVersion) _showError(failure);
    } finally {
      _itemsOpen = false;
    }
  }

  Future<void> _send(BuildContext context) async {
    final text = _message.text.trim();
    if (_busy || text.isEmpty || _voice.recognizing) return;
    if (_api case final MemoryCloud api) {
      final request = parseAction(text, DateTime.now());
      var apps = const <String, String>{};
      if (request case AppRequest(:final name, :final browser)) {
        final version = _sessionVersion;
        setState(() => _loading = true);
        try {
          final installed = await (await _actionEngine(api)).apps();
          apps = matchApps(installed, name, browser: browser);
        } on Object {
          // Handled below: the card or the chat answers.
        }
        if (!mounted || version != _sessionVersion) return;
        setState(() => _loading = false);
      }
      if (!context.mounted) return;
      // "Open" something that is not an app is ordinary chat.
      final ordinary =
          request == null ||
          request is AppRequest && apps.isEmpty && !request.explicit;
      if (!ordinary) {
        _message.clear();
        if (request is ShowItemsRequest) {
          await _openItems(context, api);
          return;
        }
        final card = ActionItem(
          message: text,
          after: _messages.lastOrNull?.id,
          request: request,
          engine: () => _actionEngine(api),
          arabic: _arabic,
          apps: apps,
        );
        setState(() {
          _notice = _error = null;
          _cards.add(card);
        });
        await card.start();
        return;
      }
    }
    _message.clear();
    await _sendTurn(text);
  }

  void _sendCardAsChat(ActionItem card) {
    if (_busy || !_cards.remove(card)) return;
    card.dispose();
    unawaited(_sendTurn(card.message));
  }

  /// Sends [text] as a turn. With [retry], the server reuses the user message
  /// that the failed turn already stored.
  Future<void> _sendTurn(String text, {bool retry = false}) async {
    final version = _sessionVersion;
    final id = generationId();
    var started = false;
    var backup = false;
    String? completed;
    _failedTurn = null;
    setState(() {
      _turn = id;
      _pending = text;
      _delta = '';
      _notice = _error = null;
    });
    try {
      final chat = _selected ?? await _create();
      if (!mounted || version != _sessionVersion || _turn != id) return;
      await for (final event in _api.generate(
        chat.id,
        id,
        text,
        _tone,
        retry: retry,
      )) {
        if (!mounted || version != _sessionVersion || _turn != id) break;
        if (event.kind == 'started') started = true;
        if (event.kind == 'provider') backup = true;
        if (event.kind == 'delta' && !_stopping) {
          setState(() => _delta += event.value);
        }
        if (event.kind == 'done' && event.value == 'completed' && !_stopping) {
          completed = _delta;
          if (backup) setState(() => _notice = 'answeredByBackup');
        }
        if (event.kind == 'done' && event.value == 'cancelled') {
          setState(() => _notice = 'stopped');
        }
      }
    } catch (failure) {
      if (mounted && version == _sessionVersion && _turn == id && !_stopping) {
        if (!started && _message.text.isEmpty && !retry) _message.text = text;
        // Once started, the server keeps the message; Retry resends it.
        if (started &&
            failure is ApiFailure &&
            const {
              'generation_failed',
              'provider_busy',
              'timeout',
            }.contains(failure.code)) {
          _failedTurn = (conversation: _selected?.id, text: text);
        }
        _showError(failure);
      }
    } finally {
      if (mounted && version == _sessionVersion && _turn == id && !_stopping) {
        await _finish(chat: _selected, version: version, id: id);
        if (mounted &&
            version == _sessionVersion &&
            _turn == null &&
            completed != null &&
            _voice.settings.autoSpeak) {
          unawaited(_voice.play(completed));
        }
      }
    }
  }

  Future<void> _finish({
    required Conversation? chat,
    required int version,
    required String id,
  }) async {
    // Keep the finished turn on screen until its saved copy has loaded.
    setState(() => _stopping = true);
    try {
      if (chat != null) await _loadHistory(chat);
      if (mounted && version == _sessionVersion) await _reloadConversations();
    } catch (failure) {
      if (mounted && version == _sessionVersion && _error == null) {
        _showError(failure);
      }
    } finally {
      if (mounted && version == _sessionVersion && _turn == id) {
        setState(() {
          _turn = null;
          _pending = null;
          _delta = '';
          _stopping = false;
        });
      }
    }
  }

  Future<void> _stop() async {
    final id = _turn;
    final chat = _selected;
    if (id == null || _stopping) return;
    final version = _sessionVersion;
    setState(() => _stopping = true);
    try {
      if (chat != null) await _api.stop(chat.id, id);
      if (mounted && version == _sessionVersion) {
        setState(() => _notice = 'stopped');
      }
    } catch (failure) {
      if (mounted && version == _sessionVersion) _showError(failure);
    } finally {
      if (mounted && version == _sessionVersion && _turn == id) {
        await _finish(chat: chat, version: version, id: id);
      }
    }
  }

  Future<void> _signOut() async {
    final version = _sessionVersion;
    _clearSession();
    setState(() {
      _error = _notice = null;
      _loading = true;
    });
    try {
      await _api.logout();
    } on Object {
      if (mounted && _sessionVersion == version + 1) {
        setState(() => _notice = 'localSignOut');
      }
    } finally {
      if (mounted && _sessionVersion == version + 1) {
        setState(() => _loading = false);
      }
    }
  }

  void _openSettings(BuildContext context) {
    _settingsOpen = true;
    _updateVoiceForeground();
    unawaited(_voice.cancel(reset: true));
    Navigator.of(context)
        .push<void>(
          MaterialPageRoute(
            builder: (pageContext) => StatefulBuilder(
              builder: (context, updateSheet) => Scaffold(
                appBar: AppBar(title: Text(tr('settings'))),
                body: _settingsBody(context, pageContext, updateSheet),
              ),
            ),
          ),
        )
        .whenComplete(() {
          if (mounted) {
            // Settings may have switched the chat model; refresh the banner.
            setState(() => _settingsOpen = false);
            _updateVoiceForeground();
          }
        });
  }

  Widget _settingsBody(
    BuildContext context,
    BuildContext pageContext,
    StateSetter updateSheet,
  ) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SettingsSection(
              icon: Icons.forum_outlined,
              title: tr('sectionConversation'),
              children: [
                FieldLabel(tr('language')),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (name, arabic) in [
                      ('English', false),
                      ('العربية', true),
                    ])
                      ChoiceChip(
                        label: Text(name),
                        selected: _arabic == arabic,
                        onSelected: (_) {
                          setState(() => _arabic = arabic);
                          updateSheet(() {});
                          unawaited(_savePreferences());
                        },
                      ),
                  ],
                ),
                if (_signedIn) ...[
                  const SizedBox(height: 8),
                  FieldLabel(tr('tone')),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final tone in ['balanced', 'warm', 'concise'])
                        ChoiceChip(
                          label: Text(tr(tone)),
                          selected: _tone == tone,
                          onSelected: (_) {
                            setState(() => _tone = tone);
                            updateSheet(() {});
                            unawaited(_savePreferences());
                          },
                        ),
                    ],
                  ),
                  if (_api is AccountApi) ...[
                    const SizedBox(height: 8),
                    FieldLabel(tr('address')),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final address in addressChoices)
                          ChoiceChip(
                            label: Text(tr('address_$address')),
                            selected: _address == address,
                            onSelected: (_) => unawaited(
                              _chooseAddress(address, () => updateSheet(() {})),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tr('addressHint'),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ],
            ),
            if (_signedIn) ...[
              SettingsSection(
                icon: Icons.graphic_eq,
                title: tr('voiceSettings'),
                children: [VoicePreferences(voice: _voice, arabic: _arabic)],
              ),
              if (_api case final ProviderStatusApi providers)
                SettingsSection(
                  icon: Icons.cloud_outlined,
                  title: tr('providerHeading'),
                  children: [ProviderSettings(api: providers, arabic: _arabic)],
                ),
            ],
            SettingsSection(
              icon: Icons.face_retouching_natural,
              title: tr('avatarTitle'),
              children: [
                Center(
                  child: AvatarView(
                    activity: AvatarActivity.idle,
                    preferences: _avatar,
                    expression: AvatarExpression.cheerful,
                  ),
                ),
                for (final (labelKey, value, change) in [
                  (
                    'avatarVisible',
                    _avatar.visible,
                    (bool value) => _avatar.withChanges(visible: value),
                  ),
                  (
                    'avatarAnimate',
                    _avatar.animate,
                    (bool value) => _avatar.withChanges(animate: value),
                  ),
                  (
                    'avatarReduced',
                    _avatar.reducedMotion,
                    (bool value) => _avatar.withChanges(reducedMotion: value),
                  ),
                  (
                    'avatarLarge',
                    _avatar.large,
                    (bool value) => _avatar.withChanges(large: value),
                  ),
                  if (_threeD)
                    (
                      'avatarThreeD',
                      _avatar.threeD,
                      (bool value) => _avatar.withChanges(threeD: value),
                    ),
                ])
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr(labelKey)),
                    value: value,
                    onChanged: (enabled) {
                      setState(() => _avatar = change(enabled));
                      updateSheet(() {});
                      unawaited(_savePreferences());
                    },
                  ),
              ],
            ),
            if (_signedIn)
              SettingsSection(
                icon: Icons.person_outline,
                title: tr('sectionAccount'),
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    onPressed: () {
                      Navigator.pop(pageContext);
                      unawaited(_signOut());
                    },
                    icon: const Icon(Icons.logout),
                    label: Text(tr('signOut')),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _settingsButton(BuildContext context) => IconButton(
    tooltip: tr('settings'),
    onPressed: () => _openSettings(context),
    icon: const Icon(Icons.tune),
  );

  Widget _feedback(BuildContext context, {VoidCallback? retry}) {
    final message = _error ?? _notice;
    if (message == null) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          Expanded(
            child: Text(
              tr(message),
              style: TextStyle(
                color: _error == null
                    ? Theme.of(context).colorScheme.tertiary
                    : Theme.of(context).colorScheme.error,
              ),
            ),
          ),
          if (_error != null && retry != null)
            TextButton(onPressed: retry, child: Text(tr('retry'))),
        ],
      ),
    );
  }

  Widget _auth(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        actions: [_settingsButton(context)],
      ),
      extendBodyBehindAppBar: true,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              scheme.primaryContainer.withValues(alpha: .55),
              scheme.surface,
              scheme.surface,
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: AvatarView(
                          activity: AvatarActivity.idle,
                          preferences: _avatar.withChanges(
                            large: MediaQuery.sizeOf(context).height > 720,
                          ),
                          expression: AvatarExpression.cheerful,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Avenelle',
                        textAlign: TextAlign.center,
                        style: text.headlineLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tr('tagline'),
                        textAlign: TextAlign.center,
                        style: text.bodyLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (!_register) ...[
                                Text(tr('welcomeBack'), style: text.titleLarge),
                                const SizedBox(height: 14),
                              ],
                              TextField(
                                key: const Key('email'),
                                controller: _email,
                                enabled: !_loading,
                                keyboardType: TextInputType.emailAddress,
                                autofillHints: const [AutofillHints.email],
                                decoration: InputDecoration(
                                  labelText: tr('email'),
                                  prefixIcon: const Icon(Icons.mail_outline),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                key: const Key('password'),
                                controller: _password,
                                enabled: !_loading,
                                obscureText: true,
                                autocorrect: false,
                                enableSuggestions: false,
                                autofillHints: [
                                  _register
                                      ? AutofillHints.newPassword
                                      : AutofillHints.password,
                                ],
                                onSubmitted: (_) =>
                                    _loading ? null : _authenticate(),
                                decoration: InputDecoration(
                                  labelText: tr('password'),
                                  prefixIcon: const Icon(Icons.lock_outline),
                                  helperText: _register
                                      ? tr('passwordHint')
                                      : null,
                                ),
                              ),
                              const SizedBox(height: 12),
                              _feedback(context),
                              const SizedBox(height: 8),
                              FilledButton(
                                key: const Key('authenticate'),
                                onPressed: _loading ? null : _authenticate,
                                child: Text(
                                  tr(_register ? 'register' : 'signIn'),
                                ),
                              ),
                              if (_loading) ...[
                                const SizedBox(height: 12),
                                const LinearProgressIndicator(),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (widget.openRegistration) ...[
                        const SizedBox(height: 8),
                        TextButton(
                          key: const Key('toggleRegister'),
                          onPressed: _loading
                              ? null
                              : () => setState(() {
                                  _register = !_register;
                                  _notice = _error = null;
                                  _password.clear();
                                }),
                          child: Text(tr(_register ? 'signIn' : 'register')),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _drawer(BuildContext context) => Drawer(
    child: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 18),
            child: Row(
              children: [
                AvatarView(
                  activity: AvatarActivity.idle,
                  preferences: _avatar.withChanges(large: false),
                  expression: AvatarExpression.cheerful,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Avenelle',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      Text(
                        tr('history'),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: _busy
                ? null
                : () {
                    Navigator.pop(context);
                    _run(() async {
                      await _create();
                      if (mounted) setState(_clearCards);
                    });
                  },
            icon: const Icon(Icons.add),
            label: Text(tr('new')),
          ),
          const SizedBox(height: 10),
          if (_api case final MemoryCloud api)
            ListTile(
              leading: const Icon(Icons.sticky_note_2_outlined),
              title: Text(
                _arabic ? 'الملاحظات والتذكيرات' : 'Notes & reminders',
              ),
              enabled: !_busy,
              onTap: () {
                Navigator.pop(context);
                unawaited(_openItems(context, api));
              },
            ),
          if (_conversations.isEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(tr('emptyHistory')),
            ),
          for (final chat in _conversations)
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline),
              selected: _selected?.id == chat.id,
              enabled: !_busy,
              title: Text(
                chat.title,
                textDirection: contentDirection(chat.title),
              ),
              onTap: () {
                Navigator.pop(context);
                _select(chat);
              },
            ),
          if (_moreChats)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => _run(() => _reloadConversations(append: true)),
              child: Text(tr('more')),
            ),
        ],
      ),
    ),
  );

  Widget _bubble(
    BuildContext context,
    String role,
    String text, {
    bool playable = false,
  }) {
    final user = role == 'user';
    final scheme = Theme.of(context).colorScheme;
    const round = Radius.circular(22);
    const tail = Radius.circular(6);
    return Align(
      alignment: user
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Semantics(
        container: true,
        label: user ? tr('you') : 'Avenelle',
        child: Container(
          constraints: const BoxConstraints(maxWidth: 560),
          margin: EdgeInsetsDirectional.only(
            top: 5,
            bottom: 5,
            start: user ? 48 : 0,
            end: user ? 0 : 48,
          ),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: user ? scheme.primaryContainer : scheme.surfaceContainerHigh,
            borderRadius: BorderRadiusDirectional.only(
              topStart: round,
              topEnd: round,
              bottomStart: user ? round : tail,
              bottomEnd: user ? tail : round,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!user) ...[
                Text(
                  'Avenelle',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
              ],
              SelectableText(
                text,
                textDirection: contentDirection(text),
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: user ? scheme.onPrimaryContainer : scheme.onSurface,
                ),
              ),
              if (!user && playable)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: tr(
                      _voice.phase == VoicePhase.speaking
                          ? 'voiceStopSpeech'
                          : 'voicePlay',
                    ),
                    onPressed: _voice.phase == VoicePhase.speaking
                        ? _voice.cancel
                        : _voice.active
                        ? null
                        : () => _voice.play(text),
                    icon: Icon(
                      _voice.phase == VoicePhase.speaking
                          ? Icons.stop_circle_outlined
                          : Icons.volume_up_outlined,
                      size: 20,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openVoiceConversation(
    BuildContext context,
    VoiceDialogueApi api,
  ) async {
    if (_busy || _voice.active || _dialogue != null) return;
    final version = _sessionVersion;
    final navigator = Navigator.of(context);
    final preferences = _voice.settings;
    final dialogue = VoiceDialogue(
      voice: _voice,
      api: api,
      resolveConversation: () async => (_selected ?? await _create()).id,
      tone: _tone,
      onSessionExpired: () {
        if (mounted && _sessionVersion == version) {
          _clearSession();
          if (navigator.canPop()) navigator.pop();
        }
      },
    );
    _dialogue = dialogue;
    await navigator.push<void>(
      MaterialPageRoute(
        builder: (context) => VoiceConversationScreen(
          dialogue: dialogue,
          avatar: _avatar,
          arabic: _arabic,
          cloud: _cloudChat,
          backup: _cloudBackup,
          onSignOut: () => unawaited(_signOut()),
        ),
      ),
    );
    if (!mounted || _dialogue != dialogue) return;
    _dialogue = null;
    dialogue.dispose();
    if (_sessionVersion != version || !_signedIn) return;
    _voice.configure(preferences);
    await _run(() async {
      if (_selected case final chat?) await _loadHistory(chat);
      await _reloadConversations();
    });
  }

  Future<void> _openMemory(BuildContext context, MemoryCloud api) async {
    if (_busy || _voice.active || _memory != null) return;
    final version = _sessionVersion;
    final navigator = Navigator.of(context);
    final conversation = _selected?.id;
    try {
      final owner = await api.memoryAccount();
      if (!mounted ||
          !_signedIn ||
          version != _sessionVersion ||
          _memory != null) {
        return;
      }
      final repository = MemoryRepository(owner, AndroidMemoryStorage(), api);
      _memory = repository;
      await navigator.push<void>(
        MaterialPageRoute(
          builder: (_) => MemoryScreen(
            repository: repository,
            arabic: _arabic,
            conversation: conversation,
          ),
        ),
      );
      repository.close();
      if (_memory == repository) _memory = null;
    } on Object catch (failure) {
      if (mounted && version == _sessionVersion) _showError(failure);
    }
  }

  Widget _chat(BuildContext context) {
    final activity = avatarActivity(
      audio: _dialogue == null ? _voice.phase : VoicePhase.idle,
      playing: _dialogue == null && _voice.playbackActive,
      generating: _pending != null && !_stopping,
      interrupted: _notice == 'stopped',
      offline: _error == 'offline' || _error == 'timeout',
      failed: _error != null && _error != 'offline' && _error != 'timeout',
    );
    // Each card stays under the message it followed when it was made.
    List<Widget> cards(int index) => [
      for (final card in _cards)
        if (_messages.lastIndexWhere(
              (item) => card.after != null && item.id <= card.after!,
            ) ==
            index) ...[
          _bubble(context, 'user', card.message),
          ActionCard(
            key: ObjectKey(card),
            item: card,
            onChat: _busy ? null : () => _sendCardAsChat(card),
          ),
        ],
    ];
    final rows = [
      ...cards(-1),
      for (final (index, item) in _messages.indexed) ...[
        _bubble(context, item.role, item.text, playable: true),
        ...cards(index),
      ],
      if (_pending != null) _bubble(context, 'user', _pending!),
      if (_pending != null && (_delta.isNotEmpty || !_stopping))
        _bubble(context, 'assistant', _delta.isEmpty ? tr('thinking') : _delta),
    ];
    return Scaffold(
      appBar: AppBar(
        title: Builder(
          builder: (context) {
            final title = _selected?.title ?? 'Avenelle';
            return Text(title, textDirection: contentDirection(title));
          },
        ),
        actions: [
          if (_api case final VoiceDialogueApi api)
            IconButton(
              tooltip: tr('dialogueTitle'),
              onPressed: _busy || _voice.active
                  ? null
                  : () => _openVoiceConversation(context, api),
              icon: const Icon(Icons.graphic_eq),
            ),
          if (_api case final MemoryCloud api)
            IconButton(
              tooltip: tr('memoryTitle'),
              onPressed: _busy || _voice.active
                  ? null
                  : () => _openMemory(context, api),
              icon: const Icon(Icons.bookmark_outline),
            ),
          _settingsButton(context),
        ],
      ),
      drawer: _drawer(context),
      onDrawerChanged: (open) {
        _drawerOpen = open;
        _updateVoiceForeground();
        if (open) unawaited(_voice.cancel());
      },
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _companionHeader(context, activity),
                  if (_loading) const LinearProgressIndicator(),
                  Expanded(
                    child: rows.isEmpty
                        ? _emptyState(context)
                        : ListView(
                            reverse: true,
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            children: [
                              ...rows.reversed,
                              if (_moreMessages)
                                TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _run(
                                          () => _loadHistory(
                                            _selected!,
                                            append: true,
                                          ),
                                        ),
                                  child: Text(tr('more')),
                                ),
                            ],
                          ),
                  ),
                  _feedback(
                    context,
                    retry: _busy
                        ? null
                        : switch (_failedTurn) {
                            (:final String conversation, :final text)
                                when conversation == _selected?.id =>
                              () => unawaited(_sendTurn(text, retry: true)),
                            _ => () => _run(() async {
                              final chat = _selected;
                              if (chat != null) await _loadHistory(chat);
                              await _reloadConversations();
                            }),
                          },
                  ),
                  VoiceStatus(voice: _voice, arabic: _arabic),
                  const SizedBox(height: 6),
                  _composer(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _companionHeader(BuildContext context, AvatarActivity activity) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 16, 10),
        child: Row(
          children: [
            AvatarView(
              activity: activity,
              preferences: _avatar,
              expression: _messages.isEmpty && activity == AvatarActivity.idle
                  ? AvatarExpression.cheerful
                  : AvatarExpression.neutral,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _cloudChat ? scheme.tertiary : scheme.outline,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          tr(_cloudChat ? 'geminiActive' : 'mock'),
                          style: text.titleSmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr(_cloudChat ? 'geminiActiveDetail' : 'mockDetail'),
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.auto_awesome,
                size: 30,
                color: scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              tr('welcome'),
              textAlign: TextAlign.center,
              style: text.headlineSmall,
            ),
            const SizedBox(height: 6),
            Text(
              tr('welcomeDetail'),
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final key in [
                  'suggestPlan',
                  'suggestTalk',
                  'suggestLearn',
                ])
                  ActionChip(
                    key: Key(key),
                    label: Text(tr(key)),
                    onPressed: _busy
                        ? null
                        : () => _message.value = TextEditingValue(
                            text: tr(key),
                            selection: TextSelection.collapsed(
                              offset: tr(key).length,
                            ),
                          ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _composer(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(6, 4, 6, 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: _message,
              // The box follows the language being typed.
              builder: (context, value, _) => TextField(
                key: const Key('composer'),
                controller: _message,
                textDirection: contentDirection(value.text),
                minLines: 1,
                maxLines: 5,
                maxLength: 4000,
                decoration: InputDecoration(
                  hintText: tr('message'),
                  counterText: '',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                ),
              ),
            ),
          ),
          if (_voice.phase == VoicePhase.listening)
            IconButton.filledTonal(
              tooltip: tr('voiceFinish'),
              onPressed: _voice.finishListening,
              icon: const Icon(Icons.mic_off),
            )
          else if (_voice.phase == VoicePhase.speaking)
            IconButton(
              tooltip: tr('voiceStopSpeech'),
              onPressed: _voice.cancel,
              icon: const Icon(Icons.volume_off),
            )
          else
            IconButton(
              tooltip: tr('voiceStart'),
              onPressed: _voice.active || _busy ? null : _voice.start,
              icon: const Icon(Icons.mic_none),
            ),
          const SizedBox(width: 2),
          if (_turn != null)
            IconButton.filledTonal(
              tooltip: tr('stop'),
              onPressed: _stopping ? null : _stop,
              icon: const Icon(Icons.stop),
            )
          else
            IconButton.filled(
              tooltip: tr('send'),
              onPressed: _busy || _voice.recognizing
                  ? null
                  : () => _send(context),
              icon: const Icon(Icons.arrow_upward),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Avenelle',
    debugShowCheckedModeBanner: false,
    locale: Locale(_arabic ? 'ar' : 'en'),
    supportedLocales: const [Locale('en'), Locale('ar')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: AvenelleTheme.light,
    darkTheme: AvenelleTheme.dark,
    themeMode: ThemeMode.system,
    home: Builder(
      builder: (context) => _restoring
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : _signedIn
          ? _chat(context)
          : _auth(context),
    ),
  );
}
