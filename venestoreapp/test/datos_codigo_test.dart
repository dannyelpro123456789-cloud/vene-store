import 'package:flutter_test/flutter_test.dart';
import 'package:venestoreapp/servicios/datos_codigo.dart';

void main() {
  test('un código simple es solo el código', () {
    final datos = interpretarCodigo('  00001 ');
    expect(datos.codigo, '00001');
    expect(datos.nombre, isNull);
    expect(datos.traeDatos, isFalse);
  });

  test('un código de barras de envase es solo el código', () {
    expect(interpretarCodigo('7591234567894').codigo, '7591234567894');
  });

  test('un QR con JSON trae código, nombre, costo y precio', () {
    final datos = interpretarCodigo(
      '{"codigo":"00001","nombre":"Harina de Trigo","costoUsd":1.5,"precioUsd":2}',
    );
    expect(datos.codigo, '00001');
    expect(datos.nombre, 'Harina de Trigo');
    expect(datos.costoUsd, 1.5);
    expect(datos.precioUsd, 2.0);
    expect(datos.traeDatos, isTrue);
  });

  test('el JSON acepta nombres de campo alternativos y coma decimal', () {
    final datos = interpretarCodigo(
      '{"sku":"AB12","name":"Papitas","cost":"0,8","price":1}',
    );
    expect(datos.codigo, 'AB12');
    expect(datos.nombre, 'Papitas');
    expect(datos.costoUsd, 0.8);
    expect(datos.precioUsd, 1.0);
  });

  test('un JSON sin código o inválido se usa como texto', () {
    expect(interpretarCodigo('{"nombre":"x"}').codigo, '{"nombre":"x"}');
    expect(interpretarCodigo('{roto').codigo, '{roto');
  });

  test('un costo negativo o no numérico se ignora', () {
    final datos = interpretarCodigo(
      '{"codigo":"1","costo":-3,"precio":"abc"}',
    );
    expect(datos.costoUsd, isNull);
    expect(datos.precioUsd, isNull);
  });

  test('solo se consulta el catálogo con códigos numéricos de 8 a 14 dígitos',
      () async {
    expect(await buscarNombreEnCatalogo('00001'), isNull);
    expect(await buscarNombreEnCatalogo('abc12345'), isNull);
  });
}
