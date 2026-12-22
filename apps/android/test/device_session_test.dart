import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:avenelle/chat_api.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryStore implements DeviceSessionStore {
  String? data;
  int clears = 0;

  @override
  Future<String?> read() async => data;

  @override
  Future<void> write(String value) async => data = value;

  @override
  Future<void> clear() async {
    clears++;
    data = null;
  }
}

/// Issues and rotates tokens like the API: one live access token and one
/// live device token at a time.
class FakeAuthServer {
  late HttpServer server;
  final logins = <Map<String, dynamic>>[];
  int refreshes = 0;
  int serial = 0;
  String? access;
  String? device;
  bool rejectRefresh = false;
  Duration refreshDelay = Duration.zero;

  Uri get url => Uri.parse('http://127.0.0.1:${server.port}');

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final text = await utf8.decoder.bind(request).join();
      final body = text.isEmpty ? null : jsonDecode(text) as Map;
      final response = request.response..headers.contentType = ContentType.json;
      final bearer = request.headers.value(HttpHeaders.authorizationHeader);
      switch (request.uri.path) {
        case '/v1/auth/login':
          logins.add(body!.cast());
          response.write(jsonEncode(issue(body['remember_device'] == true)));
        case '/v1/auth/refresh':
          refreshes++;
          await Future<void>.delayed(refreshDelay);
          if (rejectRefresh || body!['refresh_token'] != device) {
            device = null;
            response.statusCode = 401;
          } else {
            response.write(jsonEncode(issue(true)));
          }
        case '/v1/auth/me':
          if (bearer != 'Bearer $access') {
            response.statusCode = 401;
          } else {
            response.write(jsonEncode({'id': 'owner', 'email': 'a@x.com'}));
          }
        case '/v1/auth/logout':
          if (bearer != 'Bearer $access') {
            response.statusCode = 401;
          } else {
            access = device = null;
            response.statusCode = 204;
          }
      }
      await response.close();
    });
  }

  Map<String, Object?> issue(bool remember) {
    serial++;
    access = 'access-$serial';
    device = remember ? 'device-$serial' : null;
    return {
      'account_id': 'owner',
      'access_token': access,
      'expires_in': 900,
      'refresh_token': device,
    };
  }

  /// The access token expires; the device token still works.
  void expireAccess() => access = 'expired';
}

void main() {
  late FakeAuthServer fake;
  late MemoryStore store;

  setUp(() async {
    fake = FakeAuthServer();
    await fake.start();
    store = MemoryStore();
  });

  tearDown(() => fake.server.close(force: true));

  Future<HttpChatApi> signedIn() async {
    final api = HttpChatApi(fake.url, store: store);
    await api.authenticate(
      'a@x.com',
      'a synthetic passphrase',
      register: false,
    );
    return api;
  }

  test('sign-in remembers the device and a new start restores it', () async {
    final first = await signedIn();
    expect(fake.logins.single['remember_device'], isTrue);
    first.cloudModel = 'gemini-model';
    await Future<void>.delayed(Duration.zero);
    final saved = jsonDecode(store.data!) as Map<String, dynamic>;
    expect(saved['refresh_token'], 'device-1');
    expect(saved.containsKey('access_token'), isFalse);
    expect(saved['cloud_model'], 'gemini-model');

    final restarted = HttpChatApi(fake.url, store: store);
    expect(await restarted.restore(), isTrue);
    expect(restarted.cloudModel, 'gemini-model');
    expect(await restarted.memoryAccount(), 'owner');
    // The device token rotated, and the new one is what is stored.
    expect(jsonDecode(store.data!)['refresh_token'], 'device-2');
  });

  test(
    'an expired access token is renewed once for parallel requests',
    () async {
      final api = await signedIn();
      fake.expireAccess();
      fake.refreshDelay = const Duration(milliseconds: 50);
      final results = await Future.wait([api.address(), api.address()]);
      expect(results, hasLength(2));
      expect(fake.refreshes, 1);
    },
  );

  test('a rejected device token forgets the device', () async {
    final api = await signedIn();
    fake
      ..expireAccess()
      ..rejectRefresh = true;
    await expectLater(
      api.address(),
      throwsA(isA<ApiFailure>().having((f) => f.code, 'code', 'session')),
    );
    expect(store.data, isNull);
    final restarted = HttpChatApi(fake.url, store: store);
    expect(await restarted.restore(), isFalse);
  });

  test('an unreachable server keeps the device remembered', () async {
    await signedIn();
    final url = fake.url;
    await fake.server.close(force: true);
    final restarted = HttpChatApi(url, store: store);
    await expectLater(
      restarted.restore(),
      throwsA(isA<ApiFailure>().having((f) => f.code, 'code', 'offline')),
    );
    expect(jsonDecode(store.data!)['refresh_token'], 'device-1');
  });

  test('signing out forgets the device, even with an expired token', () async {
    final api = await signedIn();
    fake.expireAccess();
    await api.logout();
    expect(fake.refreshes, 1);
    expect(fake.device, isNull);
    expect(store.data, isNull);
  });

  test('without a store the device is not remembered', () async {
    final api = HttpChatApi(fake.url);
    await api.authenticate(
      'a@x.com',
      'a synthetic passphrase',
      register: false,
    );
    expect(fake.logins.single.containsKey('remember_device'), isFalse);
    expect(await api.restore(), isFalse);
  });

  test('damaged saved data is cleared', () async {
    store.data = 'not json';
    expect(await HttpChatApi(fake.url, store: store).restore(), isFalse);
    expect(store.clears, 1);
  });
}
