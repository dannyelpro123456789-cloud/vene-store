from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from auth import enrutadorAuth, iniciarDatos
from almacen import enrutadorAlmacen
from caja import enrutadorCaja
from db import asegurarIndices, cliente

@asynccontextmanager
async def cicloVida(aplicacion: FastAPI):
    try:
        await asegurarIndices()
        await iniciarDatos()
        yield
    finally:
        cliente.close()

app = FastAPI(title="Vene-Store API", lifespan=cicloVida)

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
