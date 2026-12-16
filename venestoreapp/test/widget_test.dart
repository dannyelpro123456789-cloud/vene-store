import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';

import 'package:venestoreapp/main.dart';
import 'package:venestoreapp/servicios/sesion.dart';

void main() {
  setUp(() {
    FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform({});
  });

  testWidgets('Muestra la pantalla de login de Vene-Store', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => EstadoSesion(),
        child: const VeneStoreApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Vene-Store'), findsOneWidget);
    expect(find.text('Entrar'), findsOneWidget);
  });
}
