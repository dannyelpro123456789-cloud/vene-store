import hashlib
import time
from datetime import datetime, timezone

from fastapi import HTTPException, Request
from pymongo import ReturnDocument
from pymongo.errors import DuplicateKeyError

from db import rateLimits


async def limitarSolicitud(
    request: Request,
    accion: str,
    maximo: int,
    ventanaSegundos: int,
    identidad: str | None = None,
) -> None:
    ahora = time.time()
    inicioVentana = int(ahora // ventanaSegundos) * ventanaSegundos
    expiraEn = datetime.fromtimestamp(
        inicioVentana + ventanaSegundos,
        timezone.utc,
    )
    cliente = request.client.host if request.client else "desconocido"
    sujetos = (
        [f"identidad:{identidad.strip().lower()}"]
        if identidad
        else [f"ip:{cliente}"]
    )

    for sujeto in sujetos:
        huella = hashlib.sha256(
            f"{accion}:{sujeto}".encode("utf-8"),
        ).hexdigest()
        clave = f"{accion}:{inicioVentana}:{huella}"
        try:
            registro = await rateLimits.find_one_and_update(
                {"_id": clave},
                {
                    "$inc": {"intentos": 1},
                    "$setOnInsert": {"expiraEn": expiraEn},
                },
                upsert=True,
                return_document=ReturnDocument.AFTER,
            )
        except DuplicateKeyError:
            registro = await rateLimits.find_one_and_update(
                {"_id": clave},
                {"$inc": {"intentos": 1}},
                return_document=ReturnDocument.AFTER,
            )

        if registro["intentos"] > maximo:
            segundosRestantes = max(
                1,
                int(expiraEn.timestamp() - ahora),
            )
            raise HTTPException(
                status_code=429,
                detail="Demasiados intentos. Espera antes de volver a probar.",
                headers={"Retry-After": str(segundosRestantes)},
            )