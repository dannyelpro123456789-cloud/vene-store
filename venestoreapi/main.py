from contextlib import asynccontextmanager
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from auth import enrutadorAuth, iniciarDatos
from almacen import enrutadorAlmacen
from caja import enrutadorCaja
from db import asegurarIndices

@asynccontextmanager
async def cicloVida(aplicacion: FastAPI):
    await asegurarIndices()
    await iniciarDatos()
    yield

app = FastAPI(title="Vene-Store API", lifespan=cicloVida)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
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
