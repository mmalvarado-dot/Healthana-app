import 'dart:typed_data';
import 'package:flutter/material.dart'
    show BuildContext, ScaffoldMessenger, SnackBar, Text, Colors, Duration, Navigator, MaterialPageRoute;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../utils/registro_utils.dart';
import 'pdf_vista_previa_screen.dart';

class PdfService {
  static const List<String> _meses = [
    'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
    'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
  ];

  static String _periodo(DateTime? mes) =>
      mes == null ? '' : '${_meses[mes.month - 1]} ${mes.year}';

  /// Genera el PDF y abre una vista previa con botones para compartir o guardar.
  static Future<void> generarYCompartirPDF({
    required dynamic config,
    required List<dynamic> historialTomas,
    List<dynamic> sintomas = const [],
    DateTime? mes,
    BuildContext? context,
  }) async {
    try {
      final bytes = await _construirPdf(
        config: config,
        historialTomas: historialTomas,
        sintomas: sintomas,
        mes: mes,
      );

      final periodo = _periodo(mes);
      final sufijo = periodo.isEmpty ? '' : '_${periodo.replaceAll(' ', '_')}';
      final nombreArchivo = 'Reporte_HEALTHANA$sufijo.pdf';

      if (context != null && context.mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PdfVistaPreviaScreen(
              bytes: bytes,
              nombreArchivo: nombreArchivo,
            ),
          ),
        );
      } else {
        // Sin pantalla disponible: abre directamente el menú de compartir
        await Printing.sharePdf(bytes: bytes, filename: nombreArchivo);
      }
    } catch (e) {
      if (context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al generar el PDF: $e'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 6),
          ),
        );
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Colores
  // ---------------------------------------------------------------------------

  static PdfColor _colorNivel(int nivel) {
    switch (nivel) {
      case 0: return PdfColors.green700;
      case 1: return PdfColors.amber800;
      case 2: return PdfColors.orange800;
      case 3: return PdfColors.red600;
      default: return PdfColors.red900;
    }
  }

  static PdfColor _colorCarita(int id) {
    switch (id) {
      case 1: return PdfColors.teal700;
      case 2: return PdfColors.green600;
      case 3: return PdfColors.amber800;
      case 4: return PdfColors.deepOrange700;
      case 5: return PdfColors.red800;
      default: return PdfColors.grey600;
    }
  }

  // ---------------------------------------------------------------------------
  // Construcción del documento
  // ---------------------------------------------------------------------------

  static Future<Uint8List> _construirPdf({
    required dynamic config,
    required List<dynamic> historialTomas,
    required List<dynamic> sintomas,
    DateTime? mes,
  }) async {
    final pdf = pw.Document();
    final fontRegular = pw.Font.helvetica();
    final fontBold = pw.Font.helveticaBold();

    final fechaActual = DateTime.now();
    final fechaFormateada =
        '${fechaActual.day.toString().padLeft(2, '0')}/${fechaActual.month.toString().padLeft(2, '0')}/${fechaActual.year}';
    final periodo = _periodo(mes);

    // Ejecuta f y devuelve null si el campo no existe
    dynamic safe(dynamic Function() f) {
      try {
        return f();
      } catch (_) {
        return null;
      }
    }

    String getCampo(dynamic obj, List<String> llaves, String defecto) {
      if (obj == null) return defecto;
      if (obj is Map) {
        for (var k in llaves) {
          if (obj[k] != null && obj[k].toString().trim().isNotEmpty) {
            return obj[k].toString().trim();
          }
        }
      } else {
        for (var k in llaves) {
          dynamic val;
          if (k == 'nombrePaciente') val = safe(() => obj.nombrePaciente);
          else if (k == 'edadPaciente') val = safe(() => obj.edadPaciente);
          else if (k == 'tipoSangre') val = safe(() => obj.tipoSangre);
          else if (k == 'contactoNombre') val = safe(() => obj.contactoNombre);
          else if (k == 'contactoTelefono') val = safe(() => obj.contactoTelefono);
          else if (k == 'notasMedicas') val = safe(() => obj.notasMedicas);
          if (val != null && val.toString().trim().isNotEmpty) return val.toString().trim();
        }
      }
      return defecto;
    }

    final nombre = getCampo(config, ['nombrePaciente', 'nombre'], 'Paciente');
    final edad = getCampo(config, ['edadPaciente', 'edad'], '--');
    final sangre = getCampo(config, ['tipoSangre', 'sangre'], '--');
    final contactoNom = getCampo(config, ['contactoNombre', 'contacto'], 'Sin registrar');
    final contactoTel = getCampo(config, ['contactoTelefono', 'telefono'], 'Sin registrar');
    final notas = getCampo(config, ['notasMedicas', 'notas'], 'Sin observaciones.');

    // ----------------------------------------------------------------
    // Tomas: de la más antigua a la más reciente
    // ----------------------------------------------------------------
    final tomas = List<dynamic>.from(historialTomas)
      ..sort((a, b) {
        final da = TomaUtils.fechaReferencia(a);
        final db = TomaUtils.fechaReferencia(b);
        if (da == null && db == null) return 0;
        if (da == null) return 1;
        if (db == null) return -1;
        return da.compareTo(db);
      });

    final totalTomas = tomas.length;
    int nATiempo = 0, nRetraso = 0, nNoTomada = 0;
    for (final t in tomas) {
      final c = TomaUtils.categoria(t);
      if (c == 0) {
        nATiempo++;
      } else if (c == 1) {
        nRetraso++;
      } else {
        nNoTomada++;
      }
    }
    final conProblema = nRetraso + nNoTomada;
    final adherencia =
        totalTomas == 0 ? '--' : '${((nATiempo / totalTomas) * 100).round()}%';

    final retrasos = tomas
        .map((t) => TomaUtils.retrasoMinutos(t))
        .whereType<int>()
        .where((m) => m > 0)
        .toList();
    final retrasoPromedio = retrasos.isEmpty
        ? '--'
        : TomaUtils.duracion(
            (retrasos.reduce((a, b) => a + b) / retrasos.length).round());

    // ----------------------------------------------------------------
    // Síntomas
    // ----------------------------------------------------------------
    final diasMalestar = <String>{};
    final filasSintomas = <Map<String, dynamic>>[];
    final conteoAnimo = <int, int>{1: 0, 2: 0, 3: 0, 4: 0, 5: 0};

    for (final s in sintomas) {
      final id = safe(() => s.caritaId);
      final texto = safe(() => s.transcripcionTexto);
      final fechaRaw = safe(() => s.fechaHora);

      final int caritaId = id is int ? id : int.tryParse('$id') ?? 0;
      final fecha = fechaRaw == null ? null : DateTime.tryParse(fechaRaw.toString());
      final nota = (texto ?? '').toString().trim();

      if (conteoAnimo.containsKey(caritaId)) {
        conteoAnimo[caritaId] = conteoAnimo[caritaId]! + 1;
      }
      if (caritaId >= 3 && fechaRaw != null) {
        diasMalestar.add(fechaRaw.toString().split('T').first);
      }

      filasSintomas.add({
        'fecha': fecha == null ? '--' : TomaUtils.formatoFechaHora(fecha),
        'id': caritaId,
        'nota': nota.isEmpty ? 'Sin nota' : nota,
      });
    }
    final totalSintomas = filasSintomas.length;

    // ----------------------------------------------------------------
    // Widgets auxiliares
    // ----------------------------------------------------------------
    pw.Widget titulo(String t) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 14, bottom: 5),
          child: pw.Text(
            t,
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
        );

    pw.Widget celda(String t, {PdfColor? color, bool bold = false}) => pw.Padding(
          padding: const pw.EdgeInsets.all(4),
          child: pw.Text(
            t,
            style: pw.TextStyle(
              fontSize: 9,
              color: color,
              fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            ),
          ),
        );

    pw.Widget tablaW(
      List<String> cabecera,
      List<List<pw.Widget>> filas,
      Map<int, pw.TableColumnWidth> anchos,
    ) {
      return pw.Table(
        columnWidths: anchos,
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
        border: pw.TableBorder(
          horizontalInside: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
        ),
        children: [
          pw.TableRow(
            decoration: pw.BoxDecoration(color: PdfColors.grey200),
            children: cabecera.map((c) => celda(c, bold: true)).toList(),
          ),
          ...filas.map((f) => pw.TableRow(children: f)),
        ],
      );
    }

    pw.Widget punto(PdfColor c) => pw.Container(
          width: 8,
          height: 8,
          decoration: pw.BoxDecoration(color: c, shape: pw.BoxShape.circle),
        );

    pw.Widget cajaResumen(String etiqueta, String valor) => pw.Expanded(
          child: pw.Container(
            margin: const pw.EdgeInsets.only(right: 6),
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey400, width: 0.5),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(etiqueta, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
                pw.SizedBox(height: 3),
                pw.Text(valor, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
              ],
            ),
          ),
        );

    // Barra horizontal dividida en tramos (a tiempo / retraso / no tomada)
    pw.Widget barraApilada(List<int> valores, List<PdfColor> colores) {
      final total = valores.fold<int>(0, (a, b) => a + b);
      if (total == 0) return pw.SizedBox();
      return pw.Row(
        children: [
          for (var i = 0; i < valores.length; i++)
            if (valores[i] > 0)
              pw.Expanded(
                flex: valores[i],
                child: pw.Container(height: 12, color: colores[i]),
              ),
        ],
      );
    }

    pw.Widget leyenda(String texto, int n, int total, PdfColor c) {
      final pct = total == 0 ? 0 : ((n / total) * 100).round();
      return pw.Padding(
        padding: const pw.EdgeInsets.only(right: 14),
        child: pw.Row(
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            punto(c),
            pw.SizedBox(width: 4),
            pw.Text('$texto: $n ($pct%)', style: const pw.TextStyle(fontSize: 9)),
          ],
        ),
      );
    }

    // Fila de barra para el ánimo del mes
    pw.Widget filaAnimo(int id, int n, int total) {
      const double ancho = 220;
      final frac = total == 0 ? 0.0 : n / total;
      final c = _colorCarita(id);
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: pw.Row(
          children: [
            pw.SizedBox(
              width: 60,
              child: pw.Text(CaritaUtils.etiqueta(id), style: const pw.TextStyle(fontSize: 9)),
            ),
            pw.Container(
              width: ancho,
              height: 8,
              color: PdfColors.grey200,
              alignment: pw.Alignment.centerLeft,
              child: n == 0 ? null : pw.Container(width: ancho * frac, height: 8, color: c),
            ),
            pw.SizedBox(width: 8),
            pw.Text('$n', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
          ],
        ),
      );
    }

    // Celda de retraso con barrita
    pw.Widget celdaRetraso(dynamic t) {
      final nivel = TomaUtils.nivelRetraso(t);
      final c = _colorNivel(nivel);
      final frac = TomaUtils.fraccionRetraso(t);
      return pw.Padding(
        padding: const pw.EdgeInsets.all(4),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              TomaUtils.textoRetraso(t),
              style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: c),
            ),
            if (frac > 0)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 3),
                child: pw.Container(
                  width: 50,
                  height: 4,
                  color: PdfColors.grey200,
                  alignment: pw.Alignment.centerLeft,
                  child: pw.Container(width: 50 * frac, height: 4, color: c),
                ),
              ),
          ],
        ),
      );
    }

    // ----------------------------------------------------------------
    // Filas de las tablas
    // ----------------------------------------------------------------
    final filasTomas = tomas.map<List<pw.Widget>>((t) {
      final nomMed = getCampo(t, ['nombre', 'medicamento'], 'Medicamento');
      final dosisMed = getCampo(t, ['dosis'], '');
      final prog = TomaUtils.programada(t);
      final real = TomaUtils.real(t);
      return [
        celda('$nomMed $dosisMed'.trim(), bold: true),
        celda(prog == null ? 'sin dato' : TomaUtils.formatoFechaHora(prog)),
        celda(real == null ? '--' : TomaUtils.formatoFechaHora(real)),
        celdaRetraso(t),
      ];
    }).toList();

    final filasSintomasW = filasSintomas.map<List<pw.Widget>>((f) {
      final id = f['id'] as int;
      final c = _colorCarita(id);
      return [
        celda(f['fecha'] as String),
        pw.Padding(
          padding: const pw.EdgeInsets.all(4),
          child: pw.Row(
            mainAxisSize: pw.MainAxisSize.min,
            children: [
              punto(c),
              pw.SizedBox(width: 4),
              pw.Text(
                CaritaUtils.etiqueta(id),
                style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: c),
              ),
            ],
          ),
        ),
        celda(f['nota'] as String),
      ];
    }).toList();

    // ----------------------------------------------------------------
    // Documento (MultiPage: crece a las páginas que haga falta)
    // ----------------------------------------------------------------
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        theme: pw.ThemeData.withFont(base: fontRegular, bold: fontBold),
        footer: (pw.Context ctx) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'Página ${ctx.pageNumber} de ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
          ),
        ),
        build: (pw.Context ctx) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'HEALTHANA - REPORTE CLÍNICO',
                style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: PdfColors.red800),
              ),
              pw.Text('Fecha: $fechaFormateada', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
            ],
          ),
          if (periodo.isNotEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 2),
              child: pw.Text('Periodo: $periodo', style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800)),
            ),
          pw.SizedBox(height: 4),
          pw.Divider(thickness: 1, color: PdfColors.red800),

          titulo('DATOS DEL PACIENTE'),
          pw.Text('Nombre: $nombre   |   Edad: $edad años   |   Tipo de Sangre: $sangre',
              style: const pw.TextStyle(fontSize: 10)),

          titulo('CONTACTO DE EMERGENCIA'),
          pw.Text('Nombre: $contactoNom   |   Teléfono: $contactoTel',
              style: const pw.TextStyle(fontSize: 10)),

          titulo('NOTAS MÉDICAS Y OBSERVACIONES'),
          pw.Text(notas, style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800)),

          titulo('RESUMEN DEL PERIODO'),
          pw.Row(
            children: [
              cajaResumen('ADHERENCIA', adherencia),
              cajaResumen('TOMAS CON PROBLEMA', '$conProblema de $totalTomas'),
              cajaResumen('RETRASO PROMEDIO', retrasoPromedio),
              cajaResumen('DÍAS CON MALESTAR', '${diasMalestar.length}'),
            ],
          ),

          // ---- Cómo fueron las tomas (barra) ----
          titulo('CÓMO FUERON LAS TOMAS'),
          if (totalTomas == 0)
            pw.Text('No hay tomas registradas en este periodo.',
                style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600))
          else ...[
            barraApilada(
              [nATiempo, nRetraso, nNoTomada],
              [PdfColors.green700, PdfColors.orange800, PdfColors.red900],
            ),
            pw.SizedBox(height: 6),
            pw.Row(
              children: [
                leyenda('A tiempo', nATiempo, totalTomas, PdfColors.green700),
                leyenda('Con retraso', nRetraso, totalTomas, PdfColors.orange800),
                leyenda('No tomadas', nNoTomada, totalTomas, PdfColors.red900),
              ],
            ),
          ],

          // ---- Detalle de tomas ----
          titulo('DETALLE DE MEDICAMENTOS ($totalTomas tomas)'),
          if (filasTomas.isEmpty)
            pw.Text('No hay tomas registradas en este periodo.',
                style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600))
          else ...[
            tablaW(
              ['Medicamento', 'Programada', 'Tomada', 'Retraso'],
              filasTomas,
              {
                0: const pw.FlexColumnWidth(3),
                1: const pw.FlexColumnWidth(2.4),
                2: const pw.FlexColumnWidth(2.4),
                3: const pw.FlexColumnWidth(1.8),
              },
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'La barra de retraso mide hasta 2 horas. Leve: hasta 30 min · Moderado: hasta 1 h · Importante: más de 1 h.',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
            ),
          ],

          // ---- Ánimo del mes (barras) ----
          titulo('ÁNIMO DEL PERIODO'),
          if (totalSintomas == 0)
            pw.Text('No hay registros de ánimo en este periodo.',
                style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600))
          else
            pw.Column(
              children: [
                for (final id in [1, 2, 3, 4, 5])
                  filaAnimo(id, conteoAnimo[id] ?? 0, totalSintomas),
              ],
            ),

          // ---- Detalle de síntomas ----
          titulo('SÍNTOMAS REGISTRADOS ($totalSintomas registros)'),
          if (filasSintomasW.isEmpty)
            pw.Text('No hay síntomas registrados en este periodo.',
                style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey600))
          else
            tablaW(
              ['Fecha', 'Estado', 'Nota'],
              filasSintomasW,
              {
                0: const pw.FlexColumnWidth(2.4),
                1: const pw.FlexColumnWidth(1.8),
                2: const pw.FlexColumnWidth(5),
              },
            ),
        ],
      ),
    );

    return pdf.save();
  }
}
