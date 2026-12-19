import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Datos guardados en el teléfono para poder trabajar sin conexión:
/// copia de los productos, el perfil de la última sesión y las ventas que
/// todavía no se enviaron al servidor.
///
/// Todo falla en silencio: si no se puede leer o escribir, la app sigue
/// funcionando como antes (solo sin el modo sin conexión).
class AlmacenLocal {
  static String _clave(String tipo, String idTienda) => 'vs_${tipo}_$idTienda';
  static const String _clavePerfil = 'vs_perfil';

  static Future<void> _escribir(String clave, Object valor) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(clave, jsonEncode(valor));
    } catch (_) {}
  }

  static Future<dynamic> _leer(String clave) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final texto = prefs.getString(clave);
      if (texto == null) return null;
      return jsonDecode(texto);
    } catch (_) {
      return null;
    }
  }

  static Future<void> guardarProductos(
    String idTienda,
    List<dynamic> productos,
  ) => _escribir(_clave('productos', idTienda), productos);

  static Future<List<dynamic>?> leerProductos(String idTienda) async {
    final valor = await _leer(_clave('productos', idTienda));
    return valor is List ? valor : null;
  }

  static Future<void> guardarPerfil(Map<String, dynamic> perfil) =>
      _escribir(_clavePerfil, perfil);

  static Future<Map<String, dynamic>?> leerPerfil() async {
    final valor = await _leer(_clavePerfil);
    return valor is Map ? Map<String, dynamic>.from(valor) : null;
  }

  static Future<void> guardarPendientes(
    String idTienda,
    List<Map<String, dynamic>> ventas,
  ) => _escribir(_clave('pendientes', idTienda), ventas);

  static Future<List<Map<String, dynamic>>> leerPendientes(
    String idTienda,
  ) async {
    final valor = await _leer(_clave('pendientes', idTienda));
    if (valor is! List) return [];
    return valor
        .whereType<Map>()
        .map((venta) => Map<String, dynamic>.from(venta))
        .toList();
  }

  /// Borra todo lo guardado de una tienda (al eliminar su cuenta).
  static Future<void> borrarTienda(String idTienda) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_clave('productos', idTienda));
      await prefs.remove(_clave('pendientes', idTienda));
      await prefs.remove(_clavePerfil);
    } catch (_) {}
  }
}
