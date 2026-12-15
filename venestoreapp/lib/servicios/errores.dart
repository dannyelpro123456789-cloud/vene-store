import 'package:dio/dio.dart';

/// Convierte un error de red o de la API en un texto legible para el usuario.
///
/// La API responde `detail` como texto en la mayoría de errores, pero como
/// lista cuando falla una validación (código 422); en ese caso se toma el
/// primer mensaje.
String mensajeDeError(Object error, String porDefecto) {
  if (error is DioException) {
    final respuesta = error.response;

    if (respuesta == null) {
      return 'No se pudo conectar al servidor';
    }

    final datos = respuesta.data;

    if (datos is Map) {
      final detalle = datos['detail'];

      if (detalle is String && detalle.isNotEmpty) {
        return detalle;
      }

      if (detalle is List && detalle.isNotEmpty) {
        final primero = detalle.first;

        if (primero is Map && primero['msg'] != null) {
          return primero['msg'].toString().replaceFirst('Value error, ', '');
        }
      }
    }
  }

  return porDefecto;
}
