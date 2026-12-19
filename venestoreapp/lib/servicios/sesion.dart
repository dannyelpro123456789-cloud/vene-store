import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

import 'api.dart';

class EstadoSesion extends ChangeNotifier {
  String token = '';
  String rol = '';
  String nombreTienda = '';
  String idTienda = '';
  double tasaDia = 40.0;

  List<dynamic> productos = [];
  List<dynamic> ventasHoy = [];
  final List<Map<String, dynamic>> carrito = [];
  Map<String, dynamic> cuaderno = {};
  Map<String, dynamic> resumenCierre = {};
  List<dynamic> historialCierres = [];
  List<dynamic> tiendasMaster = [];

  Future<bool> restaurarSesion() async {
    String? tokenGuardado;
    try {
      tokenGuardado = await Api.almacenSeguro.read(key: 'token');
    } on MissingPluginException {
      return false;
    }
    if (tokenGuardado == null || tokenGuardado.isEmpty) return false;

    token = tokenGuardado;
    try {
      final respuesta = await Api.cliente.get('/sesion');
      _aplicarDatosSesion(Map<String, dynamic>.from(respuesta.data as Map));
      notifyListeners();
      return true;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401 ||
          error.response?.statusCode == 403 ||
          error.response?.statusCode == 404) {
        await cerrarSesion();
        return false;
      }
      rethrow;
    }
  }

  Future<void> cerrarSesion() async {
    token = '';
    rol = '';
    nombreTienda = '';
    idTienda = '';
    tasaDia = 40.0;
    productos = [];
    ventasHoy = [];
    carrito.clear();
    cuaderno = {};
    resumenCierre = {};
    historialCierres = [];
    tiendasMaster = [];

    try {
      await Api.almacenSeguro.delete(key: 'token');
    } catch (_) {}

    notifyListeners();
  }

  /// Borra la cuenta y todos sus datos en el servidor (no se puede deshacer)
  /// y cierra la sesión. Si la clave es incorrecta lanza el error de la API.
  Future<void> eliminarCuenta(String clave) async {
    await Api.cliente.post(
      '/cuenta/eliminar',
      data: {'clave': clave.trim()},
    );

    await cerrarSesion();
  }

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
    _aplicarDatosSesion(datos);
    await Api.almacenSeguro.write(key: 'token', value: token);
    notifyListeners();
  }

  void _aplicarDatosSesion(Map<String, dynamic> datos) {
    token = (datos['token'] as String?) ?? token;
    rol = datos['rol'] ?? '';
    nombreTienda = datos['nombreTienda'] ?? 'Panel Master';
    idTienda = datos['idTienda'] ?? '';
    tasaDia = ((datos['tasaDia'] ?? 40.0) as num).toDouble();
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

  Future<void> editarProducto({
    required String codigo,
    required String nombre,
    required double costoUsd,
    required double precioUsd,
  }) async {
    await Api.cliente.patch(
      '/productos/${Uri.encodeComponent(codigo)}',
      data: {
        'nombre': nombre.trim(),
        'costoUsd': costoUsd,
        'precioUsd': precioUsd,
      },
    );

    await cargarProductos();
  }

  Future<void> eliminarProducto(String codigo) async {
    await Api.cliente.delete('/productos/${Uri.encodeComponent(codigo)}');
    await cargarProductos();
  }

  Future<void> cargarVentasHoy() async {
    final respuesta = await Api.cliente.get('/ventas/hoy');
    ventasHoy = List<dynamic>.from(respuesta.data as List);
    notifyListeners();
  }

  /// Anula una venta de hoy: la API devuelve el stock y recalcula el cierre.
  Future<void> anularVenta(String idVenta) async {
    await Api.cliente.delete('/ventas/${Uri.encodeComponent(idVenta)}');

    // La anulación ya se hizo; si una recarga falla no debe parecer un error.
    try {
      await cargarVentasHoy();
    } catch (_) {}
    await refrescarTrasVenta();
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

  void cambiarCantidad(String codigo, int cantidad) {
    final indice = carrito.indexWhere((item) => item['codigo'] == codigo);
    if (indice < 0) return;

    if (cantidad <= 0) {
      carrito.removeAt(indice);
    } else {
      carrito[indice]['cantidad'] = cantidad;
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

  Future<Map<String, dynamic>> cobrarVenta({required String monedaPago}) async {
    final items = carrito
        .map(
          (item) => {
            'codigo': item['codigo'],
            'cantidad': item['cantidad'],
          },
        )
        .toList();

    final respuesta = await Api.cliente.post(
      '/cobrar',
      data: {
        'items': items,
        'monedaPago': monedaPago,
      },
    );

    final comprobante = Map<String, dynamic>.from(respuesta.data as Map);
    carrito.clear();
    notifyListeners();

    await refrescarTrasVenta();
    return comprobante;
  }

  /// La venta ya quedó guardada; una recarga fallida no debe parecer otro cobro.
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