from os import getenv
from datetime import datetime, timezone, timedelta
import jwt
import bcrypt
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from db import tiendas
from dotenv import load_dotenv

load_dotenv()

claveSecreta = getenv("JWTSECRET", "venestoreclave2026")
esquema = HTTPBearer()

def crearToken(datos: dict, horasValidez: int = 24) -> str:
    carga = datos.copy()
    carga["exp"] = datetime.now(timezone.utc) + timedelta(hours=horasValidez)
    return jwt.encode(carga, claveSecreta, algorithm="HS256")

def leerToken(token: str) -> dict:
    try:
        return jwt.decode(token, claveSecreta, algorithms=["HS256"])
    except Exception:
        return {}

def encriptarClave(clavePlana: str) -> str:
    sal = bcrypt.gensalt()
    claveBytes = clavePlana.encode("utf-8")
    hashBytes = bcrypt.hashpw(claveBytes, sal)
    return hashBytes.decode("utf-8")

def verificarClave(clavePlana: str, claveHash: str) -> bool:
    claveBytes = clavePlana.encode("utf-8")
    hashBytes = claveHash.encode("utf-8")
    return bcrypt.checkpw(claveBytes, hashBytes)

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
    if rol != "master" and estado != "activa":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Tienda inactiva o sin permisos"
        )
    return tienda
