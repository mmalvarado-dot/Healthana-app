import 'dart:async';

import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../database/database_helper.dart';
import '../models/medicamento_model.dart';
import '../providers/app_provider.dart';
import '../main.dart';
import '../screens/alarma_screen.dart';
import 'voz_service.dart';

typedef _PayloadAlarma = Map<String, String>;

class NotificacionesService {
  static const int idRecordatorioSintomas = 88888;
  static const int _baseIdMedicamento = 100000;
  static const int _baseIdPosponer = 200000;
  static const int _maxSlotsPorMedicamento = 24;
  static const int _maxOcurrenciasIrregulares = 8;

  // Temporizadores de 5 minutos sin respuesta (sin bucle de re-notificación).
  static final Map<int, Timer> _timersSinRespuesta = {};
  static final Map<int, int> _medPorNotificationId = {};
  static int? _medIdActivo;
  static final Set<String> _accionesEnCurso = {};

  static bool _esIdValido(int id) => id > 0 && id <= AwesomeNotifications.maxID;

  static int _idSlotMedicamento(int idMedicamento, int slotIndex) =>
      _baseIdMedicamento + (idMedicamento * 100) + slotIndex;

  static int _idPosponerMedicamento(int idMedicamento, int slotIndex) =>
      _baseIdPosponer + (idMedicamento * 100) + slotIndex;

  static int? _extraerInt(dynamic valor) =>
      int.tryParse(valor?.toString() ?? '');

  static _PayloadAlarma _normalizarPayload(Map<String, dynamic> payload) {
    return payload.map((key, value) => MapEntry(key, value?.toString() ?? ''));
  }

  static Future<String> _obtenerTimeZoneLocal() async {
    try {
      final tz = await AwesomeNotifications().getLocalTimeZoneIdentifier();
      if (tz.trim().isNotEmpty) {
        AwesomeNotifications.localTimeZoneIdentifier = tz;
        return tz;
      }
    } catch (e, st) {
      debugPrint('Error obteniendo timeZone local: $e\n$st');
    }
    final fallback = AwesomeNotifications.localTimeZoneIdentifier.trim();
    return fallback.isNotEmpty ? fallback : 'UTC';
  }

  static Future<void> _cancelarNotificacionSegura(int id) async {
    if (!_esIdValido(id)) return;
    try {
      await AwesomeNotifications().cancel(id);
    } catch (e, st) {
      debugPrint('Error cancelando notificación $id: $e\n$st');
    }
  }

  static Future<void> _descartarNotificacionSegura(int id) async {
    if (!_esIdValido(id)) return;
    try {
      await AwesomeNotifications().dismiss(id);
    } catch (e, st) {
      debugPrint('Error descartando notificación $id: $e\n$st');
    }
  }

  static Future<void> _crearNotificacionProgramada({
    required NotificationContent content,
    required NotificationSchedule Function(bool preciseAlarm) buildSchedule,
    List<NotificationActionButton>? actionButtons,
  }) async {
    final id = content.id;
    if (id == null || !_esIdValido(id)) {
      debugPrint('ID de notificación inválido o fuera de rango: $id');
      return;
    }

    bool usarAlarmaExacta = true;
    try {
      final concedidos = await AwesomeNotifications().checkPermissionList(
        channelKey: content.channelKey,
        permissions: const [NotificationPermission.PreciseAlarms],
      );
      usarAlarmaExacta =
          concedidos.contains(NotificationPermission.PreciseAlarms);
    } catch (e, st) {
      debugPrint('No se pudo verificar PreciseAlarms para $id: $e\n$st');
      usarAlarmaExacta = false;
    }

    try {
      await AwesomeNotifications().createNotification(
        content: content,
        schedule: buildSchedule(usarAlarmaExacta),
        actionButtons: actionButtons,
      );
    } catch (e, st) {
      debugPrint(
          'Error programando notificación $id (precise=$usarAlarmaExacta): $e\n$st');
      if (usarAlarmaExacta) {
        try {
          await AwesomeNotifications().createNotification(
            content: content,
            schedule: buildSchedule(false),
            actionButtons: actionButtons,
          );
        } catch (e2, st2) {
          debugPrint(
              'Error en reintento sin preciseAlarm para notificación $id: $e2\n$st2');
        }
      }
    }
  }

  static List<NotificationActionButton> _botonesAccionMedicamento({
    String labelPosponer = 'Posponer 15 min',
  }) {
    return [
      NotificationActionButton(
        key: 'TAKE_NOW',
        label: 'Tomar Ahora',
        color: Colors.green,
        autoDismissible: true,
        actionType: ActionType.Default,
      ),
      NotificationActionButton(
        key: 'SNOOZE',
        label: labelPosponer,
        color: Colors.orange,
        autoDismissible: true,
        actionType: ActionType.Default,
      ),
    ];
  }

  // 1. Programar todas las alarmas de un medicamento según su frecuencia
  static Future<void> programarAlarmaMedicamento({
    required int idMedicamento,
    required String nombreMedicamento,
    required DateTime horaProgramada,
    int? frecuenciaHoras,
  }) async {
    try {
      if (idMedicamento <= 0) {
        debugPrint(
            'programarAlarmaMedicamento: idMedicamento inválido ($idMedicamento)');
        return;
      }

      int frecuencia = frecuenciaHoras ?? 24;
      bool estaActivo = true;
      String nombreReal = nombreMedicamento.trim().isEmpty
          ? 'tu medicamento'
          : nombreMedicamento.trim();

      try {
        final meds = await DatabaseHelper.instance.getMedicamentos();
        final Medicamento med = meds.firstWhere((m) => m.id == idMedicamento);
        estaActivo = med.isActivo;
        if (med.nombre.trim().isNotEmpty) {
          nombreReal = med.nombre.trim();
        }
        if (frecuenciaHoras == null && med.frecuenciaHoras > 0) {
          frecuencia = med.frecuenciaHoras;
        }
      } catch (e, st) {
        debugPrint(
            'Aviso consultando medicamento $idMedicamento en DB: $e\n$st');
      }

      if (frecuencia <= 0) frecuencia = 24;

      if (!estaActivo) {
        await cancelarAlarmaMedicamento(idMedicamento);
        return;
      }

      await _cancelarHorariosMedicamento(idMedicamento);

      final timeZoneLocal = await _obtenerTimeZoneLocal();
      final horaBaseLocal = horaProgramada.toLocal();

      if (frecuencia <= 24 && 24 % frecuencia == 0) {
        final cantidadSlots = 24 ~/ frecuencia;
        for (int slotIndex = 0; slotIndex < cantidadSlots; slotIndex++) {
          final slotHora =
              horaBaseLocal.add(Duration(hours: frecuencia * slotIndex));
          final notifId = _idSlotMedicamento(idMedicamento, slotIndex);
          if (!_esIdValido(notifId)) {
            debugPrint(
                'ID de slot fuera de rango para medicamento $idMedicamento: $notifId');
            continue;
          }

          final horaSlot =
              '${slotHora.hour.toString().padLeft(2, '0')}:${slotHora.minute.toString().padLeft(2, '0')}';

          await _crearNotificacionProgramada(
            content: NotificationContent(
              id: notifId,
              channelKey: 'medication_channel',
              title: '¡Hora de tu medicina!',
              body: 'Es hora de tomar: $nombreReal',
              category: NotificationCategory.Alarm,
              wakeUpScreen: true,
              fullScreenIntent: true,
              criticalAlert: true,
              payload: {
                'medicamentoId': idMedicamento.toString(),
                'notificationId': notifId.toString(),
                'slotIndex': slotIndex.toString(),
                'horaSlot': horaSlot,
                'horaProgramada': slotHora.toIso8601String(),
                'retrasado': 'false',
              },
            ),
            buildSchedule: (preciseAlarm) => NotificationCalendar(
              hour: slotHora.hour,
              minute: slotHora.minute,
              second: 0,
              timeZone: timeZoneLocal,
              repeats: true,
              allowWhileIdle: true,
              preciseAlarm: preciseAlarm,
            ),
            actionButtons: _botonesAccionMedicamento(),
          );
        }
        return;
      }

      // Frecuencias que no dividen 24h (ej. 5h, 10h, 36h, 48h):
      // se programan las próximas ocurrencias con IDs únicos por slot.
      final ahora = DateTime.now();
      var proxima = horaBaseLocal;
      while (proxima.isBefore(ahora.subtract(const Duration(minutes: 1)))) {
        proxima = proxima.add(Duration(hours: frecuencia));
      }
      if (!proxima.isAfter(ahora)) {
        proxima = ahora.add(const Duration(seconds: 5));
      }

      for (int slotIndex = 0;
          slotIndex < _maxOcurrenciasIrregulares;
          slotIndex++) {
        final fechaOcurrencia =
            proxima.add(Duration(hours: frecuencia * slotIndex)).toLocal();
        final notifId = _idSlotMedicamento(idMedicamento, slotIndex);
        if (!_esIdValido(notifId)) {
          debugPrint(
              'ID irregular fuera de rango para medicamento $idMedicamento: $notifId');
          continue;
        }

        await _crearNotificacionProgramada(
          content: NotificationContent(
            id: notifId,
            channelKey: 'medication_channel',
            title: '¡Hora de tu medicina!',
            body: 'Es hora de tomar: $nombreReal',
            category: NotificationCategory.Alarm,
            wakeUpScreen: true,
            fullScreenIntent: true,
            criticalAlert: true,
            payload: {
              'medicamentoId': idMedicamento.toString(),
              'notificationId': notifId.toString(),
              'slotIndex': slotIndex.toString(),
              'horaProgramada': fechaOcurrencia.toIso8601String(),
              'retrasado': 'false',
            },
          ),
          buildSchedule: (preciseAlarm) => NotificationCalendar(
            year: fechaOcurrencia.year,
            month: fechaOcurrencia.month,
            day: fechaOcurrencia.day,
            hour: fechaOcurrencia.hour,
            minute: fechaOcurrencia.minute,
            second: fechaOcurrencia.second,
            timeZone: timeZoneLocal,
            repeats: false,
            allowWhileIdle: true,
            preciseAlarm: preciseAlarm,
          ),
          actionButtons: _botonesAccionMedicamento(),
        );
      }
    } catch (e, st) {
      debugPrint('Error en programarAlarmaMedicamento($idMedicamento): $e\n$st');
    }
  }

  static Future<void> _cancelarHorariosMedicamento(int idMedicamento) async {
    try {
      if (idMedicamento <= 0) return;
      final futures = <Future<void>>[
        _cancelarNotificacionSegura(idMedicamento),
      ];
      for (int i = 0; i < _maxSlotsPorMedicamento; i++) {
        futures.add(
          _cancelarNotificacionSegura(_idSlotMedicamento(idMedicamento, i)),
        );
      }
      await Future.wait(futures);
    } catch (e, st) {
      debugPrint(
          'Error en _cancelarHorariosMedicamento($idMedicamento): $e\n$st');
    }
  }

  static Future<void> _cancelarPosponerMedicamento(int idMedicamento) async {
    try {
      if (idMedicamento <= 0) return;
      final futures = <Future<void>>[];
      for (int i = 0; i < _maxSlotsPorMedicamento; i++) {
        futures.add(
          _cancelarNotificacionSegura(_idPosponerMedicamento(idMedicamento, i)),
        );
      }
      await Future.wait(futures);
    } catch (e, st) {
      debugPrint(
          'Error en _cancelarPosponerMedicamento($idMedicamento): $e\n$st');
    }
  }

  // 2. Cancelar todas las alarmas y posposiciones de un medicamento
  static Future<void> cancelarAlarmaMedicamento(int idMedicamento) async {
    try {
      _cancelarTemporizadoresDeMedicamento(idMedicamento);
      _colaAlarmasPendientes.removeWhere(
        (p) => _extraerInt(p['medicamentoId']) == idMedicamento,
      );
      if (_medIdEnPantalla == idMedicamento) {
        await VozService.detener();
        _cerrarAlarmaAbiertaSiAplica(idMedicamento);
      }
      await Future.wait([
        _cancelarHorariosMedicamento(idMedicamento),
        _cancelarPosponerMedicamento(idMedicamento),
      ]);
    } catch (e, st) {
      debugPrint('Error en cancelarAlarmaMedicamento($idMedicamento): $e\n$st');
    }
  }

  static Future<void> _mostrarConfirmacion({
    required String titulo,
    required String mensaje,
    required String mensajeVoz,
  }) async {
    await VozService.hablar(mensajeVoz);

    final context = MyApp.navigatorKey.currentContext;
    if (context != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$titulo. $mensaje'),
          duration: const Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  static Future<void> cancelarRecordatorioCita(int idCita) async {
    try {
      if (idCita <= 0) return;
      await Future.wait([
        _cancelarNotificacionSegura(idCita * 10),
        _cancelarNotificacionSegura((idCita * 10) + 1),
      ]);
    } catch (e, st) {
      debugPrint('Error en cancelarRecordatorioCita($idCita): $e\n$st');
    }
  }

  // 3. Programar recordatorios para Citas Médicas
  static Future<void> programarRecordatorioCita({
    required int idCita,
    required String titulo,
    required DateTime fechaHoraCita,
    String medico = '',
    String lugar = '',
    String notas = '',
  }) async {
    try {
      if (idCita <= 0) {
        debugPrint('programarRecordatorioCita: idCita inválido ($idCita)');
        return;
      }

      await cancelarRecordatorioCita(idCita);

      final citaLocal = fechaHoraCita.toLocal();
      final ahora = DateTime.now();
      final tituloSeguro =
          titulo.trim().isEmpty ? 'Cita médica' : titulo.trim();
      final medicoSeguro = medico.trim();
      final lugarSeguro = lugar.trim();
      final notasSeguras = notas.trim();
      final timeZoneLocal = await _obtenerTimeZoneLocal();
      final horaTexto =
          '${citaLocal.hour.toString().padLeft(2, '0')}:${citaLocal.minute.toString().padLeft(2, '0')}';

      final detalleCita = StringBuffer(tituloSeguro);
      if (medicoSeguro.isNotEmpty) {
        detalleCita.write(' con $medicoSeguro');
      }
      if (lugarSeguro.isNotEmpty) {
        detalleCita.write(' en $lugarSeguro');
      }

      final detalleStr = detalleCita.toString();
      final textoNotas24h =
          notasSeguras.isNotEmpty ? ' Notas adicionales: $notasSeguras.' : '';
      final textoNotas2h =
          notasSeguras.isNotEmpty ? ' Recuerda: $notasSeguras.' : '';

      final recordatorio24h = citaLocal.subtract(const Duration(hours: 24));
      if (recordatorio24h.isAfter(ahora)) {
        final notif24hId = idCita * 10;
        final cuerpo24h =
            'Mañana a las $horaTexto tienes tu cita de $detalleStr.$textoNotas24h';
        final voz24h = 'Recordatorio de cita médica. $cuerpo24h';

        await _crearNotificacionProgramada(
          content: NotificationContent(
            id: notif24hId,
            channelKey: 'appointment_channel',
            title: 'Cita Médica Mañana 📅',
            body: cuerpo24h,
            category: NotificationCategory.Reminder,
            payload: {
              'tipo': 'recordatorio_cita',
              'notificationId': notif24hId.toString(),
              'titulo': tituloSeguro,
              'mensaje': cuerpo24h,
              'mensajeVoz': voz24h,
            },
          ),
          buildSchedule: (preciseAlarm) => NotificationCalendar(
            year: recordatorio24h.year,
            month: recordatorio24h.month,
            day: recordatorio24h.day,
            hour: recordatorio24h.hour,
            minute: recordatorio24h.minute,
            second: recordatorio24h.second,
            timeZone: timeZoneLocal,
            repeats: false,
            allowWhileIdle: true,
            preciseAlarm: preciseAlarm,
          ),
        );
      }

      final recordatorio2h = citaLocal.subtract(const Duration(hours: 2));
      if (recordatorio2h.isAfter(ahora)) {
        final notif2hId = (idCita * 10) + 1;
        final cuerpo2h =
            'En 2 horas tienes tu cita de $detalleStr.$textoNotas2h';
        final voz2h =
            'Cita médica próxima. En dos horas tienes tu cita de $detalleStr.$textoNotas2h';

        await _crearNotificacionProgramada(
          content: NotificationContent(
            id: notif2hId,
            channelKey: 'medication_channel',
            title: 'Cita Médica Próxima 🚨',
            body: cuerpo2h,
            category: NotificationCategory.Alarm,
            wakeUpScreen: true,
            fullScreenIntent: true,
            criticalAlert: true,
            payload: {
              'tipo': 'alarma_cita',
              'notificationId': notif2hId.toString(),
              'titulo': medicoSeguro.isNotEmpty
                  ? '$tituloSeguro • $medicoSeguro'
                  : tituloSeguro,
              'mensaje': cuerpo2h,
              'mensajeVoz': voz2h,
            },
          ),
          buildSchedule: (preciseAlarm) => NotificationCalendar(
            year: recordatorio2h.year,
            month: recordatorio2h.month,
            day: recordatorio2h.day,
            hour: recordatorio2h.hour,
            minute: recordatorio2h.minute,
            second: recordatorio2h.second,
            timeZone: timeZoneLocal,
            repeats: false,
            allowWhileIdle: true,
            preciseAlarm: preciseAlarm,
          ),
        );
      }
    } catch (e, st) {
      debugPrint('Error en programarRecordatorioCita($idCita): $e\n$st');
    }
  }

  // 4. Programar Recordatorio Diario para Síntomas
  static Future<void> programarRecordatorioDiario({
    required int hora,
    required int minuto,
  }) async {
    try {
      await cancelarRecordatorioDiario();

      final horaValida = hora.clamp(0, 23);
      final minutoValido = minuto.clamp(0, 59);
      final timeZoneLocal = await _obtenerTimeZoneLocal();

      await _crearNotificacionProgramada(
        content: NotificationContent(
          id: idRecordatorioSintomas,
          channelKey: 'symptom_channel',
          title: '¿Cómo te sentiste hoy? 😊',
          body:
              'Tómate un segundo para registrar cómo te has sentido. ¡Tu salud es importante!',
          category: NotificationCategory.Reminder,
          wakeUpScreen: true,
          payload: {
            'tipo': 'sintoma_diario',
            'notificationId': idRecordatorioSintomas.toString(),
          },
        ),
        buildSchedule: (preciseAlarm) => NotificationCalendar(
          hour: horaValida,
          minute: minutoValido,
          second: 0,
          timeZone: timeZoneLocal,
          repeats: true,
          allowWhileIdle: true,
          preciseAlarm: preciseAlarm,
        ),
      );
    } catch (e, st) {
      debugPrint('Error en programarRecordatorioDiario($hora:$minuto): $e\n$st');
    }
  }

  static Future<void> programarRecordatorioDiarioSintomas() async {
    try {
      await programarRecordatorioDiario(hora: 20, minuto: 0);
    } catch (e, st) {
      debugPrint('Error en programarRecordatorioDiarioSintomas: $e\n$st');
    }
  }

  static Future<void> cancelarRecordatorioDiario() async {
    try {
      await _cancelarNotificacionSegura(idRecordatorioSintomas);
    } catch (e, st) {
      debugPrint('Error en cancelarRecordatorioDiario: $e\n$st');
    }
  }

  static String _resolverHoraProgramada(Map<String, dynamic> payload) {
    final esRetrasado = payload['retrasado'] == 'true';
    if (!esRetrasado) {
      final horaSlot = payload['horaSlot']?.toString();
      if (horaSlot != null && horaSlot.contains(':')) {
        final partes = horaSlot.split(':');
        final h = int.tryParse(partes[0]);
        final m = int.tryParse(partes[1]);
        if (h != null && m != null) {
          final ahora = DateTime.now();
          var programadaHoy =
              DateTime(ahora.year, ahora.month, ahora.day, h, m);
          if (programadaHoy.isAfter(ahora.add(const Duration(hours: 12)))) {
            programadaHoy = programadaHoy.subtract(const Duration(days: 1));
          }
          return programadaHoy.toIso8601String();
        }
      }
    }
    return payload['horaProgramada']?.toString() ??
        DateTime.now().toIso8601String();
  }

  static void _cancelarTemporizador(int notificationId, {int? medId}) {
    final timer = _timersSinRespuesta.remove(notificationId);
    timer?.cancel();
    final medAsociado = _medPorNotificationId.remove(notificationId) ?? medId;
    if (medAsociado != null && _medIdActivo == medAsociado) {
      final quedanDelMismoMed =
          _medPorNotificationId.values.any((id) => id == medAsociado);
      if (!quedanDelMismoMed) {
        _medIdActivo = null;
      }
    }
  }

  static void _cancelarTemporizadoresDeMedicamento(int medId) {
    final ids = _medPorNotificationId.entries
        .where((e) => e.value == medId)
        .map((e) => e.key)
        .toList();
    for (final notifId in ids) {
      _timersSinRespuesta.remove(notifId)?.cancel();
      _medPorNotificationId.remove(notifId);
    }
    if (_medIdActivo == medId) {
      _medIdActivo = null;
    }
  }

  static void _iniciarAlarmaSinRespuesta({
    required int medId,
    required int notificationId,
    required String horaProgramadaStr,
  }) {
    if (_timersSinRespuesta.containsKey(notificationId)) return;
    _medIdActivo = medId;
    _medPorNotificationId[notificationId] = medId;

    _timersSinRespuesta[notificationId] = Timer(
      const Duration(minutes: 5),
      () async {
        _timersSinRespuesta.remove(notificationId);
        _medPorNotificationId.remove(notificationId);
        if (_medIdActivo == medId) {
          _medIdActivo = null;
        }
        await _registrarNoTomada(medId, notificationId, horaProgramadaStr);
      },
    );
  }

  static Future<void> _detenerAlarmaMedicamento({
    required int medId,
    required int notificationId,
  }) async {
    _cancelarTemporizador(notificationId, medId: medId);
    _cancelarTemporizadoresDeMedicamento(medId);
    _medIdActivo = null;
    await VozService.detener();
    await _descartarNotificacionSegura(notificationId);
    await _descartarNotificacionSegura(medId);
    _colaAlarmasPendientes.removeWhere(
      (p) => _extraerInt(p['medicamentoId']) == medId,
    );
  }

  static Future<void> _confirmarTomaDesdeAlarma({
    required int medId,
    required int notificationId,
    required String horaProgramadaStr,
    required bool esRetrasado,
  }) async {
    final accionKey = 'toma_$medId';
    if (!_accionesEnCurso.add(accionKey)) return;

    try {
      await _detenerAlarmaMedicamento(
        medId: medId,
        notificationId: notificationId,
      );
      await _cancelarPosponerMedicamento(medId);
      _cerrarAlarmaAbiertaSiAplica(medId);

      final estado = esRetrasado ? 'RETRASO' : 'TOMADO_A_TIEMPO';
      final ahora = DateTime.now().toIso8601String();

      await DatabaseHelper.instance
          .registrarToma(medId, horaProgramadaStr, ahora, estado);

      final meds = await DatabaseHelper.instance.getMedicamentos();
      try {
        final medicamento = meds.firstWhere((m) => m.id == medId);

        if (medicamento.inventarioActual > 0) {
          await DatabaseHelper.instance
              .actualizarInventario(medId, medicamento.inventarioActual - 1);
        }

        final frecuencia =
            medicamento.frecuenciaHoras > 0 ? medicamento.frecuenciaHoras : 24;
        if (frecuencia > 24 || 24 % frecuencia != 0) {
          final horaAnterior =
              DateTime.tryParse(horaProgramadaStr) ?? DateTime.now();
          var proximaToma = horaAnterior.add(Duration(hours: frecuencia));
          while (proximaToma.isBefore(DateTime.now())) {
            proximaToma = proximaToma.add(Duration(hours: frecuencia));
          }
          await programarAlarmaMedicamento(
            idMedicamento: medId,
            nombreMedicamento: medicamento.nombre,
            horaProgramada: proximaToma,
            frecuenciaHoras: frecuencia,
          );
        }

        final context = MyApp.navigatorKey.currentContext;
        if (context != null && context.mounted) {
          try {
            await Provider.of<AppProvider>(context, listen: false)
                .cargarDatos();
          } catch (_) {}
        }

        await _mostrarConfirmacion(
          titulo: 'Toma registrada',
          mensaje: 'Se confirmó la toma de ${medicamento.nombre}.',
          mensajeVoz: 'Toma registrada correctamente.',
        );
      } catch (_) {
        await _mostrarConfirmacion(
          titulo: 'Toma registrada',
          mensaje: 'La toma quedó registrada correctamente.',
          mensajeVoz: 'Toma registrada correctamente.',
        );
      }
    } finally {
      _accionesEnCurso.remove(accionKey);
    }
  }

  static Future<void> _posponerTomaDesdeAlarma({
    required int medId,
    required int notificationId,
    required int slotIndex,
    required String horaProgramadaStr,
  }) async {
    final accionKey = 'toma_$medId';
    if (!_accionesEnCurso.add(accionKey)) return;

    try {
      await _detenerAlarmaMedicamento(
        medId: medId,
        notificationId: notificationId,
      );
      _cerrarAlarmaAbiertaSiAplica(medId);

      final nuevaHora = DateTime.now().add(const Duration(minutes: 15)).toLocal();
      final snoozeId = _idPosponerMedicamento(medId, slotIndex);
      final timeZoneLocal = await _obtenerTimeZoneLocal();
      await _cancelarNotificacionSegura(snoozeId);

      await _crearNotificacionProgramada(
        content: NotificationContent(
          id: snoozeId,
          channelKey: 'medication_channel',
          title: 'Toma pospuesta',
          body:
              'Nueva alarma a las ${nuevaHora.hour.toString().padLeft(2, '0')}:${nuevaHora.minute.toString().padLeft(2, '0')}.',
          category: NotificationCategory.Alarm,
          wakeUpScreen: true,
          fullScreenIntent: true,
          criticalAlert: true,
          payload: {
            'medicamentoId': medId.toString(),
            'notificationId': snoozeId.toString(),
            'slotIndex': slotIndex.toString(),
            'horaProgramada': horaProgramadaStr,
            'retrasado': 'true',
          },
        ),
        buildSchedule: (preciseAlarm) => NotificationCalendar(
          year: nuevaHora.year,
          month: nuevaHora.month,
          day: nuevaHora.day,
          hour: nuevaHora.hour,
          minute: nuevaHora.minute,
          second: nuevaHora.second,
          timeZone: timeZoneLocal,
          repeats: false,
          allowWhileIdle: true,
          preciseAlarm: preciseAlarm,
        ),
        actionButtons: _botonesAccionMedicamento(
          labelPosponer: 'Posponer 15 min más',
        ),
      );

      await _mostrarConfirmacion(
        titulo: 'Toma pospuesta',
        mensaje:
            'Nueva alarma a las ${nuevaHora.hour.toString().padLeft(2, '0')}:${nuevaHora.minute.toString().padLeft(2, '0')}.',
        mensajeVoz:
            'Toma pospuesta quince minutos, hasta las ${nuevaHora.hour.toString().padLeft(2, '0')} ${nuevaHora.minute.toString().padLeft(2, '0')}.',
      );
    } finally {
      _accionesEnCurso.remove(accionKey);
    }
  }

  static Future<void> _registrarNoTomada(
    int medId,
    int notificationId,
    String horaProgramadaStr,
  ) async {
    await VozService.detener();
    await _descartarNotificacionSegura(notificationId);
    _cerrarAlarmaAbiertaSiAplica(medId);

    final ahora = DateTime.now().toIso8601String();
    await DatabaseHelper.instance
        .registrarToma(medId, horaProgramadaStr, ahora, 'NO_TOMADA');

    try {
      final meds = await DatabaseHelper.instance.getMedicamentos();
      final medicamento = meds.firstWhere((m) => m.id == medId);
      final frecuencia =
          medicamento.frecuenciaHoras > 0 ? medicamento.frecuenciaHoras : 24;
      if (frecuencia > 24 || 24 % frecuencia != 0) {
        final horaAnterior =
            DateTime.tryParse(horaProgramadaStr) ?? DateTime.now();
        var proximaToma = horaAnterior.add(Duration(hours: frecuencia));
        while (proximaToma.isBefore(DateTime.now())) {
          proximaToma = proximaToma.add(Duration(hours: frecuencia));
        }
        await programarAlarmaMedicamento(
          idMedicamento: medId,
          nombreMedicamento: medicamento.nombre,
          horaProgramada: proximaToma,
          frecuenciaHoras: frecuencia,
        );
      }
    } catch (_) {}

    final context = MyApp.navigatorKey.currentContext;
    if (context != null && context.mounted) {
      try {
        await Provider.of<AppProvider>(context, listen: false).cargarDatos();
      } catch (_) {}
    }
  }

  // Escucha cuándo la notificación ya apareció en el teléfono.
  // Las alarmas críticas repiten la voz hasta 5 minutos sin re-notificar cada 10s.
  @pragma("vm:entry-point")
  static Future<void> onNotificationDisplayedMethod(
      ReceivedNotification receivedNotification) async {
    final payload = receivedNotification.payload ?? {};

    if (payload['tipo'] == 'sintoma_diario' ||
        receivedNotification.id == idRecordatorioSintomas ||
        receivedNotification.channelKey == 'symptom_channel') {
      await VozService.hablar(
        '¿Cómo te sentiste hoy? Es hora de registrar cómo te has sentido.',
      );
      return;
    }

    if (payload['tipo'] == 'recordatorio_cita') {
      final vozGuardada = (payload['mensajeVoz'] ?? '').trim();
      final textoVoz = vozGuardada.isNotEmpty
          ? vozGuardada
          : (payload['mensaje'] ?? 'Tienes una cita médica mañana.');
      await VozService.hablar(textoVoz);
      return;
    }

    if (payload['tipo'] == 'alarma_cita') {
      final mensaje = payload['mensaje'] ?? 'Tienes una cita médica próxima.';
      final vozGuardada = (payload['mensajeVoz'] ?? '').trim();
      final textoVoz = vozGuardada.isNotEmpty ? vozGuardada : mensaje;

      final payloadNormalizado = _normalizarPayload(payload)
        ..putIfAbsent(
          'notificationId',
          () => (receivedNotification.id ?? 0).toString(),
        );

      final context = MyApp.navigatorKey.currentContext;
      final puedeMostrarPantalla = context != null && context.mounted;

      registrarPayloadAlarma(payloadNormalizado);
      if (puedeMostrarPantalla) {
        unawaited(procesarAlarmaPendiente());
      } else {
        await VozService.hablarRepetido(
          textoVoz,
          intervalo: const Duration(seconds: 10),
          duracion: const Duration(minutes: 5),
        );
      }
      return;
    }

    if (payload.containsKey('medicamentoId')) {
      final medId = _extraerInt(payload['medicamentoId']);
      if (medId == null) return;

      final notificationId = receivedNotification.id ??
          _extraerInt(payload['notificationId']) ??
          medId;
      if (_timersSinRespuesta.containsKey(notificationId) ||
          _medIdEnPantalla == medId) {
        return;
      }

      final horaProgramadaStr = _resolverHoraProgramada(payload);
      final payloadNormalizado = _normalizarPayload(payload)
        ..['notificationId'] = notificationId.toString()
        ..['horaProgramada'] = horaProgramadaStr;

      _iniciarAlarmaSinRespuesta(
        medId: medId,
        notificationId: notificationId,
        horaProgramadaStr: horaProgramadaStr,
      );

      final context = MyApp.navigatorKey.currentContext;
      final puedeMostrarPantalla = context != null && context.mounted;

      // Abre la pantalla de alarma (o la encola si ya hay otra alarma en pantalla).
      registrarPayloadAlarma(payloadNormalizado);
      if (puedeMostrarPantalla) {
        unawaited(procesarAlarmaPendiente());
      } else {
        String nombreMedicamento = 'tu medicamento';
        try {
          final medicamentos = await DatabaseHelper.instance.getMedicamentos();
          final medicamento =
              medicamentos.firstWhere((med) => med.id == medId);
          nombreMedicamento = medicamento.nombre;
        } catch (_) {}

        await VozService.hablarRepetido(
          'Es hora de tomar tu medicamento: $nombreMedicamento.',
          intervalo: const Duration(seconds: 10),
          duracion: const Duration(minutes: 5),
        );
      }
    }
  }

  // 5. Escuchador de acciones en notificaciones
  @pragma("vm:entry-point")
  static Future<void> onActionReceivedMethod(
      ReceivedAction receivedAction) async {
    final payload = receivedAction.payload;

    // --- ACCIÓN: REDIRECCIÓN A SÍNTOMAS ---
    if (payload != null && payload['tipo'] == 'sintoma_diario') {
      await VozService.hablar('Es hora de registrar cómo te sentiste hoy.');
      final context = MyApp.navigatorKey.currentContext;
      if (context != null && context.mounted) {
        Provider.of<AppProvider>(context, listen: false).cambiarPestana(1);
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
      return;
    }

    // --- ALARMA DE CITA ---
    if (payload != null && payload['tipo'] == 'alarma_cita') {
      final payloadNormalizado = _normalizarPayload(payload)
        ..putIfAbsent(
          'notificationId',
          () => (receivedAction.id ?? 0).toString(),
        );

      if (!_mostrandoAlarma) {
        registrarPayloadAlarma(payloadNormalizado);
        unawaited(procesarAlarmaPendiente());
      }
      return;
    }

    // --- ACCIÓN: MEDICAMENTOS ---
    if (payload == null || !payload.containsKey('medicamentoId')) return;

    final medId = _extraerInt(payload['medicamentoId']);
    if (medId == null) return;

    final notificationId =
        receivedAction.id ?? _extraerInt(payload['notificationId']) ?? medId;
    final slotIndex = _extraerInt(payload['slotIndex']) ?? 0;
    final horaProgramadaStr = _resolverHoraProgramada(payload);
    final bool esRetrasado = payload['retrasado'] == 'true';

    if (receivedAction.buttonKeyPressed == 'TAKE_NOW') {
      await _confirmarTomaDesdeAlarma(
        medId: medId,
        notificationId: notificationId,
        horaProgramadaStr: horaProgramadaStr,
        esRetrasado: esRetrasado,
      );
    } else if (receivedAction.buttonKeyPressed == 'SNOOZE') {
      await _posponerTomaDesdeAlarma(
        medId: medId,
        notificationId: notificationId,
        slotIndex: slotIndex,
        horaProgramadaStr: horaProgramadaStr,
      );
    } else {
      if (_mostrandoAlarma && _medIdEnPantalla == medId) return;

      final payloadNormalizado = _normalizarPayload(payload)
        ..['notificationId'] = notificationId.toString()
        ..['horaProgramada'] = horaProgramadaStr;

      _iniciarAlarmaSinRespuesta(
        medId: medId,
        notificationId: notificationId,
        horaProgramadaStr: horaProgramadaStr,
      );

      registrarPayloadAlarma(payloadNormalizado);
      unawaited(procesarAlarmaPendiente());
    }
  }

  // ==========================================
  // PANTALLA DE ALARMA (cola sin bloqueos entre medicamentos)
  // ==========================================
  static final List<_PayloadAlarma> _colaAlarmasPendientes = [];
  static bool _mostrandoAlarma = false;
  static int? _medIdEnPantalla;
  static Route<dynamic>? _rutaAlarmaActual;

  static void _cerrarAlarmaAbiertaSiAplica(int medId) {
    if (_medIdEnPantalla != medId) return;
    final route = _rutaAlarmaActual;
    if (route == null || !route.isActive) return;
    final context = MyApp.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    if (route.isCurrent && navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  /// Guarda el payload de una alarma para mostrarla cuando exista navegación.
  static void registrarPayloadAlarma(Map<String, dynamic>? payload) {
    if (payload == null) return;
    final esAlarmaCita = payload['tipo'] == 'alarma_cita';
    final esMedicamento = payload.containsKey('medicamentoId');
    if (!esAlarmaCita && !esMedicamento) return;

    final nuevo = _normalizarPayload(payload);

    if (esMedicamento) {
      final medId = _extraerInt(nuevo['medicamentoId']);
      if (medId == null) return;
      if (_medIdEnPantalla == medId) return;
      final yaEnCola = _colaAlarmasPendientes.any(
        (p) => _extraerInt(p['medicamentoId']) == medId,
      );
      if (yaEnCola) return;
    } else {
      final notifId = _extraerInt(nuevo['notificationId']);
      final yaEnCola = _colaAlarmasPendientes.any(
        (p) =>
            p['tipo'] == 'alarma_cita' &&
            _extraerInt(p['notificationId']) == notifId,
      );
      if (yaEnCola) return;
    }

    _colaAlarmasPendientes.add(nuevo);
  }

  /// Si la app se abrió desde una notificación/alarma, recupera su contenido.
  static void registrarAccionInicial(ReceivedAction? accion) {
    if (accion?.payload == null) return;
    final payload = Map<String, dynamic>.from(accion!.payload!);
    if (accion.id != null) {
      payload.putIfAbsent('notificationId', () => accion.id.toString());
    }
    registrarPayloadAlarma(payload);
  }

  /// Muestra las alarmas pendientes en cola si la navegación ya está lista.
  static Future<void> procesarAlarmaPendiente() async {
    if (_mostrandoAlarma || _colaAlarmasPendientes.isEmpty) return;

    final context = MyApp.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;

    final payload = _colaAlarmasPendientes.removeAt(0);

    if (payload['tipo'] == 'alarma_cita') {
      await mostrarAlarmaCita(
        titulo: payload['titulo'] ?? 'Cita médica próxima',
        mensaje: payload['mensaje'] ?? 'Tienes una cita próxima.',
        mensajeVoz: payload['mensajeVoz'],
        notificationId: _extraerInt(payload['notificationId']),
      );
      return;
    }

    final medId = _extraerInt(payload['medicamentoId']);
    if (medId == null) {
      if (_colaAlarmasPendientes.isNotEmpty) {
        Future.microtask(procesarAlarmaPendiente);
      }
      return;
    }

    final notificationId = _extraerInt(payload['notificationId']) ?? medId;
    final slotIndex = _extraerInt(payload['slotIndex']) ?? 0;

    await mostrarAlarmaMedicamento(
      medId: medId,
      notificationId: notificationId,
      slotIndex: slotIndex,
      horaProgramadaStr: _resolverHoraProgramada(payload),
      esRetrasado: payload['retrasado'] == 'true',
    );
  }

  /// Muestra la pantalla de alarma de una cita médica.
  static Future<void> mostrarAlarmaCita({
    required String titulo,
    required String mensaje,
    String? mensajeVoz,
    int? notificationId,
  }) async {
    if (_mostrandoAlarma) return;
    final context = MyApp.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;

    final navigator = Navigator.of(context, rootNavigator: true);
    _mostrandoAlarma = true;
    _medIdEnPantalla = null;

    final textoVoz = (mensajeVoz != null && mensajeVoz.trim().isNotEmpty)
        ? mensajeVoz.trim()
        : mensaje;

    unawaited(
      VozService.hablarRepetido(
        textoVoz,
        intervalo: const Duration(seconds: 10),
        duracion: const Duration(minutes: 5),
      ),
    );

    final route = MaterialPageRoute<void>(
      builder: (_) => AlarmaScreen(
        titulo: titulo,
        mensaje: mensaje,
        tipo: 'cita',
        alTomar: () async {
          await VozService.detener();
          if (notificationId != null) {
            await _descartarNotificacionSegura(notificationId);
          }
        },
      ),
    );
    _rutaAlarmaActual = route;

    try {
      await navigator.push(route);
    } finally {
      _mostrandoAlarma = false;
      _rutaAlarmaActual = null;
      if (_colaAlarmasPendientes.isNotEmpty) {
        Future.microtask(procesarAlarmaPendiente);
      }
    }
  }

  /// Muestra la pantalla de alarma de un medicamento con sus acciones unificadas.
  static Future<void> mostrarAlarmaMedicamento({
    required int medId,
    int? notificationId,
    int slotIndex = 0,
    required String horaProgramadaStr,
    required bool esRetrasado,
  }) async {
    if (_mostrandoAlarma) return;
    final context = MyApp.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;

    final notifIdEfectivo = notificationId ?? medId;
    final navigator = Navigator.of(context, rootNavigator: true);
    _mostrandoAlarma = true;
    _medIdEnPantalla = medId;
    _medIdActivo = medId;

    try {
      String nombreMedicamento = 'tu medicamento';
      try {
        final medicamentos = await DatabaseHelper.instance.getMedicamentos();
        nombreMedicamento =
            medicamentos.firstWhere((med) => med.id == medId).nombre;
      } catch (_) {}

      if (_medIdEnPantalla != medId ||
          _accionesEnCurso.contains('toma_$medId')) {
        return;
      }

      unawaited(
        VozService.hablarRepetido(
          'Es hora de tomar tu medicamento: $nombreMedicamento.',
          intervalo: const Duration(seconds: 10),
          duracion: const Duration(minutes: 5),
        ),
      );

      final route = MaterialPageRoute<void>(
        builder: (_) => AlarmaScreen(
          titulo: '¡Hora de tu medicamento!',
          mensaje: 'Es hora de tomar: $nombreMedicamento',
          tipo: 'medicamento',
          alTomar: () async {
            await _confirmarTomaDesdeAlarma(
              medId: medId,
              notificationId: notifIdEfectivo,
              horaProgramadaStr: horaProgramadaStr,
              esRetrasado: esRetrasado,
            );
          },
          alPosponer: () async {
            await _posponerTomaDesdeAlarma(
              medId: medId,
              notificationId: notifIdEfectivo,
              slotIndex: slotIndex,
              horaProgramadaStr: horaProgramadaStr,
            );
          },
        ),
      );
      _rutaAlarmaActual = route;

      await navigator.push(route);
    } finally {
      _mostrandoAlarma = false;
      _medIdEnPantalla = null;
      _rutaAlarmaActual = null;
      if (_colaAlarmasPendientes.isNotEmpty) {
        Future.microtask(procesarAlarmaPendiente);
      }
    }
  }

  /// Devuelve los permisos de alarma que el usuario aún no ha concedido.
  static Future<List<NotificationPermission>> permisosAlarmaDenegados() async {
    const requeridos = [
      NotificationPermission.Alert,
      NotificationPermission.Sound,
      NotificationPermission.Vibration,
      NotificationPermission.PreciseAlarms,
      NotificationPermission.FullScreenIntent,
      NotificationPermission.CriticalAlert,
    ];
    try {
      final concedidos = await AwesomeNotifications().checkPermissionList(
        channelKey: 'medication_channel',
        permissions: requeridos,
      );
      return requeridos.where((p) => !concedidos.contains(p)).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Solicita los permisos necesarios para que la alarma tape la pantalla.
  static Future<bool> solicitarPermisosAlarma() async {
    try {
      final denegados = await permisosAlarmaDenegados();
      if (denegados.isEmpty) return true;
      return await AwesomeNotifications().requestPermissionToSendNotifications(
        permissions: denegados,
      );
    } catch (_) {
      return false;
    }
  }
}