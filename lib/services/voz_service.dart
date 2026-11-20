import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';

class VozService {
  VozService._();

  static final FlutterTts _tts = FlutterTts();
  static bool _inicializado = false;
  static Timer? _repeticion;
  static Timer? _finRepeticion;

  static Future<void> hablar(String mensaje) async {
    try {
      if (!_inicializado) {
        try {
          await _tts.setLanguage('es-EC');
        } catch (_) {
          await _tts.setLanguage('es-MX');
        }
        await _tts.setSpeechRate(0.48);
        await _tts.setVolume(1.0);
        await _tts.setPitch(1.0);
        _inicializado = true;
      }

      await _tts.stop();
      await _tts.speak(mensaje);
    } catch (_) {
      // Una falla de voz nunca debe afectar alarmas ni datos locales.
    }
  }

  static Future<void> hablarRepetido(
    String mensaje, {
    Duration intervalo = const Duration(seconds: 45),
    Duration duracion = const Duration(minutes: 5),
  }) async {
    await detener();
    await hablar(mensaje);

    final inicio = DateTime.now();
    _repeticion = Timer.periodic(intervalo, (_) async {
      if (DateTime.now().difference(inicio) >= duracion) {
        await detener();
        return;
      }
      await hablar(mensaje);
    });

    _finRepeticion = Timer(duracion, () async {
      await detener();
    });
  }

  static Future<void> detener() async {
    _repeticion?.cancel();
    _repeticion = null;
    _finRepeticion?.cancel();
    _finRepeticion = null;
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
