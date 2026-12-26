import 'package:avenelle/chat_api.dart';
import 'package:avenelle/actions/action_card.dart';
import 'package:avenelle/actions/action_request.dart';
import 'package:avenelle/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'action_fakes.dart';
import 'voice_fakes.dart';
import 'widget_test.dart' show TestChatApi, enterCredentials;

class ActionChatApi extends TestChatApi implements MemoryCloud {
  @override
  Future<String> memoryAccount() async => owner;

  @override
  void setMemoryConsent(String owner, bool allowed) {}

  @override
  Future<Object?> memoryRequest(
    String owner,
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async => null;
}

void main() {
  late ActionChatApi api;
  late TestStore store;
  late TestDevice device;

  setUp(() {
    api = ActionChatApi();
    store = TestStore();
    device = TestDevice();
  });

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(
      AvenelleApp(
        api: api,
        voiceServices: FakeVoice().ports,
        actionPorts: (store: store, device: device),
      ),
    );
    await enterCredentials(tester);
  }

  Future<void> say(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const Key('composer')), text);
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pumpAndSettle();
  }

  Finder inCard(String text) =>
      find.descendant(of: find.byType(ActionCard), matching: find.text(text));

  testWidgets('a reminder is saved in the chat and can be undone', (
    tester,
  ) async {
    await start(tester);
    await say(tester, 'Remind me tomorrow at 8 am to call Sara');
    expect(inCard('Call Sara'), findsOneWidget);
    expect(inCard('Tomorrow, 8:00 AM'), findsOneWidget);
    expect(device.rows.values.single['status'], 'pending');
    // Nothing went to the chat model.
    expect(api.active, isNull);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Reminder removed'), findsOneWidget);
    expect(device.rows.values.single['status'], 'cancelled');
  });

  testWidgets('asks only for the missing time', (tester) async {
    await start(tester);
    await say(tester, 'Remind me tomorrow to call Sara');
    expect(find.text('When should I remind you?'), findsOneWidget);
    expect(device.calls, isEmpty);
    await tester.tap(find.text('Tomorrow, 9:00 AM'));
    await tester.pumpAndSettle();
    expect(device.rows, hasLength(1));
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('offers exact timing only while Android withholds it', (
    tester,
  ) async {
    device.exact = false;
    await start(tester);
    await say(tester, 'Remind me in 10 minutes to stretch');
    expect(find.textContaining('a few minutes late'), findsOneWidget);
    await tester.tap(find.text('Allow exact time'));
    await tester.pumpAndSettle();
    expect(device.calls.last, 'reminders.allowExact');

    device.exact = true;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('a few minutes late'), findsNothing);
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('says that reminders cannot repeat', (tester) async {
    await start(tester);
    await say(tester, 'Remind me every day at 8 am to take my medicine');
    expect(find.textContaining('repeat reminders yet'), findsOneWidget);
    expect(device.calls, isEmpty);
  });

  testWidgets('a note can be edited, listed and deleted', (tester) async {
    await start(tester);
    await say(tester, 'Make a note to buy milk');
    expect(find.text('Note saved'), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('action-text')), 'buy eggs');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(inCard('buy eggs'), findsOneWidget);

    await say(tester, 'Show my notes');
    expect(find.text('Notes & reminders'), findsOneWidget);
    expect(find.text('buy eggs'), findsOneWidget);
    expect(find.text('buy milk'), findsNothing);
    await tester.tap(find.byTooltip('Delete note'));
    await tester.pumpAndSettle();
    expect(store.data[owner], contains('buy eggs'));
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(store.data[owner], isNot(contains('buy eggs')));
  });

  testWidgets('an Arabic title lines up with its time in the list', (
    tester,
  ) async {
    await start(tester);
    await say(tester, 'ذكرني بكرة الساعة 5 أتصل بسارة');
    await say(tester, 'Show my reminders');
    expect(
      tester.getTopLeft(find.text('أتصل بسارة')).dx,
      moreOrLessEquals(tester.getTopLeft(find.text('Tomorrow, 5:00 PM')).dx),
    );
  });

  testWidgets('opening waits for one tap', (tester) async {
    await start(tester);
    await say(tester, 'Open YouTube');
    expect(device.calls, ['apps.list']);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(device.calls, ['apps.list', 'apps.open']);
    expect(find.text('Opened'), findsOneWidget);

    await say(tester, 'Open http://example.org');
    expect(find.text('Open'), findsOneWidget); // Only the YouTube card's.
  });

  testWidgets('opening something that is not an app is ordinary chat', (
    tester,
  ) async {
    await start(tester);
    await tester.enterText(
      find.byKey(const Key('composer')),
      'Open the conversation',
    );
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(api.active, isNotNull);
    expect(find.byType(ActionCard), findsNothing);
    api.active!.add(const ChatEvent('done', 'completed'));
    await api.active!.close();
    await tester.pumpAndSettle();
  });

  testWidgets('a request can be sent as ordinary chat instead', (tester) async {
    await start(tester);
    await say(tester, 'Remind me about the French Revolution');
    await tester.tap(find.text('Just chat'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(ActionCard), findsNothing);
    expect(api.active, isNotNull);
    expect(find.text('Remind me about the French Revolution'), findsOneWidget);
    api.active!.add(const ChatEvent('done', 'completed'));
    await api.active!.close();
    await tester.pumpAndSettle();
  });

  testWidgets('blocked notifications are explained and can be retried', (
    tester,
  ) async {
    device.notifications = false;
    await start(tester);
    await say(tester, 'Remind me in 10 minutes to stretch');
    expect(find.textContaining('Notifications are off'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    device.notifications = true;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(device.rows, hasLength(1));
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('fits a small screen with large text in both languages', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final arabic in [false, true]) {
      final item = ActionItem(
        message: '',
        after: null,
        request: parseAction(
          arabic ? 'ذكرني بكرة أتصل بسارة' : 'Remind me tomorrow to call Sara',
          DateTime.now(),
        )!,
        engine: () => throw StateError('unused'),
        arabic: arabic,
      );
      await item.start();
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
            child: Scaffold(
              body: SingleChildScrollView(
                child: ActionCard(item: item, onChat: () {}),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(ActionChip), findsNWidgets(3));
    }
  });
}
