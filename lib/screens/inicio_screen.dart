import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../providers/app_provider.dart';
import '../models/medicamento_model.dart';
import '../models/cuidador_model.dart';
import '../utils/registro_utils.dart';
import 'ajustes_screen.dart';
import 'tutorial_cuidador_screen.dart';

enum _EstadoSlot { pendiente, tomada, noTomada }

class _TomaSlot {
  final Medicamento medicamento;
  final DateTime fechaHora;
  final String horaTexto;
  _EstadoSlot estado;

  _TomaSlot({
    required this.medicamento,
    required this.fechaHora,
    required this.horaTexto,
    this.estado = _EstadoSlot.pendiente,
  });
}

class InicioScreen extends StatelessWidget {
  const InicioScreen({super.key});

  final Color _primaryRed = const Color(0xFFE53935);

  DateTime _parsearHoraBaseHoy(String horaTexto, DateTime ahora) {
    final limpio = horaTexto.trim();
    final iso = DateTime.tryParse(limpio);
    if (iso != null) {
      final local = iso.toLocal();
      return DateTime(ahora.year, ahora.month, ahora.day, local.hour, local.minute);
    }

    final match = RegExp(r'(\d{1,2})[:.](\d{2})\s*(AM|PM|am|pm)?').firstMatch(limpio);
    if (match != null) {
      var hora = int.tryParse(match.group(1) ?? '') ?? 8;
      final minuto = int.tryParse(match.group(2) ?? '0') ?? 0;
      final periodo = match.group(3)?.toLowerCase();

      if (periodo == 'pm' && hora < 12) hora += 12;
      if (periodo == 'am' && hora == 12) hora = 0;

      return DateTime(
        ahora.year,
        ahora.month,
        ahora.day,
        hora.clamp(0, 23),
        minuto.clamp(0, 59),
      );
    }

    return DateTime(ahora.year, ahora.month, ahora.day, 8, 0);
  }

  String _formatearHoraAmPm(DateTime dt) {
    final periodo = dt.hour >= 12 ? 'PM' : 'AM';
    var hora12 = dt.hour % 12;
    if (hora12 == 0) hora12 = 12;
    final hStr = hora12.toString().padLeft(2, '0');
    final mStr = dt.minute.toString().padLeft(2, '0');
    return '$hStr:$mStr $periodo';
  }

  bool _esMismoDia(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  List<DateTime> _generarHorariosDelDia(Medicamento med, DateTime ahora) {
    final base = _parsearHoraBaseHoy(med.horaProgramada, ahora);
    final frecuencia = med.frecuenciaHoras > 0 ? med.frecuenciaHoras : 24;
    final List<DateTime> horarios = [];

    if (frecuencia <= 24 && 24 % frecuencia == 0) {
      final cantidad = 24 ~/ frecuencia;
      final minutosBase = (base.hour * 60) + base.minute;
      for (int i = 0; i < cantidad; i++) {
        final totalMin = (minutosBase + (i * frecuencia * 60)) % 1440;
        horarios.add(
          DateTime(ahora.year, ahora.month, ahora.day, totalMin ~/ 60, totalMin % 60),
        );
      }
    } else if (frecuencia >= 24) {
      horarios.add(base);
    } else {
      var cursor = base;
      while (true) {
        final anterior = cursor.subtract(Duration(hours: frecuencia));
        if (!_esMismoDia(anterior, ahora)) break;
        cursor = anterior;
      }
      while (_esMismoDia(cursor, ahora)) {
        horarios.add(cursor);
        cursor = cursor.add(Duration(hours: frecuencia));
      }
    }

    horarios.sort((a, b) => a.compareTo(b));
    return horarios;
  }

  bool _perteneceAMedicamento(dynamic toma, Medicamento med) {
    if (toma is! Map) return false;
    final medId = int.tryParse(toma['medicamento_id']?.toString() ?? '');
    if (med.id != null && medId != null) {
      return medId == med.id;
    }
    final nombre = toma['nombre']?.toString().trim().toLowerCase() ?? '';
    return nombre.isNotEmpty && nombre == med.nombre.trim().toLowerCase();
  }

  List<_TomaSlot> _construirSlotsDelDia(
    Medicamento med,
    List<dynamic> historialRaw,
    DateTime ahora,
  ) {
    final horarios = _generarHorariosDelDia(med, ahora);
    final slots = horarios
        .map(
          (dt) => _TomaSlot(
            medicamento: med,
            fechaHora: dt,
            horaTexto: _formatearHoraAmPm(dt),
          ),
        )
        .toList();

    final registrosHoy = historialRaw.where((item) {
      if (!_perteneceAMedicamento(item, med)) return false;
      final ref = TomaUtils.fechaReferencia(item);
      return ref != null && _esMismoDia(ref, ahora);
    }).toList();

    final frecuencia = med.frecuenciaHoras > 0 ? med.frecuenciaHoras : 24;
    final ventanaMaxMin = (frecuencia * 30).clamp(60, 720);
    final usados = <int>{};

    // 1. Emparejar por hora más cercana a cada horario del día.
    for (int i = 0; i < registrosHoy.length; i++) {
      final reg = registrosHoy[i];
      final ref = TomaUtils.programada(reg) ?? TomaUtils.real(reg);
      if (ref == null) continue;

      int mejorIdx = -1;
      int menorDiff = 100000;
      for (int s = 0; s < slots.length; s++) {
        if (slots[s].estado != _EstadoSlot.pendiente) continue;
        final diff = slots[s].fechaHora.difference(ref).inMinutes.abs();
        if (diff <= ventanaMaxMin && diff < menorDiff) {
          menorDiff = diff;
          mejorIdx = s;
        }
      }

      if (mejorIdx != -1) {
        slots[mejorIdx].estado = TomaUtils.esNoTomada(reg)
            ? _EstadoSlot.noTomada
            : _EstadoSlot.tomada;
        usados.add(i);
      }
    }

    // 2. Respaldo para registros sin hora programada clara.
    for (int i = 0; i < registrosHoy.length; i++) {
      if (usados.contains(i)) continue;
      final reg = registrosHoy[i];
      final idxPendiente =
          slots.indexWhere((s) => s.estado == _EstadoSlot.pendiente);
      if (idxPendiente == -1) break;
      slots[idxPendiente].estado = TomaUtils.esNoTomada(reg)
          ? _EstadoSlot.noTomada
          : _EstadoSlot.tomada;
    }

    return slots;
  }

  String _textoFrecuencia(int frecuenciaHoras) {
    if (frecuenciaHoras <= 0 || frecuenciaHoras == 24) {
      return '1 vez al día';
    }
    return 'Cada $frecuenciaHoras horas';
  }

  Future<void> _confirmarRegistroToma(
    BuildContext context,
    _TomaSlot slot,
    AppProvider provider,
  ) async {
    final med = slot.medicamento;
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.medication_rounded, color: Colors.green),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Confirmar toma',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          '¿Confirmas que ya tomaste ${med.nombre} (${slot.horaTexto})?',
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('CANCELAR', style: TextStyle(fontSize: 15)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(Icons.check),
            label: const Text(
              'SÍ, YA LA TOMÉ',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            onPressed: () => Navigator.pop(dialogCtx, true),
          ),
        ],
      ),
    );

    if (confirmado != true || med.id == null) return;

    await provider.registrarTomaMedicamento(
      med.id!,
      horaProgramada: slot.horaTexto,
    );

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Toma registrada: ${med.nombre} (${slot.horaTexto})'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  void _mostrarPerfilPaciente(BuildContext context, CuidadorConfig? config) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            left: 24,
            right: 24,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: _primaryRed.withOpacity(0.12),
                    child: Icon(Icons.person, size: 34, color: _primaryRed),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          config?.nombrePaciente ?? 'Paciente',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Text(
                          'Perfil de usuario (Solo Lectura)',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: 30),
              _buildItemPerfil(
                Icons.cake_outlined,
                'Edad',
                '${config?.edadPaciente ?? "--"} años',
              ),
              const SizedBox(height: 14),
              _buildItemPerfil(
                Icons.water_drop_outlined,
                'Tipo de Sangre',
                config?.tipoSangre ?? 'No registrado',
              ),
              const SizedBox(height: 14),
              _buildItemPerfil(
                Icons.phone_android_outlined,
                'Contacto de Emergencia',
                '${config?.contactoNombre ?? "No asignado"}\n${config?.contactoTelefono ?? ""}',
              ),
              const SizedBox(height: 14),
              _buildItemPerfil(
                Icons.assignment_outlined,
                'Notas Médicas',
                config?.notasMedicas.isNotEmpty == true
                    ? config!.notasMedicas
                    : 'Sin observaciones registradas.',
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.grey.shade200,
                    foregroundColor: Colors.black87,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text(
                    'ENTENDIDO',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildItemPerfil(IconData icono, String titulo, String valor) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icono, color: _primaryRed, size: 22),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titulo,
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.grey,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                valor,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.black87,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _mostrarOpcionesContacto(BuildContext context, String? numero) {
    if (numero == null || numero.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No hay número de emergencia guardado.')),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16.0),
              child: Text(
                'Contactar cuidador',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.phone, color: Colors.blue),
              title: const Text('Llamada telefónica'),
              onTap: () async {
                Navigator.pop(ctx);
                final Uri url = Uri.parse('tel:$numero');
                if (await canLaunchUrl(url)) await launchUrl(url);
              },
            ),
            ListTile(
              leading: const Icon(Icons.message, color: Colors.green),
              title: const Text('Mensaje por WhatsApp'),
              onTap: () async {
                Navigator.pop(ctx);
                final Uri url = Uri.parse(
                  'https://wa.me/${numero.replaceAll('+', '').replaceAll(' ', '')}',
                );
                if (await canLaunchUrl(url)) await launchUrl(url);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _solicitarPinCuidador(BuildContext context) {
    final pinController = TextEditingController();
    final provider = Provider.of<AppProvider>(context, listen: false);

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.lock, color: _primaryRed),
            const SizedBox(width: 10),
            const Text('Modo Cuidador', style: TextStyle(fontSize: 18)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Ingrese el PIN de 4 dígitos para continuar:'),
            const SizedBox(height: 16),
            TextField(
              controller: pinController,
              keyboardType: TextInputType.number,
              obscureText: true,
              maxLength: 4,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 24, letterSpacing: 8),
              decoration: InputDecoration(
                counterText: '',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('CANCELAR'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _primaryRed),
            onPressed: () async {
              final esCorrecto =
                  await provider.verificarPin(pinController.text.trim());
              if (dialogCtx.mounted) Navigator.pop(dialogCtx);

              if (esCorrecto) {
                if (!context.mounted) return;
                final prefs = await SharedPreferences.getInstance();
                if (!context.mounted) return;

                final yaVioTutorial =
                    prefs.getBool('vistoTutorialCuidador') ?? false;

                if (!yaVioTutorial) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const TutorialCuidadorScreen(),
                    ),
                  );
                } else {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const AjustesScreen()),
                  );
                }
              } else {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('PIN incorrecto.'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              }
            },
            child: const Text(
              'INGRESAR',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<AppProvider>(context);
    final cuidadorConfig = provider.cuidadorConfig;
    final nombrePaciente = cuidadorConfig?.nombrePaciente ?? 'Paciente';
    final historialList = provider.historialTomas;
    final ahora = DateTime.now();

    final medicamentosActivos =
        provider.medicamentos.where((med) => med.isActivo).toList();

    final slotsPorMed = <int, List<_TomaSlot>>{};
    final List<_TomaSlot> todosPendientes = [];

    for (int i = 0; i < medicamentosActivos.length; i++) {
      final med = medicamentosActivos[i];
      final clave = med.id ?? (-i - 1);
      final slots = _construirSlotsDelDia(med, historialList, ahora);
      slotsPorMed[clave] = slots;
      for (final slot in slots) {
        if (slot.estado == _EstadoSlot.pendiente) {
          todosPendientes.add(slot);
        }
      }
    }

    todosPendientes.sort((a, b) => a.fechaHora.compareTo(b.fechaHora));
    final _TomaSlot? proximaToma =
        todosPendientes.isNotEmpty ? todosPendientes.first : null;

    final List<dynamic> citasPendientes = provider.citas.where((cita) {
      final fecha = DateTime.tryParse(cita.fechaHora.toString());
      return fecha != null && fecha.isAfter(ahora);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: GestureDetector(
          onTap: () => _mostrarPerfilPaciente(context, cuidadorConfig),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: _primaryRed.withOpacity(0.15),
                child: Icon(Icons.person, color: _primaryRed, size: 24),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Bienvenido/a',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    Text(
                      '¡Hola, $nombrePaciente!',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.black87,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.phone_in_talk, color: Colors.green, size: 26),
            tooltip: 'Contactar',
            onPressed: () =>
                _mostrarOpcionesContacto(context, cuidadorConfig?.contactoTelefono),
          ),
          IconButton(
            icon: const Icon(Icons.settings, color: Colors.black87, size: 26),
            tooltip: 'Modo Cuidador',
            onPressed: () => _solicitarPinCuidador(context),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: provider.isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () => provider.cargarDatos(),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (proximaToma != null) ...[
                      _buildTarjetaProximaToma(
                        context,
                        proximaToma,
                        provider,
                        ahora,
                      ),
                      const SizedBox(height: 24),
                    ] else if (medicamentosActivos.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.green.shade50,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Colors.green.shade200),
                        ),
                        child: const Column(
                          children: [
                            Icon(Icons.celebration, color: Colors.green, size: 38),
                            SizedBox(height: 8),
                            Text(
                              '¡Día completado!',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Colors.green,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Ya completaste todas tus tomas programadas para hoy.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.black87),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],

                    const Text(
                      'Tus Medicamentos de Hoy',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Solo lectura • Horarios programados para el día',
                      style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                    ),
                    const SizedBox(height: 12),

                    if (medicamentosActivos.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Center(
                          child: Text(
                            'No tienes medicamentos activos.\nUsa la tuerca ⚙️ (Modo Cuidador) para agregar uno.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey, fontSize: 14),
                          ),
                        ),
                      )
                    else
                      ...List.generate(medicamentosActivos.length, (i) {
                        final med = medicamentosActivos[i];
                        final clave = med.id ?? (-i - 1);
                        final slots = slotsPorMed[clave] ?? const <_TomaSlot>[];
                        return _buildCardMedicamentoLectura(
                          med,
                          slots,
                          proximaToma,
                        );
                      }),

                    const SizedBox(height: 32),

                    const Text(
                      'Próximas Citas Médicas',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),

                    if (citasPendientes.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Center(
                          child: Text(
                            'No tienes citas médicas programadas.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey, fontSize: 14),
                          ),
                        ),
                      )
                    else
                      ...citasPendientes.map((cita) => _buildCardCita(context, cita)),

                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildTarjetaProximaToma(
    BuildContext context,
    _TomaSlot slot,
    AppProvider provider,
    DateTime ahora,
  ) {
    final med = slot.medicamento;
    final estaAtrasada = slot.fechaHora.isBefore(ahora);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [_primaryRed, Colors.red.shade800],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: _primaryRed.withOpacity(0.3),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                estaAtrasada ? 'TOMA PENDIENTE' : 'PRÓXIMA TOMA',
                style: const TextStyle(
                  color: Colors.white70,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  letterSpacing: 1,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  slot.horaTexto,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            med.nombre,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            med.dosis,
            style: const TextStyle(color: Colors.white70, fontSize: 16),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: _primaryRed,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.check_circle, size: 22),
              label: const Text(
                'YA LA TOMÉ',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              onPressed: () => _confirmarRegistroToma(context, slot, provider),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCardMedicamentoLectura(
    Medicamento med,
    List<_TomaSlot> slots,
    _TomaSlot? proximaToma,
  ) {
    final esStockBajo = med.inventarioActual <= med.inventarioAlerta;

    return Card(
      elevation: 0,
      color: esStockBajo ? const Color(0xFFFFF5F5) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: esStockBajo ? Colors.red.shade200 : Colors.grey.shade300,
        ),
      ),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  backgroundColor: esStockBajo ? Colors.white : Colors.grey.shade100,
                  child: Icon(Icons.medication, color: _primaryRed),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        med.nombre,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                          color: Colors.black87,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${med.dosis} • ${_textoFrecuencia(med.frecuenciaHoras)}',
                        style: TextStyle(
                          color: Colors.grey.shade700,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                if (esStockBajo)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.orange.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.orange.shade300),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          color: Colors.orange,
                          size: 16,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${med.inventarioActual} rest.',
                          style: const TextStyle(
                            color: Colors.orange,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: slots.map((slot) {
                final esProxima = proximaToma != null &&
                    proximaToma.medicamento.id == med.id &&
                    proximaToma.fechaHora == slot.fechaHora;
                return _buildChipHorario(slot, esProxima);
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChipHorario(_TomaSlot slot, bool esProxima) {
    Color fondo;
    Color borde;
    Color texto;
    IconData icono;

    switch (slot.estado) {
      case _EstadoSlot.tomada:
        fondo = Colors.green.shade50;
        borde = Colors.green.shade400;
        texto = Colors.green.shade800;
        icono = Icons.check_circle;
        break;
      case _EstadoSlot.noTomada:
        fondo = Colors.red.shade50;
        borde = Colors.red.shade300;
        texto = Colors.red.shade800;
        icono = Icons.cancel;
        break;
      case _EstadoSlot.pendiente:
        if (esProxima) {
          fondo = _primaryRed.withOpacity(0.12);
          borde = _primaryRed;
          texto = _primaryRed;
          icono = Icons.notifications_active;
        } else {
          fondo = Colors.grey.shade100;
          borde = Colors.grey.shade300;
          texto = Colors.black87;
          icono = Icons.schedule;
        }
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borde),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icono, size: 15, color: texto),
          const SizedBox(width: 5),
          Text(
            slot.horaTexto,
            style: TextStyle(
              color: texto,
              fontSize: 13,
              fontWeight: esProxima || slot.estado == _EstadoSlot.tomada
                  ? FontWeight.bold
                  : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCardCita(BuildContext context, dynamic cita) {
    String fechaMostrada = cita.fechaHora;
    try {
      DateTime dt = DateTime.parse(cita.fechaHora);
      String dia = dt.day.toString().padLeft(2, '0');
      String mes = dt.month.toString().padLeft(2, '0');
      String anio = dt.year.toString();
      String hora = dt.hour.toString().padLeft(2, '0');
      String min = dt.minute.toString().padLeft(2, '0');
      fechaMostrada = '$dia/$mes/$anio\n$hora:$min hs';
    } catch (e) {
      fechaMostrada = cita.fechaHora;
    }

    return Card(
      elevation: 0,
      color: Colors.blue.shade50,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.blue.shade200),
      ),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const CircleAvatar(
              backgroundColor: Colors.white,
              child: Icon(Icons.calendar_month, color: Colors.blue),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cita.medico,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    cita.titulo,
                    style: TextStyle(
                      color: Colors.blue.shade900,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.access_time, size: 14, color: Colors.black54),
                      const SizedBox(width: 6),
                      Text(
                        fechaMostrada,
                        style: const TextStyle(color: Colors.black87, fontSize: 13),
                      ),
                    ],
                  ),
                  if (cita.lugar.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.location_on, size: 14, color: Colors.black54),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            cita.lugar,
                            style: const TextStyle(
                              color: Colors.black87,
                              fontSize: 13,
                            ),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 2,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}