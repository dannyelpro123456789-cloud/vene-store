import 'package:flutter_test/flutter_test.dart';
import 'package:venestoreapp/pantallas/cierre.dart';

void main() {
  group('fechaDelCierre', () {
    test('prefiere fechaDia cuando existe', () {
      expect(
        fechaDelCierre({
          'fechaDia': '2026-12-16',
          'fecha': '2026-12-16T00:00:00+00:00',
        }),
        '2026-12-16',
      );
    });

    test('en cierres antiguos toma la parte anterior a la T', () {
      expect(
        fechaDelCierre({'fecha': '2026-12-16T00:00:00+00:00'}),
        '2026-12-16',
      );
      expect(
        fechaDelCierre({'fecha': '2026-12-16T00:00:00Z'}),
        '2026-12-16',
      );
    });

    test('no cambia de dia por la zona horaria', () {
      // Medianoche UTC es el dia anterior en Lima: no se debe convertir.
      expect(
        fechaDelCierre({'fecha': '2026-12-16T00:00:00Z'}),
        isNot('2026-12-15'),
      );
    });

    test('respeta una fecha que ya viene como texto simple', () {
      expect(fechaDelCierre({'fecha': '2026-12-15'}), '2026-12-15');
    });

    test('ignora fechaDia vacia y usa fecha', () {
      expect(
        fechaDelCierre({'fechaDia': '  ', 'fecha': '2026-12-14T00:00:00Z'}),
        '2026-12-14',
      );
    });

    test('devuelve una raya si no hay ninguna fecha', () {
      expect(fechaDelCierre({}), '—');
      expect(fechaDelCierre({'fecha': null, 'fechaDia': null}), '—');
      expect(fechaDelCierre({'fecha': ''}), '—');
    });
  });
}
