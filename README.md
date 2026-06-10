# Sistema de Seguridad SR505 + ESP32 + AWS + App Móvil

**Alumno:** Oscar David Barrientos Huillca - 225419

Sistema IoT de detección de movimiento con notificaciones push en tiempo real. El ESP32 lee el sensor PIR SR505 mediante interrupciones por hardware, envía datos a un servidor Flask en AWS EC2, y una **app Flutter** recibe notificaciones push (Firebase Cloud Messaging) al instante cuando se detecta movimiento.

---

## Capturas

| Monitor (Web) | Monitor (App) | Historial (App) | Configuración (App) |
|---|---|---|---|
| ![Monitor Web](monitor_aws.png) | ![Monitor App](monitor_app.jpg) | ![Historial App](historial_app.jpg) | ![Configuración App](configuracion_app.jpg) |

---

## Estructura del Proyecto

```
notificaciones-AWS/
├── platformIO/                      # Firmware ESP32 (PlatformIO)
│   ├── src/
│   │   └── main.cpp                 # Código con FreeRTOS (dual-core)
│   └── platformio.ini               # Configuración ESP32 + ArduinoJson
│
├── sensor_proyecto/                 # Servidor Flask (AWS EC2)
│   ├── app.py                       # API REST + PostgreSQL
│   └── templates/
│       ├── index.html               # Dashboard web con gráfico digital
│       └── historial.html           # Página de historial
│
└── sensor_sr505/                    # App Flutter (Android/iOS)
    ├── lib/
    │   └── main.dart                # Código con 3 pantallas + FCM
    ├── pubspec.yaml                 # Dependencias: Firebase, http, etc.
    └── android/ ios/ web/           # Build targets
```

---

## Arquitectura del Sistema

```
SR505 ──▶ ESP32 (interrupción RISING)
              │
              │ Core 0: WiFi + HTTP POST (c/500ms)
              │ Core 1: LED + interrupción
              ▼
      ┌───────────────┐
      │  Flask (EC2)  │──▶ PostgreSQL
      │  Puerto 5000   │
      └───────┬───────┘
              │
     ┌────────┴────────┐
     ▼                  ▼
  Web (HTML/JS)    App Flutter
  (gráfico en       (FCM push
   tiempo real)      + polling)
```

| Capa | Tecnología |
|---|---|
| Hardware | ESP32 WROOM-32 + Sensor PIR SR505 |
| Firmware | C++ con Arduino Framework, FreeRTOS (dual-core) |
| Backend | Python 3.12 + Flask |
| Base de datos | PostgreSQL 14 |
| Servidor | AWS EC2 Ubuntu 24.04 |
| App móvil | Flutter 3.x + Firebase Cloud Messaging |
| Notificaciones | FCM + flutter_local_notifications |
| Protocolo | HTTP REST sobre WiFi |

---

## Dual-Core ESP32

El firmware aprovecha los dos núcleos del ESP32:

| Core | Rol | Tareas |
|---|---|---|
| **Core 0** | Red y control | Conexión WiFi, HTTP POST cada 500ms, consulta `/estado_control` cada 5s |
| **Core 1** | Sensor y LED | loop() rápido (100ms), manejo de interrupción RISING, control del LED |

La interrupción se dispara con **RISING** (flanco de subida), por lo que el ESP32 reacciona al instante cuando el SR505 detecta movimiento, sin necesidad de polling.

---

## Conexión del Hardware

| Pin SR505 | Pin ESP32 | Función |
|---|---|---|
| VCC | VIN (5V) | Alimentación |
| GND | GND | Tierra |
| OUT | GPIO13 | Señal digital (interrupción RISING) |

> El LED integrado en **GPIO2** se enciende cuando hay movimiento. Al desactivar el sensor desde la web o la app, el LED se apaga.

---

## Notificaciones Push (FCM)

La app Flutter usa **Firebase Cloud Messaging** para recibir notificaciones en tiempo real:

```
Flujo de notificación:
─────────────────────
Sensor detecta movimiento
    → ESP32 POST /sensor
    → Flask guarda en BD
    → Firebase Admin SDK envía push FCM
    → App recibe notificación:
        • Foreground: diálogo rojo + notificación local
        • Background: notificación con full-screen intent
```

La app recibe FCM en **foreground** (diálogo + notificación local), en **background** (full-screen intent) y registra su token en `/registrar_token`. El servidor guarda el token en PostgreSQL (`fcm_tokens`) y envía el push en un hilo separado para no bloquear la respuesta al ESP32.

---

## Endpoints de la API

| Endpoint | Método | Descripción |
|---|---|---|
| `/` | GET | Dashboard web con gráfico |
| `/historial` | GET | Página de historial |
| `/sensor` | POST | Recibe datos del ESP32 (`movimiento=0/1`) |
| `/estado` | GET | Estado actual en JSON |
| `/historial_json` | GET | Detecciones filtrables por fecha |
| `/conteo_hoy` | GET | Total de detecciones del día |
| `/control` | POST | ON/OFF del sensor (`accion=apagar/encender`) |
| `/estado_control` | GET | Estado del control (consultado por ESP32) |
| `/señal` | GET | Timestamps de detecciones por fecha |
| `/registrar_token` | POST | Registro de token FCM desde la app |

---

## Control Remoto del Sensor

El sensor se puede activar/desactivar desde la web o la app:

```
Botón web/app ──POST /control──▶ Flask (sensor_activo = False)
                                      │
ESP32 ──GET /estado_control (c/5s)──▶ {"sensor_activo": false}
                                      │
                    LED apagado, sin lecturas, sin envíos HTTP
```

Cuando el sensor está desactivado:
- El gráfico web muestra una **zona gris rayada**
- La app muestra estado "Sensor desactivado" con icono `sensors_off`
- El ESP32 no envía datos (ignorados también por el servidor)

---

## App Móvil (Flutter)

Tres pantallas con navegación inferior:

### 1. Monitor
- Estado en tiempo real (movimiento/sin movimiento/desactivado)
- Detecciones hoy y última detección
- Switch para activar/desactivar sensor
- Gráfico de señal digital (últimos 5 min) con painter personalizado
- Polling cada 3 segundos

### 2. Historial
- Lista de detecciones con fecha y hora
- Filtro por selector de fecha (DatePicker)
- Indicador de cantidad de registros

### 3. Configuración
- Activar/desactivar alerta full-screen
- Información del sistema (servidor, sensor, placa)

---

## Instalación y Despliegue

### Servidor (EC2)

```bash
sudo apt update
sudo apt install python3-full python3-venv postgresql -y
sudo timedatectl set-timezone America/Lima

mkdir ~/sensor_proyecto && cd ~/sensor_proyecto
mkdir templates
python3 -m venv venv
source venv/bin/activate
pip install flask psycopg2-binary
```

```bash
sudo -u postgres psql -c "CREATE DATABASE sensordb;"
sudo -u postgres psql -c "CREATE USER sensoruser WITH PASSWORD 'tu_password';"
sudo -u postgres psql -c "GRANT ALL PRIVILEGES ON DATABASE sensordb TO sensoruser;"
sudo -u postgres psql -d sensordb -c "GRANT ALL ON SCHEMA public TO sensoruser;"
```

### Servicio systemd

```ini
[Unit]
Description=Sensor SR505 Flask App
After=network.target

[Service]
User=ubuntu
WorkingDirectory=/home/ubuntu/sensor_proyecto
Environment="PATH=/home/ubuntu/sensor_proyecto/venv/bin"
ExecStart=/home/ubuntu/sensor_proyecto/venv/bin/python3 app.py
Restart=always

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl daemon-reload && sudo systemctl enable sensor && sudo systemctl start sensor
```

### Firmware ESP32

En `platformIO/src/main.cpp` editar:

```cpp
const char* ssid       = "TU_WIFI";
const char* password   = "TU_PASSWORD";
const char* serverUrl  = "http://TU_IP_EC2:5000/sensor";
const char* controlUrl = "http://TU_IP_EC2:5000/estado_control";
```

### App Flutter

```bash
cd sensor_sr505
flutter pub get
flutter run
```

> Requiere archivo `google-services.json` en `android/app/` para FCM.

---

## Dependencias

### Firmware (PlatformIO)

```ini
lib_deps =
    bblanchon/ArduinoJson @ ^6.21.3
```

### App Flutter (pubspec.yaml)

```yaml
dependencies:
  firebase_core: ^3.6.0
  firebase_messaging: ^15.1.3
  flutter_local_notifications: ^17.2.2
  http: ^1.2.2
  shared_preferences: ^2.3.2
  permission_handler: ^11.3.1
```

---

## Comandos Útiles

```bash
# Estado del servicio
sudo systemctl status sensor

# Logs en tiempo real
journalctl -u sensor -f

# Últimas detecciones en BD
sudo -u postgres psql -d sensordb -c \
  "SELECT * FROM detecciones ORDER BY id DESC LIMIT 10;"

# Limpiar tabla
sudo -u postgres psql -d sensordb -c \
  "TRUNCATE TABLE detecciones RESTART IDENTITY;"
```

---

## Características

- Interrupción por hardware RISING — respuesta instantánea al movimiento
- Arquitectura dual-core (Core 0: red, Core 1: sensor/LED)
- Gráfico de señal digital en web y app (últimos 5-8 min)
- Zona gris rayada cuando el sensor está desactivado
- Control remoto ON/OFF desde web y app
- App con 3 pantallas: Monitor, Historial, Configuración
- Notificaciones push FCM vía Firebase Admin SDK
- Alerta full-screen opcional sobre otras apps
- Mecanismo anti-rebote (cooldown 15s)
- Historial con filtro por fecha
- Servicio systemd para disponibilidad continua

---

## Limitaciones y Pendientes

- La comunicación no usa HTTPS (sin cifrado)
- No hay autenticación de usuarios
- El gráfico se reinicia al recargar la página
- Estado ON/OFF del sensor se pierde si Flask se reinicia
- Flask corre en modo desarrollo (no apto para alta concurrencia)
- El ESP32 tarda hasta 5s en reaccionar al cambio de estado (intervalo de consulta)
