import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ApiFailure implements Exception {
  const ApiFailure(this.code);
  final String code;
}

class Conversation {
  const Conversation(this.id, this.title);
  final String id;
  final String title;

  factory Conversation.fromJson(Map<String, dynamic> value) =>
      Conversation(value['id'] as String, value['title'] as String);
}

class ChatMessage {
  const ChatMessage(this.id, this.role, this.text);
  final int id;
  final String role;
  final String text;

  factory ChatMessage.fromJson(Map<String, dynamic> value) => ChatMessage(
    value['id'] as int,
    value['role'] as String,
    value['text'] as String,
  );
}

class ChatEvent {
  const ChatEvent(this.kind, [this.value = '']);
  final String kind;
  final String value;
}

abstract interface class ChatApi {
  Future<void> authenticate(
    String email,
    String password, {
    required bool register,
  });
  Future<void> logout();
  Future<List<Conversation>> conversations({int offset = 0});
  Future<Conversation> create(String title);
  Future<List<ChatMessage>> history(String conversation, {int? before});

  /// With [retry], the server reuses the user message of the conversation's
  /// latest failed turn instead of storing [text] again.
  Stream<ChatEvent> generate(
    String conversation,
    String id,
    String text,
    String tone, {
    bool retry = false,
  });
  Future<void> stop(String conversation, String id);
}

class VoiceLease {
  const VoiceLease(this.id, this.expiresIn);
  final String id;
  final Duration expiresIn;
}

/// Where a remembered device keeps its sign-in between app starts.
abstract interface class DeviceSessionStore {
  Future<String?> read();
  Future<void> write(String data);
  Future<void> clear();
}

/// Encrypted with an Android Keystore key and excluded from backups.
class AndroidDeviceSessionStore implements DeviceSessionStore {
  static const _channel = MethodChannel('avenelle/device-session');
  // The native store is keyed by a UUID; this device has a single slot.
  static const _slot = {'owner': '00000000-0000-4000-8000-000000000000'};

  @override
  Future<String?> read() => _channel.invokeMethod<String>('read', _slot);

  @override
  Future<void> write(String data) =>
      _channel.invokeMethod<void>('write', {..._slot, 'data': data});

  @override
  Future<void> clear() => _channel.invokeMethod<void>('clear', _slot);
}

/// An API that can sign a remembered device back in without the password.
abstract interface class RememberedSession {
  /// Whether a remembered sign-in was restored. Throws [ApiFailure] with
  /// `offline` when the server cannot be reached; the device stays remembered.
  Future<bool> restore();
}

abstract interface class VoiceDialogueApi {
  Future<VoiceLease> openVoice(String conversation);
  Stream<ChatEvent> voiceTurn(
    String conversation,
    String lease,
    String id,
    String text,
    String tone,
  );
  Future<void> abortVoiceTurn(String conversation, String id);
  Future<void> closeVoice(String lease);
}

/// Account preferences stored on the server.
abstract interface class AccountApi {
  /// How Avenelle addresses the user in Arabic: unspecified, male or female.
  Future<String> address();
  Future<String> setAddress(String address);
}

const addressChoices = ['unspecified', 'male', 'female'];

abstract interface class ProviderStatusApi {
  Future<List<ProviderStatus>> providers();
  Future<void> saveCredential(
    String provider,
    String key, {
    required bool freeTierAttested,
  });
  Future<void> removeCredential(String provider);

  /// Starts a Google billing check and returns the Google sign-in URL.
  Future<Uri> startBillingCheck();

  /// The cloud model used for typed chat, or null for the mock provider.
  String? get cloudModel;
  set cloudModel(String? model);

  /// A model from another provider that answers when the cloud model is busy,
  /// or null for no backup. It is only sent with a cloud model.
  String? get backupModel;
  set backupModel(String? model);

  /// Whether relevant saved memories go to the cloud model with a message.
  /// Off by default; it applies only while a cloud model is chosen.
  bool get shareMemoryWithCloud;
  set shareMemoryWithCloud(bool allowed);
}

class ProviderStatus {
  const ProviderStatus({
    required this.id,
    required this.target,
    required this.textStreaming,
    required this.model,
    required this.eligibility,
    required this.credentialConfigured,
    required this.dailyRequests,
    this.freeTierAttested = false,
    this.billingStatus,
    this.billingCheckedAt,
    this.billingCheckAvailable = false,
  });

  final String id;
  final String target;
  final bool textStreaming;
  final String? model;
  final String eligibility;
  final bool credentialConfigured;
  final int? dailyRequests;
  final bool freeTierAttested;

  /// Google-reported billing state: 'free', 'billed' or null when unchecked.
  final String? billingStatus;
  final DateTime? billingCheckedAt;
  final bool billingCheckAvailable;

  bool get available => eligibility == 'available';

  factory ProviderStatus.fromJson(Map<String, dynamic> value) => ProviderStatus(
    id: value['id'] as String,
    target: value['target'] as String,
    textStreaming: value['text_streaming'] as bool,
    model: value['model'] as String?,
    eligibility: value['eligibility'] as String,
    credentialConfigured: value['credential_configured'] as bool,
    dailyRequests: value['daily_requests'] as int?,
    freeTierAttested: value['free_tier_attested'] as bool? ?? false,
    billingStatus: switch (value['billing_status']) {
      'free' => 'free',
      'billed' => 'billed',
      _ => null,
    },
    billingCheckedAt: DateTime.tryParse(
      value['billing_checked_at'] as String? ?? '',
    ),
    billingCheckAvailable: value['billing_check_available'] as bool? ?? false,
  );
}

String generationId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

abstract interface class MemoryCloud {
  Future<String> memoryAccount();
  void setMemoryConsent(String owner, bool allowed);
  Future<Object?> memoryRequest(
    String owner,
    String method,
    String path, {
    Map<String, Object?>? body,
  });
}

class HttpChatApi
    implements
        ChatApi,
        AccountApi,
        ProviderStatusApi,
        VoiceDialogueApi,
        MemoryCloud,
        RememberedSession {
  HttpChatApi(this.endpoint, {this._store});

  factory HttpChatApi.fromEnvironment() {
    const value = String.fromEnvironment('AVENELLE_API_URL');
    final fallback = kDebugMode ? 'http://10.0.2.2:8000' : '';
    return HttpChatApi(
      Uri.tryParse(value.isEmpty ? fallback : value),
      store: AndroidDeviceSessionStore(),
    );
  }

  final Uri? endpoint;
  final DeviceSessionStore? _store;
  String? _token;
  String? _refresh;
  Future<bool>? _renewing;

  /// Changes on every sign-in and sign-out, never on a token refresh.
  int _epoch = 0;
  String? _memoryOwner;
  bool _memoryConsent = false;
  String? _cloudModel;
  String? _backupModel;
  bool _shareMemory = false;
  final Map<String, HttpClient> _streams = {};
  static const _networkTimeout = Duration(seconds: 10);

  Uri _url(String path, [Map<String, String>? query]) {
    final base = endpoint;
    if (base == null ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        (base.scheme != 'https' &&
            !(kDebugMode &&
                base.scheme == 'http' &&
                const {
                  '10.0.2.2',
                  '127.0.0.1',
                  'localhost',
                }.contains(base.host)))) {
      throw const ApiFailure('configuration');
    }
    return base.replace(
      path: '${base.path.replaceFirst(RegExp(r'/$'), '')}$path',
      queryParameters: query,
    );
  }

  HttpClient _client() => HttpClient()..connectionTimeout = _networkTimeout;

  Future<HttpClientResponse> _request(
    HttpClient client,
    String method,
    Uri uri, {
    Map<String, Object?>? body,
    bool authenticated = true,
    bool stream = false,
    bool renewed = false,
  }) async {
    final token = authenticated ? _token : null;
    if (authenticated && token == null) throw const ApiFailure('session');
    final request = await client.openUrl(method, uri).timeout(_networkTimeout);
    request.followRedirects = false;
    request.headers.set(
      HttpHeaders.acceptHeader,
      stream ? 'text/event-stream' : 'application/json',
    );
    if (token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));
    }
    final response = await request.close().timeout(_networkTimeout);
    // An expired access token: a remembered device renews it once and retries.
    if (response.statusCode == 401 &&
        authenticated &&
        !renewed &&
        _refresh != null) {
      await response.drain<void>();
      if (await _renew(token)) {
        return _request(
          client,
          method,
          uri,
          body: body,
          stream: stream,
          renewed: true,
        );
      }
      throw const ApiFailure('session');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiFailure(switch (response.statusCode) {
        401 => authenticated ? 'session' : 'credentials',
        403 when !authenticated => 'registrationDisabled',
        404 => 'not_found',
        409 => 'busy',
        422 => 'invalid',
        429 => 'limited',
        _ => 'server',
      });
    }
    return response;
  }

  Future<Object?> _json(
    String method,
    String path, {
    Map<String, Object?>? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    final client = _client();
    try {
      final response = await _request(
        client,
        method,
        _url(path, query),
        body: body,
        authenticated: authenticated,
      );
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_networkTimeout);
      return text.isEmpty ? null : jsonDecode(text);
    } on SocketException {
      throw const ApiFailure('offline');
    } on TimeoutException {
      throw const ApiFailure('offline');
    } on HttpException {
      throw const ApiFailure('offline');
    } on TlsException {
      throw const ApiFailure('offline');
    } finally {
      client.close(force: true);
    }
  }

  Future<void> validateDeviceAction(
    String owner,
    String action,
    String target,
  ) async {
    final epoch = _epoch;
    if (_token == null || await memoryAccount() != owner || _epoch != epoch) {
      throw const ApiFailure('session');
    }
    final data = await _json(
      'POST',
      '/v1/actions/validate',
      body: {'action': action, 'target': target},
    ) as Map<String, dynamic>;
    final proposal = data['proposal'] as Map<String, dynamic>;
    if (_epoch != epoch ||
        data['account'] != owner ||
        proposal['action'] != action ||
        proposal['target'] != target) {
      throw const ApiFailure('session');
    }
  }

  @override
  Future<String> memoryAccount() async {
    if (_memoryOwner case final cached?) return cached;
    final epoch = _epoch;
    if (_token == null) throw const ApiFailure('session');
    final result = await _json('GET', '/v1/auth/me') as Map<String, dynamic>;
    if (_epoch != epoch) throw const ApiFailure('session');
    return _memoryOwner = result['id'] as String;
  }

  @override
  Future<String> address() async {
    final result = await _json('GET', '/v1/auth/me') as Map<String, dynamic>;
    final value = result['address'];
    return addressChoices.contains(value) ? value as String : 'unspecified';
  }

  @override
  Future<String> setAddress(String address) async {
    if (!addressChoices.contains(address)) throw const ApiFailure('server');
    final result = await _json(
      'PATCH',
      '/v1/auth/me',
      body: {'address': address},
    ) as Map<String, dynamic>;
    final value = result['address'];
    if (value != address) throw const ApiFailure('server');
    return address;
  }

  @override
  void setMemoryConsent(String owner, bool allowed) {
    if (_token != null && _memoryOwner == owner) _memoryConsent = allowed;
  }

  @override
  Future<Object?> memoryRequest(
    String owner,
    String method,
    String path, {
    Map<String, Object?>? body,
  }) {
    if (_token == null || _memoryOwner != owner) {
      throw const ApiFailure('session');
    }
    return _json(method, '/v1/memory$path', body: body);
  }

  @override
  bool get shareMemoryWithCloud => _shareMemory;

  @override
  set shareMemoryWithCloud(bool allowed) {
    _shareMemory = _token != null && allowed;
    unawaited(_remember());
  }

  @override
  String? get cloudModel => _cloudModel;

  @override
  set cloudModel(String? model) {
    _cloudModel = _token == null ? null : model;
    unawaited(_remember());
  }

  @override
  String? get backupModel => _backupModel;

  @override
  set backupModel(String? model) {
    _backupModel = _token == null ? null : model;
    unawaited(_remember());
  }

  @override
  Future<void> saveCredential(
    String provider,
    String key, {
    required bool freeTierAttested,
  }) async {
    await _json(
      'PUT',
      '/v1/providers/$provider/credential',
      body: {'key': key, 'free_tier_attested': freeTierAttested},
    );
  }

  @override
  Future<void> removeCredential(String provider) async {
    await _json('DELETE', '/v1/providers/$provider/credential');
    if (provider == 'gemini') _cloudModel = null;
    if (provider == 'groq') _backupModel = null;
  }

  @override
  Future<Uri> startBillingCheck() async {
    final data = await _json(
      'POST',
      '/v1/providers/gemini/billing/checks',
    ) as Map<String, dynamic>;
    final url = Uri.tryParse(data['authorization_url'] as String? ?? '');
    // Only ever open Google's own sign-in page.
    if (url == null ||
        url.scheme != 'https' ||
        url.host != 'accounts.google.com' ||
        url.hasPort && url.port != 443) {
      throw const ApiFailure('server');
    }
    return url;
  }

  @override
  Future<List<ProviderStatus>> providers() async {
    final data = await _json('GET', '/v1/providers') as List<dynamic>;
    return data
        .map((value) => ProviderStatus.fromJson(value as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<void> authenticate(
    String email,
    String password, {
    required bool register,
  }) async {
    final result = await _json(
      'POST',
      '/v1/auth/${register ? 'register' : 'login'}',
      body: {
        'email': email,
        'password': password,
        if (!register && _store != null) 'remember_device': true,
      },
      authenticated: false,
    );
    if (!register) {
      final session = result as Map<String, dynamic>;
      _epoch++;
      _memoryOwner = session['account_id'] as String?;
      _memoryConsent = false;
      _cloudModel = null;
      _backupModel = null;
      _shareMemory = false;
      _token = session['access_token'] as String;
      _refresh = session['refresh_token'] as String?;
      await _remember();
    }
  }

  @override
  Future<bool> restore() async {
    final store = _store;
    if (store == null || _token != null) return false;
    final Map<String, dynamic> saved;
    try {
      final data = await store.read();
      if (data == null) return false;
      saved = jsonDecode(data) as Map<String, dynamic>;
    } on Object {
      await _forget();
      return false;
    }
    if (saved['refresh_token'] case final String refresh) {
      final epoch = ++_epoch;
      _refresh = refresh;
      try {
        if (!await _renew(null)) return false;
      } on ApiFailure {
        // Offline: stay remembered and try again on the next start.
        if (_epoch == epoch) _refresh = null;
        rethrow;
      }
      if (_epoch != epoch) return false;
      _cloudModel = saved['cloud_model'] as String?;
      _backupModel = saved['backup_model'] as String?;
      _shareMemory = saved['share_memory'] == true;
      await _remember();
      return true;
    }
    await _forget();
    return false;
  }

  /// Trades the device token for a new access token. One renewal runs at a
  /// time: the server revokes a device whose old token is presented again.
  Future<bool> _renew(String? stale) {
    if (_token != null && _token != stale) return Future.value(true);
    return _renewing ??= _renewOnce().whenComplete(() => _renewing = null);
  }

  Future<bool> _renewOnce() async {
    final refresh = _refresh;
    final epoch = _epoch;
    if (refresh == null) return false;
    final Map<String, dynamic> session;
    try {
      session = await _json(
        'POST',
        '/v1/auth/refresh',
        body: {'refresh_token': refresh},
        authenticated: false,
      ) as Map<String, dynamic>;
    } on ApiFailure catch (failure) {
      if (failure.code != 'credentials') rethrow;
      // Expired, signed out elsewhere or revoked: sign in with the password.
      if (_epoch == epoch) {
        _token = _refresh = null;
        await _forget();
      }
      return false;
    }
    if (_epoch != epoch) return false;
    _token = session['access_token'] as String;
    _refresh = session['refresh_token'] as String?;
    _memoryOwner ??= session['account_id'] as String?;
    await _remember();
    return true;
  }

  Future<void> _remember() async {
    final store = _store;
    final refresh = _refresh;
    if (store == null || refresh == null || _token == null) return;
    try {
      await store.write(
        jsonEncode({
          'refresh_token': refresh,
          'cloud_model': _cloudModel,
          'backup_model': _backupModel,
          'share_memory': _shareMemory,
        }),
      );
    } on Object {
      // Not remembered this time; the next sign-in will ask for the password.
    }
  }

  Future<void> _forget() async {
    try {
      await _store?.clear();
    } on Object {
      // Nothing usable is left: the server rotates or revokes the token.
    }
  }

  @override
  Future<void> logout() async {
    try {
      await _json('POST', '/v1/auth/logout');
    } finally {
      _epoch++;
      _token = _refresh = null;
      await _forget();
      _memoryOwner = null;
      _memoryConsent = false;
      _cloudModel = null;
      _backupModel = null;
      _shareMemory = false;
      for (final client in _streams.values) {
        client.close(force: true);
      }
      _streams.clear();
    }
  }

  @override
  Future<List<Conversation>> conversations({int offset = 0}) async {
    final result = await _json(
      'GET',
      '/v1/chat/conversations',
      query: {'offset': '$offset'},
    ) as List<dynamic>;
    return result
        .map((item) => Conversation.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<Conversation> create(String title) async {
    final result = await _json(
      'POST',
      '/v1/chat/conversations',
      body: {'title': title},
    );
    return Conversation.fromJson(result as Map<String, dynamic>);
  }

  @override
  Future<List<ChatMessage>> history(String conversation, {int? before}) async {
    final result = await _json(
      'GET',
      '/v1/chat/conversations/$conversation/messages',
      query: {if (before != null) 'before': '$before'},
    ) as List<dynamic>;
    return result
        .map((item) => ChatMessage.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  @override
  Stream<ChatEvent> generate(
    String conversation,
    String id,
    String text,
    String tone, {
    bool retry = false,
  }) => _generate(conversation, id, text, tone, retry: retry);

  @override
  Stream<ChatEvent> voiceTurn(
    String conversation,
    String lease,
    String id,
    String text,
    String tone,
  ) => _generate(conversation, id, text, tone, lease: lease);

  @override
  Future<VoiceLease> openVoice(String conversation) async {
    final result = await _json(
      'POST',
      '/v1/voice/sessions',
      body: {'conversation_id': conversation},
    ) as Map<String, dynamic>;
    final seconds = result['expires_in'];
    final id = result['id'];
    if (id is! String ||
        !RegExp(r'^[0-9a-f-]{36}$').hasMatch(id) ||
        seconds is! int ||
        seconds < 1 ||
        seconds > 300) {
      throw const ApiFailure('server');
    }
    return VoiceLease(id, Duration(seconds: seconds));
  }

  @override
  Future<void> abortVoiceTurn(String conversation, String id) {
    _streams.remove(id)?.close(force: true);
    return stop(conversation, id);
  }

  @override
  Future<void> closeVoice(String lease) async {
    await _json('DELETE', '/v1/voice/sessions/$lease');
  }

  Stream<ChatEvent> _generate(
    String conversation,
    String id,
    String text,
    String tone, {
    String? lease,
    bool retry = false,
  }) async* {
    final client = _client();
    _streams[id] = client;
    try {
      final response = await _request(
        client,
        'POST',
        _url('/v1/chat/conversations/$conversation/generations'),
        stream: true,
        body: {
          'id': id,
          'message': text,
          'tone': tone,
          // Typed and voice turns use the chosen cloud model. Saved
          // memories go with them only after their own consent.
          ...switch (_cloudModel) {
            final String model => {
              'model': model,
              'target': 'cloud',
              'allow_cloud': true,
              'allow_memory': _memoryConsent && _shareMemory,
              'backup_model': ?_backupModel,
            },
            _ => {
              'model': 'avenelle-mock',
              'target': 'mock',
              'allow_memory': _memoryConsent,
            },
          },
          'voice_session': ?lease,
          if (retry) 'retry': true,
        },
      );
      if (response.headers.contentType?.mimeType != 'text/event-stream') {
        throw const ApiFailure('server');
      }
      var received = 0;
      final lines = response
          .map((chunk) {
            received += chunk.length;
            if (received > 128 * 1024) {
              throw const ApiFailure('generation_failed');
            }
            return chunk;
          })
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(const Duration(seconds: 32));
      yield* parseChatEvents(lines);
    } on SocketException {
      throw const ApiFailure('offline');
    } on HttpException {
      throw const ApiFailure('offline');
    } on TlsException {
      throw const ApiFailure('offline');
    } on TimeoutException {
      throw const ApiFailure('timeout');
    } finally {
      _streams.remove(id);
      client.close(force: true);
    }
  }

  @override
  Future<void> stop(String conversation, String id) async {
    try {
      await _json(
        'DELETE',
        '/v1/chat/conversations/$conversation/generations/$id',
      );
    } on ApiFailure catch (failure) {
      if (failure.code != 'not_found') rethrow;
    } finally {
      _streams.remove(id)?.close(force: true);
    }
  }
}

@visibleForTesting
Stream<ChatEvent> parseChatEvents(Stream<String> lines) async* {
  var kind = '';
  final data = <String>[];
  await for (final line in lines) {
    if (line.startsWith('event:')) {
      kind = line.substring(6).trim();
    } else if (line.startsWith('data:')) {
      data.add(line.substring(5).trimLeft());
    } else if (line.isEmpty && data.isNotEmpty) {
      final value = jsonDecode(data.join('\n')) as Map<String, dynamic>;
      data.clear();
      switch (kind) {
        case 'started':
          yield ChatEvent(kind);
        case 'delta':
          yield ChatEvent(kind, value['text'] as String);
        case 'provider':
          yield ChatEvent(kind, value['model'] as String);
        case 'done':
          yield ChatEvent(kind, value['status'] as String);
          return;
        case 'error':
          throw ApiFailure(switch (value['code']) {
            'timeout' => 'timeout',
            'provider_busy' => 'provider_busy',
            _ => 'generation_failed',
          });
      }
      kind = '';
    }
  }
  throw const ApiFailure('offline');
}
