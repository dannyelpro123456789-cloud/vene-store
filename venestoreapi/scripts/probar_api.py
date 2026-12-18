"""Prueba de humo de la API contra una base real (por ejemplo MongoDB Atlas).

Uso (con la API ya corriendo y su .env configurado):

    cd venestoreapi
    python scripts/probar_api.py                       # http://127.0.0.1:8000
    python scripts/probar_api.py https://mi-api.com    # otra direccion

Lee MASTERCORREO / MASTERCLAVE / MONGOURL del .env (o pide la clave por
teclado). No imprime ninguna clave ni la cadena de conexion.

Trabaja SOLO en la tienda demo del master: crea un producto de prueba, lo
vende, anula la venta, guarda el cierre y borra el producto. No toca tiendas
reales. Si algo falla en el medio, puede quedar un producto "ZZ-PRUEBA".
"""
import getpass
import json
import os
import sys
import urllib.error
import urllib.request

CODIGO_PRUEBA = "ZZPRUEBA"


class Fallo(Exception):
    pass


def pedir_http(base):
    def pedir(metodo, ruta, cuerpo=None, token=None):
        datos = json.dumps(cuerpo).encode() if cuerpo is not None else None
        peticion = urllib.request.Request(base + ruta, data=datos, method=metodo)
        peticion.add_header("Content-Type", "application/json")
        if token:
            peticion.add_header("Authorization", f"Bearer {token}")
        try:
            with urllib.request.urlopen(peticion, timeout=20) as r:
                return r.status, json.loads(r.read() or b"null")
        except urllib.error.HTTPError as e:
            try:
                return e.code, json.loads(e.read() or b"null")
            except Exception:
                return e.code, None

    return pedir


def _detalle(respuesta):
    """Texto de error de la API (nunca lleva claves)."""
    if isinstance(respuesta, dict) and isinstance(respuesta.get("detail"), str):
        return respuesta["detail"]
    return ""


def ejecutar(pedir, correo, clave, mostrar=print):
    """Devuelve (pasos_ok, lista_de_fallos). `pedir` hace la peticion HTTP."""
    resultados = []

    def paso(nombre, condicion, detalle=""):
        mostrar(f"  [{'OK' if condicion else 'FALLA'}] {nombre}"
                + (f"  -> {detalle}" if detalle and not condicion else ""))
        resultados.append((nombre, condicion))
        if not condicion:
            raise Fallo(nombre)

    token = None
    try:
        codigo, r = pedir("GET", "/salud")
        paso("La API responde y la base de datos contesta (/salud)",
             codigo == 200 and (r or {}).get("baseDatos") == "ok", f"HTTP {codigo}")

        codigo, r = pedir("POST", "/login", {"correo": correo, "clave": clave})
        paso("Login del master", codigo == 200, f"HTTP {codigo} {_detalle(r)}")
        master = r["token"]

        codigo, r = pedir("POST", "/master/demo", token=master)
        paso("Abrir la tienda demo", codigo == 200, f"HTTP {codigo} {_detalle(r)}")
        token = r["token"]

        # Por si una prueba anterior quedo a medias.
        pedir("DELETE", f"/productos/{CODIGO_PRUEBA}", token=token)

        codigo, r = pedir("POST", "/productos", {
            "codigo": CODIGO_PRUEBA, "nombre": "Producto de prueba",
            "costoUsd": 1.0, "precioUsd": 2.0, "stock": 10}, token)
        paso("Crear producto", codigo == 200, f"HTTP {codigo} {r}")

        codigo, r = pedir("PATCH", f"/productos/{CODIGO_PRUEBA}", {"precioUsd": 3.0}, token)
        paso("Editar precio", codigo == 200 and r.get("precioUsd") == 3.0, f"HTTP {codigo}")

        codigo, r = pedir("PATCH", "/mercancia", {"codigo": CODIGO_PRUEBA, "cantidad": 5}, token)
        paso("Meter stock (10 + 5)", codigo == 200 and r.get("stockNuevo") == 15, f"HTTP {codigo}")

        codigo, r = pedir("POST", "/cobrar", {
            "items": [{"codigo": CODIGO_PRUEBA, "cantidad": 3}], "monedaPago": "USD"}, token)
        paso("Cobrar 3 unidades", codigo == 200 and r.get("totalUsd") == 9.0, f"HTTP {codigo} {r}")
        id_venta = r["idVenta"]

        codigo, r = pedir("GET", "/productos", token=token)
        prod = next((p for p in r if p["codigo"] == CODIGO_PRUEBA), {})
        paso("El stock bajo a 12", prod.get("stock") == 12 and prod.get("vendidos") == 3,
             f"stock={prod.get('stock')}")

        codigo, r = pedir("GET", "/ventas/hoy", token=token)
        paso("La venta sale en 'Ventas de hoy'",
             codigo == 200 and any(v["idVenta"] == id_venta for v in r))

        codigo, r = pedir("POST", "/cierre/guardar", token=token)
        paso("Guardar el cierre del dia", codigo == 200, f"HTTP {codigo}")
        ventas_antes = r["cierre"]["ventasUsd"]

        codigo, r = pedir("DELETE", f"/ventas/{id_venta}", token=token)
        paso("Anular la venta", codigo == 200 and r.get("cierreActualizado") is True,
             f"HTTP {codigo} {r}")

        codigo, r = pedir("GET", "/productos", token=token)
        prod = next((p for p in r if p["codigo"] == CODIGO_PRUEBA), {})
        paso("El stock volvio a 15", prod.get("stock") == 15 and prod.get("vendidos") == 0,
             f"stock={prod.get('stock')}")

        codigo, r = pedir("GET", "/cierre/historial", token=token)
        hoy = r[0] if codigo == 200 and r else {}
        paso("El cierre guardado se actualizo al anular",
             hoy.get("ventasUsd") == round(ventas_antes - 9.0, 2),
             f"antes={ventas_antes} ahora={hoy.get('ventasUsd')}")

        codigo, _ = pedir("DELETE", f"/ventas/{id_venta}", token=token)
        paso("Anular otra vez es rechazado (no duplica stock)", codigo == 400, f"HTTP {codigo}")
    except Fallo:
        pass
    except urllib.error.URLError:
        mostrar("  [FALLA] No se pudo conectar a la API. Esta corriendo? "
                "(uvicorn main:app) y la direccion es la correcta?")
        resultados.append(("sin conexion con la API", False))
    except Exception as error:  # JSON, etc.
        mostrar(f"  [FALLA] Error inesperado: {type(error).__name__}")
        resultados.append(("error inesperado", False))
    finally:
        if token:
            codigo, _ = pedir("DELETE", f"/productos/{CODIGO_PRUEBA}", token=token)
            mostrar(f"  [{'OK' if codigo == 200 else '--'}] Limpieza: borrar producto de prueba")

    fallos = [n for n, ok in resultados if not ok]
    return len(resultados) - len(fallos), fallos


def revisar_transacciones(mostrar=print):
    """Pregunta a MongoDB (con MONGOURL) si soporta transacciones."""
    url = os.getenv("MONGOURL")
    if not url:
        mostrar("  [--] MONGOURL no esta definido; se omite la revision de transacciones")
        return
    try:
        from pymongo import MongoClient
        info = MongoClient(url, serverSelectionTimeoutMS=8000).admin.command("hello")
        ok = bool(info.get("setName")) or info.get("msg") == "isdbgrid"
        mostrar(f"  [{'OK' if ok else 'AVISO'}] Transacciones "
                + ("disponibles (replica set)" if ok else
                   "NO disponibles: la API usara el modo de compensacion"))
    except Exception as error:
        mostrar(f"  [FALLA] No se pudo consultar MongoDB directamente: {type(error).__name__}")


def main():
    try:
        from dotenv import load_dotenv
        load_dotenv()
    except ImportError:
        pass

    base = (sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8000").rstrip("/")
    correo = os.getenv("MASTERCORREO", "master@venestore.com")
    clave = os.getenv("MASTERCLAVE") or getpass.getpass("Clave del master: ")

    print(f"\nProbando {base}\n")
    ok, fallos = ejecutar(pedir_http(base), correo, clave)
    revisar_transacciones()
    print()
    if fallos:
        print(f"RESULTADO: fallo en -> {fallos[0]}")
        sys.exit(1)
    print(f"RESULTADO: todo bien ({ok} comprobaciones)")


if __name__ == "__main__":
    main()
