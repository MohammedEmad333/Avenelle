import 'package:avenelle/avatar/avatar_view.dart';
import 'package:avenelle/chat_api.dart';
import 'package:avenelle/main.dart';
import 'package:avenelle/voice.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'voice_dialogue_test.dart' show MockVoiceDialogueApi;
import 'voice_fakes.dart';
import 'widget_test.dart' show CloudChatApi, TestChatApi, enterCredentials;

class TestConversationalChat extends TestChatApi implements VoiceDialogueApi {
  final mock = MockVoiceDialogueApi();

  @override
  Future<VoiceLease> openVoice(String conversation) =>
      mock.openVoice(conversation);

  @override
  Stream<ChatEvent> voiceTurn(
    String conversation,
    String lease,
    String id,
    String text,
    String tone,
  ) => mock.voiceTurn(conversation, lease, id, text, tone);

  @override
  Future<void> abortVoiceTurn(String conversation, String id) =>
      mock.abortVoiceTurn(conversation, id);

  @override
  Future<void> closeVoice(String lease) => mock.closeVoice(lease);
}

class CloudConversationalChat extends CloudChatApi implements VoiceDialogueApi {
  final mock = MockVoiceDialogueApi();

  @override
  Future<VoiceLease> openVoice(String conversation) =>
      mock.openVoice(conversation);

  @override
  Stream<ChatEvent> voiceTurn(
    String conversation,
    String lease,
    String id,
    String text,
    String tone,
  ) => mock.voiceTurn(conversation, lease, id, text, tone);

  @override
  Future<void> abortVoiceTurn(String conversation, String id) =>
      mock.abortVoiceTurn(conversation, id);

  @override
  Future<void> closeVoice(String lease) => mock.closeVoice(lease);
}

void main() {
  for (final (cloud, backup, google, groq) in [
    ('gemini-3.1-flash-lite', 'openai/gpt-oss-120b', true, true),
    ('gemini-3.1-flash-lite', null, true, false),
    (null, null, false, false),
  ]) {
    testWidgets(
      'the voice notice names who gets the text (cloud: $cloud, backup: $backup)',
      (tester) async {
        final api = CloudConversationalChat()
          ..cloudModel = cloud
          ..backupModel = backup;
        await tester.pumpWidget(
          AvenelleApp(api: api, voiceServices: FakeVoice().ports),
        );
        await enterCredentials(tester);
        await tester.tap(find.byTooltip('Voice conversation'));
        await tester.pumpAndSettle();
        final notice = find.textContaining('Listening and speaking take turns');
        expect(notice, findsOneWidget);
        final text = tester.widget<Text>(notice).data!;
        expect(text.contains('Google Gemini'), google);
        expect(text.contains('Groq'), groq);
      },
    );
  }

  testWidgets(
    'voice screen supports RTL and stops on background and sign-out',
    (tester) async {
      final api = TestConversationalChat();
      final voice = FakeVoice();
      await tester.pumpWidget(
        AvenelleApp(api: api, voiceServices: voice.ports),
      );
      await enterCredentials(tester);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('العربية'));
      await tester.pumpAndSettle();
      // Settings is a page: go back to see the change.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('محادثة صوتية'));
      await tester.pumpAndSettle();
      final start = find.text('ابدأ الجلسة الصوتية');
      expect(Directionality.of(tester.element(start)), TextDirection.rtl);
      expect(voice.starts, 0);
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(voice.starts, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(voice.cancels, 1);
      expect(api.mock.closes, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(voice.starts, 1);
      await tester.tap(start);
      await tester.pumpAndSettle();
      voice.emit(VoiceEventType.finalText, 'اختبار');
      api.mock.reply('أهلاً');
      await tester.pumpAndSettle();
      expect(voice.spoken, 'أهلاً');
      await tester.tap(find.byTooltip('تسجيل الخروج'));
      await tester.pumpAndSettle();
      expect(voice.speechStops, 1);
      expect(api.mock.closes, 2);
      expect(find.text('تسجيل الدخول'), findsOneWidget);
    },
  );

  testWidgets('the large portrait fits a narrow screen with large text', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      AvenelleApp(
        api: TestConversationalChat(),
        voiceServices: FakeVoice().ports,
      ),
    );
    await enterCredentials(tester);
    final portrait = find.byType(AvatarView);
    for (final (large, side) in [(false, 176.0), (true, 208.0)]) {
      if (large) {
        await tester.tap(find.byTooltip('Settings'));
        await tester.pumpAndSettle();
        final option = find.text('Larger character');
        await tester.scrollUntilVisible(
          option,
          120,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        await tester.tap(option);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip('Voice conversation'));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pumpAndSettle();
      expect(tester.getSize(portrait.last), Size.square(side));
      expect(tester.takeException(), isNull);
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    }
  });
}
