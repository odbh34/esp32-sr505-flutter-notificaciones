import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';

const String baseUrl = 'http://18.116.200.170:5000';

final FlutterLocalNotificationsPlugin localNotif =
    FlutterLocalNotificationsPlugin();

const AndroidNotificationChannel alertChannel = AndroidNotificationChannel(
  'sensor_alert_channel',
  'Alertas de movimiento',
  description: 'Notificaciones cuando el sensor detecta movimiento',
  importance: Importance.max,
  playSound: true,
  enableVibration: true,
);

// ── Navegador global para abrir la app desde background ──────────────────────
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

// ── Handler background: muestra notificación y abre la app ───────────────────
// ── Handler background ───────────────────────────────────────────────────────
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();

  // ← Inicializar localNotif también en background
  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  await localNotif.initialize(const InitializationSettings(android: androidInit));
  await localNotif
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(alertChannel);

  await _mostrarNotificacionLocal(message, fullScreen: true);
}

// ── Leer data en vez de notification ────────────────────────────────────────
Future<void> _mostrarNotificacionLocal(RemoteMessage message,
    {bool fullScreen = false}) async {
  final prefs = await SharedPreferences.getInstance();
  final alertaCompleta = prefs.getBool('alerta_pantalla_completa') ?? true;

  // ← Leer desde message.data, no message.notification
  final titulo = message.data['title'] ?? '🚨 Movimiento detectado';
  final cuerpo = message.data['body'] ?? '';

  final androidDetails = AndroidNotificationDetails(
    alertChannel.id,
    alertChannel.name,
    channelDescription: alertChannel.description,
    importance: Importance.max,
    priority: Priority.high,
    fullScreenIntent: fullScreen && alertaCompleta,
    visibility: NotificationVisibility.public,
    playSound: true,
    enableVibration: true,
    category: AndroidNotificationCategory.alarm, // ← clave para fullScreen
  );

  await localNotif.show(
    DateTime.now().millisecondsSinceEpoch ~/ 1000,
    titulo,
    cuerpo,
    NotificationDetails(android: androidDetails),
  );
}

// ── Muestra pantalla de alerta sobre la app actual ───────────────────────────
void _mostrarAlertaEnApp(BuildContext context) {
  showDialog(
    context: context,
    barrierDismissible: true,
    builder: (_) => const _DialogoAlerta(),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();

  const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
  await localNotif.initialize(
    const InitializationSettings(android: androidInit),
    onDidReceiveNotificationResponse: (details) {
      // Cuando el usuario toca la notificación, navegar al monitor
      navigatorKey.currentState
          ?.pushNamedAndRemoveUntil('/', (route) => false);
    },
  );

  await localNotif
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(alertChannel);

  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  await FirebaseMessaging.instance.requestPermission(
    alert: true,
    sound: true,
    badge: true,
  );

  // Pedir permiso de superposición (necesario para abrir sobre otras apps)
  if (await Permission.systemAlertWindow.isDenied) {
    await Permission.systemAlertWindow.request();
  }

  runApp(const SensorApp());
}

class SensorApp extends StatefulWidget {
  const SensorApp({super.key});

  @override
  State<SensorApp> createState() => _SensorAppState();
}

class _SensorAppState extends State<SensorApp> {
  @override
  void initState() {
    super.initState();

    // Cuando la app está en primer plano y llega un mensaje FCM
    FirebaseMessaging.onMessage.listen((message) async {
      final prefs = await SharedPreferences.getInstance();
      final alertaCompleta = prefs.getBool('alerta_pantalla_completa') ?? true;

      // Mostrar notificación local
      await _mostrarNotificacionLocal(message, fullScreen: false);

      // Mostrar diálogo de alerta dentro de la app si está activado
      if (alertaCompleta && navigatorKey.currentContext != null) {
        _mostrarAlertaEnApp(navigatorKey.currentContext!);
      }
    });

    // Cuando el usuario toca la notificación y la app estaba en background
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      navigatorKey.currentState
          ?.pushNamedAndRemoveUntil('/', (route) => false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sensor SR505',
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: const ColorScheme.dark(
          primary: Colors.tealAccent,
          surface: Color(0xFF1E1E2E),
        ),
        scaffoldBackgroundColor: const Color(0xFF1E1E2E),
      ),
      home: const HomePage(),
    );
  }
}

// ─── Diálogo de alerta (se muestra encima de la app) ─────────────────────────
class _DialogoAlerta extends StatelessWidget {
  const _DialogoAlerta();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFF1E1E2E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Icono animado
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.redAccent.withOpacity(0.15),
                shape: BoxShape.circle,
                border: Border.all(
                    color: Colors.redAccent.withOpacity(0.5), width: 2),
              ),
              child: const Icon(Icons.warning_amber_rounded,
                  color: Colors.redAccent, size: 48),
            ),
            const SizedBox(height: 20),
            const Text('¡Movimiento detectado!',
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Colors.redAccent)),
            const SizedBox(height: 8),
            Text(
              'El sensor SR505 detectó actividad',
              style: TextStyle(fontSize: 13, color: Colors.grey[400]),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(
                          color: Colors.grey.withOpacity(0.4)),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Cerrar',
                        style: TextStyle(color: Colors.grey)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.pop(context);
                      navigatorKey.currentState
                          ?.pushNamedAndRemoveUntil('/', (r) => false);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.redAccent,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Ver monitor',
                        style: TextStyle(color: Colors.white)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─── HomePage ─────────────────────────────────────────────────────────────────
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _paginaActual = 0;

  final List<Widget> _paginas = const [
    PaginaMonitoreo(),
    PaginaHistorial(),
    PaginaConfiguracion(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _paginas[_paginaActual],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _paginaActual,
        onDestinationSelected: (i) => setState(() => _paginaActual = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.sensors), label: 'Monitor'),
          NavigationDestination(icon: Icon(Icons.history), label: 'Historial'),
          NavigationDestination(
              icon: Icon(Icons.settings), label: 'Configuración'),
        ],
      ),
    );
  }
}

// ─── Página de monitoreo ──────────────────────────────────────────────────────
class PaginaMonitoreo extends StatefulWidget {
  const PaginaMonitoreo({super.key});

  @override
  State<PaginaMonitoreo> createState() => _PaginaMonitoreoState();
}

class _PaginaMonitoreoState extends State<PaginaMonitoreo> {
  bool _movimiento = false;
  bool _sensorActivo = true;
  String _ultimaVez = '--';
  int _conteoHoy = 0;
  List<DateTime> _detecciones = [];
  Timer? _timer;
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _registrarTokenFCM();
    _actualizar();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _actualizar());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _registrarTokenFCM() async {
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null) return;
      await http.post(
        Uri.parse('$baseUrl/registrar_token'),
        body: {'token': token},
      );
    } catch (e) {
      debugPrint('Error registrando token: $e');
    }
  }

  Future<void> _actualizar() async {
    try {
      final resEstado = await http.get(Uri.parse('$baseUrl/estado'));
      final resControl = await http.get(Uri.parse('$baseUrl/estado_control'));
      final resConteo = await http.get(Uri.parse('$baseUrl/conteo_hoy'));
      final resSenial = await http.get(Uri.parse('$baseUrl/senal'));

      if (!mounted) return;

      final estado = jsonDecode(resEstado.body);
      final control = jsonDecode(resControl.body);
      final conteo = jsonDecode(resConteo.body);
      final List<dynamic> rawSenal = jsonDecode(resSenial.body);
      final detecciones = rawSenal
          .map((t) => DateTime.tryParse(t.toString()))
          .whereType<DateTime>()
          .toList();

      setState(() {
        _movimiento = estado['movimiento'] ?? false;
        _ultimaVez = estado['timestamp'] ?? '--';
        _sensorActivo = control['sensor_activo'] ?? true;
        _conteoHoy = conteo['total'] ?? 0;
        _detecciones = detecciones;
        _cargando = false;
      });
    } catch (e) {
      debugPrint('Error actualizando: $e');
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _toggleSensor() async {
    final accion = _sensorActivo ? 'apagar' : 'encender';
    try {
      await http.post(Uri.parse('$baseUrl/control'), body: {'accion': accion});
      _actualizar();
    } catch (e) {
      debugPrint('Error controlando sensor: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: _cargando
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _actualizar,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Sensor SR505',
                              style: TextStyle(
                                  fontSize: 22, fontWeight: FontWeight.bold)),
                          Text('Sistema de seguridad',
                              style:
                                  TextStyle(fontSize: 12, color: Colors.grey)),
                        ],
                      ),
                      IconButton(
                          onPressed: _actualizar,
                          icon: const Icon(Icons.refresh)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _tarjetaEstado(),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                        child: _tarjetaInfo(
                            'Detecciones hoy', '$_conteoHoy', Icons.bar_chart)),
                    const SizedBox(width: 12),
                    Expanded(
                        child: _tarjetaInfo(
                            'Última vez',
                            _ultimaVez.length > 10
                                ? _ultimaVez.substring(11, 19)
                                : _ultimaVez,
                            Icons.access_time)),
                  ]),
                  const SizedBox(height: 12),
                  _tarjetaControl(),
                  const SizedBox(height: 16),
                  _tarjetaGrafico(),
                ],
              ),
            ),
    );
  }

  Widget _tarjetaEstado() {
    final color = !_sensorActivo
        ? Colors.grey
        : _movimiento
            ? Colors.redAccent
            : Colors.tealAccent;
    final texto = !_sensorActivo
        ? 'Sensor desactivado'
        : _movimiento
            ? '¡Movimiento detectado!'
            : 'Sin movimiento';
    final icono = !_sensorActivo
        ? Icons.sensors_off
        : _movimiento
            ? Icons.warning_amber_rounded
            : Icons.check_circle_outline;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withOpacity(0.5), width: 1.5),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withOpacity(0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icono, color: color, size: 32),
          ),
          const SizedBox(width: 16),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(texto,
                  style: TextStyle(
                      color: color,
                      fontSize: 17,
                      fontWeight: FontWeight.bold)),
              Text(
                _sensorActivo ? 'ESP32 online' : 'ESP32 en espera',
                style: TextStyle(color: color.withOpacity(0.7), fontSize: 12),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tarjetaInfo(String titulo, String valor, IconData icono) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF2A2A3E),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, size: 18, color: Colors.tealAccent),
          const SizedBox(height: 8),
          Text(valor,
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 2),
          Text(titulo,
              style: TextStyle(fontSize: 11, color: Colors.grey[500])),
        ],
      ),
    );
  }

  Widget _tarjetaControl() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF2A2A3E),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(children: [
            Icon(
              _sensorActivo ? Icons.sensors : Icons.sensors_off,
              color: _sensorActivo ? Colors.tealAccent : Colors.grey,
              size: 20,
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _sensorActivo ? 'Sensor activo' : 'Sensor apagado',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w500),
                ),
                Text(
                  _sensorActivo ? 'Leyendo y enviando datos' : 'ESP32 en espera',
                  style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                ),
              ],
            ),
          ]),
          Switch(
            value: _sensorActivo,
            activeColor: Colors.tealAccent,
            onChanged: (_) => _toggleSensor(),
          ),
        ],
      ),
    );
  }

  Widget _tarjetaGrafico() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF2A2A3E),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Señal digital',
                  style:
                      TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.06),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text('Últimos 5 min',
                    style: TextStyle(fontSize: 11, color: Colors.grey)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 120,
            child: CustomPaint(
              painter: _GraficoPainter(_detecciones, _sensorActivo),
              size: Size.infinite,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _leyendaItem(Colors.redAccent, 'Movimiento'),
              const SizedBox(width: 14),
              _leyendaItem(Colors.tealAccent, 'Sin movimiento'),
              const SizedBox(width: 14),
              _leyendaRayado('Desactivado'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _leyendaItem(Color color, String label) {
    return Row(children: [
      Container(
          width: 18,
          height: 3,
          decoration: BoxDecoration(
              color: color, borderRadius: BorderRadius.circular(2))),
      const SizedBox(width: 5),
      Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
    ]);
  }

  Widget _leyendaRayado(String label) {
    return Row(children: [
      SizedBox(
        width: 18,
        height: 10,
        child: CustomPaint(painter: _RayadoPainter()),
      ),
      const SizedBox(width: 5),
      Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
    ]);
  }
}

// ─── Painter rayado ───────────────────────────────────────────────────────────
class _RayadoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height),
        Paint()..color = Colors.grey.withOpacity(0.15));
    final paint = Paint()
      ..color = Colors.grey.withOpacity(0.35)
      ..strokeWidth = 1;
    for (double i = -size.height; i < size.width + size.height; i += 4) {
      canvas.drawLine(Offset(i, 0), Offset(i + size.height, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_RayadoPainter old) => false;
}

// ─── Painter gráfico señal digital ───────────────────────────────────────────
class _GraficoPainter extends CustomPainter {
  final List<DateTime> detecciones;
  final bool sensorActivo;

  _GraficoPainter(this.detecciones, this.sensorActivo);

  @override
  void paint(Canvas canvas, Size size) {
    final ahora = DateTime.now();
    final hace5min = ahora.subtract(const Duration(minutes: 5));
    const double totalSec = 5 * 60.0;
    const double duracionPulso = 8.0;

    final double yAlto = size.height * 0.08;
    final double yBajo = size.height * 0.78;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, size.width, size.height),
          const Radius.circular(6)),
      Paint()..color = const Color(0xFF15152A),
    );

    final guia = Paint()
      ..color = Colors.white.withOpacity(0.07)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, yAlto), Offset(size.width, yAlto), guia);
    canvas.drawLine(Offset(0, yBajo), Offset(size.width, yBajo), guia);

    _pintarTexto(canvas, '1', Offset(3, yAlto - 1),
        Colors.grey.withOpacity(0.6), 9);
    _pintarTexto(canvas, '0', Offset(3, yBajo - 1),
        Colors.grey.withOpacity(0.6), 9);

    for (int m = 0; m <= 5; m++) {
      final x = (m / 5.0) * size.width;
      final label = m == 5 ? 'ahora' : '-${5 - m}m';
      _pintarTexto(canvas, label, Offset(x - (m == 5 ? 20 : 8), yBajo + 6),
          Colors.grey.withOpacity(0.4), 8);
      canvas.drawLine(Offset(x, yBajo), Offset(x, yBajo + 4),
          Paint()
            ..color = Colors.grey.withOpacity(0.25)
            ..strokeWidth = 1);
    }

    if (!sensorActivo) {
      _dibujarRayado(canvas, 0, size.width, yAlto, yBajo);
      _pintarTexto(canvas, 'DESACTIVADO',
          Offset(size.width / 2 - 32, (yAlto + yBajo) / 2 - 5),
          Colors.grey.withOpacity(0.5), 10);
      return;
    }

    final recent = detecciones
        .where((t) => t.isAfter(hace5min))
        .toList()
      ..sort((a, b) => a.compareTo(b));

    final paintVerde = Paint()
      ..color = Colors.tealAccent
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final paintRojo = Paint()
      ..color = Colors.redAccent
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final paintTrans = Paint()
      ..color = Colors.white.withOpacity(0.35)
      ..strokeWidth = 1.2;

    if (recent.isEmpty) {
      canvas.drawLine(Offset(0, yBajo), Offset(size.width, yBajo), paintVerde);
      return;
    }

    double xActual = 0;

    for (final det in recent) {
      final diffInicio = det.difference(hace5min).inMilliseconds / 1000.0;
      final diffFin = (diffInicio + duracionPulso).clamp(0.0, totalSec);
      final xInicio = (diffInicio / totalSec) * size.width;
      final xFin = (diffFin / totalSec) * size.width;

      if (xInicio > xActual) {
        canvas.drawLine(
            Offset(xActual, yBajo), Offset(xInicio, yBajo), paintVerde);
        canvas.drawLine(
            Offset(xInicio, yBajo), Offset(xInicio, yAlto), paintTrans);
      }

      canvas.drawRect(Rect.fromLTRB(xInicio, yAlto, xFin, yBajo),
          Paint()..color = Colors.redAccent.withOpacity(0.1));
      canvas.drawLine(Offset(xInicio, yAlto), Offset(xFin, yAlto), paintRojo);

      if (xFin < size.width) {
        canvas.drawLine(
            Offset(xFin, yAlto), Offset(xFin, yBajo), paintTrans);
      }

      xActual = xFin;
    }

    if (xActual < size.width) {
      canvas.drawLine(
          Offset(xActual, yBajo), Offset(size.width, yBajo), paintVerde);
    }
  }

  void _dibujarRayado(
      Canvas canvas, double x0, double x1, double yAlto, double yBajo) {
    canvas.drawRect(Rect.fromLTRB(x0, yAlto, x1, yBajo),
        Paint()..color = Colors.grey.withOpacity(0.12));
    final paint = Paint()
      ..color = Colors.grey.withOpacity(0.22)
      ..strokeWidth = 1;
    for (double s = x0 - (yBajo - yAlto);
        s < x1 + (yBajo - yAlto);
        s += 8) {
      canvas.drawLine(
          Offset(s, yAlto), Offset(s + (yBajo - yAlto), yBajo), paint);
    }
  }

  void _pintarTexto(Canvas canvas, String text, Offset offset, Color color,
      double fontSize) {
    final tp = TextPainter(
      text: TextSpan(
          text: text, style: TextStyle(color: color, fontSize: fontSize)),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(_GraficoPainter old) =>
      old.detecciones != detecciones || old.sensorActivo != sensorActivo;
}

// ─── Página de historial ──────────────────────────────────────────────────────
class PaginaHistorial extends StatefulWidget {
  const PaginaHistorial({super.key});

  @override
  State<PaginaHistorial> createState() => _PaginaHistorialState();
}

class _PaginaHistorialState extends State<PaginaHistorial> {
  List<Map<String, dynamic>> _registros = [];
  bool _cargando = true;
  String _fechaSeleccionada =
      DateTime.now().toIso8601String().substring(0, 10);

  @override
  void initState() {
    super.initState();
    _cargarHistorial();
  }

  Future<void> _cargarHistorial() async {
    setState(() => _cargando = true);
    try {
      final res = await http.get(
          Uri.parse('$baseUrl/historial_json?fecha=$_fechaSeleccionada'));
      setState(() {
        _registros = List<Map<String, dynamic>>.from(jsonDecode(res.body));
        _cargando = false;
      });
    } catch (e) {
      setState(() => _cargando = false);
    }
  }

  Future<void> _elegirFecha() async {
    final fecha = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
    );
    if (fecha != null) {
      setState(
          () => _fechaSeleccionada = fecha.toIso8601String().substring(0, 10));
      _cargarHistorial();
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Historial',
                        style: TextStyle(
                            fontSize: 22, fontWeight: FontWeight.bold)),
                    Text('${_registros.length} registros',
                        style: const TextStyle(
                            fontSize: 12, color: Colors.grey)),
                  ],
                ),
                TextButton.icon(
                  onPressed: _elegirFecha,
                  icon: const Icon(Icons.calendar_today, size: 15),
                  label: Text(_fechaSeleccionada,
                      style: const TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ),
          if (_cargando)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (_registros.isEmpty)
            Expanded(
                child: Center(
                    child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.search_off, size: 48, color: Colors.grey[700]),
                const SizedBox(height: 12),
                Text('Sin detecciones el $_fechaSeleccionada',
                    style: TextStyle(color: Colors.grey[500])),
              ],
            )))
          else
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: _registros.length,
                itemBuilder: (ctx, i) {
                  final ts = _registros[i]['timestamp'] ?? '';
                  final hora = ts.length > 16 ? ts.substring(11, 19) : ts;
                  final fecha = ts.length > 10 ? ts.substring(0, 10) : ts;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2A2A3E),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: Colors.redAccent.withOpacity(0.2), width: 1),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: Colors.redAccent.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.warning_amber_rounded,
                              color: Colors.redAccent, size: 18),
                        ),
                        const SizedBox(width: 12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(hora,
                                style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600)),
                            Text(fecha,
                                style: TextStyle(
                                    fontSize: 11, color: Colors.grey[500])),
                          ],
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.redAccent.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text('Movimiento',
                              style: TextStyle(
                                  fontSize: 10, color: Colors.redAccent)),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

// ─── Página de configuración ──────────────────────────────────────────────────
class PaginaConfiguracion extends StatefulWidget {
  const PaginaConfiguracion({super.key});

  @override
  State<PaginaConfiguracion> createState() => _PaginaConfiguracionState();
}

class _PaginaConfiguracionState extends State<PaginaConfiguracion> {
  bool _alertaPantallaCompleta = true;

  @override
  void initState() {
    super.initState();
    _cargarPreferencias();
  }

  Future<void> _cargarPreferencias() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _alertaPantallaCompleta =
          prefs.getBool('alerta_pantalla_completa') ?? true;
    });
  }

  Future<void> _guardarPreferencia(bool valor) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('alerta_pantalla_completa', valor);
    setState(() => _alertaPantallaCompleta = valor);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Configuración',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text('Preferencias de la app',
              style: TextStyle(fontSize: 12, color: Colors.grey)),
          const SizedBox(height: 24),

          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 8),
            child: Text('NOTIFICACIONES',
                style: TextStyle(
                    fontSize: 11, color: Colors.grey, letterSpacing: 1.2)),
          ),

          Container(
            decoration: BoxDecoration(
              color: const Color(0xFF2A2A3E),
              borderRadius: BorderRadius.circular(12),
            ),
            child: _opcionSwitch(
              icono: Icons.fullscreen,
              titulo: 'Alerta pantalla completa',
              subtitulo: _alertaPantallaCompleta
                  ? 'La app se abre automáticamente al detectar movimiento'
                  : 'Solo muestra un banner de notificación',
              valor: _alertaPantallaCompleta,
              onChange: _guardarPreferencia,
            ),
          ),

          const SizedBox(height: 8),

          // Nota explicativa
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'Cuando está activado, la app aparece sobre otras aplicaciones '
              '(Facebook, YouTube, etc.) al detectar movimiento. '
              'Requiere el permiso "Superposición de aplicaciones" en Ajustes del teléfono.',
              style: TextStyle(fontSize: 11, color: Colors.grey[600]),
            ),
          ),

          const SizedBox(height: 20),

          const Padding(
            padding: EdgeInsets.only(left: 4, bottom: 8),
            child: Text('INFORMACIÓN',
                style: TextStyle(
                    fontSize: 11, color: Colors.grey, letterSpacing: 1.2)),
          ),

          Container(
            decoration: BoxDecoration(
              color: const Color(0xFF2A2A3E),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                _filaInfo(Icons.cloud, 'Servidor', baseUrl),
                const Divider(height: 1, color: Color(0xFF1E1E2E)),
                _filaInfo(Icons.sensors, 'Sensor', 'SR505 PIR'),
                const Divider(height: 1, color: Color(0xFF1E1E2E)),
                _filaInfo(Icons.developer_board, 'Plataforma', 'ESP32 WROOM-32'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _opcionSwitch({
    required IconData icono,
    required String titulo,
    required String subtitulo,
    required bool valor,
    required Function(bool) onChange,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.tealAccent.withOpacity(0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icono, color: Colors.tealAccent, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w500)),
                Text(subtitulo,
                    style: TextStyle(fontSize: 11, color: Colors.grey[500])),
              ],
            ),
          ),
          Switch(
            value: valor,
            activeColor: Colors.tealAccent,
            onChanged: onChange,
          ),
        ],
      ),
    );
  }

  Widget _filaInfo(IconData icono, String label, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Icon(icono, color: Colors.grey, size: 18),
          const SizedBox(width: 12),
          Text(label,
              style: TextStyle(fontSize: 13, color: Colors.grey[400])),
          const Spacer(),
          Text(valor,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
              overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}