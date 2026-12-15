import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class Api {
  static const String urlBase = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://192.168.0.252:8000',
  );
  static const FlutterSecureStorage almacenSeguro = FlutterSecureStorage();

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
