import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class Api {
  /// Dirección de la API. En desarrollo se usa la de tu red local; en una
  /// versión de publicación hay que indicarla al compilar, con HTTPS:
  /// `flutter build appbundle --dart-define=API_BASE_URL=https://tu-api.com`
  static const String urlBase = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://192.168.0.252:8000',
  );
  static const FlutterSecureStorage almacenSeguro = FlutterSecureStorage();

  /// Devuelve un texto si esta versión no debe arrancar con esa dirección.
  ///
  /// En desarrollo (debug) todo vale. En una versión de publicación (release)
  /// la dirección debe ser HTTPS: así nunca se publica una app apuntando a la
  /// IP local de desarrollo ni mandando claves sin cifrar.
  static String? problemaDeConfiguracion({String? url, bool? esRelease}) {
    if (!(esRelease ?? kReleaseMode)) return null;

    final uri = Uri.tryParse((url ?? urlBase).trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return 'Esta versión se compiló sin una dirección segura (HTTPS) para '
          'el servidor. Compílala con --dart-define=API_BASE_URL=https://...';
    }
    return null;
  }

  static final Dio cliente =
      Dio(
          BaseOptions(
            baseUrl: urlBase,
            connectTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 8),
          ),
        )
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (opciones, manejador) async {
              final token = await almacenSeguro.read(key: 'token');
              if (token != null && token.isNotEmpty) {
                opciones.headers['Authorization'] = 'Bearer $token';
              }
              return manejador.next(opciones);
            },
          ),
        );
}
