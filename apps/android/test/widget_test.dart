import 'package:avenelle/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows Avenelle identity', (tester) async {
    await tester.pumpWidget(const AvenelleApp());
    expect(find.text('Avenelle'), findsOneWidget);
    expect(find.text('Your AI. Your world. Your companion.'), findsOneWidget);
  });
}
