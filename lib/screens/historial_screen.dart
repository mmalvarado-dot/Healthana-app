import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../providers/app_provider.dart';
import '../services/pdf_service.dart'; // Importante para el PDF
import '../utils/registro_utils.dart';

class HistorialScreen extends StatefulWidget {
  const HistorialScreen({super.key});

  @override
  State<HistorialScreen> createState() => _HistorialScreenState();
}

class _HistorialScreenState extends State<HistorialScreen> {
  static const List<String> _meses = [
    "Enero",
    "Febrero",
    "Marzo",
    "Abril",
    "Mayo",
    "Junio",
    "Julio",
    "Agosto",
    "Septiembre",
    "Octubre",
    "Noviembre",
    "Diciembre",
  ];

  // Mes que se está viendo (por defecto, el mes actual)
  late DateTime _mes;
  bool _yaImprimio = false; // solo para depuración

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _mes = DateTime(now.year, now.month);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Provider.of<AppProvider>(context, listen: false).cargarDatos();
    });
  }

  // ---------------------------------------------------------------------------
  // Utilidades
  // ---------------------------------------------------------------------------

  bool get _esMesActual {
    final now = DateTime.now();
    return _mes.year == now.year && _mes.month == now.month;
  }

  void _mesAnterior() {
    setState(() => _mes = DateTime(_mes.year, _mes.month - 1));
  }

  void _mesSiguiente() {
    if (_esMesActual) return;
    setState(() => _mes = DateTime(_mes.year, _mes.month + 1));
  }

  /// true si la fecha ISO pertenece al mes seleccionado.
  /// Si no hay fecha, solo se incluye cuando se ve el mes actual.
  bool _esDelMes(dynamic iso) {
    if (iso == null) return _esMesActual;
    final d = DateTime.tryParse(iso.toString());
    if (d == null) return _esMesActual;
    return d.year == _mes.year && d.month == _mes.month;
  }

  // CORREGIDO: mismo orden que las caritas de la pantalla de síntomas
  // 1 = Muy bien ... 5 = Muy mal
  String _etiquetaCarita(int caritaId) {
    switch (caritaId) {
      case 1:
        return "Muy bien";
      case 2:
        return "Bien";
      case 3:
        return "Regular";
      case 4:
        return "Mal";
      case 5:
        return "Muy mal";
      default:
        return "Registrado";
    }
  }

  String _emojiCarita(int caritaId) {
    switch (caritaId) {
      case 1:
        return "🤩";
      case 2:
        return "🙂";
      case 3:
        return "😐";
      case 4:
        return "🤒";
      case 5:
        return "😫";
      default:
        return "📝";
    }
  }

  Color _colorCarita(int caritaId) {
    switch (caritaId) {
      case 1:
        return const Color(0xFF00897B);
      case 2:
        return const Color(0xFF43A047);
      case 3:
        return const Color(0xFFEF8F00);
      case 4:
        return const Color(0xFFD84315);
      case 5:
        return const Color(0xFFB71C1C);
      default:
        return Colors.grey;
    }
  }

  Future<void> _abrirUrl(Uri url, String mensajeError,
      {LaunchMode mode = LaunchMode.platformDefault}) async {
    bool ok = false;
    try {
      if (await canLaunchUrl(url)) {
        ok = await launchUrl(url, mode: mode);
      }
    } catch (_) {
      ok = false;
    }
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(mensajeError), backgroundColor: Colors.redAccent),
      );
    }
  }

  void _mostrarOpcionesContacto(String telefono) {
    final tel = telefono.trim();
    // Si no hay teléfono, avisa y no abre el menú
    if (tel.isEmpty || tel == "--" || tel == "Sin registrar") {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              "Aún no has registrado el número de teléfono del contacto de emergencia."),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFFFFF0EC),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Contactar cuidador',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF333333),
                ),
              ),
              const SizedBox(height: 20),
              ListTile(
                leading: const Icon(Icons.phone, color: Color(0xFF42A5F5)),
                title: const Text(
                  'Llamada telefónica',
                  style: TextStyle(fontSize: 16, color: Colors.black87),
                ),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await _abrirUrl(
                    Uri.parse('tel:$tel'),
                    'No se pudo abrir el teléfono.',
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.message, color: Color(0xFF4CAF50)),
                title: const Text(
                  'Mensaje por WhatsApp',
                  style: TextStyle(fontSize: 16, color: Colors.black87),
                ),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  final numero = tel.replaceAll(RegExp(r'[^0-9]'), '');
                  await _abrirUrl(
                    Uri.parse('https://wa.me/$numero'),
                    'No se pudo abrir WhatsApp.',
                    mode: LaunchMode.externalApplication,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<AppProvider>(context);
    final config = provider.cuidadorConfig;

    // DEPURACIÓN: imprime en la consola las columnas reales de una toma.
    // Cuando todo funcione, puedes borrar estas 4 líneas y la variable _yaImprimio.
    if (!_yaImprimio && provider.historialTomas.isNotEmpty) {
      _yaImprimio = true;
      debugPrint(
          'DATOS_TOMA => ${TomaUtils.diagnostico(provider.historialTomas.first)}');
    }

    // Solo los datos del mes seleccionado
    final tomas = provider.historialTomas
        .where(
            (t) => _esDelMes(TomaUtils.fechaReferencia(t)?.toIso8601String()))
        .toList();

    // Síntomas del mes, del más reciente al más antiguo
    final sintomas = provider.sintomas
        .where((s) => _esDelMes(s.fechaHora))
        .toList()
      ..sort((a, b) => b.fechaHora.compareTo(a.fechaHora));

    final int totalTomas = tomas.length;
    final int tomasATiempo = tomas.where((t) => TomaUtils.esATiempo(t)).length;
    final double? adherenciaPct =
        totalTomas == 0 ? null : (tomasATiempo / totalTomas) * 100;
    final String adherencia =
        adherenciaPct == null ? "--" : "${adherenciaPct.round()}%";

    // Días con malestar: solo cuenta Regular, Mal y Muy mal (no los "bien")
    final int diasConMalestar = sintomas
        .where((s) => s.caritaId >= 3)
        .map((s) => s.fechaHora.split('T').first)
        .toSet()
        .length;

    final retrasos = tomas.where((t) => !TomaUtils.esATiempo(t)).toList();

    void exportarPdf() {
      PdfService.generarYCompartirPDF(
        config: provider.cuidadorConfig,
        historialTomas: tomas,
        sintomas: sintomas,
        mes: _mes,
        context: context,
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFFAF8F9),
      body: SafeArea(
        child: provider.isLoading
            ? const Center(child: CircularProgressIndicator(color: Colors.red))
            : SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                    horizontal: 20.0, vertical: 10.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildTopBar(exportarPdf),
                    const SizedBox(height: 20),
                    _buildHeaderTitle(),
                    const SizedBox(height: 12),
                    _buildSelectorMes(),
                    const SizedBox(height: 20),
                    _buildPatientInfoCard(config),
                    const SizedBox(height: 20),
                    _buildSectionTitle("CONTACTO DE EMERGENCIA"),
                    _buildEmergencyContactCard(config),
                    const SizedBox(height: 20),
                    _buildSectionTitle("INFORMACIÓN MÉDICA"),
                    _buildMedicalInfoCard(config),
                    const SizedBox(height: 20),
                    _buildSectionTitle("RESUMEN ESTADÍSTICO"),
                    _buildStatisticsStats(
                        adherencia, adherenciaPct, diasConMalestar),
                    const SizedBox(height: 20),
                    _buildSectionTitle("RETRASOS EN MEDICACIÓN"),
                    _buildMedicationDelays(retrasos, tomas),
                    const SizedBox(height: 20),
                    _buildSectionTitle("SÍNTOMAS REGISTRADOS"),
                    _buildSymptomsList(sintomas),
                    const SizedBox(height: 30),
                  ],
                ),
              ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Widgets
  // ---------------------------------------------------------------------------

  Widget _buildTopBar(VoidCallback onExportar) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.medical_information_outlined,
                    color: Color(0xFFA020F0), size: 18),
                SizedBox(width: 8),
                Flexible(
                  child: Text(
                    "HISTORIAL CLÍNICO",
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.black54),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: onExportar,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.picture_as_pdf, color: Colors.red, size: 18),
                SizedBox(width: 8),
                Text("Exportar PDF",
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.red)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderTitle() {
    return const Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // CORREGIDO: antes decía "HELTHANA"
            Text("HEALTHANA",
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF333333))),
            Text("REPORTE CLÍNICO MENSUAL",
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey)),
          ],
        ),
        Text("ID: 22839-A", style: TextStyle(fontSize: 10, color: Colors.grey)),
      ],
    );
  }

  // Selector de mes con flechas
  Widget _buildSelectorMes() {
    final nombre = "${_meses[_mes.month - 1]} ${_mes.year}";
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: const Color(0xFFEEEEEE)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            tooltip: 'Mes anterior',
            icon: const Icon(Icons.chevron_left),
            onPressed: _mesAnterior,
          ),
          Text(
            nombre,
            style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF333333)),
          ),
          IconButton(
            tooltip: 'Mes siguiente',
            icon: const Icon(Icons.chevron_right),
            onPressed: _esMesActual ? null : _mesSiguiente,
          ),
        ],
      ),
    );
  }

  Widget _buildPatientInfoCard(dynamic config) {
    return _buildCardContainer(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildLabelText("PACIENTE"),
                Text(
                  config?.nombrePaciente?.isNotEmpty == true
                      ? config!.nombrePaciente!
                      : "Sin registrar",
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                _buildLabelText("MÉDICO TRATANTE"),
                const Row(
                  children: [
                    Icon(Icons.circle, size: 8, color: Colors.grey),
                    SizedBox(width: 4),
                    Text("Sin registrar",
                        style: TextStyle(fontSize: 14, color: Colors.black87)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildLabelText("EDAD"),
              Text(
                config?.edadPaciente != null && config!.edadPaciente! > 0
                    ? "${config.edadPaciente} años"
                    : "--",
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              _buildLabelText("TIPO DE SANGRE"),
              Row(
                children: [
                  const Icon(Icons.bloodtype, size: 16, color: Colors.red),
                  const SizedBox(width: 4),
                  Text(
                    config?.tipoSangre?.isNotEmpty == true
                        ? config!.tipoSangre!
                        : "--",
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.red),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmergencyContactCard(dynamic config) {
    return _buildCardContainer(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildLabelText("NOMBRE DEL CONTACTO"),
                Text(
                  config?.contactoNombre?.isNotEmpty == true
                      ? config!.contactoNombre!
                      : "Sin registrar",
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                _buildLabelText("TELÉFONO"),
                Text(
                  config?.contactoTelefono?.isNotEmpty == true
                      ? config!.contactoTelefono!
                      : "--",
                  style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF5A4036)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          GestureDetector(
            onTap: () =>
                _mostrarOpcionesContacto(config?.contactoTelefono ?? ""),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.1),
                  shape: BoxShape.circle),
              child: const Icon(Icons.call, color: Colors.red, size: 26),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMedicalInfoCard(dynamic config) {
    return _buildCardContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.warning_amber_rounded,
                  size: 16, color: Colors.orange),
              const SizedBox(width: 6),
              _buildLabelText("NOTAS / ALERGIAS"),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            config?.notasMedicas?.isNotEmpty == true
                ? config!.notasMedicas!
                : "Sin notas registradas.",
            style: const TextStyle(fontSize: 15, color: Colors.black87),
          ),
        ],
      ),
    );
  }

  Widget _buildStatisticsStats(
      String adherencia, double? adherenciaPct, int diasConMalestar) {
    final String estadoSintomas = diasConMalestar == 0
        ? "Óptimo"
        : diasConMalestar < 3
            ? "Regular"
            : "Alerta";
    final Color colorSintomas = diasConMalestar == 0
        ? Colors.green
        : diasConMalestar < 3
            ? Colors.orange
            : Colors.red;

    // Color y flecha de adherencia según el porcentaje
    Color colorAdherencia = Colors.grey;
    IconData iconoAdherencia = Icons.remove;
    if (adherenciaPct != null) {
      if (adherenciaPct >= 80) {
        colorAdherencia = Colors.green;
        iconoAdherencia = Icons.trending_up;
      } else if (adherenciaPct >= 50) {
        colorAdherencia = Colors.orange;
        iconoAdherencia = Icons.trending_flat;
      } else {
        colorAdherencia = Colors.red;
        iconoAdherencia = Icons.trending_down;
      }
    }

    return Row(
      children: [
        Expanded(
          child: _buildCardContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildLabelText("ADHERENCIA MED"),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(adherencia,
                        style: const TextStyle(
                            fontSize: 24, fontWeight: FontWeight.w900)),
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: colorAdherencia.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Icon(iconoAdherencia,
                          color: colorAdherencia, size: 16),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildCardContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildLabelText("DÍAS CON MALESTAR"),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      diasConMalestar.toString(),
                      style: const TextStyle(
                          fontSize: 24, fontWeight: FontWeight.w900),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: colorSintomas.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        estadoSintomas,
                        style: TextStyle(
                            color: colorSintomas,
                            fontSize: 11,
                            fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Retrasos en medicación (tarjetas con barras)
  // ---------------------------------------------------------------------------

  Color _colorNivel(int nivel) {
    switch (nivel) {
      case 0:
        return const Color(0xFF2E7D32);
      case 1:
        return const Color(0xFFF9A825);
      case 2:
        return const Color(0xFFEF6C00);
      case 3:
        return const Color(0xFFD32F2F);
      default:
        return const Color(0xFF8E0000);
    }
  }

  String _etiquetaNivel(int nivel) {
    switch (nivel) {
      case 0:
        return 'A tiempo';
      case 1:
        return 'Retraso leve';
      case 2:
        return 'Retraso moderado';
      case 3:
        return 'Retraso importante';
      default:
        return 'No tomada';
    }
  }

  Widget _buildMedicationDelays(List retrasos, List todas) {
    if (todas.isEmpty) {
      return _buildCardContainer(
        child: _buildEmptyState(
          icon: Icons.medication_outlined,
          iconColor: Colors.grey,
          message: "No hay tomas registradas este mes.",
        ),
      );
    }

    int aTiempo = 0, conRetraso = 0, noTomadas = 0;
    for (final t in todas) {
      final c = TomaUtils.categoria(t);
      if (c == 0) {
        aTiempo++;
      } else if (c == 1) {
        conRetraso++;
      } else {
        noTomadas++;
      }
    }

    final resumen = _buildCardContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildLabelText(
              "CÓMO FUERON LAS TOMAS DE ${_meses[_mes.month - 1].toUpperCase()}"),
          const SizedBox(height: 10),
          _buildBarraApilada(
            [aTiempo, conRetraso, noTomadas],
            const [Color(0xFF2E7D32), Color(0xFFEF6C00), Color(0xFF8E0000)],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              _buildLeyenda("A tiempo", aTiempo, const Color(0xFF2E7D32)),
              _buildLeyenda("Con retraso", conRetraso, const Color(0xFFEF6C00)),
              _buildLeyenda("No tomadas", noTomadas, const Color(0xFF8E0000)),
            ],
          ),
        ],
      ),
    );

    if (retrasos.isEmpty) {
      return Column(
        children: [
          resumen,
          const SizedBox(height: 12),
          _buildCardContainer(
            child: _buildEmptyState(
              icon: Icons.check_circle_outline,
              iconColor: Colors.teal,
              message: "Sin retrasos en la medicación este mes. ¡Muy bien!",
            ),
          ),
        ],
      );
    }

    // Más reciente primero
    final lista = List.from(retrasos)
      ..sort((a, b) {
        final da = TomaUtils.fechaReferencia(a);
        final db = TomaUtils.fechaReferencia(b);
        if (da == null || db == null) return 0;
        return db.compareTo(da);
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        resumen,
        const SizedBox(height: 12),
        _buildCardContainer(
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(top: 10),
              initiallyExpanded: false,
              maintainState: true,
              leading: const Icon(Icons.schedule, color: Color(0xFFEF6C00)),
              title: const Text(
                'Ver registros de retrasos',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                  '${lista.length} registro${lista.length == 1 ? '' : 's'}'),
              children: [
                for (final item in lista) ...[
                  _buildTomaRetrasoCard(item),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(left: 4, top: 8),
          child: Text(
            "La barra mide el retraso hasta 2 horas.",
            style: TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ),
      ],
    );
  }

  Widget _buildTomaRetrasoCard(dynamic item) {
    final nivel = TomaUtils.nivelRetraso(item);
    final color = _colorNivel(nivel);
    final frac = TomaUtils.fraccionRetraso(item);
    final prog = TomaUtils.programada(item);
    final real = TomaUtils.real(item);
    final nombre = (item['nombre'] ?? '').toString();
    final dosis = (item['dosis'] ?? '').toString();
    final noTomada = real == null;

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.02),
                blurRadius: 10,
                offset: const Offset(0, 4)),
          ],
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 6, color: color),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  nombre.isEmpty ? 'Medicamento' : nombre,
                                  style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF1E293B)),
                                ),
                                if (dosis.isNotEmpty)
                                  Text(dosis,
                                      style: const TextStyle(
                                          fontSize: 13, color: Colors.grey)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              _etiquetaNivel(nivel),
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: color),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          const Icon(Icons.schedule,
                              size: 16, color: Colors.grey),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              prog == null
                                  ? 'Programada: sin dato'
                                  : 'Programada: ${TomaUtils.formatoFechaHora(prog)}',
                              style: const TextStyle(
                                  fontSize: 13, color: Colors.black87),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                              noTomada
                                  ? Icons.cancel_outlined
                                  : Icons.check_circle_outline,
                              size: 16,
                              color: color),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              noTomada
                                  ? 'No se registró la toma'
                                  : 'Tomada: ${TomaUtils.formatoFechaHora(real)}',
                              style: const TextStyle(
                                  fontSize: 13, color: Colors.black87),
                            ),
                          ),
                        ],
                      ),
                      if (!noTomada) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value: frac,
                                  minHeight: 10,
                                  backgroundColor: const Color(0xFFEEEEEE),
                                  valueColor:
                                      AlwaysStoppedAnimation<Color>(color),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              TomaUtils.textoRetraso(item),
                              style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  color: color),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Barra horizontal dividida en tramos proporcionales
  Widget _buildBarraApilada(List<int> valores, List<Color> colores) {
    final total = valores.fold<int>(0, (a, b) => a + b);
    if (total == 0) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        height: 16,
        child: Row(
          children: [
            for (int i = 0; i < valores.length; i++)
              if (valores[i] > 0)
                Expanded(flex: valores[i], child: Container(color: colores[i])),
          ],
        ),
      ),
    );
  }

  Widget _buildLeyenda(String texto, int n, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text("$texto: $n",
            style: const TextStyle(fontSize: 13, color: Colors.black87)),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Síntomas registrados (barras de ánimo + tarjetas)
  // ---------------------------------------------------------------------------

  Widget _buildSymptomsList(List sintomas) {
    if (sintomas.isEmpty) {
      return _buildCardContainer(
        child: _buildEmptyState(
          icon: Icons.health_and_safety_outlined,
          iconColor: Colors.red,
          message: "Sin síntomas registrados este mes.",
        ),
      );
    }

    final conteo = <int, int>{1: 0, 2: 0, 3: 0, 4: 0, 5: 0};
    for (final s in sintomas) {
      final id = s.caritaId as int;
      if (conteo.containsKey(id)) conteo[id] = conteo[id]! + 1;
    }
    final total = sintomas.length;

    final resumen = _buildCardContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildLabelText(
              "CÓMO TE SENTISTE EN ${_meses[_mes.month - 1].toUpperCase()}"),
          const SizedBox(height: 12),
          for (final id in [1, 2, 3, 4, 5])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 108,
                    child: Row(
                      children: [
                        Text(_emojiCarita(id),
                            style: const TextStyle(fontSize: 18)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _etiquetaCarita(id),
                            style: const TextStyle(
                                fontSize: 13, color: Colors.black87),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: conteo[id]! / total,
                        minHeight: 12,
                        backgroundColor: const Color(0xFFEEEEEE),
                        valueColor:
                            AlwaysStoppedAnimation<Color>(_colorCarita(id)),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 30,
                    child: Text(
                      "${conteo[id]}",
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: _colorCarita(id)),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        resumen,
        const SizedBox(height: 12),
        _buildCardContainer(
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(top: 10),
              initiallyExpanded: false,
              maintainState: true,
              leading: const Icon(Icons.sentiment_satisfied_alt,
                  color: Color(0xFF43A047)),
              title: const Text(
                'Ver registros de síntomas',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                  '${sintomas.length} registro${sintomas.length == 1 ? '' : 's'}'),
              children: [
                for (final item in sintomas) ...[
                  _buildSintomaCard(item),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSintomaCard(dynamic item) {
    final int id = item.caritaId as int;
    final color = _colorCarita(id);
    final String nota = (item.transcripcionTexto ?? '').toString().trim();
    final fecha = DateTime.tryParse(item.fechaHora.toString());

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.02),
                blurRadius: 10,
                offset: const Offset(0, 4)),
          ],
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 6, color: color),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Text(_emojiCarita(id),
                            style: const TextStyle(fontSize: 26)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _etiquetaCarita(id),
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w900,
                                        color: color),
                                  ),
                                ),
                                Text(
                                  fecha == null
                                      ? '--'
                                      : TomaUtils.formatoFechaHora(fecha),
                                  style: const TextStyle(
                                      fontSize: 12, color: Colors.grey),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              nota.isEmpty ? 'Sin nota' : nota,
                              style: TextStyle(
                                fontSize: 14,
                                fontStyle: nota.isEmpty
                                    ? FontStyle.italic
                                    : FontStyle.normal,
                                color:
                                    nota.isEmpty ? Colors.grey : Colors.black87,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0, left: 4.0),
      child: Text(title,
          style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Colors.black54)),
    );
  }

  Widget _buildLabelText(String text) {
    return Text(text,
        style: const TextStyle(
            fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey));
  }

  Widget _buildCardContainer({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 10,
              offset: const Offset(0, 4)),
        ],
      ),
      child: child,
    );
  }

  Widget _buildEmptyState(
      {required IconData icon,
      required Color iconColor,
      required String message}) {
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.1),
                shape: BoxShape.circle),
            child: Icon(icon, color: iconColor, size: 24),
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 13, fontStyle: FontStyle.italic, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
