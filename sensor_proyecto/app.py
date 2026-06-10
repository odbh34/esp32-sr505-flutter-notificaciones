from flask import Flask, request, jsonify, render_template
import psycopg2
import json
import os
import threading
from datetime import datetime

# imports de Firebase
import firebase_admin
from firebase_admin import credentials, messaging

app = Flask(__name__)

DB_CONFIG = {
    'host': 'localhost',
    'database': 'sensordb',
    'user': 'sensoruser',
    'password': '123456789'
}

ultimo_registro = None
sensor_activo = True

# inicializar Firebase Admin SDK
cred = credentials.Certificate('/home/ubuntu/sensor_proyecto/firebase_key.json')
firebase_admin.initialize_app(cred)

# token del dispositivo Flutter (se actualiza desde la app)
flutter_token = None


def get_db():
    return psycopg2.connect(**DB_CONFIG)


def init_db():
    conn = get_db()
    cur = conn.cursor()
    cur.execute('''
        CREATE TABLE IF NOT EXISTS detecciones (
            id SERIAL PRIMARY KEY,
            timestamp TIMESTAMP NOT NULL,
            movimiento BOOLEAN NOT NULL
        )
    ''')
    cur.execute('''
        CREATE TABLE IF NOT EXISTS fcm_tokens (
            id SERIAL PRIMARY KEY,
            token TEXT NOT NULL,
            updated_at TIMESTAMP DEFAULT NOW()
        )
    ''')
    conn.commit()
    cur.close()
    conn.close()


def enviar_push(titulo, cuerpo):
    global flutter_token

    if not flutter_token:
        try:
            conn = get_db()
            cur = conn.cursor()
            cur.execute('SELECT token FROM fcm_tokens ORDER BY updated_at DESC LIMIT 1')
            row = cur.fetchone()
            cur.close()
            conn.close()
            if row:
                flutter_token = row[0]
        except Exception as e:
            print(f'Error obteniendo token FCM: {e}')
            return

    if not flutter_token:
        print('No hay token FCM registrado todavía')
        return

    try:
        message = messaging.Message(
            data={
                'title': titulo,
                'body': cuerpo,
            },
            android=messaging.AndroidConfig(
                priority='high',
            ),
            token=flutter_token,
        )
        response = messaging.send(message)
        print(f'Push enviado correctamente: {response}')
    except Exception as e:
        print(f'Error enviando push: {e}')

@app.route('/registrar_token', methods=['POST'])
def registrar_token():
    global flutter_token
    token = request.form.get('token') or request.json.get('token')
    if not token:
        return jsonify({'error': 'token requerido'}), 400

    flutter_token = token

    try:
        conn = get_db()
        cur = conn.cursor()
        cur.execute('DELETE FROM fcm_tokens')
        cur.execute('INSERT INTO fcm_tokens (token, updated_at) VALUES (%s, %s)', (token, datetime.now()))
        conn.commit()
        cur.close()
        conn.close()
    except Exception as e:
        print(f'Error guardando token: {e}')

    return jsonify({'ok': True})


@app.route('/sensor', methods=['POST'])
def recibir_sensor():
    global ultimo_registro, sensor_activo
    if not sensor_activo:
        return 'IGNORADO', 200

    movimiento = request.form.get('movimiento', '0') == '1'
    ahora = datetime.now()
    estado = {'movimiento': movimiento, 'timestamp': ahora.strftime('%Y-%m-%d %H:%M:%S')}

    with open('estado.json', 'w') as f:
        json.dump(estado, f)

    if movimiento:
        if ultimo_registro is None or (ahora - ultimo_registro).total_seconds() >= 15:
            ultimo_registro = ahora
            conn = get_db()
            cur = conn.cursor()
            cur.execute('INSERT INTO detecciones (timestamp, movimiento) VALUES (%s, %s)', (ahora, True))
            conn.commit()
            cur.close()
            conn.close()

            # Enviar push en hilo separado para no bloquear la respuesta al ESP32
            threading.Thread(
                target=enviar_push,
                args=('🚨 Movimiento detectado', f'Sensor SR505 — {ahora.strftime("%H:%M:%S")}'),
                daemon=True
            ).start()

    return 'OK', 200


@app.route('/estado')
def estado():
    if not os.path.exists('estado.json'):
        return jsonify({'movimiento': False, 'timestamp': 'Sin datos aún'})
    with open('estado.json') as f:
        return jsonify(json.load(f))


@app.route('/historial_json')
def historial_json():
    fecha = request.args.get('fecha')
    conn = get_db()
    cur = conn.cursor()
    if fecha:
        cur.execute(
            'SELECT timestamp FROM detecciones WHERE timestamp::date = %s ORDER BY timestamp DESC LIMIT 50',
            (fecha,)
        )
    else:
        cur.execute('SELECT timestamp FROM detecciones ORDER BY timestamp DESC LIMIT 50')
    rows = cur.fetchall()
    cur.close()
    conn.close()
    return jsonify([{'timestamp': r[0].strftime('%Y-%m-%d %H:%M:%S')} for r in rows])


@app.route('/conteo_hoy')
def conteo_hoy():
    conn = get_db()
    cur = conn.cursor()
    cur.execute("SELECT COUNT(*) FROM detecciones WHERE timestamp::date = CURRENT_DATE")
    count = cur.fetchone()[0]
    cur.close()
    conn.close()
    return jsonify({'total': count})


@app.route('/control', methods=['POST'])
def control():
    global sensor_activo
    accion = request.form.get('accion')
    if accion == 'apagar':
        sensor_activo = False
    elif accion == 'encender':
        sensor_activo = True
    return jsonify({'sensor_activo': sensor_activo})


@app.route('/estado_control')
def estado_control():
    return jsonify({'sensor_activo': sensor_activo})


@app.route('/senal')
def senal():
    fecha = request.args.get('fecha', datetime.now().strftime('%Y-%m-%d'))
    conn = get_db()
    cur = conn.cursor()
    cur.execute('''
        SELECT timestamp FROM detecciones
        WHERE timestamp::date = %s
        ORDER BY timestamp ASC
    ''', (fecha,))
    rows = cur.fetchall()
    cur.close()
    conn.close()
    return jsonify([r[0].strftime('%Y-%m-%d %H:%M:%S') for r in rows])


@app.route('/')
def index():
    return render_template('index.html')


@app.route('/historial')
def historial():
    return render_template('historial.html')


if __name__ == '__main__':
    init_db()
    app.run(host='0.0.0.0', port=5000)
