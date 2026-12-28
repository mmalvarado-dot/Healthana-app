/// Utilidades compartidas por la pantalla de Historial, Inicio y el PDF.
/// Guárdalo en: lib/utils/registro_utils.dart

class CaritaUtils {
  /// 1 = Muy bien ... 5 = Muy mal (mismo orden que la pantalla de síntomas)
  static String etiqueta(int caritaId) {
    switch (caritaId) {
      case 1:
        return 'Muy bien';
      case 2:
        return 'Bien';
      case 3:
        return 'Regular';
      case 4:
        return 'Mal';
      case 5:
        return 'Muy mal';
      default:
        return 'Registrado';
    }
  }
}

class TomaUtils {
  /// Minutos de margen para considerar una toma "a tiempo"
  /// (coincide con el posponer de 15 min).
  static const int toleranciaMin = 15;

  static const List<String> _llavesReal = [
    'fecha_hora_real',
    'hora_real',
    'fecha_real',
  ];

  static const List<String> _llavesProgramada = [
    'fecha_hora_programada',
    'hora_programada',
    'fecha_programada',
    'fecha_hora_prog',
    'hora_prevista',
    'programada',
    'horario',
    'hora_toma',
  ];

  static bool _tieneValor(dynamic v) =>
      v != null && v.toString().trim().isNotEmpty;

  static dynamic _valor(dynamic toma, List<String> llaves) {
    if (toma is! Map) return null;
    for (final k in llaves) {
      final v = toma[k];
      if (_tieneValor(v)) return v;
    }
    return null;
  }

  /// Busca una columna cuyo nombre contenga alguna de las palabras (si no se
  /// encontró por nombre exacto), ignorando las que contengan palabras excluidas.
  static dynamic _valorParecido(
    dynamic toma,
    List<String> contiene, {
    List<String> excluye = const [],
  }) {
    if (toma is! Map) return null;
    for (final entry in toma.entries) {
      final k = entry.key.toString().toLowerCase();
      if (!contiene.any((p) => k.contains(p))) continue;
      if (excluye.any((p) => k.contains(p))) continue;
      if (_tieneValor(entry.value)) return entry.value;
    }
    return null;
  }

  /// Texto con las columnas que llegan en una toma (para depurar).
  static String diagnostico(dynamic toma) {
    if (toma is! Map) return 'no es Map: ${toma.runtimeType}';
    return toma.entries.map((e) => '${e.key}=${e.value}').join(' | ');
  }

  /// Hora en que realmente se tomó (null si no se registró).
  static DateTime? real(dynamic toma) {
    final v = _valor(toma, _llavesReal) ??
        _valorParecido(toma, ['real', 'tomad', 'confirm'],
            excluye: ['estado', 'program']);
    if (v == null) return null;
    return DateTime.tryParse(v.toString().trim())?.toLocal();
  }

  /// Hora en que correspondía tomarla.
  /// Acepta fecha completa o solo "HH:mm" (en ese caso usa el día de la toma real).
  static DateTime? programada(dynamic toma) {
    final v = _valor(toma, _llavesProgramada) ??
        _valorParecido(
            toma, ['program', 'prev', 'agend', 'esperad', 'asignad']) ??
        _valorParecido(toma, ['hora', 'fecha', 'horario'],
            excluye: ['real', 'tomad', 'registro', 'creac', 'estado']);
    if (v == null) return null;
    final texto = v.toString().trim();

    final iso = DateTime.tryParse(texto);
    if (iso != null) return iso.toLocal();

    final m =
        RegExp(r'(\d{1,2})[:.]?(\d{2})?\s*(AM|PM|am|pm)?').firstMatch(texto);
    final r = real(toma);
    if (m != null && r != null) {
      var hora = int.tryParse(m.group(1) ?? '') ?? r.hour;
      final minuto = int.tryParse(m.group(2) ?? '0') ?? 0;
      final periodo = m.group(3)?.toLowerCase();

      if (periodo == 'pm' && hora < 12) hora += 12;
      if (periodo == 'am' && hora == 12) hora = 0;

      return DateTime(
        r.year,
        r.month,
        r.day,
        hora,
        minuto,
      );
    }
    return null;
  }

  /// Fecha para saber a qué mes o día pertenece la toma.
  static DateTime? fechaReferencia(dynamic toma) =>
      programada(toma) ?? real(toma);

  /// true si la toma quedó marcada como NO_TOMADA o no tiene hora real.
  static bool esNoTomada(dynamic toma) {
    if (toma is Map) {
      final estado = (toma['estado'] ?? '').toString().trim().toUpperCase();
      if (estado == 'NO_TOMADA') return true;
    }
    return real(toma) == null;
  }

  /// Minutos de retraso respecto a la hora programada.
  /// 0 si se tomó a la hora o antes. null si no se tomó o faltan datos.
  static int? retrasoMinutos(dynamic toma) {
    if (esNoTomada(toma)) return null;
    final r = real(toma);
    final p = programada(toma);
    if (r == null || p == null) return null;
    final diff = r.difference(p).inMinutes;
    return diff < 0 ? 0 : diff;
  }

  /// true si la toma se hizo a tiempo.
  /// 1) Si es NO_TOMADA, siempre es false.
  /// 2) Si existe 'estado', se respeta.
  /// 3) Si no hay estado, se calcula con el retraso.
  /// 4) Si no hay ninguno, se considera a tiempo solo si hay hora real.
  static bool esATiempo(dynamic toma) {
    if (esNoTomada(toma)) return false;
    if (toma is Map) {
      final estado = (toma['estado'] ?? '').toString().trim().toUpperCase();
      if (estado.isNotEmpty) return estado == 'TOMADO_A_TIEMPO';
    }
    final retraso = retrasoMinutos(toma);
    if (retraso != null) return retraso <= toleranciaMin;
    return real(toma) != null;
  }

  /// 0 = a tiempo, 1 = con retraso, 2 = no tomada
  static int categoria(dynamic toma) {
    if (esNoTomada(toma)) return 2;
    if (esATiempo(toma)) return 0;
    return 1;
  }

  /// Gravedad del retraso:
  /// 0 = sin retraso, 1 = leve (hasta 30 min), 2 = moderado (hasta 60 min),
  /// 3 = importante (más de 60 min), 4 = no tomada
  static int nivelRetraso(dynamic toma) {
    if (esNoTomada(toma)) return 4;
    final m = retrasoMinutos(toma);
    if (m == null) return esATiempo(toma) ? 0 : 1;
    if (m <= toleranciaMin && esATiempo(toma)) return 0;
    if (m <= 30) return 1;
    if (m <= 60) return 2;
    return 3;
  }

  /// Largo de la barra de retraso (0.0 a 1.0). 2 horas = barra completa.
  static double fraccionRetraso(dynamic toma, {int maximoMin = 120}) {
    if (esNoTomada(toma)) return 0;
    final m = retrasoMinutos(toma);
    if (m == null || m <= 0) return 0;
    return (m / maximoMin).clamp(0.0, 1.0).toDouble();
  }

  /// Ej: "+15 min", "+1 h 20 min", "A tiempo", "No tomada".
  static String textoRetraso(dynamic toma) {
    if (esNoTomada(toma)) return 'No tomada';
    final r = real(toma);
    if (r == null) return 'No tomada';
    final m = retrasoMinutos(toma);
    if (m == null) return 'Tomada ${hora(r)}';
    if (m <= 0) return 'A tiempo';
    return '+${duracion(m)}';
  }

  static String duracion(int minutos) {
    if (minutos < 60) return '$minutos min';
    if (minutos < 1440) {
      final h = minutos ~/ 60;
      final min = minutos % 60;
      return min == 0 ? '$h h' : '$h h $min min';
    }
    final d = minutos ~/ 1440;
    final h = (minutos % 1440) ~/ 60;
    return h == 0 ? '$d d' : '$d d $h h';
  }

  static String hora(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  static String formatoFechaHora(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} ${hora(d)}';
}