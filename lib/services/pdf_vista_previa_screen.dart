import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

/// Vista previa del PDF con botones grandes para compartir o guardar.
/// Guárdalo en: lib/services/pdf_vista_previa_screen.dart
class PdfVistaPreviaScreen extends StatelessWidget {
  final Uint8List bytes;
  final String nombreArchivo;

  const PdfVistaPreviaScreen({
    super.key,
    required this.bytes,
    required this.nombreArchivo,
  });

  Future<void> _compartir(BuildContext context) async {
    try {
      await Printing.sharePdf(bytes: bytes, filename: nombreArchivo);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo compartir el PDF: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // Abre el diálogo de impresión de Android: allí se puede elegir
  // "Guardar como PDF" para dejar el archivo en el teléfono.
  Future<void> _imprimirOGuardar(BuildContext context) async {
    try {
      await Printing.layoutPdf(
        name: nombreArchivo,
        onLayout: (format) async => bytes,
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo abrir la impresión: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFAF8F9),
      appBar: AppBar(
        title: const Text(
          'Vista previa del reporte',
          style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
        ),
        backgroundColor: Colors.white,
        elevation: 0,
        iconTheme: const IconThemeData(color: Color(0xFF1E293B)),
      ),
      body: Column(
        children: [
          Expanded(
            child: PdfPreview(
              build: (format) async => bytes,
              pdfFileName: nombreArchivo,
              useActions: false, // los botones los ponemos abajo, más grandes
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
              loadingWidget: const CircularProgressIndicator(color: Colors.red),
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 10,
                    offset: const Offset(0, -2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 52,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFC2185B),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        onPressed: () => _compartir(context),
                        icon: const Icon(Icons.share),
                        label: const Text(
                          'Compartir',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 52,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFC2185B),
                          side: const BorderSide(color: Color(0xFFC2185B), width: 1.5),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => _imprimirOGuardar(context),
                        icon: const Icon(Icons.download),
                        label: const Text(
                          'Guardar / Imprimir',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
