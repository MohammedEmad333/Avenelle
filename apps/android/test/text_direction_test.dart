import 'package:avenelle/text_direction.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('direction follows the first strong letter', () {
    expect(contentDirection('Hello?'), TextDirection.ltr);
    expect(contentDirection('شو رأيك نطلع مشوار بكرا؟'), TextDirection.rtl);
    expect(contentDirection('فكرة حلوة! Python سهلة.'), TextDirection.rtl);
    expect(contentDirection('Python هي الأفضل'), TextDirection.ltr);
    expect(contentDirection('  «١٢٣» – مرحبا'), TextDirection.rtl);
    expect(contentDirection('(2026) hello'), TextDirection.ltr);
    expect(contentDirection('שלום'), TextDirection.rtl);
    expect(contentDirection('Привет'), TextDirection.ltr);
  });

  test('text without letters keeps the surrounding direction', () {
    expect(contentDirection(''), isNull);
    expect(contentDirection('123 ?!'), isNull);
    expect(contentDirection('😀'), isNull);
  });
}
