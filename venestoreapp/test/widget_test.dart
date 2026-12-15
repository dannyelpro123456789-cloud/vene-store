import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:venestoreapp/main.dart';
import 'package:venestoreapp/servicios/sesion.dart';

void main() {
  testWidgets('Muestra la pantalla de login de Vene-Store', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EstadoSesion(),
        child: const VeneStoreApp(),
      ),
    );

    expect(find.text('Vene-Store'), findsOneWidget);
    expect(find.text('Entrar'), findsOneWidget);
  });
}
