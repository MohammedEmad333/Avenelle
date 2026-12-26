import 'dart:async';
import 'dart:convert';

import 'package:avenelle/chat_api.dart';
import 'package:avenelle/device_preferences.dart';
import 'package:avenelle/main.dart';
import 'package:avenelle/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'voice_fakes.dart';

class TestChatApi implements ChatApi {
  final retries = <bool>[];
  final List<Conversation> chats = [
    const Conversation('known', 'Previous chat'),
  ];
  final Map<String, List<ChatMessage>> rows = {
    'known': [const ChatMessage(1, 'assistant', 'Previously saved reply')],
  };
  final List<bool> authModes = [];
  bool offline = false;
  bool stopped = false;
  String? tone;
  Completer<Conversation>? deferredCreate;
  StreamController<ChatEvent>? active;

  @override
  Future<void> authenticate(
    String email,
    String password, {
    required bool register,
  }) async {
    authModes.add(register);
    if (offline) throw const ApiFailure('offline');
  }

  @override
  Future<void> logout() async {}

  @override
  Future<List<Conversation>> conversations({int offset = 0}) async {
    if (offline) throw const ApiFailure('offline');
    return List.of(chats);
  }

  @override
  Future<Conversation> create(String title) async {
    final deferred = deferredCreate;
    if (deferred != null) return deferred.future;
    final chat = Conversation('new-${chats.length}', title);
    chats.insert(0, chat);
    rows[chat.id] = [];
    return chat;
  }

  @override
  Future<List<ChatMessage>> history(String conversation, {int? before}) async =>
      List.of(rows[conversation]!);

  @override
  Stream<ChatEvent> generate(
    String conversation,
    String id,
    String text,
    String tone, {
    bool retry = false,
  }) {
    this.tone = tone;
    retries.add(retry);
    if (!retry) rows[conversation]!.add(ChatMessage(2, 'user', text));
    active = StreamController<ChatEvent>();
    return active!.stream;
  }

  @override
  Future<void> stop(String conversation, String id) async {
    stopped = true;
    active?.add(const ChatEvent('done', 'cancelled'));
    await active?.close();
  }
}

/// Holds each history request until the test releases it.
class SlowHistoryApi extends TestChatApi {
  Completer<void>? gate;
  bool failHistory = false;

  @override
  Future<List<ChatMessage>> history(String conversation, {int? before}) async {
    await gate?.future;
    if (failHistory) throw const ApiFailure('offline');
    return super.history(conversation, before: before);
  }
}

class AccountChatApi extends TestChatApi implements AccountApi {
  String stored = 'male';
  bool failSave = false;
  final saved = <String>[];

  @override
  Future<String> address() async => stored;

  @override
  Future<String> setAddress(String address) async {
    if (failSave) throw const ApiFailure('server');
    saved.add(address);
    return stored = address;
  }
}

class CloudChatApi extends TestChatApi implements ProviderStatusApi {
  @override
  String? cloudModel = 'gemini-3.1-flash-lite';

  @override
  String? backupModel;

  @override
  bool shareMemoryWithCloud = false;

  @override
  Future<List<ProviderStatus>> providers() async => [];

  @override
  Future<void> saveCredential(
    String provider,
    String key, {
    required bool freeTierAttested,
  }) async {}

  @override
  Future<void> removeCredential(String provider) async {}

  @override
  Future<Uri> startBillingCheck() async =>
      Uri.parse('https://accounts.google.com/');
}

Future<void> enterCredentials(WidgetTester tester) async {
  await tester.enterText(find.byKey(const Key('email')), 'sample@example.com');
  await tester.enterText(
    find.byKey(const Key('password')),
    'A synthetic test passphrase',
  );
  await tester.tap(find.byKey(const Key('authenticate')));
  await tester.pumpAndSettle();
}

class MemoryPreferenceStore implements PreferenceStore {
  String? data;

  @override
  Future<String?> read() async => data;

  @override
  Future<void> write(String value) async => data = value;
}

void main() {
  testWidgets('registers, signs in and opens saved conversation history', (
    tester,
  ) async {
    final api = TestChatApi();
    await tester.pumpWidget(
      AvenelleApp(api: api, voiceServices: FakeVoice().ports),
    );
    expect(find.text('Your AI. Your world. Your companion.'), findsOneWidget);
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    await enterCredentials(tester);
    expect(
      find.text('Registration received. Sign in to continue.'),
      findsOneWidget,
    );
    await enterCredentials(tester);
    expect(api.authModes, [true, false]);
    expect(find.text('Mock provider active'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Previous chat'));
    await tester.pumpAndSettle();
    expect(find.text('Previously saved reply'), findsOneWidget);
  });

  testWidgets('a starter suggestion fills the composer without sending', (
    tester,
  ) async {
    final api = TestChatApi();
    await tester.pumpWidget(
      AvenelleApp(api: api, voiceServices: FakeVoice().ports),
    );
    await enterCredentials(tester);
    await tester.tap(find.byKey(const Key('suggestPlan')));
    await tester.pump();
    final composer = tester.widget<TextField>(
      find.byKey(const Key('composer')),
    );
    expect(composer.controller!.text, 'Help me plan my day');
    expect(find.text('Help me plan my day'), findsNWidgets(2));
  });

  testWidgets('message bubbles use the warm theme colours', (tester) async {
    final api = TestChatApi();
    await tester.pumpWidget(
      AvenelleApp(api: api, voiceServices: FakeVoice().ports),
    );
    await enterCredentials(tester);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Previous chat'));
    await tester.pumpAndSettle();
    final bubble = tester.widget<Container>(
      find
          .ancestor(
            of: find.text('Previously saved reply'),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(
      (bubble.decoration! as BoxDecoration).color,
      AvenelleTheme.light.colorScheme.surfaceContainerHigh,
    );
  });

  testWidgets('language, tone and avatar choices are remembered', (
    tester,
  ) async {
    final store = MemoryPreferenceStore();
    await tester.pumpWidget(
      AvenelleApp(
        api: TestChatApi(),
        voiceServices: FakeVoice().ports,
        preferences: store,
      ),
    );
    await enterCredentials(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Settings'), findsOneWidget);
    await tester.tap(find.text('Warm'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العربية'));
    await tester.pumpAndSettle();
    // The page stays open and switches language in place.
    expect(find.widgetWithText(AppBar, 'الإعدادات'), findsOneWidget);
    final saved = jsonDecode(store.data!) as Map<String, dynamic>;
    expect(saved['arabic'], isTrue);
    expect(saved['tone'], 'warm');

    // A new start, signed out, comes back in Arabic.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      AvenelleApp(
        api: TestChatApi(),
        voiceServices: FakeVoice().ports,
        preferences: store,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('تسجيل الدخول'), findsOneWidget);
  });

  testWidgets('hides account creation when the server disables sign-up', (
    tester,
  ) async {
    await tester.pumpWidget(
      AvenelleApp(
        api: TestChatApi(),
        voiceServices: FakeVoice().ports,
        openRegistration: false,
      ),
    );
    expect(find.byKey(const Key('authenticate')), findsOneWidget);
    expect(find.text('Create account'), findsNothing);
  });

  testWidgets(
    'starts a conversation, renders streamed text and stops generation',
    (tester) async {
      final api = TestChatApi();
      await tester.pumpWidget(
        AvenelleApp(api: api, voiceServices: FakeVoice().ports),
      );
      await enterCredentials(tester);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Warm'));
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Warm'))).pop();
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('composer')), 'Hello');
      await tester.tap(find.byTooltip('Send message'));
      await tester.pump();
      api.active!.add(const ChatEvent('started'));
      api.active!.add(const ChatEvent('delta', 'A streamed'));
      await tester.pump();
      expect(find.text('A streamed'), findsOneWidget);
      expect(api.tone, 'warm');
      expect(api.chats.first.title, 'New conversation');
      await tester.tap(find.byTooltip('Stop generation'));
      await tester.pumpAndSettle();
      expect(api.stopped, isTrue);
      expect(find.text('Generation stopped.'), findsOneWidget);
      expect(find.text('Hello'), findsOneWidget);
      expect(find.text('A streamed'), findsNothing);
    },
  );

  testWidgets('shows offline errors and switches to Arabic RTL', (
    tester,
  ) async {
    final api = TestChatApi()..offline = true;
    await tester.pumpWidget(
      AvenelleApp(api: api, voiceServices: FakeVoice().ports),
    );
    await enterCredentials(tester);
    expect(find.textContaining('Connection unavailable'), findsOneWidget);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العربية'));
    await tester.pumpAndSettle();
    // Settings is a page: go back to see the change.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    final translated = find.text('تسجيل الدخول');
    expect(translated, findsOneWidget);
    expect(Directionality.of(tester.element(translated)), TextDirection.rtl);
  });

  testWidgets('a prior session cannot select a conversation after sign-out', (
    tester,
  ) async {
    final api = TestChatApi()..deferredCreate = Completer<Conversation>();
    await tester.pumpWidget(
      AvenelleApp(api: api, voiceServices: FakeVoice().ports),
    );
    await enterCredentials(tester);
    await tester.enterText(find.byKey(const Key('composer')), 'Old request');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pump();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await enterCredentials(tester);
    api.deferredCreate!.complete(
      const Conversation('stale', 'Old account chat'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Old account chat'), findsNothing);
    expect(find.text('Old request'), findsNothing);
    expect(api.active, isNull);
  });

  test(
    'SSE decoder handles multiline JSON, Arabic and terminal events',
    () async {
      final events = await parseChatEvents(
        Stream.fromIterable([
          ': keepalive',
          '',
          'event: started',
          'data: {}',
          '',
          'event: delta',
          'data: {',
          'data: "text": "مرحبا"}',
          '',
          'event: done',
          'data: {"status":"completed"}',
          '',
        ]),
      ).toList();
      expect(events.map((event) => event.kind), ['started', 'delta', 'done']);
      expect(events[1].value, 'مرحبا');
      expect(events.last.value, 'completed');
    },
  );

  test('SSE decoder reports a missing terminal event', () async {
    await expectLater(
      parseChatEvents(Stream.fromIterable(['event: started', 'data: {}', '']))
          .toList(),
      throwsA(
        isA<ApiFailure>().having((error) => error.code, 'code', 'offline'),
      ),
    );
  });

  testWidgets('settings load and save how Avenelle addresses the user', (
    tester,
  ) async {
    final api = AccountChatApi();
    await tester.pumpWidget(
      AvenelleApp(api: api, voiceServices: FakeVoice().ports),
    );
    await enterCredentials(tester);
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    ChoiceChip chip(String label) =>
        tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label));
    expect(find.text('Address me as'), findsOneWidget);
    expect(chip('Male').selected, isTrue);

    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Female'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Female'));
    await tester.pumpAndSettle();
    expect(api.saved, ['female']);
    expect(chip('Female').selected, isTrue);

    api.failSave = true;
    await tester.tap(find.widgetWithText(ChoiceChip, 'Not set'));
    await tester.pumpAndSettle();
    expect(chip('Female').selected, isTrue);
    expect(chip('Not set').selected, isFalse);
  });

  testWidgets('the chat banner names Gemini when it answers typed chat', (
    tester,
  ) async {
    final api = CloudChatApi();
    await tester.pumpWidget(
      AvenelleApp(api: api, voiceServices: FakeVoice().ports),
    );
    await enterCredentials(tester);
    expect(find.text('Google Gemini active'), findsOneWidget);
    expect(find.text('Mock provider active'), findsNothing);
  });

  testWidgets('a busy provider says so and Retry resends the failed message', (
    tester,
  ) async {
    final api = TestChatApi();
    await tester.pumpWidget(
      AvenelleApp(api: api, voiceServices: FakeVoice().ports),
    );
    await enterCredentials(tester);
    await tester.enterText(find.byKey(const Key('composer')), 'Hello');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pump();
    api.active!.add(const ChatEvent('started'));
    api.active!.addError(const ApiFailure('provider_busy'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'The AI provider is busy right now. Wait a minute, then tap Retry.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(api.retries, [false, true]);
    api.active!.add(const ChatEvent('started'));
    api.active!.add(const ChatEvent('delta', 'Second try'));
    api.active!.add(const ChatEvent('done', 'completed'));
    await tester.pumpAndSettle();
    final chat = api.rows.keys.firstWhere((key) => key != 'known');
    expect(api.rows[chat]!.where((row) => row.role == 'user'), hasLength(1));
    expect(find.textContaining('busy right now'), findsNothing);
  });

  testWidgets('a reply from the backup provider is labelled', (tester) async {
    final api = CloudChatApi();
    await tester.pumpWidget(
      AvenelleApp(api: api, voiceServices: FakeVoice().ports),
    );
    await enterCredentials(tester);
    await tester.enterText(find.byKey(const Key('composer')), 'Hello');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pump();
    api.active!.add(const ChatEvent('started'));
    api.active!.add(const ChatEvent('provider', 'openai/gpt-oss-120b'));
    api.active!.add(const ChatEvent('delta', 'From Groq'));
    api.active!.add(const ChatEvent('done', 'completed'));
    await tester.pumpAndSettle();
    expect(find.text('Gemini was busy, so Groq answered.'), findsOneWidget);
  });

  testWidgets('messages and the composer follow their own language', (
    tester,
  ) async {
    final api = TestChatApi();
    api.rows['known'] = [
      const ChatMessage(1, 'user', 'Hello?'),
      const ChatMessage(2, 'assistant', 'فكرة حلوة! وين حابب تروح؟'),
    ];
    await tester.pumpWidget(
      AvenelleApp(api: api, voiceServices: FakeVoice().ports),
    );
    await enterCredentials(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العربية'));
    await tester.pumpAndSettle();
    if (find.text('العربية').evaluate().isNotEmpty) {
      Navigator.of(tester.element(find.text('العربية'))).pop();
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Previous chat'));
    await tester.pumpAndSettle();

    TextDirection? direction(String text) => tester
        .widget<SelectableText>(find.widgetWithText(SelectableText, text))
        .textDirection;
    expect(direction('Hello?'), TextDirection.ltr);
    expect(direction('فكرة حلوة! وين حابب تروح؟'), TextDirection.rtl);
    expect(
      tester
          .widget<Text>(
            find.descendant(
              of: find.byType(AppBar),
              matching: find.text('Previous chat'),
            ),
          )
          .textDirection,
      TextDirection.ltr,
    );

    TextDirection? composer() => tester
        .widget<TextField>(find.byKey(const Key('composer')))
        .textDirection;
    expect(composer(), isNull);
    await tester.enterText(find.byKey(const Key('composer')), 'Hi there.');
    await tester.pump();
    expect(composer(), TextDirection.ltr);
    await tester.enterText(find.byKey(const Key('composer')), 'مرحبا.');
    await tester.pump();
    expect(composer(), TextDirection.rtl);
  });

  testWidgets('a finished reply stays visible while history reloads', (
    tester,
  ) async {
    final api = SlowHistoryApi();
    await tester.pumpWidget(
      AvenelleApp(api: api, voiceServices: FakeVoice().ports),
    );
    await enterCredentials(tester);
    for (final (failed, question, reply) in [
      (false, 'First question', 'First reply'),
      (true, 'Second question', ''),
    ]) {
      await tester.enterText(find.byKey(const Key('composer')), question);
      await tester.tap(find.byIcon(Icons.arrow_upward));
      await tester.pump();
      await tester.pump();
      api.active!.add(const ChatEvent('started'));
      final chat = api.chats.first.id;
      api.gate = Completer<void>();
      if (failed) {
        api.active!.addError(const ApiFailure('generation_failed'));
      } else {
        api.active!.add(ChatEvent('delta', reply));
        api.rows[chat]!.add(ChatMessage(3, 'assistant', reply));
        api.active!.add(const ChatEvent('done', 'completed'));
      }
      unawaited(api.active!.close());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // The server has not sent the history yet.
      expect(find.text(question), findsOneWidget);
      expect(find.text('Preparing a response…'), findsNothing);
      if (!failed) expect(find.text(reply), findsOneWidget);

      api.gate!.complete();
      api.gate = null;
      await tester.pumpAndSettle();
      expect(find.text(question), findsOneWidget);
      expect(find.text('First reply'), findsOneWidget);
    }
  });

  testWidgets('a failed history reload clears the finished turn', (
    tester,
  ) async {
    final api = SlowHistoryApi();
    await tester.pumpWidget(
      AvenelleApp(api: api, voiceServices: FakeVoice().ports),
    );
    await enterCredentials(tester);
    await tester.enterText(find.byKey(const Key('composer')), 'Question');
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pump();
    await tester.pump();
    api.failHistory = true;
    api.active!
      ..add(const ChatEvent('started'))
      ..add(const ChatEvent('delta', 'Reply'))
      ..add(const ChatEvent('done', 'completed'));
    unawaited(api.active!.close());
    await tester.pumpAndSettle();
    expect(find.text('Reply'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);

    api.failHistory = false;
    api.rows[api.chats.first.id]!.add(
      const ChatMessage(3, 'assistant', 'Reply'),
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Question'), findsOneWidget);
    expect(find.text('Reply'), findsOneWidget);
  });
}
