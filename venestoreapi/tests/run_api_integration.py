import json
import os
import secrets
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from pymongo import MongoClient


API_DIR = Path(__file__).resolve().parents[1]
DB_PREFIX = "vs_int_"


def llamada(base, metodo, ruta, cuerpo=None, token=None):
    datos = None if cuerpo is None else json.dumps(cuerpo).encode("utf-8")
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    solicitud = urllib.request.Request(
        f"{base}{ruta}",
        data=datos,
        headers=headers,
        method=metodo,
    )
    try:
        with urllib.request.urlopen(solicitud, timeout=5) as respuesta:
            texto = respuesta.read().decode("utf-8")
            return respuesta.status, json.loads(texto) if texto else None
    except urllib.error.HTTPError as error:
        texto = error.read().decode("utf-8")
        return error.code, json.loads(texto) if texto else None


def comprobar(actual, esperado, nombre):
    if actual != esperado:
        raise AssertionError(f"{nombre}: esperado HTTP {esperado}, recibido {actual}")


def esperarApi(proceso, base):
    limite = time.monotonic() + 40
    while time.monotonic() < limite:
        if proceso.poll() is not None:
            salida = proceso.stdout.read().decode("utf-8", errors="replace")
            raise RuntimeError(f"La API terminó durante el arranque:\n{salida}")
        try:
            codigo, datos = llamada(base, "GET", "/estado")
            if codigo == 200 and datos.get("estado") == "activo":
                return
        except (OSError, ValueError):
            time.sleep(0.25)
    raise TimeoutError("La API de integración no respondió en 40 segundos")


def ejecutarFlujos(base, clienteMongo, nombreDb, correoMaster, claveMaster):
    comprobar(llamada(base, "GET", "/tiendas")[0], 401, "ruta protegida")
    comprobar(
        llamada(base, "POST", "/registro", {
            "correo": "correo-invalido",
            "clave": "claveValida123",
            "nombreTienda": "Bodega Test",
            "encargado": "Persona Test",
        })[0],
        422,
        "validación de correo",
    )

    datosTienda = {
        "correo": "bodega1@example.com",
        "clave": "claveIntegra123",
        "nombreTienda": "Bodega Integracion",
        "encargado": "Encargado Test",
        "telefono": "04140000001",
    }
    estado, registrada = llamada(base, "POST", "/registro", datosTienda)
    comprobar(estado, 200, "registro tienda")
    idTienda = registrada["idTienda"]
    comprobar(llamada(base, "POST", "/registro", {
        **datosTienda,
        "correo": datosTienda["correo"].upper(),
    })[0], 400, "correo duplicado sin distinguir mayúsculas")
    comprobar(
        llamada(base, "POST", "/login", {
            "correo": datosTienda["correo"],
            "clave": datosTienda["clave"],
        })[0],
        403,
        "login pendiente",
    )

    estado, sesionMaster = llamada(base, "POST", "/login", {
        "correo": correoMaster,
        "clave": claveMaster,
    })
    comprobar(estado, 200, "login Master")
    tokenMaster = sesionMaster["token"]
    comprobar(llamada(base, "GET", "/tiendas", token=tokenMaster)[0], 200, "lista Master")
    comprobar(llamada(
        base,
        "PATCH",
        f"/tienda/{idTienda}/estado",
        {"estado": "activa"},
        tokenMaster,
    )[0], 200, "activar tienda")

    tiendas = llamada(base, "GET", "/tiendas", token=tokenMaster)[1]
    tiendaAntes = next(tienda for tienda in tiendas if tienda["idTienda"] == idTienda)
    comprobar(llamada(
        base,
        "PATCH",
        f"/tienda/{idTienda}/estado",
        {"estado": "activa"},
        tokenMaster,
    )[0], 200, "repetir activación")
    tiendas = llamada(base, "GET", "/tiendas", token=tokenMaster)[1]
    tiendaDespues = next(tienda for tienda in tiendas if tienda["idTienda"] == idTienda)
    assert tiendaAntes["proximoCobro"] == tiendaDespues["proximoCobro"]

    estado, sesionTienda = llamada(base, "POST", "/login", {
        "correo": datosTienda["correo"],
        "clave": datosTienda["clave"],
    })
    comprobar(estado, 200, "login tienda activa")
    tokenTienda = sesionTienda["token"]
    comprobar(llamada(base, "GET", "/sesion", token=tokenTienda)[1]["idTienda"], idTienda, "perfil sesión")

    estado, producto = llamada(base, "POST", "/productos", {
        "codigo": "",
        "nombre": "Producto Integracion",
        "costoUsd": 1.0,
        "precioUsd": 2.5,
        "stock": 3,
    }, tokenTienda)
    comprobar(estado, 200, "crear producto")
    codigo = producto["codigo"]
    comprobar(codigo, "00001", "código correlativo")
    comprobar(llamada(base, "GET", "/productos", token=tokenTienda)[0], 200, "listar productos")

    datosSegundaTienda = {
        "correo": "bodega2@example.com",
        "clave": "claveIntegra456",
        "nombreTienda": "Segunda Bodega",
        "encargado": "Segundo Encargado",
    }
    estado, segundaTienda = llamada(base, "POST", "/registro", datosSegundaTienda)
    comprobar(estado, 200, "registro segunda tienda")
    idSegundaTienda = segundaTienda["idTienda"]
    comprobar(llamada(
        base,
        "PATCH",
        f"/tienda/{idSegundaTienda}/estado",
        {"estado": "activa"},
        tokenMaster,
    )[0], 200, "activar segunda tienda")
    estado, segundaSesion = llamada(base, "POST", "/login", {
        "correo": datosSegundaTienda["correo"],
        "clave": datosSegundaTienda["clave"],
    })
    comprobar(estado, 200, "login segunda tienda")
    productosSegundaTienda = llamada(
        base,
        "GET",
        "/productos",
        token=segundaSesion["token"],
    )[1]
    comprobar(productosSegundaTienda, [], "aislamiento de inventario entre tiendas")

    statusCero = llamada(base, "PATCH", "/tasa", {"tasaDia": 0}, tokenTienda)[0]
    comprobar(statusCero, 422, "rechazar tasa cero")
    comprobar(llamada(base, "PATCH", "/tasa", {"tasaDia": 50}, tokenTienda)[0], 200, "actualizar tasa")

    estado, entrada = llamada(base, "PATCH", "/mercancia", {
        "codigo": codigo,
        "cantidad": 2,
    }, tokenTienda)
    comprobar(estado, 200, "entrada mercancía")
    comprobar(entrada["stockNuevo"], 5, "stock tras entrada")

    def entradaConcurrente(cantidad):
        return llamada(base, "PATCH", "/mercancia", {
            "codigo": codigo,
            "cantidad": cantidad,
        }, tokenTienda)

    with ThreadPoolExecutor(max_workers=2) as pool:
        resultadosEntradas = list(pool.map(entradaConcurrente, (1, 2)))
    for codigoEstado, _ in resultadosEntradas:
        comprobar(codigoEstado, 200, "entrada concurrente")
    inventarioTrasEntradas = llamada(base, "GET", "/productos", token=tokenTienda)[1]
    comprobar(inventarioTrasEntradas[0]["stock"], 8, "stock sin incrementos perdidos")

    estado, venta = llamada(base, "POST", "/cobrar", {
        "items": [{"codigo": codigo, "cantidad": 2}],
        "monedaPago": "Bs",
    }, tokenTienda)
    comprobar(estado, 200, "cobro")
    comprobar(venta["totalUsd"], 5.0, "total de venta USD")
    comprobar(venta["totalBs"], 250.0, "total de venta Bs")

    estado, inventario = llamada(base, "GET", "/productos", token=tokenTienda)
    comprobar(estado, 200, "inventario después de venta")
    comprobar(inventario[0]["stock"], 6, "stock después de venta")
    comprobar(inventario[0]["vendidos"], 2, "unidades vendidas")
    comprobar(llamada(base, "POST", "/cobrar", {
        "items": [{"codigo": codigo, "cantidad": 10}],
        "monedaPago": "Bs",
    }, tokenTienda)[0], 400, "rechazar stock insuficiente")
    inventarioTrasRechazo = llamada(base, "GET", "/productos", token=tokenTienda)[1]
    comprobar(inventarioTrasRechazo[0]["stock"], 6, "no modificar stock en venta rechazada")

    estado, cuaderno = llamada(base, "GET", "/cuaderno", token=tokenTienda)
    comprobar(estado, 200, "cuaderno")
    comprobar(cuaderno["ventasUsd"], 5.0, "total cuaderno USD")
    comprobar(cuaderno["gananciaUsd"], 3.0, "ganancia cuaderno USD")

    comprobar(llamada(base, "GET", "/cierre/resumen", token=tokenTienda)[0], 200, "resumen cierre")
    comprobar(llamada(base, "POST", "/cierre/guardar", token=tokenTienda)[0], 200, "guardar cierre")
    comprobar(llamada(base, "GET", "/cierre/historial", token=tokenTienda)[0], 200, "historial cierres")

    comprobar(llamada(base, "POST", "/master/demo", token=tokenMaster)[0], 404, "la sesión demo ya no existe")
    comprobar(llamada(
        base,
        "PATCH",
        f"/tienda/{idTienda}/estado",
        {"estado": "suspendida"},
        tokenMaster,
    )[0], 200, "suspender tienda")
    comprobar(llamada(base, "GET", "/productos", token=tokenTienda)[0], 403, "bloquear tienda suspendida")

    for intento in range(10):
        status, _ = llamada(base, "POST", "/login", {
            "correo": "rate-limit@example.test",
            "clave": "claveErrada",
        })
        comprobar(status, 401, f"intento inválido {intento + 1}")
    comprobar(llamada(base, "POST", "/login", {
        "correo": "rate-limit@example.test",
        "clave": "claveErrada",
    })[0], 429, "limitar intentos de login")

    db = clienteMongo[nombreDb]
    print("API integration flows passed: auth, tenancy, stock, sales, close, subscriptions, rate limit")


def main():
    mongoUrl = os.getenv("MONGO_TEST_URL", "").strip()
    if not mongoUrl:
        raise SystemExit(
            "Define MONGO_TEST_URL con una instancia Mongo de pruebas. "
            "No se reutiliza MONGOURL para evitar tocar datos de desarrollo o producción."
        )

    nombreDb = f"{DB_PREFIX}{uuid.uuid4().hex[:8]}"
    correoMaster = "master-integration@example.test"
    claveMaster = f"Integration-{secrets.token_urlsafe(18)}"
    puerto = socket.socket()
    puerto.bind(("127.0.0.1", 0))
    numeroPuerto = puerto.getsockname()[1]
    puerto.close()
    base = f"http://127.0.0.1:{numeroPuerto}"

    clienteMongo = MongoClient(mongoUrl, serverSelectionTimeoutMS=5000)
    clienteMongo.admin.command("ping")
    if nombreDb in clienteMongo.list_database_names():
        raise RuntimeError("El nombre de base temporal ya existe; se cancela para proteger datos")

    entorno = os.environ.copy()
    entorno.update({
        "MONGOURL": mongoUrl,
        "DBNAME": nombreDb,
        "JWTSECRET": secrets.token_urlsafe(48),
        "MASTERCLAVE": claveMaster,
        "MASTERCORREO": correoMaster,
    })
    proceso = subprocess.Popen(
        [sys.executable, "-m", "uvicorn", "main:app", "--host", "127.0.0.1", "--port", str(numeroPuerto)],
        cwd=API_DIR,
        env=entorno,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )

    try:
        esperarApi(proceso, base)
        ejecutarFlujos(base, clienteMongo, nombreDb, correoMaster, claveMaster)
    finally:
        proceso.terminate()
        try:
            salida, _ = proceso.communicate(timeout=10)
        except subprocess.TimeoutExpired:
            proceso.kill()
            salida, _ = proceso.communicate()
        if proceso.returncode not in (0, -15, 143) and salida:
            print(salida.decode("utf-8", errors="replace"), file=sys.stderr)
        if nombreDb.startswith(DB_PREFIX):
            clienteMongo.drop_database(nombreDb)
        clienteMongo.close()


if __name__ == "__main__":
    main()