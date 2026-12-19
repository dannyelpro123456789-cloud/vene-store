import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venestoreapp/pantallas/politica.dart';

void main() {
  testWidgets('la política explica cómo eliminar la cuenta', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PantallaPolitica()));

    expect(find.text('Política de privacidad'), findsOneWidget);

    await tester.dragUntilVisible(
      find.textContaining('Eliminar mi cuenta'),
      find.byType(ListView),
      const Offset(0, -300),
    );
    expect(find.textContaining('Eliminar mi cuenta'), findsWidgets);
  });
}
