import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

import 'almacen_local.dart';
import 'api.dart';
import 'errores.dart';

class EstadoSesion extends ChangeNotifier {
  String token = '';
  // Token del master mientras está dentro de Bodega Demo (para poder volver).
  String tokenMasterRespaldo = '';
  String rol = '';
  String nombreTienda = '';
  String idTienda = '';
  double tasaDia = 40.0;

  List<dynamic> productos = [];
  // Última lista de productos del servidor (o de la copia del teléfono), sin
  // restar las ventas pendientes; `productos` es esta lista ya con ellas.
  List<dynamic> _productosBase = [];
  List<dynamic> ventasHoy = [];
  final List<Map<String, dynamic>> carrito = [];
  Map<String, dynamic> cuaderno = {};
  Map<String, dynamic> resumenCierre = {};
  List<dynamic> historialCierres = [];
  List<dynamic> tiendasMaster = [];

  /// Ventas hechas sin conexión que todavía no llegaron al servidor.
  List<Map<String, dynamic>> ventasPendientes = [];
  bool sinConexion = false;
  bool get enModoDemo => tokenMasterRespaldo.isNotEmpty;
  bool sincronizando = false;
  Timer? _temporizador;
  final Random _azar = Random.secure();

  /// Un fallo de red (sin respuesta del servidor): no hay señal, se cortó la
  /// conexión o se agotó el tiempo. Un error con respuesta (400, 403...) no lo es.
  static bool esFalloDeRed(Object error) =>
      error is DioException && error.response == null;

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
      final datos = Map<String, dynamic>.from(respuesta.data as Map);
      _aplicarDatosSesion(datos);
      await AlmacenLocal.guardarPerfil(_perfilActual());
      await _cargarDatosLocales();
      sinConexion = false;
      notifyListeners();
      return true;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401 ||
          error.response?.statusCode == 403 ||
          error.response?.statusCode == 404) {
        await cerrarSesion();
        return false;
      }

      // Sin señal al abrir la app: se entra con el último perfil guardado
      // para poder seguir vendiendo. El servidor confirmará la sesión después.
      if (esFalloDeRed(error)) {
        final perfil = await AlmacenLocal.leerPerfil();
        if (perfil != null && (perfil['idTienda'] ?? '').toString().isNotEmpty) {
          _aplicarDatosSesion(perfil);
          await _cargarDatosLocales();
          sinConexion = true;
          notifyListeners();
          return true;
        }
      }
      rethrow;
    }
  }

  Map<String, dynamic> _perfilActual() => {
    'rol': rol,
    'nombreTienda': nombreTienda,
    'idTienda': idTienda,
    'tasaDia': tasaDia,
  };

  Future<void> _cargarDatosLocales() async {
    if (idTienda.isEmpty) return;
    ventasPendientes = await AlmacenLocal.leerPendientes(idTienda);
  }

  Future<void> cerrarSesion() async {
    detenerSincronizacionAutomatica();
    // Las ventas pendientes quedan guardadas en el teléfono y se enviarán
    // cuando esa tienda vuelva a iniciar sesión.
    ventasPendientes = [];
    sinConexion = false;
    token = '';
    tokenMasterRespaldo = '';
    rol = '';
    nombreTienda = '';
    idTienda = '';
    tasaDia = 40.0;
    productos = [];
    _productosBase = [];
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
    final tienda = idTienda;
    await Api.cliente.post(
      '/cuenta/eliminar',
      data: {'clave': clave.trim()},
    );

    await AlmacenLocal.borrarTienda(tienda);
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
    tokenMasterRespaldo = '';
    await guardarSesion(datos);
  }

  /// El master abre la tienda demo: la API le entrega una sesión de la demo,
  /// y se guarda el token master para poder volver sin iniciar sesión otra vez.
  Future<void> abrirModoDemo() async {
    final respuesta = await Api.cliente.post('/master/demo');
    final datos = Map<String, dynamic>.from(respuesta.data as Map);
    tokenMasterRespaldo = token;
    await guardarSesion(datos);
  }

  /// Restaura la sesión del panel Master cuando se sale de Bodega Demo.
  Future<void> volverAMaster() async {
    if (tokenMasterRespaldo.isEmpty) return;

    final tokenMaster = tokenMasterRespaldo;
    tokenMasterRespaldo = '';
    detenerSincronizacionAutomatica();
    token = tokenMaster;
    carrito.clear();
    productos = [];
    _productosBase = [];
    cuaderno = {};
    resumenCierre = {};
    historialCierres = [];
    ventasHoy = [];
    ventasPendientes = [];
    sinConexion = false;

    await Api.almacenSeguro.write(key: 'token', value: token);

    final respuesta = await Api.cliente.get('/sesion');
    _aplicarDatosSesion(Map<String, dynamic>.from(respuesta.data as Map));
    await AlmacenLocal.guardarPerfil(_perfilActual());
    notifyListeners();
  }

  Future<void> guardarSesion(Map<String, dynamic> datos) async {
    _aplicarDatosSesion(datos);
    await Api.almacenSeguro.write(key: 'token', value: token);
    await AlmacenLocal.guardarPerfil(_perfilActual());
    await _cargarDatosLocales();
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
    try {
      final respuesta = await Api.cliente.get('/productos');
      final lista = List<dynamic>.from(respuesta.data as List);
      sinConexion = false;
      await AlmacenLocal.guardarProductos(idTienda, lista);
      _productosBase = lista;
      productos = _restarPendientes(lista);
    } on DioException catch (error) {
      if (!esFalloDeRed(error)) rethrow;

      // Sin conexión: se usa la última copia guardada en el teléfono.
      final copia = await AlmacenLocal.leerProductos(idTienda);
      if (copia == null) rethrow;
      sinConexion = true;
      _productosBase = copia;
      productos = _restarPendientes(copia);
    }
    notifyListeners();
  }

  /// Aplica a la lista del servidor las ventas que aún no se enviaron, para
  /// que el stock mostrado sea el real del teléfono.
  List<dynamic> _restarPendientes(List<dynamic> lista) {
    final copia = lista
        .map((p) => Map<String, dynamic>.from(p as Map))
        .toList();

    for (final venta in ventasPendientes) {
      for (final item in (venta['items'] as List)) {
        for (final producto in copia) {
          if (producto['codigo'] == item['codigo']) {
            final cantidad = (item['cantidad'] as num).toInt();
            producto['stock'] = ((producto['stock'] ?? 0) as num).toInt() - cantidad;
            producto['vendidos'] =
                ((producto['vendidos'] ?? 0) as num).toInt() + cantidad;
          }
        }
      }
    }
    return copia;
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
    String? nombre,
    double? costoUsd,
    double? precioUsd,
  }) async {
    final cambios = <String, dynamic>{};
    if (nombre != null && nombre.trim().isNotEmpty) {
      cambios['nombre'] = nombre.trim();
    }
    if (costoUsd != null) cambios['costoUsd'] = costoUsd;
    if (precioUsd != null) cambios['precioUsd'] = precioUsd;

    await Api.cliente.patch(
      '/productos/${Uri.encodeComponent(codigo.trim())}',
      data: cambios,
    );
    await cargarProductos();
    await cargarCuaderno();
  }

  Future<void> eliminarProducto(String codigo) async {
    await Api.cliente.delete(
      '/productos/${Uri.encodeComponent(codigo.trim())}',
    );
    await cargarProductos();
    await cargarCuaderno();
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

  /// Agrega un producto al carrito respetando el stock disponible.
  /// Devuelve false si no hay suficiente stock para agregar una unidad más.
  bool agregarAlCarrito(Map<String, dynamic> producto) {
    final stockMax = ((producto['stock'] ?? 0) as num).toInt();
    final indice = carrito.indexWhere(
      (item) => item['codigo'] == producto['codigo'],
    );

    if (indice >= 0) {
      final actual = carrito[indice]['cantidad'] as int;
      if (stockMax > 0 && actual >= stockMax) {
        return false;
      }
      carrito[indice]['cantidad'] = actual + 1;
      carrito[indice]['stockMax'] = stockMax;
    } else {
      if (stockMax <= 0) {
        return false;
      }
      carrito.add({
        'codigo': producto['codigo'],
        'nombre': producto['nombre'],
        'precioUsd': (producto['precioUsd'] as num).toDouble(),
        'cantidad': 1,
        'stockMax': stockMax,
      });
    }

    notifyListeners();
    return true;
  }

  /// Cambia la cantidad de un producto en el carrito respetando stockMax.
  /// Devuelve false si se intentó superar el stock disponible.
  bool cambiarCantidad(String codigo, int cantidad) {
    final indice = carrito.indexWhere((item) => item['codigo'] == codigo);
    if (indice < 0) return false;

    if (cantidad <= 0) {
      carrito.removeAt(indice);
      notifyListeners();
      return true;
    }

    final stockMax = ((carrito[indice]['stockMax'] ?? 999999) as num).toInt();
    if (cantidad > stockMax) {
      return false;
    }

    carrito[indice]['cantidad'] = cantidad;
    notifyListeners();
    return true;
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

    // Identifica este cobro: si la respuesta se pierde y se reenvía, el
    // servidor reconoce que es el mismo y no lo registra dos veces.
    final idLocal = nuevoIdLocal();
    final instante = DateTime.now().toUtc();

    try {
      final respuesta = await Api.cliente.post(
        '/cobrar',
        data: {
          'items': items,
          'monedaPago': monedaPago,
          'idLocal': idLocal,
        },
      );

      final comprobante = Map<String, dynamic>.from(respuesta.data as Map);
      carrito.clear();
      sinConexion = false;
      notifyListeners();

      await refrescarTrasVenta();
      if (ventasPendientes.isNotEmpty) {
        unawaited(sincronizarPendientes());
      }
      return comprobante;
    } on DioException catch (error) {
      // Con respuesta del servidor (stock insuficiente, etc.) es un error real.
      // Sin respuesta, la venta se guarda en el teléfono y se envía después.
      if (!esFalloDeRed(error) || rol == 'master') rethrow;
      return _guardarVentaPendiente(idLocal, instante, monedaPago);
    }
  }

  String nuevoIdLocal() {
    final bytes = List<int>.generate(16, (_) => _azar.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  double _redondear(double valor) => (valor * 100).roundToDouble() / 100;

  Future<Map<String, dynamic>> _guardarVentaPendiente(
    String idLocal,
    DateTime instante,
    String monedaPago,
  ) async {
    final articulos = <Map<String, dynamic>>[];
    var totalUsd = 0.0;

    for (final item in carrito) {
      final cantidad = item['cantidad'] as int;
      final precioUsd = item['precioUsd'] as double;
      final subtotal = _redondear(precioUsd * cantidad);
      totalUsd += precioUsd * cantidad;
      articulos.add({
        'codigo': item['codigo'],
        'nombre': item['nombre'],
        'cantidad': cantidad,
        'precioUsd': precioUsd,
        'subtotalUsd': subtotal,
      });
    }

    totalUsd = _redondear(totalUsd);
    final totalBs = _redondear(totalUsd * tasaDia);
    final montoPagado = monedaPago == 'Bs' ? totalBs : totalUsd;

    final venta = <String, dynamic>{
      'idLocal': idLocal,
      'fechaLocal': instante.toIso8601String(),
      'monedaPago': monedaPago,
      'items': articulos,
      'totalUsd': totalUsd,
      'totalBs': totalBs,
      'montoPagado': montoPagado,
    };

    ventasPendientes.add(venta);
    await AlmacenLocal.guardarPendientes(idTienda, ventasPendientes);

    carrito.clear();
    productos = _restarPendientes(_productosBase);
    sinConexion = true;
    notifyListeners();

    return {
      'pendiente': true,
      'idLocal': idLocal,
      'mensaje': 'Venta guardada sin conexión',
      'totalUsd': totalUsd,
      'totalBs': totalBs,
      'monedaPago': monedaPago,
      'montoPagado': montoPagado,
      'items': articulos,
    };
  }

  /// Envía al servidor las ventas guardadas sin conexión, en orden.
  /// Devuelve cuántas se enviaron. Seguro de llamar varias veces seguidas.
  Future<int> sincronizarPendientes() async {
    if (sincronizando || token.isEmpty || ventasPendientes.isEmpty) return 0;

    sincronizando = true;
    notifyListeners();
    var enviadas = 0;

    try {
      for (final venta in List<Map<String, dynamic>>.from(ventasPendientes)) {
        // Una venta que el servidor rechazó espera a que la revises.
        if (venta['error'] != null) continue;

        try {
          await Api.cliente.post(
            '/cobrar',
            data: {
              'items': [
                for (final item in (venta['items'] as List))
                  {'codigo': item['codigo'], 'cantidad': item['cantidad']},
              ],
              'monedaPago': venta['monedaPago'],
              'idLocal': venta['idLocal'],
              'sincronizada': true,
              'fechaLocal': venta['fechaLocal'],
            },
          );
          ventasPendientes.removeWhere((v) => v['idLocal'] == venta['idLocal']);
          await AlmacenLocal.guardarPendientes(idTienda, ventasPendientes);
          enviadas++;
        } on DioException catch (error) {
          if (esFalloDeRed(error)) {
            sinConexion = true;
            break;
          }

          final codigo = error.response?.statusCode ?? 0;
          // Sesión vencida o servidor caído: no es culpa de la venta, se
          // reintenta más tarde y no se marca.
          if (codigo == 401 || codigo == 403 || codigo >= 500) break;

          venta['error'] = mensajeDeError(error, 'El servidor rechazó la venta');
          await AlmacenLocal.guardarPendientes(idTienda, ventasPendientes);
        }
      }
    } finally {
      sincronizando = false;
    }

    if (enviadas > 0) {
      sinConexion = false;
      await refrescarTrasVenta();
    }
    notifyListeners();
    return enviadas;
  }

  /// Quita el aviso de error de una venta para volver a intentar enviarla.
  Future<void> reintentarVentaPendiente(String idLocal) async {
    for (final venta in ventasPendientes) {
      if (venta['idLocal'] == idLocal) venta.remove('error');
    }
    await AlmacenLocal.guardarPendientes(idTienda, ventasPendientes);
    notifyListeners();
    await sincronizarPendientes();
  }

  /// Descarta una venta pendiente (por ejemplo, una que el servidor rechazó).
  Future<void> descartarVentaPendiente(String idLocal) async {
    ventasPendientes.removeWhere((v) => v['idLocal'] == idLocal);
    await AlmacenLocal.guardarPendientes(idTienda, ventasPendientes);
    productos = _restarPendientes(_productosBase);
    notifyListeners();
    try {
      await cargarProductos();
    } catch (_) {}
  }

  /// Carga inicial de la tienda: tolera que no haya conexión.
  Future<void> cargarInicio() async {
    try {
      await cargarProductos();
    } catch (_) {}
    try {
      await cargarCuaderno();
    } catch (_) {}
    await sincronizarPendientes();
  }

  void iniciarSincronizacionAutomatica() {
    _temporizador?.cancel();
    _temporizador = Timer.periodic(const Duration(seconds: 30), (_) async {
      if (token.isEmpty) return;
      try {
        if (ventasPendientes.isNotEmpty) {
          await sincronizarPendientes();
        } else if (sinConexion) {
          await cargarProductos(); // si responde, vuelve la conexión
        }
      } catch (_) {}
    });
  }

  void detenerSincronizacionAutomatica() {
    _temporizador?.cancel();
    _temporizador = null;
  }

  @override
  void dispose() {
    detenerSincronizacionAutomatica();
    super.dispose();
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
    tasaDia = ((cuaderno['tasaDia'] ?? tasaDia) as num).toDouble();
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