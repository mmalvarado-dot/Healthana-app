import 'package:flutter/material.dart';
import '../database/database_helper.dart';
import '../models/medicamento_model.dart';
import '../models/sintoma_model.dart';
import '../models/cuidador_model.dart';
import '../models/cita_model.dart';
import '../services/notificaciones_service.dart';
import '../services/voz_service.dart';

class AppProvider extends ChangeNotifier {
  List<Medicamento> _medicamentos = [];
  List<Sintoma> _sintomas = [];

  // Línea simplificada para que no se borre al copiar y pegar
  List _historialTomas = [];

  List<CitaMedica> _citas = [];
  CuidadorConfig? _cuidadorConfig;
  bool _isLoading = false;

  int _pestanaActual = 0;

  // Getters
  List<Medicamento> get medicamentos => _medicamentos;
  List<Sintoma> get sintomas => _sintomas;

  // Línea simplificada
  List get historialTomas => _historialTomas;

  List<CitaMedica> get citas => _citas;
  CuidadorConfig? get cuidadorConfig => _cuidadorConfig;
  bool get isLoading => _isLoading;
  int get pestanaActual => _pestanaActual;

  void cambiarPestana(int nuevoIndice) {
    _pestanaActual = nuevoIndice;
    notifyListeners();
  }

  Future<void> cargarDatos() async {
    if (_isLoading) return;

    _isLoading = true;
    notifyListeners();

    try {
      _medicamentos = await DatabaseHelper.instance.getMedicamentos();
      _sintomas = await DatabaseHelper.instance.getSintomas();
      _cuidadorConfig = await DatabaseHelper.instance.getCuidadorConfig();
      _historialTomas = await DatabaseHelper.instance.getHistorialTomas();

      final citasData = await DatabaseHelper.instance.getCitas();
      _citas = citasData.map((c) => CitaMedica.fromMap(c)).toList();

      // Las notificaciones son secundarias: nunca bloquean la carga local.
      try {
        await NotificacionesService.programarRecordatorioDiarioSintomas();
      } catch (e) {
        debugPrint('No se pudo programar el recordatorio diario: $e');
      }

      bool huboCambios = false;
      final ahora = DateTime.now();

      for (var cita in _citas) {
        if (cita.repeticion != 'mensual') continue;

        final fechaCita = DateTime.tryParse(cita.fechaHora);
        if (fechaCita == null || !fechaCita.isBefore(ahora)) continue;

        final proximaFecha = DateTime(
          fechaCita.year,
          fechaCita.month + 1,
          fechaCita.day,
          fechaCita.hour,
          fechaCita.minute,
        );

        final nuevaCita = CitaMedica(
          titulo: cita.titulo,
          medico: cita.medico,
          lugar: cita.lugar,
          notas: cita.notas,
          fechaHora: proximaFecha.toIso8601String(),
          repeticion: 'mensual',
        );

        final nuevoId =
            await DatabaseHelper.instance.insertCita(nuevaCita.toMap());

        if (proximaFecha.isAfter(ahora)) {
          try {
            await NotificacionesService.programarRecordatorioCita(
              idCita: nuevoId,
              titulo: nuevaCita.titulo,
              medico: nuevaCita.medico,
              lugar: nuevaCita.lugar,
              notas: nuevaCita.notas,
              fechaHoraCita: proximaFecha,
            );
          } catch (e) {
            debugPrint('No se pudo programar la cita: $e');
          }
        }

        final citaViejaActualizada = CitaMedica(
          id: cita.id,
          titulo: cita.titulo,
          medico: cita.medico,
          lugar: cita.lugar,
          notas: cita.notas,
          fechaHora: cita.fechaHora,
          repeticion: 'ninguna',
        );
        await DatabaseHelper.instance.updateCita(citaViejaActualizada.toMap());

        huboCambios = true;
      }

      if (huboCambios) {
        final citasActualizadas = await DatabaseHelper.instance.getCitas();
        _citas = citasActualizadas.map((c) => CitaMedica.fromMap(c)).toList();
      }
    } catch (e, stackTrace) {
      debugPrint('Error cargando datos locales: $e');
      debugPrint('$stackTrace');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> verificarPin(String pinIngresado) async {
    return await DatabaseHelper.instance.verificarPin(pinIngresado);
  }

  Future<void> cambiarPin(String nuevoPin) async {
    await DatabaseHelper.instance.actualizarPin(nuevoPin);
    await cargarDatos();
  }

  Future<void> actualizarConfiguracion(CuidadorConfig nuevaConfig) async {
    final configConSync = nuevaConfig.copyWith(
      updatedAt: DateTime.now(),
      isDirty: true,
    );

    await DatabaseHelper.instance.actualizarCuidadorConfig(configConSync);

    _cuidadorConfig = await DatabaseHelper.instance.getCuidadorConfig();
    notifyListeners();
  }

  Future<void> registrarTomaMedicamento(int medicamentoId,
      {String estado = 'TOMADO_A_TIEMPO', String? horaProgramada}) async {
    // Si la alarma estaba sonando, detener la voz al confirmar la toma.
    await VozService.detener();

    final ahora = DateTime.now().toIso8601String();
    final horaProg = horaProgramada ?? ahora;

    await DatabaseHelper.instance.registrarToma(
      medicamentoId,
      horaProg,
      ahora,
      estado,
    );

    final medIndex = _medicamentos.indexWhere((m) => m.id == medicamentoId);
    if (medIndex != -1) {
      final med = _medicamentos[medIndex];
      if (med.inventarioActual > 0) {
        await DatabaseHelper.instance
            .actualizarInventario(med.id!, med.inventarioActual - 1);
      }
    }

    await cargarDatos();
  }

  Future<void> guardarSintoma({
    required int caritaId,
    String? audioPath,
    String? transcripcion,
  }) async {
    final nuevoSintoma = Sintoma(
      caritaId: caritaId,
      audioPath: audioPath,
      transcripcionTexto: transcripcion,
      fechaHora: DateTime.now().toIso8601String(),
    );
    await DatabaseHelper.instance.insertSintoma(nuevoSintoma);
    await cargarDatos();
  }

  Future<int> agregarMedicamento(Medicamento med) async {
    final ahora = DateTime.now();
    final medConSync = med.copyWith(
      updatedAt: ahora,
      isDirty: true,
    );
    final idInsertado =
        await DatabaseHelper.instance.insertMedicamento(medConSync);
    await cargarDatos();
    return idInsertado;
  }

  Future<void> actualizarMedicamento(Medicamento med) async {
    final medConSync = med.copyWith(
      updatedAt: DateTime.now(),
      isDirty: true,
    );
    await DatabaseHelper.instance.updateMedicamento(medConSync);
    await cargarDatos();
  }

  Future<void> cambiarEstadoMedicamento(int id, bool activar) async {
    final medIndex = _medicamentos.indexWhere((m) => m.id == id);
    if (medIndex != -1) {
      final med = _medicamentos[medIndex];
      final medActualizado = med.copyWith(
        estadoActivo: activar ? 1 : 0,
        updatedAt: DateTime.now(),
        isDirty: true,
      );
      await DatabaseHelper.instance.updateMedicamento(medActualizado);
    }
    await cargarDatos();
  }

  Future<void> eliminarMedicamento(int id) async {
    final medIndex = _medicamentos.indexWhere((m) => m.id == id);
    if (medIndex != -1) {
      final med = _medicamentos[medIndex];
      final medBorrado = med.copyWith(
        isDeleted: true,
        isDirty: true,
        updatedAt: DateTime.now(),
      );
      await DatabaseHelper.instance
          .updateMedicamento(medBorrado); // Soft delete
    }
    await cargarDatos();
  }

  Future<void> agregarCita(CitaMedica cita) async {
    final ahora = DateTime.now();
    final citaConSync = cita.copyWith(
      updatedAt: ahora,
      isDirty: true,
    );
    final idInsertado =
        await DatabaseHelper.instance.insertCita(citaConSync.toMap());

    final fechaCita = DateTime.tryParse(cita.fechaHora);
    if (fechaCita != null && fechaCita.isAfter(DateTime.now())) {
      try {
        await NotificacionesService.programarRecordatorioCita(
          idCita: idInsertado,
          titulo: cita.titulo,
          medico: cita.medico,
          lugar: cita.lugar,
          notas: cita.notas,
          fechaHoraCita: fechaCita,
        );
      } catch (e) {
        debugPrint('No se pudo programar la cita: $e');
      }
    }
    await cargarDatos();
  }

  Future<void> actualizarCita(CitaMedica cita) async {
    final citaConSync = cita.copyWith(
      updatedAt: DateTime.now(),
      isDirty: true,
    );
    await DatabaseHelper.instance.updateCita(citaConSync.toMap());

    final fechaCita = DateTime.tryParse(cita.fechaHora);
    if (cita.id != null && fechaCita != null && fechaCita.isAfter(DateTime.now())) {
      try {
        await NotificacionesService.programarRecordatorioCita(
          idCita: cita.id!,
          titulo: cita.titulo,
          medico: cita.medico,
          lugar: cita.lugar,
          notas: cita.notas,
          fechaHoraCita: fechaCita,
        );
      } catch (e) {
        debugPrint('No se pudo actualizar la alarma de la cita: $e');
      }
    }
    await cargarDatos();
  }

  Future<void> eliminarCita(int id) async {
    final citaIndex = _citas.indexWhere((c) => c.id == id);
    if (citaIndex != -1) {
      final cita = _citas[citaIndex];
      final citaBorrada = cita.copyWith(
        isDeleted: true,
        isDirty: true,
        updatedAt: DateTime.now(),
      );
      await DatabaseHelper.instance
          .updateCita(citaBorrada.toMap()); // Soft delete
      try {
        await NotificacionesService.cancelarRecordatorioCita(id);
      } catch (_) {}
    }
    await cargarDatos();
  }
}