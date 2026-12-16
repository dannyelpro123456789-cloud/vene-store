# Vene-Store API

Backend REST para Vene-Store, construido con FastAPI y MongoDB.

## Requisitos

- Python 3.10 o superior
- MongoDB accesible desde el equipo o servidor
- Dependencias de `requirements.txt`

## Configuracion local

Crea `venestoreapi/.env` localmente. No subas ese archivo ni pegues sus valores en chats o repositorios publicos.

Variables requeridas:

- `MONGOURL`: URI de MongoDB. En produccion debe apuntar a una base accesible desde el servidor.
- `DBNAME`: nombre de la base de datos.
- `JWTSECRET`: valor aleatorio de al menos 32 caracteres.
- `MASTERCLAVE`: clave del usuario Master, de 12 a 72 caracteres.

Variables opcionales:

- `MASTERCORREO`: correo del Master; por defecto `master@venestore.com`.
- La app movil nativa no requiere configuracion CORS. `localhost` y `127.0.0.1` quedan permitidos solo para pruebas locales de Flutter Web.

Genera el secreto JWT con:

```powershell
python -c "import secrets; print(secrets.token_urlsafe(48))"
```

Instala e inicia en PowerShell:

```powershell
cd F:\Vene-Store\venestoreapi
.\venv\Scripts\Activate.ps1
pip install -r requirements.txt
uvicorn main:app --host 0.0.0.0 --port 8000
```

La API publica `/estado` y la documentacion interactiva en `/docs`.

## Base de datos

Al iniciar, la API asegura indices y ejecuta migraciones versionadas de correos y fechas. Antes de desplegar una version nueva sobre una base que contenga datos importantes, realiza un respaldo de MongoDB. Las fechas deben poder convertirse desde ISO-8601 o `YYYY-MM-DD`; una fecha malformada detiene el arranque para evitar conservar datos inconsistentes.

MongoDB en replica set o Atlas permite transacciones multi-documento. En modo standalone las ventas y entradas de inventario usan compensacion cuando falla la escritura del movimiento.

## Pruebas

```powershell
python -m unittest discover -s tests -v
```

Las pruebas unitarias no necesitan credenciales reales ni modifican los documentos de la base.

Para probar los flujos HTTP completos, define `MONGO_TEST_URL` con una instancia Mongo de pruebas y ejecuta:

```powershell
$env:MONGO_TEST_URL = "mongodb://127.0.0.1:27017/?replicaSet=rs0"
python tests/run_api_integration.py
Remove-Item Env:MONGO_TEST_URL
```

El runner crea una base con nombre aleatorio, arranca una instancia temporal de la API y elimina esa base al terminar. No uses una URI de producción.

## Despliegue en servidor

En el servidor instala Python, crea un entorno virtual e instala las dependencias:

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
```

Configura `MONGOURL`, `DBNAME`, `JWTSECRET` y `MASTERCLAVE` como variables del servicio. No copies el `.env` local al repositorio ni guardes secretos en el código. Ejecuta FastAPI detrás de un servidor HTTPS o proxy inverso:

```bash
uvicorn main:app --host 127.0.0.1 --port 8000
```

El proceso debe quedar administrado por el servicio de procesos del proveedor o por `systemd`. MongoDB debe ser accesible desde ese servidor y contar con respaldos.

Despues de obtener la URL HTTPS publica, compila el APK desde `venestoreapp`:

Despues de obtener la URL HTTPS publica, compila el APK desde `venestoreapp`:

```powershell
cd F:\Vene-Store\venestoreapp
flutter build apk --release --dart-define=API_BASE_URL=https://TU-DOMINIO-DE-API
```

Para distribuir el APK de release, crea una keystore propia y configura `android/key.properties` localmente. Ese archivo y las keystores estan ignorados por Git. No uses la firma debug de desarrollo para Play Store. El identificador Android/iOS es `com.venestore.app.venestoreapp`; confirma que sea el identificador que quieres conservar y que este disponible en las tiendas antes de publicar.

El proyecto iOS se debe compilar y firmar desde macOS con Xcode y una cuenta Apple Developer. Windows no puede generar el IPA final.
