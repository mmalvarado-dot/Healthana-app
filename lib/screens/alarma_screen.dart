import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/voz_service.dart';

class AlarmaScreen extends StatefulWidget {
  final String titulo;
  final String mensaje;
  final String tipo;
  final FutureOr<void> Function()? alTomar;
  final FutureOr<void> Function()? alPosponer;

  const AlarmaScreen({
    super.key,
    required this.titulo,
    required this.mensaje,
    this.tipo = 'medicamento',
    this.alTomar,
    this.alPosponer,
  });

  @override
  State<AlarmaScreen> createState() => _AlarmaScreenState();
}

class _AlarmaScreenState extends State<AlarmaScreen> {
  static const MethodChannel _canalPantalla =
      MethodChannel('com.example.healthana/pantalla_alarma');

  bool _procesando = false;

  @override
  void initState() {
    super.initState();
    _cambiarModoPantalla('activarModoAlarma');
  }

  @override
  void dispose() {
    _cambiarModoPantalla('desactivarModoAlarma');
    super.dispose();
  }

  Future<void> _cambiarModoPantalla(String metodo) async {
    try {
      await _canalPantalla.invokeMethod(metodo);
    } catch (_) {}
  }

  Future<void> _ejecutarYCerrar(FutureOr<void> Function()? accion) async {
    if (_procesando) return;
    setState(() => _procesando = true);
    try {
      await VozService.detener();
      if (accion != null) {
        await accion();
      }
    } finally {
      if (mounted) {
        final esActual = ModalRoute.of(context)?.isCurrent ?? false;
        final navigator = Navigator.of(context);
        if (esActual && navigator.canPop()) {
          navigator.pop();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final esMedicamento = widget.tipo == 'medicamento';

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_procesando) {
          VozService.detener();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF17181A),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 110,
                      height: 110,
                      decoration: BoxDecoration(
                        color: esMedicamento
                            ? const Color(0xFFE53935)
                            : const Color(0xFF1885FF),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        esMedicamento
                            ? Icons.medication_rounded
                            : Icons.event_available_rounded,
                        color: Colors.white,
                        size: 58,
                      ),
                    ),
                    const SizedBox(height: 28),
                    Text(
                      widget.titulo,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      widget.mensaje,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 36),
                    if (esMedicamento) ...[
                      SizedBox(
                        width: double.infinity,
                        height: 58,
                        child: ElevatedButton.icon(
                          onPressed: _procesando
                              ? null
                              : () => _ejecutarYCerrar(widget.alTomar),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF43A047),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          icon: const Icon(Icons.check_circle),
                          label: const Text(
                            'TOMAR AHORA',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        height: 58,
                        child: OutlinedButton.icon(
                          onPressed: _procesando
                              ? null
                              : () => _ejecutarYCerrar(widget.alPosponer),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white54),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          icon: const Icon(Icons.snooze),
                          label: const Text(
                            'POSPONER 15 MIN',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ] else
                      SizedBox(
                        width: double.infinity,
                        height: 58,
                        child: ElevatedButton(
                          onPressed: _procesando
                              ? null
                              : () => _ejecutarYCerrar(widget.alTomar),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF1885FF),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text(
                            'ENTENDIDO',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}