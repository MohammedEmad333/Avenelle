import 'package:avenelle/actions/action_engine.dart';
import 'package:avenelle/chat_api.dart';
import 'package:avenelle/provider_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const mock = ProviderStatus(
  id: 'mock',
  target: 'mock',
  textStreaming: true,
  model: 'avenelle-mock',
  eligibility: 'mock',
  credentialConfigured: false,
  dailyRequests: 50,
);

ProviderStatus gemini({
  required bool stored,
  required bool available,
  String? billing,
  bool checkable = false,
}) => ProviderStatus(
  id: 'gemini',
  target: 'cloud',
  textStreaming: true,
  model: 'gemini-3.1-flash-lite',
  eligibility: available ? 'available' : 'disabled',
  credentialConfigured: stored,
  dailyRequests: available ? 50 : null,
  freeTierAttested: available,
  billingStatus: billing,
  billingCheckedAt: billing == null ? null : DateTime.utc(2026, 12, 18, 10),
  billingCheckAvailable: checkable,
);

class TestProviderStatusApi implements ProviderStatusApi {
  TestProviderStatusApi({
    this.stored = true,
    this.attested = false,
    this.billing,
    this.checkable = false,
  });

  bool stored;
  bool attested;
  bool groqStored = false;
  bool groqAttested = false;
  String? billing;
  bool checkable;
  bool failStart = false;
  int loads = 0;
  final saved = <(String, String, bool)>[];
  final removed = <String>[];

  @override
  String? cloudModel;

  @override
  String? backupModel;

  @override
  bool shareMemoryWithCloud = false;

  @override
  Future<Uri> startBillingCheck() async {
    if (failStart) throw const ApiFailure('server');
    return Uri.parse('https://accounts.google.com/o/oauth2/v2/auth?state=s');
  }

  @override
  Future<List<ProviderStatus>> providers() async {
    loads++;
    return _statuses();
  }

  List<ProviderStatus> _statuses() => [
    mock,
    gemini(
      stored: stored,
      available:
          stored && billing != 'billed' && (attested || billing == 'free'),
      billing: billing,
      checkable: checkable,
    ),
    ProviderStatus(
      id: 'groq',
      target: 'cloud',
      textStreaming: true,
      model: 'openai/gpt-oss-120b',
      eligibility: groqStored && groqAttested ? 'available' : 'disabled',
      credentialConfigured: groqStored,
      dailyRequests: groqStored && groqAttested ? 50 : null,
      freeTierAttested: groqAttested,
    ),
    const ProviderStatus(
      id: 'openrouter',
      target: 'cloud',
      textStreaming: true,
      model: null,
      eligibility: 'disabled',
      credentialConfigured: false,
      dailyRequests: null,
    ),
  ];

  @override
  Future<void> saveCredential(
    String provider,
    String key, {
    required bool freeTierAttested,
  }) async {
    saved.add((provider, key, freeTierAttested));
    if (provider == 'groq') {
      groqStored = true;
      groqAttested = freeTierAttested;
      return;
    }
    stored = true;
    attested = freeTierAttested;
  }

  @override
  Future<void> removeCredential(String provider) async {
    removed.add(provider);
    if (provider == 'groq') {
      groqStored = groqAttested = false;
      backupModel = null;
      return;
    }
    stored = false;
    attested = false;
    cloudModel = null;
  }
}

class FakeBrowser implements DeviceActions {
  final opened = <ActionData>[];

  @override
  Future<Object?> invoke(String operation, ActionData arguments) async {
    expect(operation, 'web.open');
    opened.add(arguments);
    return 'handoff';
  }
}

Future<void> show(
  WidgetTester tester,
  ProviderStatusApi api, {
  bool arabic = false,
  DeviceActions? browser,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Directionality(
          textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
          child: SingleChildScrollView(
            child: ProviderSettings(api: api, arabic: arabic, browser: browser),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Arabic provider settings show the mock and disabled cloud status',
    (tester) async {
      await show(tester, TestProviderStatusApi(), arabic: true);
      final cloud = find.text('Google Gemini');
      expect(Directionality.of(tester.element(cloud)), TextDirection.rtl);
      expect(find.text('avenelle-mock'), findsOneWidget);
      expect(
        find.textContaining('أضف مفتاحًا من مشروع Google'),
        findsOneWidget,
      );
      expect(find.textContaining('المعالجة السحابية معطّلة'), findsOneWidget);
      expect(find.text('مفتاح الوصول محفوظ'), findsOneWidget);
      expect(find.text('الحدّ اليومي في التطبيق 50'), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNothing);
    },
  );

  testWidgets('an attested Gemini key offers an opt-in with disclosure', (
    tester,
  ) async {
    final api = TestProviderStatusApi(attested: true);
    await show(tester, api);
    expect(find.textContaining('sent to Google'), findsOneWidget);
    expect(api.cloudModel, isNull);
    final use = find.widgetWithText(
      SwitchListTile,
      'Use Gemini for chat and voice',
    );
    final share = find.widgetWithText(
      SwitchListTile,
      'Share saved memories with Gemini',
    );
    expect(share, findsNothing, reason: 'memory sharing follows Gemini');
    await tester.tap(use);
    await tester.pumpAndSettle();
    expect(api.cloudModel, 'gemini-3.1-flash-lite');
    expect(find.text('gemini-3.1-flash-lite'), findsOneWidget);
    expect(api.shareMemoryWithCloud, isFalse, reason: 'off by default');
    await tester.ensureVisible(share);
    await tester.tap(share);
    await tester.pumpAndSettle();
    expect(api.shareMemoryWithCloud, isTrue);
    await tester.ensureVisible(use);
    await tester.tap(use);
    await tester.pumpAndSettle();
    expect(api.cloudModel, isNull);
    expect(share, findsNothing);
  });

  testWidgets('the key dialog sends the billing attestation only when ticked', (
    tester,
  ) async {
    final api = TestProviderStatusApi(stored: false);
    await show(tester, api);
    await tester.tap(find.text('Add Gemini key'));
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Save');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'synthetic-key');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(api.saved.single, ('gemini', 'synthetic-key', false));
    expect(find.byType(SwitchListTile), findsNothing);

    await tester.tap(find.text('Replace key'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'synthetic-key');
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(api.saved.last, ('gemini', 'synthetic-key', true));
    expect(find.byType(SwitchListTile), findsOneWidget);
  });

  testWidgets('removing the key or losing eligibility turns cloud chat off', (
    tester,
  ) async {
    final api = TestProviderStatusApi(attested: true)
      ..cloudModel = 'gemini-3.1-flash-lite';
    await show(tester, api);
    expect(api.cloudModel, 'gemini-3.1-flash-lite');
    await tester.ensureVisible(find.text('Remove key').first);
    await tester.tap(find.text('Remove key').first);
    await tester.pumpAndSettle();
    expect(api.removed, ['gemini']);
    expect(api.cloudModel, isNull);
    expect(find.text('avenelle-mock'), findsOneWidget);

    final stale = TestProviderStatusApi()..cloudModel = 'gemini-3.1-flash-lite';
    await show(tester, stale);
    expect(stale.cloudModel, isNull);
  });

  testWidgets('billing check opens Google and shows the result', (
    tester,
  ) async {
    final api = TestProviderStatusApi(attested: true, checkable: true);
    final browser = FakeBrowser();
    await show(tester, api, browser: browser);
    expect(find.text('Billing not verified by Google yet.'), findsOneWidget);
    await tester.tap(find.text('Verify billing with Google'));
    await tester.pumpAndSettle();
    expect(browser.opened.single, {
      'target': 'https://accounts.google.com/o/oauth2/v2/auth?state=s',
    });
    expect(find.textContaining('Finish signing in'), findsOneWidget);

    api.billing = 'free';
    final before = api.loads;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(api.loads, greaterThan(before));
    expect(find.textContaining('Google verified: no billing'), findsOneWidget);
    expect(find.textContaining('(2026-12-18)'), findsOneWidget);
    expect(find.textContaining('Finish signing in'), findsNothing);
  });

  testWidgets('a billed project turns Gemini off and failures are shown', (
    tester,
  ) async {
    final api = TestProviderStatusApi(
      attested: true,
      billing: 'billed',
      checkable: true,
    )..cloudModel = 'gemini-3.1-flash-lite';
    final browser = FakeBrowser();
    await show(tester, api, browser: browser);
    expect(find.textContaining('Gemini is off'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(api.cloudModel, isNull);

    api.failStart = true;
    await tester.tap(find.text('Verify billing with Google'));
    await tester.pumpAndSettle();
    expect(browser.opened, isEmpty);
    expect(
      find.text('Could not start the Google check. Try again.'),
      findsOneWidget,
    );
  });

  testWidgets('Google verification enables an unconfirmed key', (tester) async {
    final api = TestProviderStatusApi(checkable: true);
    await show(tester, api, browser: FakeBrowser());
    expect(
      find.textContaining('Verify billing with Google, or save'),
      findsOneWidget,
    );
    expect(find.byType(SwitchListTile), findsNothing);

    api.billing = 'free';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Free tier ready.'), findsOneWidget);
    expect(find.textContaining('You confirmed'), findsNothing);
    expect(find.byType(SwitchListTile), findsOneWidget);
  });

  testWidgets('Groq is a backup only with a confirmed key and Gemini on', (
    tester,
  ) async {
    final api = TestProviderStatusApi(attested: true);
    await show(tester, api);
    await tester.ensureVisible(find.text('Add Groq key'));
    await tester.tap(find.text('Add Groq key'));
    await tester.pumpAndSettle();
    expect(find.text('Groq API key'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'synthetic-groq');
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(api.saved.single, ('groq', 'synthetic-groq', true));

    final backup = find.widgetWithText(
      SwitchListTile,
      'Use Groq when Gemini is busy',
    );
    await tester.ensureVisible(backup);
    expect(find.text('Turn on Gemini for typed chat first.'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(backup).onChanged, isNull);

    final useGemini = find.widgetWithText(
      SwitchListTile,
      'Use Gemini for chat and voice',
    );
    await tester.ensureVisible(useGemini);
    await tester.tap(useGemini);
    await tester.pumpAndSettle();
    expect(find.textContaining('sent to Groq'), findsOneWidget);
    await tester.ensureVisible(backup);
    await tester.tap(backup);
    await tester.pumpAndSettle();
    expect(api.backupModel, 'openai/gpt-oss-120b');

    await tester.ensureVisible(find.text('Remove key').last);
    await tester.tap(find.text('Remove key').last);
    await tester.pumpAndSettle();
    expect(api.removed, ['groq']);
    expect(api.backupModel, isNull);
    expect(api.cloudModel, 'gemini-3.1-flash-lite');
  });

  testWidgets('a backup the server no longer offers is turned off', (
    tester,
  ) async {
    final api = TestProviderStatusApi(attested: true)
      ..cloudModel = 'gemini-3.1-flash-lite'
      ..backupModel = 'openai/gpt-oss-120b';
    await show(tester, api);
    expect(api.backupModel, isNull);
    expect(api.cloudModel, 'gemini-3.1-flash-lite');
  });
}
