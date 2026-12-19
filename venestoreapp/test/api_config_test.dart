import 'package:flutter_test/flutter_test.dart';
import 'package:venestoreapp/servicios/api.dart';

void main() {
  group('problemaDeConfiguracion', () {
    test('en desarrollo acepta cualquier dirección', () {
      expect(
        Api.problemaDeConfiguracion(
          url: 'http://192.168.0.252:8000',
          esRelease: false,
        ),
        isNull,
      );
    });

    test('en publicación rechaza http y la IP local', () {
      for (final url in [
        'http://192.168.0.252:8000',
        'http://mi-api.com',
        '',
        'mi-api.com',
        'https://',
      ]) {
        expect(
          Api.problemaDeConfiguracion(url: url, esRelease: true),
          isNotNull,
          reason: url,
        );
      }
    });

    test('en publicación acepta https', () {
      expect(
        Api.problemaDeConfiguracion(
          url: 'https://api.vene-store.com',
          esRelease: true,
        ),
        isNull,
      );
    });
  });
}
