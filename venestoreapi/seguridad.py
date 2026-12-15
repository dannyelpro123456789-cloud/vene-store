from os import getenv
from datetime import datetime, timezone, timedelta
import jwt
import bcrypt
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from db import tiendas
from dotenv import load_dotenv

load_dotenv()

LARGO_MINIMO_SECRETO = 32
LARGO_MAXIMO_CLAVE_BYTES = 72  # limite de bcrypt


def leerSecretoJwt() -> str:
    """Lee JWTSECRET del entorno. No hay valor por defecto a proposito:
    una clave escrita en el codigo permitiria fabricar tokens validos."""
    secreto = getenv("JWTSECRET", "").strip()

    if len(secreto) < LARGO_MINIMO_SECRETO:
        raise RuntimeError(
            "Falta JWTSECRET o es demasiado corta. Define en el archivo .env "
            "una clave aleatoria de al menos 32 caracteres. Para generar una: "
            'python -c "import secrets; print(secrets.token_urlsafe(48))"'
        )

    return secreto


claveSecreta = leerSecretoJwt()
esquema = HTTPBearer()

def crearToken(datos: dict, horasValidez: int = 24) -> str:
    carga = datos.copy()
    carga["exp"] = datetime.now(timezone.utc) + timedelta(hours=horasValidez)
    return jwt.encode(carga, claveSecreta, algorithm="HS256")

def leerToken(token: str) -> dict:
    try:
        return jwt.decode(
            token,
            claveSecreta,
            algorithms=["HS256"],
            options={"require": ["exp"]},
        )
    except jwt.PyJWTError:
        return {}

def encriptarClave(clavePlana: str) -> str:
    claveBytes = clavePlana.encode("utf-8")

    if len(claveBytes) > LARGO_MAXIMO_CLAVE_BYTES:
        raise ValueError("La clave supera el maximo de 72 bytes")

    sal = bcrypt.gensalt()
    hashBytes = bcrypt.hashpw(claveBytes, sal)
    return hashBytes.decode("utf-8")

def _fechaCobroValor(valor):
    if isinstance(valor, datetime):
        fecha = valor
    elif hasattr(valor, "year") and hasattr(valor, "month"):
        fecha = datetime(valor.year, valor.month, valor.day, tzinfo=timezone.utc)
    elif isinstance(valor, str) and valor.strip():
        texto = valor.strip()
        if texto.endswith("Z"):
            texto = texto[:-1] + "+00:00"
        try:
            fecha = datetime.fromisoformat(texto)
        except ValueError:
            try:
                fecha = datetime.strptime(texto[:10], "%Y-%m-%d").replace(
                    tzinfo=timezone.utc,
                )
            except ValueError:
                return None
    else:
        return None

    if fecha.tzinfo is None:
        fecha = fecha.replace(tzinfo=timezone.utc)
    return fecha.astimezone(timezone.utc)


def suscripcionVencida(tienda: dict) -> bool:
    if tienda.get("rol") == "master" or tienda.get("idTienda") == "demo":
        return False

    cobro = _fechaCobroValor(tienda.get("cobro"))
    if cobro is None:
        return True

    hoy = datetime.now(timezone.utc).date()
    return cobro.date() < hoy


def verificarClave(clavePlana: str, claveHash: str) -> bool:
    """Devuelve False ante cualquier problema (hash invalido, tipos raros)."""
    try:
        claveBytes = clavePlana.encode("utf-8")
        if len(claveBytes) > LARGO_MAXIMO_CLAVE_BYTES:
            return False
        hashBytes = claveHash.encode("utf-8")
        return bcrypt.checkpw(claveBytes, hashBytes)
    except (ValueError, TypeError, AttributeError):
        return False

async def tiendaActual(credenciales: HTTPAuthorizationCredentials = Depends(esquema)) -> dict:
    token = credenciales.credentials
    carga = leerToken(token)
    idTienda = carga.get("idTienda")
    if not idTienda:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Token invalido"
        )
    tienda = await tiendas.find_one({"idTienda": idTienda})
    if not tienda:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Tienda no encontrada"
        )
    rol = tienda.get("rol", "")
    estado = tienda.get("estado", "")
    if rol != "master" and suscripcionVencida(tienda):
        await tiendas.update_one(
            {"idTienda": idTienda},
            {"$set": {"estado": "suspendida"}},
        )
        estado = "suspendida"

    if rol != "master" and estado != "activa":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Tienda inactiva o sin permisos"
        )
    return tienda
