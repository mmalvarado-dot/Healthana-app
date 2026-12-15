import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:awesome_notifications/awesome_notifications.dart';
import '../providers/app_provider.dart';
import '../services/notificaciones_service.dart';
import 'inicio_screen.dart';
import 'sintomas_screen.dart';
import 'historial_screen.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  final List<Widget> _pantallas = const [
    InicioScreen(),
    SintomasScreen(),
    HistorialScreen(),
  ];

  @override
  void initState() {
    super.initState();

    // Si la app se abrió desde una alarma, muestra su pantalla ahora que
    // la navegación ya está lista (arranque en frío).
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final accionInicial =
          await AwesomeNotifications().getInitialNotificationAction();
      NotificacionesService.registrarAccionInicial(accionInicial);
      await NotificacionesService.procesarAlarmaPendiente();
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<AppProvider>(context);

    return Scaffold(
      body: IndexedStack(
        index: provider.pestanaActual,
        children: _pantallas,
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: provider.pestanaActual,
        onTap: (index) => provider.cambiarPestana(index),
        selectedItemColor: const Color(0xFF1885FF),
        unselectedItemColor: Colors.grey,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home),
            label: 'Inicio',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.add_circle_outline),
            label: 'Síntomas',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.history),
            label: 'Historial',
          ),
        ],
      ),
    );
  }
}