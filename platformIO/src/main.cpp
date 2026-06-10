#include <Arduino.h>
#include <WiFi.h>
#include <HTTPClient.h>
#include <ArduinoJson.h>

#define SENSOR_PIN    13
#define LED_INTERNO    2

const char* ssid       = "HONOR X7";
const char* password   = "0123456789";
const char* serverUrl  = "http://18.116.200.170:5000/sensor";
const char* controlUrl = "http://18.116.200.170:5000/estado_control";

// ── Declaración adelantada ───────────────────────────────────────────────────
void sincronizarControl();

// ── Variables compartidas entre cores ────────────────────────────────────────
volatile bool movimientoDetectado = false;  // Flag puesto por la interrupción
volatile bool sensorActivo        = true;   // Sincronizado con el servidor

portMUX_TYPE mux = portMUX_INITIALIZER_UNLOCKED;  // Mutex para acceso seguro

// ── INTERRUPCIÓN (trigger) — se ejecuta al instante cuando el pin cambia ─────
// Esto es lo que te dijeron: en lugar de leer el pin cada 500ms,
// el ESP32 reacciona inmediatamente al cambio de señal del SR505.
void IRAM_ATTR onMovimiento() {
  portENTER_CRITICAL_ISR(&mux);
  if (sensorActivo) {
    movimientoDetectado = true;
  }
  portEXIT_CRITICAL_ISR(&mux);
}

// ── CORE 0: maneja WiFi, HTTP y sincronización de control ────────────────────
// El Core 1 (loop principal) se dedica solo a leer el sensor y el LED.
void tareaRed(void* param) {
  // Conectar WiFi
  WiFi.begin(ssid, password);
  Serial.print("[Core0] Conectando WiFi");
  while (WiFi.status() != WL_CONNECTED) {
    delay(500);
    Serial.print(".");
  }
  Serial.println("\n[Core0] Conectado! IP: " + WiFi.localIP().toString());

  // Sincronizar estado inicial
  sincronizarControl();

  for (;;) {  // Loop infinito del Core 0
    // ── Enviar datos si hubo movimiento ──────────────────────────────────────
    bool hayMovimiento = false;
    portENTER_CRITICAL(&mux);
    if (movimientoDetectado) {
      hayMovimiento = true;
      movimientoDetectado = false;  // Limpiar flag
    }
    portEXIT_CRITICAL(&mux);

    if (WiFi.status() == WL_CONNECTED) {
      // Enviar estado actual (movimiento o no)
      int estadoPin = digitalRead(SENSOR_PIN);
      HTTPClient http;
      http.begin(serverUrl);
      http.addHeader("Content-Type", "application/x-www-form-urlencoded");
      String body = "movimiento=" + String(estadoPin);
      int code = http.POST(body);
      http.end();

      if (hayMovimiento) {
        Serial.println("[Core0] POST enviado — movimiento=1, code=" + String(code));
      }

      // ── Sincronizar control cada 5 segundos ──────────────────────────────
      static unsigned long ultimaSync = 0;
      if (millis() - ultimaSync >= 5000) {
        ultimaSync = millis();
        sincronizarControl();
      }
    }

    delay(500);  // Core 0 consulta cada 500ms
  }
}

// ── Consulta al servidor si el sensor debe estar activo ──────────────────────
void sincronizarControl() {
  if (WiFi.status() != WL_CONNECTED) return;

  HTTPClient http;
  http.begin(controlUrl);
  int code = http.GET();

  if (code == 200) {
    String payload = http.getString();
    StaticJsonDocument<64> doc;
    if (deserializeJson(doc, payload) == DeserializationError::Ok) {
      portENTER_CRITICAL(&mux);
      sensorActivo = doc["sensor_activo"].as<bool>();
      portEXIT_CRITICAL(&mux);
      Serial.println("[Core0] sensor_activo = " + String(sensorActivo ? "true" : "false"));
    }
  }
  http.end();
}

// ── SETUP ────────────────────────────────────────────────────────────────────
void setup() {
  Serial.begin(115200);
  pinMode(SENSOR_PIN, INPUT_PULLDOWN);
  pinMode(LED_INTERNO, OUTPUT);
  digitalWrite(LED_INTERNO, LOW);

  // Registrar interrupción en RISING (cuando el sensor detecta movimiento)
  // RISING = flanco de subida: pin pasa de LOW a HIGH
  attachInterrupt(digitalPinToInterrupt(SENSOR_PIN), onMovimiento, RISING);

  Serial.println("[Core1] Esperando calibración del sensor (10s)...");
  delay(10000);
  Serial.println("[Core1] Listo!");

  // Lanzar tarea de red en el Core 0
  // Core 1 (loop) se encarga del LED y la interrupción
  xTaskCreatePinnedToCore(
    tareaRed,     // Función
    "TareaRed",   // Nombre
    8192,         // Stack size (bytes)
    NULL,         // Parámetro
    1,            // Prioridad
    NULL,         // Handle
    0             // Core 0
  );
}

// ── CORE 1: loop principal — solo LED ────────────────────────────────────────
void loop() {
  bool activo;
  portENTER_CRITICAL(&mux);
  activo = sensorActivo;
  portEXIT_CRITICAL(&mux);

  if (!activo) {
    digitalWrite(LED_INTERNO, LOW);
    delay(100);
    return;
  }

  // LED refleja el estado del pin en tiempo real
  int estado = digitalRead(SENSOR_PIN);
  digitalWrite(LED_INTERNO, estado == HIGH ? HIGH : LOW);

  if (estado == HIGH) {
    Serial.println("[Core1] MOVIMIENTO detectado");
  }

  delay(100);  // Core 1 más rápido (100ms) para LED más responsivo
}