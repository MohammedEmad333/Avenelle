import 'package:avenelle/chat_api.dart';
import 'package:avenelle/provider_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class TestProviderStatusApi implements ProviderStatusApi {
  @override
  Future<List<ProviderStatus>> providers() async => const [
    ProviderStatus(
      id: 'mock',
      target: 'mock',
      textStreaming: true,
      model: 'avenelle-mock',
      eligibility: 'mock',
      credentialConfigured: false,
      dailyRequests: 50,
    ),
    ProviderStatus(
      id: 'gemini',
      target: 'cloud',
      textStreaming: true,
      model: null,
      eligibility: 'disabled',
      credentialConfigured: true,
      dailyRequests: null,
    ),
  ];
}

void main() {
  testWidgets(
    'Arabic provider settings show the mock and disabled cloud status',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: SingleChildScrollView(
                child: ProviderSettings(
                  api: TestProviderStatusApi(),
                  arabic: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final cloud = find.text('Google Gemini');
      expect(Directionality.of(tester.element(cloud)), TextDirection.rtl);
      expect(find.text('avenelle-mock'), findsOneWidget);
      expect(find.textContaining('المعالجة السحابية معطّلة'), findsOneWidget);
      expect(find.text('مفتاح الوصول محفوظ'), findsOneWidget);
      expect(find.text('الحدّ اليومي في التطبيق 50'), findsOneWidget);
    },
  );
}
