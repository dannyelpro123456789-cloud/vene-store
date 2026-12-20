import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venestoreapp/servicios/api.dart';
import 'package:venestoreapp/servicios/sesion.dart';

class AdaptadorHttpFalso implements HttpClientAdapter {
  AdaptadorHttpFalso(this.codigo, this.respuesta);

  final int codigo;
  final Map<String, dynamic> respuesta;
  RequestOptions? ultimaSolicitud;
  final List<RequestOptions> solicitudes = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    ultimaSolicitud = options;
    solicitudes.add(options);
    return ResponseBody.fromString(
      jsonEncode(respuesta),
      codigo,
      headers: {Headers.contentTypeHeader: ['application/json']},
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late TestFlutterSecureStoragePlatform almacenamiento;
  late HttpClientAdapter adaptadorAnterior;

  setUp(() {
    almacenamiento = TestFlutterSecureStoragePlatform({});
    FlutterSecureStoragePlatform.instance = almacenamiento;
    adaptadorAnterior = Api.cliente.httpClientAdapter;
  });

  tearDown(() {
    Api.cliente.httpClientAdapter = adaptadorAnterior;
  });

  test('restaura perfil y envía el token guardado', () async {
    almacenamiento.data['token'] = 'token-valido';
    final adaptador = AdaptadorHttpFalso(200, {
      'rol': 'tienda',
      'nombreTienda': 'Bodega Prueba',
      'tasaDia': 55.0,
      'idTienda': 'tienda-1',
    });
    Api.cliente.httpClientAdapter = adaptador;
    final sesion = EstadoSesion();

    final restaurada = await sesion.restaurarSesion();

    expect(restaurada, isTrue);
    expect(sesion.token, 'token-valido');
    expect(sesion.nombreTienda, 'Bodega Prueba');
    expect(adaptador.ultimaSolicitud?.headers['Authorization'], 'Bearer token-valido');
  });

  test('borra token inválido al restaurar sesión', () async {
    almacenamiento.data['token'] = 'token-expirado';
    Api.cliente.httpClientAdapter = AdaptadorHttpFalso(401, {'detail': 'Token invalido'});
    final sesion = EstadoSesion();

    final restaurada = await sesion.restaurarSesion();

    expect(restaurada, isFalse);
    expect(almacenamiento.data.containsKey('token'), isFalse);
    expect(sesion.token, isEmpty);
  });

  test('cerrar sesión borra token y datos locales', () async {
    almacenamiento.data['token'] = 'token-prueba';
    final sesion = EstadoSesion()
      ..token = 'token-prueba'
      ..rol = 'tienda'
      ..nombreTienda = 'Bodega Prueba'
      ..idTienda = 'tienda-1'
      ..tasaDia = 55.0
      ..productos = [<String, dynamic>{'codigo': '00001'}]
      ..ventasHoy = [<String, dynamic>{'idVenta': 'abc'}]
      ..carrito.add(<String, dynamic>{'codigo': '00001', 'cantidad': 1});

    await sesion.cerrarSesion();

    expect(almacenamiento.data.containsKey('token'), isFalse);
    expect(sesion.token, isEmpty);
    expect(sesion.idTienda, isEmpty);
    expect(sesion.productos, isEmpty);
    expect(sesion.ventasHoy, isEmpty);
    expect(sesion.carrito, isEmpty);
  });

  test('cantidad cero quita el producto del carrito', () {
    final sesion = EstadoSesion();
    sesion.agregarAlCarrito({
      'codigo': '00001',
      'nombre': 'Producto de prueba',
      'precioUsd': 2.5,
      'stock': 10,
    });

    sesion.cambiarCantidad('00001', 3);
    expect(sesion.carrito.single['cantidad'], 3);

    sesion.cambiarCantidad('00001', 0);
    expect(sesion.carrito, isEmpty);
  });

  test('anular venta llama a DELETE /ventas/{id} aunque falle la recarga', () async {
    // La respuesta no es una lista: las recargas fallan y no deben propagarse.
    final adaptador = AdaptadorHttpFalso(200, {'mensaje': 'Venta anulada'});
    Api.cliente.httpClientAdapter = adaptador;
    final sesion = EstadoSesion();

    await sesion.anularVenta('64b7f0c2a1b2c3d4e5f60718');

    final primera = adaptador.solicitudes.first;
    expect(primera.method, 'DELETE');
    expect(primera.path, '/ventas/64b7f0c2a1b2c3d4e5f60718');
  });

  test('editar producto envía solo nombre, costo y precio', () async {
    final adaptador = AdaptadorHttpFalso(200, {'mensaje': 'ok'});
    Api.cliente.httpClientAdapter = adaptador;
    final sesion = EstadoSesion();

    // La recarga de productos falla con este adaptador; lo que importa es
    // la petición enviada.
    try {
      await sesion.editarProducto(
        codigo: '00001',
        nombre: '  Harina  ',
        costoUsd: 1.5,
        precioUsd: 2.25,
      );
    } catch (_) {}

    final primera = adaptador.solicitudes.first;
    expect(primera.method, 'PATCH');
    expect(primera.path, '/productos/00001');
    expect(primera.data, {'nombre': 'Harina', 'costoUsd': 1.5, 'precioUsd': 2.25});
  });

  test('eliminar producto llama a DELETE /productos/{codigo}', () async {
    final adaptador = AdaptadorHttpFalso(200, {'mensaje': 'ok'});
    Api.cliente.httpClientAdapter = adaptador;
    final sesion = EstadoSesion();

    try {
      await sesion.eliminarProducto('00001');
    } catch (_) {}

    expect(adaptador.solicitudes.first.method, 'DELETE');
    expect(adaptador.solicitudes.first.path, '/productos/00001');
  });

  test('eliminar cuenta envía la clave y cierra la sesión', () async {
    almacenamiento.data['token'] = 'token-prueba';
    final adaptador = AdaptadorHttpFalso(200, {'mensaje': 'Cuenta eliminada'});
    Api.cliente.httpClientAdapter = adaptador;
    final sesion = EstadoSesion()
      ..token = 'token-prueba'
      ..idTienda = 'tienda-1';

    await sesion.eliminarCuenta('  MiClave123 ');

    final peticion = adaptador.solicitudes.first;
    expect(peticion.method, 'POST');
    expect(peticion.path, '/cuenta/eliminar');
    expect(peticion.data, {'clave': 'MiClave123'});
    expect(sesion.token, isEmpty);
    expect(almacenamiento.data.containsKey('token'), isFalse);
  });

  test('si la API rechaza la clave, la sesión no se cierra', () async {
    Api.cliente.httpClientAdapter =
        AdaptadorHttpFalso(403, {'detail': 'Clave incorrecta'});
    final sesion = EstadoSesion()..token = 'token-prueba';

    await expectLater(sesion.eliminarCuenta('mala'), throwsA(isA<DioException>()));

    expect(sesion.token, 'token-prueba');
  });

  test('el carrito no deja pasar del stock disponible', () {
    final sesion = EstadoSesion();
    final producto = {
      'codigo': '00001',
      'nombre': 'Harina',
      'precioUsd': 2.0,
      'stock': 2,
    };

    expect(sesion.agregarAlCarrito(producto), isTrue);
    expect(sesion.agregarAlCarrito(producto), isTrue);
    expect(sesion.agregarAlCarrito(producto), isFalse); // ya son 2 de 2
    expect(sesion.carrito.single['cantidad'], 2);

    expect(sesion.cambiarCantidad('00001', 3), isFalse);
    expect(sesion.carrito.single['cantidad'], 2);
    expect(sesion.cambiarCantidad('00001', 1), isTrue);
  });

  test('un producto sin stock no se agrega al carrito', () {
    final sesion = EstadoSesion();

    final agregado = sesion.agregarAlCarrito({
      'codigo': '00002',
      'nombre': 'Agotado',
      'precioUsd': 1.0,
      'stock': 0,
    });

    expect(agregado, isFalse);
    expect(sesion.carrito, isEmpty);
  });

  test('editar producto con solo el precio envía solo ese campo', () async {
    final adaptador = AdaptadorHttpFalso(200, {'mensaje': 'ok'});
    Api.cliente.httpClientAdapter = adaptador;

    try {
      await EstadoSesion().editarProducto(codigo: '00001', precioUsd: 3.0);
    } catch (_) {}

    expect(adaptador.solicitudes.first.data, {'precioUsd': 3.0});
  });
}
