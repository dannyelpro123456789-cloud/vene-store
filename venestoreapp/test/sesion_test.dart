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

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    ultimaSolicitud = options;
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
      ..carrito.add(<String, dynamic>{'codigo': '00001', 'cantidad': 1});

    await sesion.cerrarSesion();

    expect(almacenamiento.data.containsKey('token'), isFalse);
    expect(sesion.token, isEmpty);
    expect(sesion.idTienda, isEmpty);
    expect(sesion.productos, isEmpty);
    expect(sesion.carrito, isEmpty);
  });

  test('cantidad cero quita el producto del carrito', () {
    final sesion = EstadoSesion();
    sesion.agregarAlCarrito({
      'codigo': '00001',
      'nombre': 'Producto de prueba',
      'precioUsd': 2.5,
    });

    sesion.cambiarCantidad('00001', 3);
    expect(sesion.carrito.single['cantidad'], 3);

    sesion.cambiarCantidad('00001', 0);
    expect(sesion.carrito, isEmpty);
  });
}