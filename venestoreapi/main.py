import asyncio
from contextlib import asynccontextmanager
from os import getenv

from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from auth import enrutadorAuth, iniciarDatos
from almacen import enrutadorAlmacen
from caja import enrutadorCaja
from db import asegurarIndices, cliente

SEGUNDOS_ESPERA_SALUD = 3


def opcionesDocumentacion(entorno: str) -> dict:
    """En produccion se apagan /docs, /redoc y /openapi.json: la app movil no
    los necesita y asi no se publica el mapa completo de la API."""
    if entorno.strip().lower() == "produccion":
        return {"docs_url": None, "redoc_url": None, "openapi_url": None}
    return {}


@asynccontextmanager
async def cicloVida(aplicacion: FastAPI):
    try:
        await asegurarIndices()
        await iniciarDatos()
        yield
    finally:
        cliente.close()

app = FastAPI(
    title="Vene-Store API",
    lifespan=cicloVida,
    **opcionesDocumentacion(getenv("ENTORNO", "desarrollo")),
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=[],
    allow_origin_regex=r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$",
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(enrutadorAuth)
app.include_router(enrutadorAlmacen)
app.include_router(enrutadorCaja)

@app.get("/estado")
async def obtenerEstado():
    return {"estado": "activo", "servicio": "Vene-Store API"}


@app.get("/salud")
async def comprobarSalud():
    """Para el monitoreo del proveedor: responde 200 solo si MongoDB contesta.
    El detalle del fallo no se devuelve para no filtrar datos de la conexion."""
    try:
        await asyncio.wait_for(
            cliente.admin.command("ping"),
            timeout=SEGUNDOS_ESPERA_SALUD,
        )
    except Exception:
        raise HTTPException(503, "Base de datos no disponible")

    return {"estado": "activo", "baseDatos": "ok"}
