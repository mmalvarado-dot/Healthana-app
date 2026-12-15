import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../database/database_helper.dart';
import '../providers/app_provider.dart';
import '../main.dart';
import '../screens/alarma_screen.dart';
import 'voz_service.dart';

class NotificacionesService {
  static const int idRecordatorioSintomas = 88888;

  // 1. Programar la alarma inicial o siguiente toma de un medicamento
  static Future<void> programarAlarmaMedicamento({
    required int idMedicamento,
    required String nombreMedicamento,
    required DateTime horaProgramada,
  }) async {
    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: idMedicamento,
        channelKey: 'medication_channel',
        title: '¡Hora de tu medicina!',
        body: 'Es hora de tomar: $nombreMedicamento',
        category: NotificationCategory.Alarm,
        wakeUpScreen: true,
        fullScreenIntent: true,
        criticalAlert: true,
        payload: {
          'medicamentoId': idMedicamento.toString(),
          'horaProgramada': horaProgramada.toIso8601String(),
          'retrasado': 'false',
        },
      ),
      schedule: NotificationCalendar.fromDate(date: horaProgramada),
      actionButtons: [
        NotificationActionButton(
          key: 'TAKE_NOW',
          label: 'Tomar Ahora',
          color: Colors.green,
          autoDismissible: true,
          actionType: ActionType.SilentAction,
        ),
        NotificationActionButton(
          key: 'SNOOZE',
          label: 'Posponer 15 min',
          color: Colors.orange,
          autoDismissible: true,
          actionType: ActionType.SilentAction,
        ),
      ],
    );
  }

  // 2. Cancelar la alarma de un medicamento
  static Future<void> cancelarAlarmaMedicamento(int idMedicamento) async {
    await AwesomeNotifications().cancel(idMedicamento);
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

  // 3. Programar recordatorios para Citas Médicas
  static Future<void> programarRecordatorioCita({
    required int idCita,
    required String titulo,
    required DateTime fechaHoraCita,
  }) async {
    final recordatorio24h = fechaHoraCita.subtract(const Duration(hours: 24));
    if (recordatorio24h.isAfter(DateTime.now())) {
      await AwesomeNotifications().createNotification(
        content: NotificationContent(
          id: idCita * 10,
          channelKey: 'appointment_channel',
          title: 'Cita Médica Mañana 📅',
          body:
              'Mañana tienes la cita: $titulo a las ${fechaHoraCita.hour.toString().padLeft(2, '0')}:${fechaHoraCita.minute.toString().padLeft(2, '0')}.',
          category: NotificationCategory.Reminder,
          payload: {
            'tipo': 'recordatorio_cita',
            'titulo': titulo,
            'mensaje':
                'Mañana tienes la cita: $titulo a las ${fechaHoraCita.hour.toString().padLeft(2, '0')}:${fechaHoraCita.minute.toString().padLeft(2, '0')}.',
          },
        ),
        schedule: NotificationCalendar.fromDate(date: recordatorio24h),
      );
    }

    final recordatorio2h = fechaHoraCita.subtract(const Duration(hours: 2));
    if (recordatorio2h.isAfter(DateTime.now())) {
      await AwesomeNotifications().createNotification(
        content: NotificationContent(
          id: (idCita * 10) + 1,
          channelKey: 'appointment_channel',
          title: 'Cita Médica Próxima 🚨',
          body: 'En 2 horas tienes la cita: $titulo. ¡Prepárate!',
          category: NotificationCategory.Alarm,
          wakeUpScreen: true,
          fullScreenIntent: true,
          criticalAlert: true,
          payload: {
            'tipo': 'alarma_cita',
            'titulo': titulo,
            'mensaje': 'En 2 horas tienes la cita: $titulo.',
          },
        ),
        schedule: NotificationCalendar.fromDate(date: recordatorio2h),
      );
    }
  }

  // 4. Programar Recordatorio Diario para Síntomas
  static Future<void> programarRecordatorioDiario({
    required int hora,
    required int minuto,
  }) async {
    await cancelarRecordatorioDiario();

    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: idRecordatorioSintomas,
        channelKey: 'symptom_channel',
        title: '¿Cómo te sentiste hoy? 😊',
        body:
            'Tómate un segundo para registrar cómo te has sentido. ¡Tu salud es importante!',
        category: NotificationCategory.Reminder,
        payload: {
          'tipo': 'sintoma_diario',
        },
      ),
      schedule: NotificationCalendar(
        hour: hora,
        minute: minuto,
        second: 0,
        millisecond: 0,
        repeats: true,
      ),
    );
  }

  static Future<void> programarRecordatorioDiarioSintomas() async {
    await programarRecordatorioDiario(hora: 20, minuto: 0);
  }

  static Future<void> cancelarRecordatorioDiario() async {
    await AwesomeNotifications().cancel(idRecordatorioSintomas);
  }

  static Future<void> _procesarTomaMedicamento(
    int medId,
    String horaProgramadaStr,
    bool esRetrasado,
  ) async {
    await VozService.detener();
    // La alarma ya no aplica: quita la notificación para que no quede sonando.
    await AwesomeNotifications().cancel(medId);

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

      final horaAnterior =
          DateTime.tryParse(horaProgramadaStr) ?? DateTime.now();
      final frecuencia =
          medicamento.frecuenciaHoras > 0 ? medicamento.frecuenciaHoras : 24;
      var proximaToma = horaAnterior.add(Duration(hours: frecuencia));
      // Nunca programar en el pasado: avanzar hasta la próxima hora futura.
      while (proximaToma.isBefore(DateTime.now())) {
        proximaToma = proximaToma.add(Duration(hours: frecuencia));
      }

      await programarAlarmaMedicamento(
        idMedicamento: medId,
        nombreMedicamento: medicamento.nombre,
        horaProgramada: proximaToma,
      );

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
  }

  static Future<void> _procesarPosponerMedicamento(
    int medId,
    String horaProgramadaStr,
  ) async {
    await VozService.detener();

    final nuevaHora = DateTime.now().add(const Duration(minutes: 15));

    await AwesomeNotifications().createNotification(
      content: NotificationContent(
        id: medId,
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
          'horaProgramada': horaProgramadaStr,
          'retrasado': 'true',
        },
      ),
      schedule: NotificationCalendar.fromDate(date: nuevaHora),
      actionButtons: [
        NotificationActionButton(
            key: 'TAKE_NOW', label: 'Tomar Ahora', color: Colors.green),
        NotificationActionButton(
            key: 'SNOOZE', label: 'Posponer 15 min más', color: Colors.orange),
      ],
    );

    await _mostrarConfirmacion(
      titulo: 'Toma pospuesta',
      mensaje:
          'Nueva alarma a las ${nuevaHora.hour.toString().padLeft(2, '0')}:${nuevaHora.minute.toString().padLeft(2, '0')}.',
      mensajeVoz:
          'Toma pospuesta quince minutos, hasta las ${nuevaHora.hour.toString().padLeft(2, '0')} ${nuevaHora.minute.toString().padLeft(2, '0')}.',
    );
  }

  // Escucha cuándo la notificación ya apareció en el teléfono.
  // Las alarmas críticas repiten la voz hasta 5 minutos.
  @pragma("vm:entry-point")
  static Future<void> onNotificationDisplayedMethod(
      ReceivedNotification receivedNotification) async {
    final payload = receivedNotification.payload ?? {};

    if (payload['tipo'] == 'sintoma_diario') {
      await VozService.hablar('Es hora de registrar cómo te sentiste hoy.');
      return;
    }

    if (payload['tipo'] == 'recordatorio_cita') {
      final titulo = payload['titulo'] ?? 'Cita médica mañana';
      final mensaje = payload['mensaje'] ?? 'Tienes una cita mañana.';
      await VozService.hablar('$titulo. $mensaje');
      return;
    }

    if (payload['tipo'] == 'alarma_cita') {
      final titulo = payload['titulo'] ?? 'Cita médica próxima';
      final mensaje = payload['mensaje'] ?? 'Tienes una cita próxima.';
      await VozService.hablarRepetido(
        '$titulo. $mensaje',
        intervalo: const Duration(seconds: 10),
        duracion: const Duration(minutes: 5),
      );

      // Abre la pantalla de alarma aunque el usuario no toque la notificación.
      registrarPayloadAlarma(payload);
      await procesarAlarmaPendiente();
      return;
    }

    if (payload.containsKey('medicamentoId')) {
      final medId = int.tryParse(payload['medicamentoId']?.toString() ?? '');
      String nombreMedicamento = 'tu medicamento';

      if (medId != null) {
        try {
          final medicamentos = await DatabaseHelper.instance.getMedicamentos();
          final medicamento = medicamentos.firstWhere((med) => med.id == medId);
          nombreMedicamento = medicamento.nombre;
        } catch (_) {}
      }

      await VozService.hablarRepetido(
        'Es hora de tomar tu medicamento: $nombreMedicamento.',
        intervalo: const Duration(seconds: 10),
        duracion: const Duration(minutes: 5),
      );

      // Abre la pantalla de alarma aunque el usuario no toque la notificación.
      registrarPayloadAlarma(payload);
      await procesarAlarmaPendiente();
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
      if (context != null) {
        Provider.of<AppProvider>(context, listen: false).cambiarPestana(1);
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
      return;
    }

    // --- ALARMA DE CITA ---
    if (payload != null && payload['tipo'] == 'alarma_cita') {
      final titulo = payload['titulo'] ?? 'Cita médica próxima';
      final mensaje = payload['mensaje'] ?? 'Tienes una cita próxima.';

      await VozService.hablarRepetido(
        '$titulo. $mensaje',
        intervalo: const Duration(seconds: 10),
        duracion: const Duration(minutes: 5),
      );

      registrarPayloadAlarma(payload);
      await procesarAlarmaPendiente();
      return;
    }

    // --- ACCIÓN: MEDICAMENTOS ---
    if (payload == null || !payload.containsKey('medicamentoId')) return;

    final medId = int.tryParse(payload['medicamentoId'] ?? '');
    if (medId == null) return;

    final String horaProgramadaStr =
        payload['horaProgramada'] ?? DateTime.now().toIso8601String();
    final bool esRetrasado = payload['retrasado'] == 'true';

    if (receivedAction.buttonKeyPressed == 'TAKE_NOW') {
      await _procesarTomaMedicamento(
        medId,
        horaProgramadaStr,
        esRetrasado,
      );
    } else if (receivedAction.buttonKeyPressed == 'SNOOZE') {
      await _procesarPosponerMedicamento(
        medId,
        horaProgramadaStr,
      );
    } else {
      String nombreMedicamento = 'tu medicamento';
      try {
        final medicamentos = await DatabaseHelper.instance.getMedicamentos();
        final medicamento = medicamentos.firstWhere((med) => med.id == medId);
        nombreMedicamento = medicamento.nombre;
      } catch (_) {}

      await VozService.hablarRepetido(
        'Es hora de tomar tu medicamento: $nombreMedicamento.',
        intervalo: const Duration(seconds: 10),
        duracion: const Duration(minutes: 5),
      );

      registrarPayloadAlarma(payload);
      await procesarAlarmaPendiente();
    }
  }

  // ==========================================
  // PANTALLA DE ALARMA (a prueba de arranque en frío)
  // ==========================================
  static Map<String, String>? _alarmaPendiente;
  static bool _mostrandoAlarma = false;

  /// Guarda el payload de una alarma para mostrarla cuando exista navegación.
  static void registrarPayloadAlarma(Map<String, dynamic>? payload) {
    if (payload == null) return;
    final esAlarmaCita = payload['tipo'] == 'alarma_cita';
    final esMedicamento = payload.containsKey('medicamentoId');
    if (!esAlarmaCita && !esMedicamento) return;

    _alarmaPendiente = payload.cast<String, String>();
  }

  /// Si la app se abrió desde una notificación/alarma, recupera su contenido.
  static void registrarAccionInicial(ReceivedAction? accion) {
    if (accion?.payload == null) return;
    registrarPayloadAlarma(accion!.payload!);
  }

  /// Muestra la pantalla de alarma pendiente si la navegación ya está lista.
  static Future<void> procesarAlarmaPendiente() async {
    final payload = _alarmaPendiente;
    if (payload == null) return;

    final context = MyApp.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;

    _alarmaPendiente = null;

    if (payload['tipo'] == 'alarma_cita') {
      await mostrarAlarmaCita(
        titulo: payload['titulo'] ?? 'Cita médica próxima',
        mensaje: payload['mensaje'] ?? 'Tienes una cita próxima.',
      );
      return;
    }

    final medId = int.tryParse(payload['medicamentoId'] ?? '');
    if (medId == null) return;

    await mostrarAlarmaMedicamento(
      medId: medId,
      horaProgramadaStr:
          payload['horaProgramada'] ?? DateTime.now().toIso8601String(),
      esRetrasado: payload['retrasado'] == 'true',
    );
  }

  /// Muestra la pantalla de alarma de una cita médica.
  static Future<void> mostrarAlarmaCita({
    required String titulo,
    required String mensaje,
  }) async {
    if (_mostrandoAlarma) return;
    final context = MyApp.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;

    final navigator = Navigator.of(context, rootNavigator: true);
    _mostrandoAlarma = true;
    try {
      await navigator.push(
        MaterialPageRoute(
          builder: (_) => AlarmaScreen(
            titulo: titulo,
            mensaje: mensaje,
            tipo: 'cita',
          ),
        ),
      );
    } finally {
      _mostrandoAlarma = false;
    }
  }

  /// Muestra la pantalla de alarma de un medicamento con sus acciones.
  static Future<void> mostrarAlarmaMedicamento({
    required int medId,
    required String horaProgramadaStr,
    required bool esRetrasado,
  }) async {
    if (_mostrandoAlarma) return;
    final context = MyApp.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;

    String nombreMedicamento = 'tu medicamento';
    try {
      final medicamentos = await DatabaseHelper.instance.getMedicamentos();
      nombreMedicamento =
          medicamentos.firstWhere((med) => med.id == medId).nombre;
    } catch (_) {}

    final navigator = Navigator.of(context, rootNavigator: true);
    _mostrandoAlarma = true;
    try {
      await navigator.push(
        MaterialPageRoute(
          builder: (_) => AlarmaScreen(
            titulo: '¡Hora de tu medicamento!',
            mensaje: 'Es hora de tomar: $nombreMedicamento',
            tipo: 'medicamento',
            alTomar: () async {
              await _procesarTomaMedicamento(
                medId,
                horaProgramadaStr,
                esRetrasado,
              );
              if (navigator.canPop()) navigator.pop();
            },
            alPosponer: () async {
              await _procesarPosponerMedicamento(medId, horaProgramadaStr);
              if (navigator.canPop()) navigator.pop();
            },
          ),
        ),
      );
    } finally {
      _mostrandoAlarma = false;
    }
  }

  /// Devuelve los permisos de alarma que el usuario aún no ha concedido.
  static Future<List<NotificationPermission>> permisosAlarmaDenegados() async {
    try {
      return await AwesomeNotifications().checkPermissionList(
        channelKey: 'medication_channel',
        permissions: const [
          NotificationPermission.Alert,
          NotificationPermission.Sound,
          NotificationPermission.Vibration,
          NotificationPermission.PreciseAlarms,
          NotificationPermission.FullScreenIntent,
          NotificationPermission.CriticalAlert,
        ],
      );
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
