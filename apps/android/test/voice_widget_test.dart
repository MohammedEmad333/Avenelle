import 'dart:async';

import 'package:avenelle/chat_api.dart';
import 'package:avenelle/main.dart';
import 'package:avenelle/voice.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'voice_fakes.dart';
import 'widget_test.dart' show TestChatApi, enterCredentials;

void main() {
  testWidgets('push-to-talk presents a partial transcript and editable draft', (
    tester,
  ) async {
    final voice = FakeVoice();
    final chat = TestChatApi();
    await tester.pumpWidget(AvenelleApp(api: chat, voiceServices: voice.ports));
    await enterCredentials(tester);
    expect(voice.permissionRequests, 0);
    await tester.tap(find.byTooltip('Start microphone'));
    await tester.pump();
    expect(find.text('Listening on this device'), findsOneWidget);
    voice.emit(VoiceEventType.partial, 'Draft from speech');
    await tester.pump();
    expect(find.text('Draft from speech'), findsOneWidget);
    await tester.tap(find.byTooltip('Finish recording'));
    await tester.pump();
    expect(find.text('Transcribing on this device…'), findsOneWidget);
    voice.emit(VoiceEventType.finalText, 'Final draft');
    await tester.pumpAndSettle();
    final composer = find.byKey(const Key('composer'));
    expect(tester.widget<TextField>(composer).controller!.text, 'Final draft');
    await tester.enterText(composer, 'Edited draft');
    expect(chat.active, isNull);
    expect(tester.widget<TextField>(composer).controller!.text, 'Edited draft');
  });

  testWidgets('Arabic RTL presents microphone denial without capture', (
    tester,
  ) async {
    final voice = FakeVoice()..permission = false;
    await tester.pumpWidget(
      AvenelleApp(api: TestChatApi(), voiceServices: voice.ports),
    );
    await enterCredentials(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('العربية'));
    await tester.pumpAndSettle();
    // Settings is a page: go back to see the change.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    final microphone = find.byTooltip('تشغيل الميكروفون');
    expect(Directionality.of(tester.element(microphone)), TextDirection.rtl);
    await tester.tap(microphone);
    await tester.pumpAndSettle();
    expect(find.textContaining('لم يُمنح إذن الميكروفون'), findsOneWidget);
    expect(voice.starts, 0);
  });

  testWidgets('cancel while listening discards speech and keeps the draft', (
    tester,
  ) async {
    final voice = FakeVoice();
    await tester.pumpWidget(
      AvenelleApp(api: TestChatApi(), voiceServices: voice.ports),
    );
    await enterCredentials(tester);
    final composer = find.byKey(const Key('composer'));
    await tester.enterText(composer, 'Typed draft');
    await tester.tap(find.byTooltip('Start microphone'));
    await tester.pump();
    voice.emit(VoiceEventType.partial, 'Discard this');
    await tester.pump();
    await tester.tap(find.byTooltip('Cancel voice session'));
    await tester.pumpAndSettle();
    voice.emit(VoiceEventType.finalText, 'Stale response');
    await tester.pump();
    expect(voice.cancels, 1);
    expect(voice.finishes, 0);
    expect(find.text('Discard this'), findsNothing);
    expect(tester.widget<TextField>(composer).controller!.text, 'Typed draft');
  });

  testWidgets('returning from the background invalidates pending mic consent', (
    tester,
  ) async {
    final permission = Completer<bool>();
    final voice = FakeVoice()..deferredPermission = permission;
    await tester.pumpWidget(
      AvenelleApp(api: TestChatApi(), voiceServices: voice.ports),
    );
    await enterCredentials(tester);
    await tester.tap(find.byTooltip('Start microphone'));
    await tester.pump();
    expect(voice.permissionRequests, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(voice.cancels, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    permission.complete(true);
    await tester.pumpAndSettle();
    expect(voice.starts, 0);
    expect(voice.cancels, 1);
  });

  testWidgets(
    'background, navigation, and sign-out release microphone capture',
    (tester) async {
      final voice = FakeVoice();
      await tester.pumpWidget(
        AvenelleApp(api: TestChatApi(), voiceServices: voice.ports),
      );
      await enterCredentials(tester);
      await tester.tap(find.byTooltip('Start microphone'));
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(voice.cancels, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Start microphone'));
      await tester.pump();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(voice.cancels, 2);
      await tester.ensureVisible(find.text('Sign out'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      voice.emit(VoiceEventType.finalText, 'stale transcript');
      await tester.pump();
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('stale transcript'), findsNothing);
    },
  );

  testWidgets('installed Arabic voice can speak a saved reply and stop', (
    tester,
  ) async {
    final voice = FakeVoice();
    await tester.pumpWidget(
      AvenelleApp(api: TestChatApi(), voiceServices: voice.ports),
    );
    await enterCredentials(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final language = find.text('Speech language');
    await tester.ensureVisible(language);
    await tester.tap(language);
    await tester.pumpAndSettle();
    await tester.tap(find.text('العربية').last);
    await tester.pumpAndSettle();
    expect(voice.queriedLanguages, contains('ar-SA'));
    Navigator.of(tester.element(language)).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Previous chat'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Play assistant message'));
    await tester.pump();
    expect(voice.spoken, 'Previously saved reply');
    expect(voice.spokenSettings!.language, 'ar-SA');
    await tester.tap(find.byTooltip('Stop speech').last);
    await tester.pumpAndSettle();
    expect(voice.speechStops, 1);
  });

  testWidgets('auto playback reads completed assistant replies only', (
    tester,
  ) async {
    final voice = FakeVoice();
    final chat = TestChatApi();
    await tester.pumpWidget(AvenelleApp(api: chat, voiceServices: voice.ports));
    await enterCredentials(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final auto = find.text('Speak completed replies automatically');
    await tester.ensureVisible(auto);
    await tester.tap(auto);
    await tester.pumpAndSettle();
    Navigator.of(tester.element(auto)).pop();
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('composer')), 'Hello');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pump();
    chat.active!.add(const ChatEvent('started'));
    chat.active!.add(const ChatEvent('delta', 'A finished response'));
    await tester.pump();
    expect(voice.spoken, isNull);
    chat.active!.add(const ChatEvent('done', 'completed'));
    unawaited(chat.active!.close());
    await tester.pump();
    await tester.pump();
    expect(voice.spoken, 'A finished response');
    voice.emit(VoiceEventType.speechDone);
    await tester.pumpAndSettle();
  });
}
