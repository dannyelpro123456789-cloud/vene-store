import 'package:audioplayers/audioplayers.dart';

/// Sonidos cortos de la app. Si el teléfono no puede reproducirlos, no pasa
/// nada: el sonido es solo una ayuda.
class Sonido {
  static AudioPlayer? _jugador;

  /// El "pip" al leer un código con la cámara.
  static Future<void> beep() async {
    try {
      final jugador = _jugador ??= AudioPlayer();
      await jugador.stop();
      await jugador.play(AssetSource('sonidos/beep.wav'));
    } catch (_) {}
  }
}
