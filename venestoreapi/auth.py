import re
from datetime import datetime, timezone, timedelta
from os import getenv
from secrets import token_urlsafe
from typing import Literal
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, EmailStr, Field, field_validator
from pymongo.errors import DuplicateKeyError
from limites import limitarSolicitud

from db import (
    cliente,
    tiendas,
    productos,
    ventas,
    movimiento,
    cierre,
    caja,
    soportaTransacciones,
)
from seguridad import (
    LARGO_MAXIMO_CLAVE_BYTES,
    crearToken,
    suscripcionVencida,
    encriptarClave,
    verificarClave,
    tiendaActual,
)

enrutadorAuth = APIRouter()

# Claves que estuvieron escritas en el repositorio publico. Solo sirven para
# detectarlas y reemplazarlas al arrancar; nunca para crear cuentas.
CLAVES_PUBLICAS_ANTIGUAS = {
    "master": "master2026",
    "demo": "demo2026",
}

LARGO_MINIMO_CLAVE_MASTER = 12

# Hash falso: el login tarda lo mismo exista o no el correo.
HASH_FALSO = encriptarClave(token_urlsafe(16))


def normalizarCorreo(valor):
    return valor.strip().lower() if isinstance(valor, str) else valor


def fechaTexto(valor):
    if isinstance(valor, datetime):
        return valor.date().isoformat()
    if isinstance(valor, str):
        return valor.split("T", 1)[0]
    return ""


def debeRenovarCobro(tienda: dict, estadoNuevo: str) -> bool:
    return estadoNuevo == "activa" and (
        tienda.get("estado") != "activa" or suscripcionVencida(tienda)
    )


class ModeloLogin(BaseModel):
    correo: str = Field(min_length=1, max_length=254)
    clave: str = Field(min_length=1, max_length=256)

    @field_validator("correo", mode="before")
    @classmethod
    def limpiarCorreo(cls, valor):
        return normalizarCorreo(valor)


class ModeloEliminarCuenta(BaseModel):
    clave: str = Field(min_length=1, max_length=256)


class ModeloRegistro(BaseModel):
    correo: EmailStr
    clave: str = Field(min_length=8, max_length=72)
    nombreTienda: str = Field(min_length=2, max_length=80)
    encargado: str = Field(min_length=2, max_length=80)
    telefono: str = Field(default="", max_length=30)

    @field_validator("correo", mode="before")
    @classmethod
    def limpiarCorreo(cls, valor):
        return normalizarCorreo(valor)

    @field_validator("nombreTienda", "encargado", "telefono", mode="before")
    @classmethod
    def limpiarTexto(cls, valor):
        return valor.strip() if isinstance(valor, str) else valor

    @field_validator("clave")
    @classmethod
    def validarLargoClave(cls, valor):
        if len(valor.encode("utf-8")) > LARGO_MAXIMO_CLAVE_BYTES:
            raise ValueError("La contraseña es demasiado larga")
        return valor


class ModeloClaveTienda(BaseModel):
    clave: str = Field(min_length=8, max_length=72)

    @field_validator("clave")
    @classmethod
    def validarLargoClave(cls, valor):
        if len(valor.encode("utf-8")) > LARGO_MAXIMO_CLAVE_BYTES:
            raise ValueError("La contraseña es demasiado larga")
        return valor


class ModeloEstadoTienda(BaseModel):
    estado: Literal["activa", "pendiente", "suspendida"]


async def buscarPorCorreo(correo: str) -> dict | None:
    """Busca una tienda por correo sin distinguir mayusculas."""
    tienda = await tiendas.find_one({"correo": correo})

    if tienda:
        return tienda

    # Cuentas antiguas pudieron guardarse con mayusculas.
    return await tiendas.find_one({
        "correo": {
            "$regex": f"^{re.escape(correo)}$",
            "$options": "i",
        },
    })


async def asegurarMaster():
    correo = normalizarCorreo(
        getenv("MASTERCORREO", "master@venestore.com")
    )
    clave = getenv("MASTERCLAVE", "")

    if clave and (
        len(clave) < LARGO_MINIMO_CLAVE_MASTER
        or len(clave.encode("utf-8")) > LARGO_MAXIMO_CLAVE_BYTES
    ):
        raise RuntimeError(
            "MASTERCLAVE debe tener entre 12 y 72 caracteres."
        )

    master = await tiendas.find_one({"idTienda": "master"})

    if master is None:
        if not clave:
            raise RuntimeError(
                "Falta MASTERCLAVE. Define en el archivo .env la clave "
                "del usuario master (minimo 12 caracteres) para crearlo."
            )

        ahora = datetime.now(timezone.utc)

        await tiendas.insert_one({
            "idTienda": "master",
            "correo": correo,
            "clave": encriptarClave(clave),
            "tienda": "Master",
            "rol": "master",
            "estado": "activa",
            "tasa": 40.0,
            "telefono": "0000000000",
            "fecha": ahora,
            "cobro": ahora + timedelta(days=365),
        })
        return

    if clave:
        # El .env manda: si cambia la clave o el correo, se actualizan.
        cambios = {}

        if not verificarClave(clave, master.get("clave", "")):
            cambios["clave"] = encriptarClave(clave)

        if master.get("correo") != correo:
            cambios["correo"] = correo

        if cambios:
            await tiendas.update_one(
                {"idTienda": "master"},
                {"$set": cambios},
            )
        return

    if verificarClave(
        CLAVES_PUBLICAS_ANTIGUAS["master"],
        master.get("clave", ""),
    ):
        raise RuntimeError(
            "El usuario master todavia usa la clave publica antigua. "
            "Define MASTERCLAVE en el archivo .env y reinicia: se "
            "reemplazara automaticamente."
        )


async def retirarDemo():
    # La tienda demo ya no se usa. Si quedó en la base de una versión
    # anterior, se suspende y, si aún tenía la clave pública antigua, se
    # reemplaza. No se borran sus datos.
    demo = await tiendas.find_one({"idTienda": "demo"})
    if demo is None:
        return

    cambios = {}
    if demo.get("estado") != "suspendida":
        cambios["estado"] = "suspendida"
    if verificarClave(CLAVES_PUBLICAS_ANTIGUAS["demo"], demo.get("clave", "")):
        cambios["clave"] = encriptarClave(token_urlsafe(32))
    if cambios:
        await tiendas.update_one({"idTienda": "demo"}, {"$set": cambios})


async def iniciarDatos():
    await asegurarMaster()
    await retirarDemo()


def respuestaSesion(tienda: dict, token: str) -> dict:
    return {
        "token": token,
        "rol": tienda.get("rol", "tienda"),
        "nombreTienda": tienda.get("tienda", ""),
        "tasaDia": float(tienda.get("tasa", 40.0)),
        "idTienda": tienda.get("idTienda", ""),
    }


@enrutadorAuth.post("/login")
async def iniciarSesion(entrada: ModeloLogin, request: Request):
    await limitarSolicitud(request, "login-ip", 20, 900)
    await limitarSolicitud(
        request,
        "login-cuenta",
        10,
        900,
        identidad=entrada.correo,
    )
    tienda = await buscarPorCorreo(entrada.correo)

    if not tienda:
        verificarClave(entrada.clave, HASH_FALSO)
        raise HTTPException(401, "Credenciales invalidas")

    if not verificarClave(entrada.clave, tienda.get("clave", "")):
        raise HTTPException(401, "Credenciales invalidas")

    rol = tienda.get("rol", "tienda")
    estado = tienda.get("estado", "")

    if rol != "master" and suscripcionVencida(tienda):
        await tiendas.update_one(
            {"idTienda": tienda.get("idTienda")},
            {"$set": {"estado": "suspendida"}},
        )
        estado = "suspendida"

    if rol != "master" and estado != "activa":
        raise HTTPException(
            403,
            "Suscripcion inactiva o pendiente de pago",
        )

    token = crearToken({
        "idTienda": tienda.get("idTienda", ""),
        "rol": rol,
    })

    return respuestaSesion(tienda, token)


@enrutadorAuth.get("/sesion")
async def consultarSesion(
    tiendaSesion: dict = Depends(tiendaActual),
):
    return {
        "rol": tiendaSesion.get("rol", "tienda"),
        "nombreTienda": tiendaSesion.get("tienda", ""),
        "tasaDia": float(tiendaSesion.get("tasa", 40.0)),
        "idTienda": tiendaSesion.get("idTienda", ""),
    }


@enrutadorAuth.post("/registro")
async def registrarTienda(entrada: ModeloRegistro, request: Request):
    await limitarSolicitud(request, "registro-ip", 5, 3600)
    existente = await buscarPorCorreo(entrada.correo)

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
        "tienda": entrada.nombreTienda,
        "encargado": entrada.encargado,
        "telefono": entrada.telefono,
        "estado": "pendiente",
        "rol": "tienda",
        "tasa": 40.0,
        "fecha": ahora,
        "cobro": ahora + timedelta(days=30),
    }

    try:
        await tiendas.insert_one(nuevaTienda)
    except DuplicateKeyError:
        raise HTTPException(
            400,
            "El correo ya se encuentra registrado",
        )

    return {
        "mensaje": "Tienda registrada con exito",
        "idTienda": idTienda,
        "nombreTienda": nuevaTienda["tienda"],
        "encargado": nuevaTienda["encargado"],
        "estado": "pendiente",
        "proximoCobro": fechaTexto(nuevaTienda["cobro"]),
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
            "correo": doc.get("correo", ""),
            "telefono": doc.get("telefono", ""),
            "estado": doc.get("estado", ""),
            "proximoCobro": fechaTexto(doc.get("cobro", "")),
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

    tienda = await tiendas.find_one({"idTienda": idTienda})
    if not tienda:
        raise HTTPException(404, "Tienda no encontrada")

    cambios = {"estado": entrada.estado}
    if debeRenovarCobro(tienda, entrada.estado):
        cambios["cobro"] = datetime.now(timezone.utc) + timedelta(days=30)

    resultado = await tiendas.update_one(
        {"idTienda": idTienda},
        {"$set": cambios},
    )

    return {
        "mensaje": "Estado actualizado",
        "idTienda": idTienda,
        "estado": entrada.estado,
    }


@enrutadorAuth.patch("/tienda/{idTienda}/clave")
async def cambiarClaveTienda(
    idTienda: str,
    entrada: ModeloClaveTienda,
    tiendaSesion: dict = Depends(tiendaActual),
):
    """El master asigna una contraseña nueva a una tienda que la olvidó.

    Las contraseñas se guardan cifradas y no se pueden ver: lo que sí se puede
    es reemplazarlas. El master comunica la nueva al dueño por su cuenta y el
    dueño debería cambiarla cuando entre."""
    if tiendaSesion.get("rol") != "master":
        raise HTTPException(
            403,
            "Acceso exclusivo para rol master",
        )

    tienda = await tiendas.find_one({"idTienda": idTienda})
    if not tienda or tienda.get("rol") == "master":
        raise HTTPException(404, "Tienda no encontrada")

    await tiendas.update_one(
        {"idTienda": idTienda},
        {"$set": {
            "clave": encriptarClave(entrada.clave),
            "claveCambiadaEn": datetime.now(timezone.utc),
        }},
    )

    return {"mensaje": "Contraseña actualizada", "idTienda": idTienda}


@enrutadorAuth.post("/cuenta/eliminar")
async def eliminarCuenta(
    entrada: ModeloEliminarCuenta,
    request: Request,
    tiendaSesion: dict = Depends(tiendaActual),
):
    """Borra la cuenta de la tienda y TODOS sus datos (lo exigen las tiendas
    de apps). Pide la clave para confirmar; no se puede deshacer."""
    idTienda = tiendaSesion.get("idTienda", "")

    if tiendaSesion.get("rol") == "master" or idTienda in ("", "demo"):
        raise HTTPException(
            403,
            "Esta cuenta no se puede eliminar",
        )

    await limitarSolicitud(
        request,
        "eliminar-cuenta",
        5,
        900,
        identidad=idTienda,
    )

    if not verificarClave(entrada.clave, tiendaSesion.get("clave", "")):
        raise HTTPException(403, "Clave incorrecta")

    async def borrarTodo(sesion=None):
        # La tienda se borra al final: si algo falla a medias (sin
        # transacciones) la cuenta sigue existiendo y se puede reintentar.
        for coleccion in (productos, ventas, movimiento, cierre, caja):
            await coleccion.delete_many({"idTienda": idTienda}, session=sesion)
        await tiendas.delete_one({"idTienda": idTienda}, session=sesion)

    if await soportaTransacciones():
        async with await cliente.start_session() as sesion:
            await sesion.with_transaction(borrarTodo)
    else:
        await borrarTodo(None)

    return {"mensaje": "Cuenta eliminada"}
