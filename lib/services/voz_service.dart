import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_tts/flutter_tts.dart';

class VozService {
  VozService._();

  static final FlutterTts _tts = FlutterTts();
  static bool _inicializado = false;
  static bool _hablandoRepetido = false;
  static Timer? _repeticion;
  static Timer? _finRepeticion;

  static Future<void> _asegurarInicializado() async {
    if (_inicializado) return;
    try {
      WidgetsFlutterBinding.ensureInitialized();
    } catch (_) {}

    const idiomas = ['es-EC', 'es-MX', 'es-ES', 'es-US', 'es'];
    for (final idioma in idiomas) {
      try {
        final disponible = await _tts.isLanguageAvailable(idioma);
        if (disponible == true || disponible == 1) {
          await _tts.setLanguage(idioma);
          break;
        }
      } catch (_) {}
    }

    await _tts.setSpeechRate(0.48);
    await _tts.setVolume(1.0);
    await _tts.setPitch(1.0);
    await _tts.awaitSpeakCompletion(true);
    _inicializado = true;
  }

  static Future<void> hablar(String mensaje) async {
    try {
      await _asegurarInicializado();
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
    _hablandoRepetido = true;

    final inicio = DateTime.now();
    await hablar(mensaje);
    if (!_hablandoRepetido) return;

    _repeticion = Timer.periodic(intervalo, (_) async {
      if (!_hablandoRepetido ||
          DateTime.now().difference(inicio) >= duracion) {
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
    _hablandoRepetido = false;
    _repeticion?.cancel();
    _repeticion = null;
    _finRepeticion?.cancel();
    _finRepeticion = null;
    try {
      await _tts.stop();
    } catch (_) {}
  }
}