# Vene-Store API

Backend REST para Vene-Store, construido con FastAPI y MongoDB.

## Requisitos

- Python 3.10 o superior
- MongoDB accesible desde el equipo o contenedor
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
- `CORS_ORIGINS`: origenes web permitidos separados por comas. Flutter Web local en `localhost` y `127.0.0.1` ya esta permitido durante desarrollo. Para Android nativo CORS no aplica.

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

## Docker y despliegue

Construye la imagen desde esta carpeta:

```powershell
docker build -t vene-store-api .
```

El contenedor escucha en `PORT` si el proveedor lo define, o en `8000`. Configura las variables requeridas desde el panel de secretos del proveedor; no las hornees en la imagen. MongoDB debe tener una URI accesible desde el contenedor. Termina HTTPS en el proveedor o en un proxy inverso y configura `CORS_ORIGINS` solo con dominios web que realmente utilices.

La imagen prepara la API, pero no crea el servicio de hosting ni la base de datos remota. Para publicar hace falta seleccionar el proveedor, configurar sus secretos y definir la URI de MongoDB.

Despues de obtener la URL HTTPS publica, compila el APK desde `venestoreapp`:

```powershell
cd F:\Vene-Store\venestoreapp
flutter build apk --release --dart-define=API_BASE_URL=https://TU-DOMINIO-DE-API
```
