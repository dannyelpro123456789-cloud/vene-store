import 'package:flutter/material.dart';

import 'api.dart';

class EstadoSesion extends ChangeNotifier {
  String token = '';
  String rol = '';
  String nombreTienda = '';
  String idTienda = '';
  double tasaDia = 40.0;

  List<dynamic> productos = [];
  final List<Map<String, dynamic>> carrito = [];
  Map<String, dynamic> cuaderno = {};
  Map<String, dynamic> resumenCierre = {};
  List<dynamic> historialCierres = [];
  List<dynamic> tiendasMaster = [];

  Future<void> iniciarSesion(String correo, String clave) async {
    final respuesta = await Api.cliente.post(
      '/login',
      data: {
        'correo': correo.trim(),
        'clave': clave.trim(),
      },
    );

    final datos = Map<String, dynamic>.from(respuesta.data as Map);
    await guardarSesion(datos);
  }

  /// El master abre la tienda demo: la API le entrega una sesión de la demo,
  /// así la app no necesita conocer ninguna contraseña.
  Future<void> abrirModoDemo() async {
    final respuesta = await Api.cliente.post('/master/demo');
    final datos = Map<String, dynamic>.from(respuesta.data as Map);
    await guardarSesion(datos);
  }

  Future<void> guardarSesion(Map<String, dynamic> datos) async {
    token = datos['token'] ?? '';
    rol = datos['rol'] ?? '';
    nombreTienda = datos['nombreTienda'] ?? 'Panel Master';
    idTienda = datos['idTienda'] ?? '';
    tasaDia = ((datos['tasaDia'] ?? 40.0) as num).toDouble();

    await Api.almacenSeguro.write(key: 'token', value: token);
    notifyListeners();
  }

  /// Cierra la sesión de verdad: borra el token guardado en el teléfono y
  /// vacía todos los datos en memoria, para que la siguiente bodega que entre
  /// en este mismo teléfono no vea nada de la anterior.
  Future<void> cerrarSesion() async {
    token = '';
    rol = '';
    nombreTienda = '';
    idTienda = '';
    tasaDia = 40.0;

    productos = [];
    carrito.clear();
    cuaderno = {};
    resumenCierre = {};
    historialCierres = [];
    tiendasMaster = [];

    try {
      await Api.almacenSeguro.delete(key: 'token');
    } catch (_) {
      // Aunque falle el borrado, los datos en memoria ya están vacíos.
    }

    notifyListeners();
  }

  Future<void> registrarTienda({
    required String nombreComercio,
    required String encargado,
    required String telefono,
    required String correo,
    required String clave,
  }) async {
    await Api.cliente.post(
      '/registro',
      data: {
        'nombreTienda': nombreComercio.trim(),
        'encargado': encargado.trim(),
        'telefono': telefono.trim(),
        'correo': correo.trim(),
        'clave': clave.trim(),
      },
    );
  }

  Future<void> cambiarTasa(double nuevaTasa) async {
    await Api.cliente.patch(
      '/tasa',
      data: {'tasaDia': nuevaTasa},
    );

    tasaDia = nuevaTasa;
    await cargarProductos();
    notifyListeners();
  }

  Future<void> cargarProductos() async {
    final respuesta = await Api.cliente.get('/productos');
    productos = List<dynamic>.from(respuesta.data as List);
    notifyListeners();
  }

  Future<void> crearProducto({
    required String nombre,
    required String codigo,
    required double costoUsd,
    required double precioUsd,
    required int stock,
  }) async {
    await Api.cliente.post(
      '/productos',
      data: {
        'nombre': nombre.trim(),
        'codigo': codigo.trim(),
        'costoUsd': costoUsd,
        'precioUsd': precioUsd,
        'stock': stock,
      },
    );

    await cargarProductos();
  }

  Future<void> sumarStock({
    required String codigo,
    required int cantidad,
    double? costoUsd,
  }) async {
    final cuerpo = <String, dynamic>{
      'codigo': codigo.trim(),
      'cantidad': cantidad,
    };

    if (costoUsd != null && costoUsd > 0) {
      cuerpo['costoUsd'] = costoUsd;
    }

    await Api.cliente.patch('/mercancia', data: cuerpo);
    await cargarProductos();
  }

  void agregarAlCarrito(Map<String, dynamic> producto) {
    final indice = carrito.indexWhere(
      (item) => item['codigo'] == producto['codigo'],
    );

    if (indice >= 0) {
      carrito[indice]['cantidad'] =
          (carrito[indice]['cantidad'] as int) + 1;
    } else {
      carrito.add({
        'codigo': producto['codigo'],
        'nombre': producto['nombre'],
        'precioUsd': (producto['precioUsd'] as num).toDouble(),
        'cantidad': 1,
      });
    }

    notifyListeners();
  }

  void limpiarCarrito() {
    carrito.clear();
    notifyListeners();
  }

  double get totalUsd => carrito.fold(
        0.0,
        (suma, item) =>
            suma + ((item['precioUsd'] as double) * (item['cantidad'] as int)),
      );

  double get totalBs => totalUsd * tasaDia;

  Future<void> cobrarVenta({required String monedaPago}) async {
    final items = carrito
        .map(
          (item) => {
            'codigo': item['codigo'],
            'cantidad': item['cantidad'],
          },
        )
        .toList();

    // Si este POST falla, la venta NO se registró y el carrito se conserva.
    await Api.cliente.post(
      '/cobrar',
      data: {
        'items': items,
        'monedaPago': monedaPago,
      },
    );

    // Desde aquí la venta ya está registrada: se vacía el carrito primero,
    // para que un fallo al recargar no deje al cajero cobrando dos veces.
    carrito.clear();
    notifyListeners();

    await refrescarTrasVenta();
  }

  /// Recarga productos y cuaderno. Nunca lanza error: la venta ya se guardó,
  /// y si la red falla aquí los datos se actualizan en la próxima carga.
  Future<void> refrescarTrasVenta() async {
    try {
      await cargarProductos();
    } catch (_) {}

    try {
      await cargarCuaderno();
    } catch (_) {}
  }

  Future<void> cargarCuaderno() async {
    final respuesta = await Api.cliente.get('/cuaderno');
    cuaderno = Map<String, dynamic>.from(respuesta.data as Map);
    notifyListeners();
  }

  Future<void> cargarResumenCierre() async {
    final respuesta = await Api.cliente.get('/cierre/resumen');
    resumenCierre = Map<String, dynamic>.from(respuesta.data as Map);
    notifyListeners();
  }

  Future<void> guardarCierreDia() async {
    final respuesta = await Api.cliente.post('/cierre/guardar');
    final datos = Map<String, dynamic>.from(respuesta.data as Map);
    final cierreGuardado = datos['cierre'];

    if (cierreGuardado is Map) {
      resumenCierre = Map<String, dynamic>.from(cierreGuardado);
    }

    notifyListeners();
  }

  Future<void> cargarHistorialCierres({int limite = 30}) async {
    final respuesta = await Api.cliente.get(
      '/cierre/historial',
      queryParameters: {'limite': limite},
    );

    historialCierres = List<dynamic>.from(respuesta.data as List);
    notifyListeners();
  }

  Future<void> cargarTiendasMaster() async {
    final respuesta = await Api.cliente.get('/tiendas');
    tiendasMaster = List<dynamic>.from(respuesta.data as List);
    notifyListeners();
  }

  Future<void> cambiarEstadoTienda(
    String id,
    String estadoNuevo,
  ) async {
    await Api.cliente.patch(
      '/tienda/$id/estado',
      data: {'estado': estadoNuevo},
    );

    await cargarTiendasMaster();
  }
}