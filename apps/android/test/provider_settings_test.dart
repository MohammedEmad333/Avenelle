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

ProviderStatus gemini({required bool stored, required bool available}) =>
    ProviderStatus(
      id: 'gemini',
      target: 'cloud',
      textStreaming: true,
      model: 'gemini-3.1-flash-lite',
      eligibility: available ? 'available' : 'disabled',
      credentialConfigured: stored,
      dailyRequests: available ? 50 : null,
      freeTierAttested: available,
    );

class TestProviderStatusApi implements ProviderStatusApi {
  TestProviderStatusApi({this.stored = true, this.attested = false});

  bool stored;
  bool attested;
  final saved = <(String, String, bool)>[];
  final removed = <String>[];

  @override
  String? cloudModel;

  @override
  Future<List<ProviderStatus>> providers() async => [
    mock,
    gemini(stored: stored, available: stored && attested),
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
    stored = true;
    attested = freeTierAttested;
  }

  @override
  Future<void> removeCredential(String provider) async {
    removed.add(provider);
    stored = false;
    attested = false;
    cloudModel = null;
  }
}

Future<void> show(
  WidgetTester tester,
  ProviderStatusApi api, {
  bool arabic = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Directionality(
          textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
          child: SingleChildScrollView(
            child: ProviderSettings(api: api, arabic: arabic),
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
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(api.cloudModel, 'gemini-3.1-flash-lite');
    expect(find.text('gemini-3.1-flash-lite'), findsOneWidget);
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    expect(api.cloudModel, isNull);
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
    await tester.tap(find.text('Remove key'));
    await tester.pumpAndSettle();
    expect(api.removed, ['gemini']);
    expect(api.cloudModel, isNull);
    expect(find.text('avenelle-mock'), findsOneWidget);

    final stale = TestProviderStatusApi()..cloudModel = 'gemini-3.1-flash-lite';
    await show(tester, stale);
    expect(stale.cloudModel, isNull);
  });
}
