from datetime import datetime, timezone, timedelta
from typing import Literal
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel

from db import tiendas
from seguridad import (
    crearToken,
    encriptarClave,
    verificarClave,
    tiendaActual,
)

enrutadorAuth = APIRouter()


class ModeloLogin(BaseModel):
    correo: str
    clave: str


class ModeloRegistro(BaseModel):
    correo: str
    clave: str
    nombreTienda: str
    encargado: str
    telefono: str = ""


class ModeloEstadoTienda(BaseModel):
    estado: Literal["activa", "pendiente", "suspendida"]


async def iniciarDatos():
    master = await tiendas.find_one({"correo": "master@venestore.com"})

    if not master:
        ahora = datetime.now(timezone.utc)

        await tiendas.insert_one({
            "idTienda": "master",
            "correo": "master@venestore.com",
            "clave": encriptarClave("master2026"),
            "tienda": "Master",
            "rol": "master",
            "estado": "activa",
            "tasa": 40.0,
            "telefono": "0000000000",
            "fecha": ahora.strftime("%Y-%m-%d"),
            "cobro": (ahora + timedelta(days=365)).strftime("%Y-%m-%d"),
        })

    demo = await tiendas.find_one({"correo": "demo@venestore.com"})

    if not demo:
        ahora = datetime.now(timezone.utc)

        await tiendas.insert_one({
            "idTienda": "demo",
            "correo": "demo@venestore.com",
            "clave": encriptarClave("demo2026"),
            "tienda": "Bodega Demo",
            "rol": "tienda",
            "estado": "activa",
            "tasa": 40.0,
            "telefono": "04140000000",
            "fecha": ahora.strftime("%Y-%m-%d"),
            "cobro": (ahora + timedelta(days=30)).strftime("%Y-%m-%d"),
        })


@enrutadorAuth.post("/login")
async def iniciarSesion(entrada: ModeloLogin):
    tienda = await tiendas.find_one({"correo": entrada.correo})

    if not tienda:
        raise HTTPException(401, "Credenciales invalidas")

    claveValida = False

    try:
        claveValida = verificarClave(
            entrada.clave,
            tienda.get("clave", ""),
        )
    except Exception:
        claveValida = entrada.clave == tienda.get("clave", "")

    if not claveValida:
        raise HTTPException(401, "Credenciales invalidas")

    rol = tienda.get("rol", "tienda")
    estado = tienda.get("estado", "")

    if rol != "master" and estado != "activa":
        raise HTTPException(
            403,
            "Suscripcion inactiva o pendiente de pago",
        )

    idTienda = tienda.get("idTienda", "")
    token = crearToken({
        "idTienda": idTienda,
        "rol": rol,
    })

    return {
        "token": token,
        "rol": rol,
        "nombreTienda": tienda.get("tienda", ""),
        "tasaDia": float(tienda.get("tasa", 40.0)),
        "idTienda": idTienda,
    }


@enrutadorAuth.post("/registro")
async def registrarTienda(entrada: ModeloRegistro):
    existente = await tiendas.find_one({"correo": entrada.correo})

    if existente:
        raise HTTPException(
            400,
            "El correo ya se encuentra registrado",
        )

    ahora = datetime.now(timezone.utc)
    idTienda = uuid4().hex[:10]

    nuevaTienda = {
        "idTienda": idTienda,
        "correo": entrada.correo,
        "clave": encriptarClave(entrada.clave),
        "tienda": entrada.nombreTienda.strip(),
        "encargado": entrada.encargado.strip(),
        "telefono": entrada.telefono.strip(),
        "estado": "pendiente",
        "rol": "tienda",
        "tasa": 40.0,
        "fecha": ahora.strftime("%Y-%m-%d"),
        "cobro": (ahora + timedelta(days=30)).strftime("%Y-%m-%d"),
    }

    await tiendas.insert_one(nuevaTienda)

    return {
        "mensaje": "Tienda registrada con exito",
        "idTienda": idTienda,
        "nombreTienda": nuevaTienda["tienda"],
        "encargado": nuevaTienda["encargado"],
        "estado": "pendiente",
        "proximoCobro": nuevaTienda["cobro"],
    }


@enrutadorAuth.get("/tiendas")
async def listarTiendas(
    tiendaSesion: dict = Depends(tiendaActual),
):
    if tiendaSesion.get("rol") != "master":
        raise HTTPException(
            403,
            "Acceso exclusivo para rol master",
        )

    cursor = tiendas.find({"rol": {"$ne": "master"}})
    comercios = []

    async for doc in cursor:
        comercios.append({
            "idTienda": doc.get("idTienda", ""),
            "nombreTienda": doc.get("tienda", ""),
            "encargado": doc.get("encargado", ""),
            "telefono": doc.get("telefono", ""),
            "estado": doc.get("estado", ""),
            "proximoCobro": doc.get("cobro", ""),
        })

    return comercios


@enrutadorAuth.patch("/tienda/{idTienda}/estado")
async def cambiarEstadoTienda(
    idTienda: str,
    entrada: ModeloEstadoTienda,
    tiendaSesion: dict = Depends(tiendaActual),
):
    if tiendaSesion.get("rol") != "master":
        raise HTTPException(
            403,
            "Acceso exclusivo para rol master",
        )

    resultado = await tiendas.update_one(
        {"idTienda": idTienda},
        {"$set": {"estado": entrada.estado}},
    )

    if resultado.matched_count == 0:
        raise HTTPException(404, "Tienda no encontrada")

    return {
        "mensaje": "Estado actualizado",
        "idTienda": idTienda,
        "estado": entrada.estado,
    }