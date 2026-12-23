import 'dart:convert';
import 'dart:io';

import 'package:avenelle/chat_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HttpServer server;
  late List<(String, String, Map<String, dynamic>?)> requests;
  var authorizationUrl = '';
  var accountAddress = 'unspecified';

  setUp(() async {
    requests = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final text = await utf8.decoder.bind(request).join();
      final body = text.isEmpty
          ? null
          : jsonDecode(text) as Map<String, dynamic>;
      requests.add((request.method, request.uri.path, body));
      final response = request.response;
      if (request.uri.path == '/v1/auth/login') {
        response.headers.contentType = ContentType.json;
        response.write(
          jsonEncode({'access_token': 'synthetic', 'account_id': 'owner'}),
        );
      } else if (request.uri.path == '/v1/auth/me') {
        if (request.method == 'PATCH') {
          accountAddress = body!['address'] as String;
        }
        response.headers.contentType = ContentType.json;
        response.write(
          jsonEncode({
            'id': 'owner',
            'email': 'a@example.com',
            'address': accountAddress,
          }),
        );
      } else if (request.uri.path.endsWith('/generations') &&
          body!['message'] == 'backup') {
        response.headers.contentType = ContentType('text', 'event-stream');
        response.write(
          'event: started\ndata: {"id":"x","model":"m"}\n\n'
          'event: provider\ndata: {"model":"openai/gpt-oss-120b"}\n\n'
          'event: done\ndata: {"status":"completed"}\n\n',
        );
      } else if (request.uri.path.endsWith('/generations') &&
          body!['message'] == 'busy') {
        response.headers.contentType = ContentType('text', 'event-stream');
        response.write(
          'event: started\ndata: {"id":"x","model":"m"}\n\n'
          'event: error\ndata: {"code":"provider_busy"}\n\n',
        );
      } else if (request.uri.path.endsWith('/generations')) {
        response.headers.contentType = ContentType('text', 'event-stream');
        response.write(
          'event: started\ndata: {"id":"x","model":"m"}\n\n'
          'event: done\ndata: {"status":"completed"}\n\n',
        );
      } else if (request.uri.path == '/v1/providers/gemini/billing/checks') {
        response.statusCode = HttpStatus.created;
        response.headers.contentType = ContentType.json;
        response.write(
          jsonEncode({
            'authorization_url': authorizationUrl,
            'expires_in': 600,
          }),
        );
      } else if (request.uri.path.startsWith('/v1/voice/')) {
        response.headers.contentType = ContentType.json;
        response.write(jsonEncode({'id': 'lease', 'expires_in': 60}));
      } else {
        response.statusCode = HttpStatus.noContent;
      }
      await response.close();
    });
  });

  tearDown(() => server.close(force: true));

  Map<String, dynamic> lastGeneration() =>
      requests.lastWhere((r) => r.$2.endsWith('/generations')).$3!;

  test('chat and voice use the chosen cloud model; memory needs consent', () async {
    final api = HttpChatApi(Uri.parse('http://127.0.0.1:${server.port}'));
    api.cloudModel = 'gemini-3.1-flash-lite';
    api.shareMemoryWithCloud = true;
    expect(api.cloudModel, isNull, reason: 'signed-out clients stay on mock');
    expect(api.shareMemoryWithCloud, isFalse);

    await api.authenticate('a@example.com', 'x' * 16, register: false);
    api.setMemoryConsent('owner', true);
    await api.generate('chat', 'id-1', 'hello', 'balanced').drain<void>();
    expect(lastGeneration(), containsPair('target', 'mock'));
    expect(lastGeneration(), containsPair('allow_memory', true));

    api.cloudModel = 'gemini-3.1-flash-lite';
    await api.generate('chat', 'id-2', 'hello', 'balanced').drain<void>();
    expect(lastGeneration(), {
      'id': 'id-2',
      'message': 'hello',
      'tone': 'balanced',
      'model': 'gemini-3.1-flash-lite',
      'target': 'cloud',
      'allow_cloud': true,
      'allow_memory': false,
    });

    await api
        .voiceTurn('chat', 'lease', 'id-3', 'hello', 'balanced')
        .drain<void>();
    expect(lastGeneration(), containsPair('target', 'cloud'));
    expect(lastGeneration(), containsPair('allow_cloud', true));
    expect(lastGeneration(), containsPair('voice_session', 'lease'));
    expect(lastGeneration(), containsPair('allow_memory', false));

    // Memory goes to the cloud only with both memory and cloud-sharing consent.
    api.shareMemoryWithCloud = true;
    await api.generate('chat', 'id-4', 'hello', 'balanced').drain<void>();
    expect(lastGeneration(), containsPair('allow_memory', true));
    api.setMemoryConsent('owner', false);
    await api.generate('chat', 'id-5', 'hello', 'balanced').drain<void>();
    expect(lastGeneration(), containsPair('allow_memory', false));

    await api.saveCredential('gemini', 'synthetic-key', freeTierAttested: true);
    expect(requests.last.$1, 'PUT');
    expect(requests.last.$2, '/v1/providers/gemini/credential');
    expect(requests.last.$3, {
      'key': 'synthetic-key',
      'free_tier_attested': true,
    });
    await api.removeCredential('gemini');
    expect(requests.last.$1, 'DELETE');
    expect(api.cloudModel, isNull);

    api.cloudModel = 'gemini-3.1-flash-lite';
    await api.logout();
    expect(api.cloudModel, isNull);
    expect(api.shareMemoryWithCloud, isFalse);
  });

  test('billing checks only open Google sign-in', () async {
    final api = HttpChatApi(Uri.parse('http://127.0.0.1:${server.port}'));
    await api.authenticate('a@example.com', 'x' * 16, register: false);
    authorizationUrl = 'https://accounts.google.com/o/oauth2/v2/auth?state=s';
    expect((await api.startBillingCheck()).toString(), authorizationUrl);
    for (final unsafe in [
      'http://accounts.google.com/o/oauth2/v2/auth',
      'https://accounts.google.com.example.com/auth',
      'https://example.com/auth',
      'https://accounts.google.com:8443/auth',
      'not a url',
    ]) {
      authorizationUrl = unsafe;
      await expectLater(api.startBillingCheck(), throwsA(isA<ApiFailure>()));
    }
  });

  test('the address preference is read and saved on the account', () async {
    final api = HttpChatApi(Uri.parse('http://127.0.0.1:${server.port}'));
    await api.authenticate('a@example.com', 'x' * 16, register: false);
    expect(await api.address(), 'unspecified');
    expect(await api.setAddress('male'), 'male');
    expect(requests.last.$1, 'PATCH');
    expect(requests.last.$3, {'address': 'male'});
    expect(await api.address(), 'male');
    await expectLater(api.setAddress('other'), throwsA(isA<ApiFailure>()));
    expect(requests.where((r) => r.$1 == 'PATCH'), hasLength(1));
  });

  test('retries are flagged and busy providers have their own error', () async {
    final api = HttpChatApi(Uri.parse('http://127.0.0.1:${server.port}'));
    await api.authenticate('a@example.com', 'x' * 16, register: false);
    await api.generate('chat', 'id-1', 'hello', 'balanced').drain<void>();
    expect(lastGeneration().containsKey('retry'), isFalse);
    await api
        .generate('chat', 'id-2', 'hello', 'balanced', retry: true)
        .drain<void>();
    expect(lastGeneration()['retry'], isTrue);
    await expectLater(
      api.generate('chat', 'id-3', 'busy', 'balanced').drain<void>(),
      throwsA(isA<ApiFailure>().having((e) => e.code, 'code', 'provider_busy')),
    );
  });

  test('the backup model is sent only with the cloud model', () async {
    final api = HttpChatApi(Uri.parse('http://127.0.0.1:${server.port}'));
    await api.authenticate('a@example.com', 'x' * 16, register: false);
    api.backupModel = 'openai/gpt-oss-120b';
    await api.generate('chat', 'id-1', 'hello', 'balanced').drain<void>();
    expect(lastGeneration().containsKey('backup_model'), isFalse);
    api.cloudModel = 'gemini-3.1-flash-lite';
    final events = await api
        .generate('chat', 'id-2', 'backup', 'balanced')
        .toList();
    expect(lastGeneration()['backup_model'], 'openai/gpt-oss-120b');
    expect(
      events.map((e) => (e.kind, e.value)),
      contains(('provider', 'openai/gpt-oss-120b')),
    );
    await api.logout();
    expect(api.backupModel, isNull);
  });
}
