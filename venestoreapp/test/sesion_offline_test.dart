import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:venestoreapp/servicios/almacen_local.dart';
import 'package:venestoreapp/servicios/api.dart';
import 'package:venestoreapp/servicios/sesion.dart';

ResponseBody json(int codigo, Object datos) => ResponseBody.fromString(
  jsonEncode(datos),
  codigo,
  headers: {Headers.contentTypeHeader: ['application/json']},
);

/// Simula que no hay señal: la petición falla sin respuesta del servidor.
ResponseBody sinRed(RequestOptions opciones) => throw DioException(
  requestOptions: opciones,
  type: DioExceptionType.connectionError,
);

class AdaptadorProgramable implements HttpClientAdapter {
  AdaptadorProgramable(this.responder);

  ResponseBody Function(RequestOptions) responder;
  final List<RequestOptions> solicitudes = [];

  List<RequestOptions> get cobros =>
      solicitudes.where((s) => s.path == '/cobrar').toList();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    solicitudes.add(options);
    return responder(options);
  }

  @override
  void close({bool force = false}) {}
}

const producto = {
  'codigo': '00001',
  'nombre': 'Harina',
  'costoUsd': 1.0,
  'precioUsd': 2.0,
  'precioBs': 100.0,
  'stock': 10,
  'vendidos': 0,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestFlutterSecureStoragePlatform almacenamiento;
  late HttpClientAdapter adaptadorAnterior;
  late AdaptadorProgramable adaptador;

  setUp(() {
    almacenamiento = TestFlutterSecureStoragePlatform({});
    FlutterSecureStoragePlatform.instance = almacenamiento;
    SharedPreferences.setMockInitialValues({});
    adaptadorAnterior = Api.cliente.httpClientAdapter;
    adaptador = AdaptadorProgramable((o) => o.path == '/productos'
        ? json(200, [producto])
        : sinRed(o));
    Api.cliente.httpClientAdapter = adaptador;
  });

  tearDown(() {
    Api.cliente.httpClientAdapter = adaptadorAnterior;
  });

  EstadoSesion sesionDeTienda() => EstadoSesion()
    ..token = 'token'
    ..rol = 'tienda'
    ..idTienda = 't1'
    ..nombreTienda = 'Bodega'
    ..tasaDia = 50.0;

  /// Sesión con productos cargados y una venta de 3 unidades hecha sin red.
  Future<EstadoSesion> sesionConVentaPendiente() async {
    final sesion = sesionDeTienda();
    await sesion.cargarProductos();
    sesion.agregarAlCarrito(Map<String, dynamic>.from(producto));
    sesion.cambiarCantidad('00001', 3);
    await sesion.cobrarVenta(monedaPago: 'Bs');
    return sesion;
  }

  test('sin conexión la venta se guarda en el teléfono y baja el stock local',
      () async {
    final sesion = sesionDeTienda();
    await sesion.cargarProductos();
    sesion.agregarAlCarrito(Map<String, dynamic>.from(producto));
    sesion.cambiarCantidad('00001', 3);

    final comprobante = await sesion.cobrarVenta(monedaPago: 'Bs');

    expect(comprobante['pendiente'], isTrue);
    expect(comprobante['totalUsd'], 6.0);
    expect(comprobante['totalBs'], 300.0);
    expect(comprobante['montoPagado'], 300.0);
    expect(sesion.carrito, isEmpty);
    expect(sesion.sinConexion, isTrue);
    expect(sesion.ventasPendientes, hasLength(1));
    expect(sesion.productos.first['stock'], 7);
    expect(sesion.productos.first['vendidos'], 3);
    expect(await AlmacenLocal.leerPendientes('t1'), hasLength(1));
  });

  test('un rechazo del servidor al cobrar no se guarda como pendiente', () async {
    adaptador.responder = (o) => o.path == '/productos'
        ? json(200, [producto])
        : json(400, {'detail': 'Stock insuficiente para Harina'});
    final sesion = sesionDeTienda();
    await sesion.cargarProductos();
    sesion.agregarAlCarrito(Map<String, dynamic>.from(producto));

    await expectLater(
      sesion.cobrarVenta(monedaPago: 'USD'),
      throwsA(isA<DioException>()),
    );

    expect(sesion.ventasPendientes, isEmpty);
    expect(sesion.carrito, hasLength(1)); // no se pierde lo que iba a cobrar
  });

  test('al volver la conexión se envían con idLocal, fecha y sincronizada',
      () async {
    final sesion = await sesionConVentaPendiente();
    final idLocal = sesion.ventasPendientes.first['idLocal'];
    final fechaLocal = sesion.ventasPendientes.first['fechaLocal'];

    adaptador.responder = (o) {
      if (o.path == '/cobrar') return json(200, {'idVenta': 'v1'});
      if (o.path == '/productos') {
        return json(200, [
          {...producto, 'stock': 7, 'vendidos': 3},
        ]);
      }
      return json(200, {});
    };

    final enviadas = await sesion.sincronizarPendientes();

    expect(enviadas, 1);
    expect(sesion.ventasPendientes, isEmpty);
    expect(sesion.sinConexion, isFalse);
    expect(await AlmacenLocal.leerPendientes('t1'), isEmpty);

    final cuerpo = adaptador.cobros.last.data as Map;
    expect(cuerpo['sincronizada'], isTrue);
    expect(cuerpo['idLocal'], idLocal);
    expect(cuerpo['fechaLocal'], fechaLocal);
    expect(cuerpo['monedaPago'], 'Bs');
    expect(cuerpo['items'], [
      {'codigo': '00001', 'cantidad': 3},
    ]);
    // con la venta ya en el servidor no se resta dos veces
    expect(sesion.productos.first['stock'], 7);
  });

  test('si sigue sin red al sincronizar, la venta se queda pendiente sin error',
      () async {
    final sesion = await sesionConVentaPendiente();

    final enviadas = await sesion.sincronizarPendientes();

    expect(enviadas, 0);
    expect(sesion.ventasPendientes, hasLength(1));
    expect(sesion.ventasPendientes.first['error'], isNull);
    expect(sesion.sinConexion, isTrue);
  });

  test('si el servidor rechaza la venta se marca con el error y no se pierde',
      () async {
    final sesion = await sesionConVentaPendiente();
    adaptador.responder = (o) => o.path == '/cobrar'
        ? json(404, {'detail': 'Producto no encontrado: 00001'})
        : json(200, [producto]);

    expect(await sesion.sincronizarPendientes(), 0);

    expect(sesion.ventasPendientes, hasLength(1));
    expect(
      sesion.ventasPendientes.first['error'],
      contains('Producto no encontrado'),
    );

    // Una venta con error no se reenvía sola...
    final antes = adaptador.cobros.length;
    await sesion.sincronizarPendientes();
    expect(adaptador.cobros.length, antes);

    // ...hasta que se pide reintentar.
    await sesion.reintentarVentaPendiente(
      sesion.ventasPendientes.first['idLocal'].toString(),
    );
    expect(adaptador.cobros.length, antes + 1);
  });

  test('descartar una venta pendiente la quita y devuelve el stock mostrado',
      () async {
    final sesion = await sesionConVentaPendiente();
    expect(sesion.productos.first['stock'], 7);

    await sesion.descartarVentaPendiente(
      sesion.ventasPendientes.first['idLocal'].toString(),
    );

    expect(sesion.ventasPendientes, isEmpty);
    expect(await AlmacenLocal.leerPendientes('t1'), isEmpty);
  });

  test('sesión de una tienda sin conexión pero con perfil guardado', () async {
    almacenamiento.data['token'] = 'token-guardado';
    await AlmacenLocal.guardarPerfil({
      'rol': 'tienda',
      'nombreTienda': 'Bodega',
      'idTienda': 't1',
      'tasaDia': 55.0,
    });
    await AlmacenLocal.guardarProductos('t1', [producto]);
    await AlmacenLocal.guardarPendientes('t1', [
      {
        'idLocal': 'abc',
        'fechaLocal': DateTime.now().toUtc().toIso8601String(),
        'monedaPago': 'USD',
        'items': [
          {'codigo': '00001', 'nombre': 'Harina', 'cantidad': 3},
        ],
      },
    ]);
    adaptador.responder = sinRed;
    final sesion = EstadoSesion();

    final restaurada = await sesion.restaurarSesion();

    expect(restaurada, isTrue);
    expect(sesion.idTienda, 't1');
    expect(sesion.tasaDia, 55.0);
    expect(sesion.sinConexion, isTrue);
    expect(sesion.ventasPendientes, hasLength(1));

    await sesion.cargarProductos(); // usa la copia y resta lo pendiente
    expect(sesion.productos.first['stock'], 7);
  });

  test('sin conexión y sin perfil guardado, restaurar sesión falla', () async {
    almacenamiento.data['token'] = 'token-guardado';
    adaptador.responder = sinRed;

    await expectLater(
      EstadoSesion().restaurarSesion(),
      throwsA(isA<DioException>()),
    );
  });

  test('cerrar sesión conserva en el teléfono las ventas pendientes', () async {
    final sesion = await sesionConVentaPendiente();

    await sesion.cerrarSesion();

    expect(sesion.ventasPendientes, isEmpty); // memoria limpia
    expect(await AlmacenLocal.leerPendientes('t1'), hasLength(1)); // guardadas
  });

  test('eliminar la cuenta borra lo guardado en el teléfono', () async {
    final sesion = await sesionConVentaPendiente();
    adaptador.responder = (o) => json(200, {'mensaje': 'Cuenta eliminada'});

    await sesion.eliminarCuenta('MiClave123');

    expect(await AlmacenLocal.leerPendientes('t1'), isEmpty);
    expect(await AlmacenLocal.leerProductos('t1'), isNull);
  });

  test('el idLocal tiene 32 caracteres hexadecimales y no se repite', () {
    final sesion = EstadoSesion();
    final ids = {for (var i = 0; i < 50; i++) sesion.nuevoIdLocal()};

    expect(ids, hasLength(50));
    for (final id in ids) {
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(id), isTrue);
    }
  });

  test('buscarProducto encuentra por código y por nombre con la lista tipada',
      () async {
    final sesion = sesionDeTienda();
    await sesion.cargarProductos();

    expect(sesion.buscarProducto('00001')?['codigo'], '00001');
    expect(sesion.buscarProducto('  00001 ')?['codigo'], '00001');
    expect(sesion.buscarProducto('harina')?['codigo'], '00001');
    expect(sesion.buscarProducto('no existe'), isNull);
    expect(sesion.buscarProducto('   '), isNull);
  });
}
