import 'dart:convert';

import 'package:dio/dio.dart';

/// Lo que se pudo sacar de un código escaneado.
class DatosCodigo {
  const DatosCodigo({
    required this.codigo,
    this.nombre,
    this.costoUsd,
    this.precioUsd,
  });

  final String codigo;
  final String? nombre;
  final double? costoUsd;
  final double? precioUsd;

  bool get traeDatos => nombre != null || costoUsd != null || precioUsd != null;
}

String? _texto(Map<String, dynamic> mapa, List<String> claves) {
  for (final clave in claves) {
    final valor = mapa[clave];
    if (valor != null && valor.toString().trim().isNotEmpty) {
      return valor.toString().trim();
    }
  }
  return null;
}

double? _numero(Map<String, dynamic> mapa, List<String> claves) {
  final valor = _texto(mapa, claves);
  if (valor == null) return null;
  final numero = double.tryParse(valor.replaceAll(',', '.'));
  return (numero != null && numero >= 0) ? numero : null;
}

/// Interpreta el texto leído por la cámara.
///
/// - Un código simple (`00001`, un código de barras de envase) es solo el código.
/// - Un QR con JSON, por ejemplo
///   `{"codigo":"00001","nombre":"Harina","costoUsd":1.5}`, trae además el
///   nombre y, si el proveedor lo incluye, el costo y el precio.
DatosCodigo interpretarCodigo(String leido) {
  final limpio = leido.trim();

  if (limpio.startsWith('{')) {
    try {
      final decodificado = jsonDecode(limpio);
      if (decodificado is Map) {
        final mapa = Map<String, dynamic>.from(decodificado);
        final codigo = _texto(mapa, ['codigo', 'código', 'code', 'sku', 'id']);
        if (codigo != null) {
          return DatosCodigo(
            codigo: codigo,
            nombre: _texto(mapa, ['nombre', 'name', 'producto', 'product']),
            costoUsd: _numero(mapa, ['costoUsd', 'costo', 'cost']),
            precioUsd: _numero(mapa, ['precioUsd', 'precio', 'price']),
          );
        }
      }
    } catch (_) {
      // No era JSON: se usa el texto tal cual.
    }
  }

  return DatosCodigo(codigo: limpio);
}

final _soloDigitos = RegExp(r'^[0-9]{8,14}$');

/// Pide a Open Food Facts (base pública de productos) el nombre de un
/// código de barras. Solo se envía el número del código. Si no hay internet
/// o el producto no está, devuelve null sin molestar al usuario.
Future<String?> buscarNombreEnCatalogo(String codigo, {Dio? cliente}) async {
  if (!_soloDigitos.hasMatch(codigo)) return null;

  final dio =
      cliente ??
      Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 4),
          receiveTimeout: const Duration(seconds: 4),
          headers: {'User-Agent': 'VeneStore/1.0 (app de bodegas)'},
        ),
      );

  try {
    final respuesta = await dio.get(
      'https://world.openfoodfacts.org/api/v2/product/$codigo',
      queryParameters: {'fields': 'product_name,brands'},
    );
    final datos = respuesta.data;
    if (datos is! Map || datos['status'] != 1) return null;

    final producto = datos['product'];
    if (producto is! Map) return null;

    final nombre = (producto['product_name'] ?? '').toString().trim();
    if (nombre.isEmpty) return null;

    final marca = (producto['brands'] ?? '')
        .toString()
        .split(',')
        .first
        .trim();
    if (marca.isNotEmpty && !nombre.toLowerCase().contains(marca.toLowerCase())) {
      return '$nombre $marca';
    }
    return nombre;
  } catch (_) {
    return null;
  }
}
