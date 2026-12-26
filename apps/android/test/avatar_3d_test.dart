import 'dart:convert';

import 'package:avenelle/avatar/avatar_3d_view.dart';
import 'package:avenelle/avatar/avatar_state.dart';
import 'package:avenelle/device_preferences.dart';
import 'package:avenelle/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'voice_fakes.dart';
import 'widget_test.dart' show TestChatApi, enterCredentials;

const _main = MethodChannel('avenelle/avatar3d');
const _view = MethodChannel('avenelle/avatar3d/7');

void main() {
  late List<Map<String, dynamic>> sent;

  setUp(() => sent = []);

  void answer(WidgetTester tester, {required bool available}) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_main, (_) async => available);
    messenger.setMockMethodCallHandler(_view, (call) async {
      sent.add(jsonDecode(call.arguments as String) as Map<String, dynamic>);
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(_main, null);
      messenger.setMockMethodCallHandler(_view, null);
    });
  }

  Future<void> report(WidgetTester tester, String state) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      _view.name,
      _view.codec.encodeMethodCall(MethodCall('state', state)),
      (_) {},
    );
    await tester.pump();
  }

  Widget scene({
    AvatarActivity activity = AvatarActivity.idle,
    AvatarPreferences preferences = const AvatarPreferences(),
  }) => MaterialApp(
    home: Avatar3DView(
      activity: activity,
      preferences: preferences,
      fallback: const Text('2D'),
      platformView: _FakeView.new,
    ),
  );

  testWidgets('a build without the model keeps the 2D portrait', (
    tester,
  ) async {
    answer(tester, available: false);
    await tester.pumpWidget(scene());
    await tester.pump();
    expect(find.text('2D'), findsOneWidget);
    expect(find.byType(_FakeView), findsNothing);
  });

  testWidgets('a platform without the bridge keeps the 2D portrait', (
    tester,
  ) async {
    await tester.pumpWidget(scene());
    await tester.pump();
    expect(find.text('2D'), findsOneWidget);
    expect(find.byType(_FakeView), findsNothing);
  });

  testWidgets('shows the 2D portrait until she is ready, then greets', (
    tester,
  ) async {
    answer(tester, available: true);
    await tester.pumpWidget(scene());
    await tester.pump();
    expect(find.text('2D'), findsOneWidget);
    expect(find.byType(_FakeView), findsOneWidget);
    expect(sent, isEmpty);

    await report(tester, 'ready');
    expect(find.text('2D'), findsNothing);
    expect(sent.single, {
      'activity': 'idle',
      'motion': true,
      'running': true,
      'greet': true,
    });

    await tester.pumpWidget(scene(activity: AvatarActivity.speaking));
    expect(sent.last, {
      'activity': 'speaking',
      'motion': true,
      'running': true,
    });
    // Ready in time, so the load limit no longer applies.
    await tester.pump(const Duration(seconds: 20));
    expect(find.byType(_FakeView), findsOneWidget);
  });

  for (final state in ['failed', 'slow']) {
    testWidgets('returns to the 2D portrait when 3D is $state', (tester) async {
      answer(tester, available: true);
      await tester.pumpWidget(scene());
      await tester.pump();
      await report(tester, 'ready');
      await report(tester, state);
      expect(find.text('2D'), findsOneWidget);
      expect(find.byType(_FakeView), findsNothing);
    });
  }

  testWidgets('gives up when she never becomes ready', (tester) async {
    answer(tester, available: true);
    await tester.pumpWidget(scene());
    await tester.pump();
    await tester.pump(const Duration(seconds: 15));
    expect(find.text('2D'), findsOneWidget);
    expect(find.byType(_FakeView), findsNothing);
  });

  testWidgets('stops in the background and respects reduced motion', (
    tester,
  ) async {
    answer(tester, available: true);
    await tester.pumpWidget(scene());
    await tester.pump();
    await report(tester, 'ready');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(sent.last['running'], isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(sent.last['running'], isTrue);
    await tester.pumpWidget(
      scene(preferences: const AvatarPreferences(reducedMotion: true)),
    );
    expect(sent.last['motion'], isFalse);
  });

  testWidgets('hiding her or turning 3D off removes the 3D view', (
    tester,
  ) async {
    answer(tester, available: true);
    for (final preferences in const [
      AvatarPreferences(visible: false),
      AvatarPreferences(threeD: false),
    ]) {
      await tester.pumpWidget(scene());
      await tester.pump();
      expect(find.byType(_FakeView), findsOneWidget);
      await tester.pumpWidget(scene(preferences: preferences));
      expect(find.byType(_FakeView), findsNothing);
      expect(find.text('2D'), findsOneWidget);
    }
  });

  for (final available in [false, true]) {
    testWidgets('settings offer 3D only when it can work ($available)', (
      tester,
    ) async {
      answer(tester, available: available);
      await tester.pumpWidget(
        AvenelleApp(api: TestChatApi(), voiceServices: FakeVoice().ports),
      );
      await enterCredentials(tester);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Larger character'),
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(
        find.text('3D character in voice conversations', skipOffstage: false),
        available ? findsOneWidget : findsNothing,
      );
    });
  }

  test('the 3D choice is remembered and defaults to on', () {
    const off = DevicePreferences(avatar: AvatarPreferences(threeD: false));
    expect(DevicePreferences.decode(off.encode()).avatar.threeD, isFalse);
    expect(DevicePreferences.decode('{}').avatar.threeD, isTrue);
  });
}

class _FakeView extends StatefulWidget {
  const _FakeView(this.onCreated);

  final ValueChanged<int> onCreated;

  @override
  State<_FakeView> createState() => _FakeViewState();
}

class _FakeViewState extends State<_FakeView> {
  @override
  void initState() {
    super.initState();
    widget.onCreated(7);
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
