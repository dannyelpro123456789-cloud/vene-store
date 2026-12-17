from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field, field_validator
from pymongo import ReturnDocument
from pymongo.errors import DuplicateKeyError

from db import cliente, tiendas, productos, ventas, movimiento, soportaTransacciones
from seguridad import tiendaActual


enrutadorAlmacen = APIRouter()

LARGO_CORRELATIVO = 5


class ModeloTasa(BaseModel):
    tasaDia: float = Field(gt=0, allow_inf_nan=False)


class ModeloProducto(BaseModel):
    codigo: str = ""
    nombre: str = Field(min_length=1)
    costoUsd: float = Field(ge=0, allow_inf_nan=False)
    precioUsd: float = Field(ge=0, allow_inf_nan=False)
    stock: int = Field(default=0, ge=0)

    @field_validator("nombre", mode="before")
    @classmethod
    def limpiarNombre(cls, valor):
        return valor.strip() if isinstance(valor, str) else valor


class ModeloEditarProducto(BaseModel):
    nombre: str | None = Field(default=None, min_length=1)
    costoUsd: float | None = Field(default=None, ge=0, allow_inf_nan=False)
    precioUsd: float | None = Field(default=None, ge=0, allow_inf_nan=False)

    @field_validator("nombre", mode="before")
    @classmethod
    def limpiarNombre(cls, valor):
        return valor.strip() if isinstance(valor, str) else valor


class ModeloEntradaMercancia(BaseModel):
    codigo: str = Field(min_length=1)
    cantidad: int = Field(gt=0)
    costoUsd: float | None = Field(default=None, gt=0, allow_inf_nan=False)

    @field_validator("codigo", mode="before")
    @classmethod
    def limpiarCodigo(cls, valor):
        return valor.strip() if isinstance(valor, str) else valor


@enrutadorAlmacen.patch("/tasa")
async def actualizarTasa(
    entrada: ModeloTasa,
    tiendaSesion: dict = Depends(tiendaActual),
):
    idTienda = tiendaSesion.get("idTienda")

    await tiendas.update_one(
        {"idTienda": idTienda},
        {"$set": {"tasa": entrada.tasaDia}},
    )

    return {
        "mensaje": "Tasa actualizada exitosamente",
        "tasaDia": entrada.tasaDia,
    }


@enrutadorAlmacen.get("/productos")
async def listarProductos(
    tiendaSesion: dict = Depends(tiendaActual),
):
    idTienda = tiendaSesion.get("idTienda")
    tasaDia = float(tiendaSesion.get("tasa", 40.0))
    cursor = productos.find({"idTienda": idTienda})
    inventario = []

    async for doc in cursor:
        costoUsd = float(doc.get("costoUsd", 0.0))
        precioUsd = float(doc.get("precioUsd", 0.0))
        precioBs = round(precioUsd * tasaDia, 2)

        inventario.append({
            "codigo": doc.get("codigo", ""),
            "nombre": doc.get("nombre", ""),
            "costoUsd": costoUsd,
            "precioUsd": precioUsd,
            "precioBs": precioBs,
            "stock": int(doc.get("stock", 0)),
            "vendidos": int(doc.get("vendidos", 0)),
        })

    return inventario


@enrutadorAlmacen.post("/productos")
async def registrarProducto(
    entrada: ModeloProducto,
    tiendaSesion: dict = Depends(tiendaActual),
):
    idTienda = tiendaSesion.get("idTienda")
    tasaDia = float(tiendaSesion.get("tasa", 40.0))
    codigoFinal = entrada.codigo.strip() if entrada.codigo else ""

    if not codigoFinal:
        maxCorrelativo = 0
        cursorCodigos = productos.find(
            {"idTienda": idTienda},
            {"codigo": 1, "_id": 0},
        )
        async for doc in cursorCodigos:
            cod = str(doc.get("codigo", ""))
            # Solo cuentan los correlativos propios (hasta 5 digitos). Un
            # codigo de barras real (EAN-13, etc.) tambien es numerico y
            # haria saltar la numeracion a 7591234567891.
            if cod.isdigit() and len(cod) <= LARGO_CORRELATIVO:
                num = int(cod)
                if num > maxCorrelativo:
                    maxCorrelativo = num

        correlativo = maxCorrelativo + 1
        codigoFinal = f"{correlativo:05d}"

        while await productos.find_one({
            "idTienda": idTienda,
            "codigo": codigoFinal,
        }):
            correlativo += 1
            codigoFinal = f"{correlativo:05d}"

    existente = await productos.find_one({
        "idTienda": idTienda,
        "codigo": codigoFinal,
    })

    if existente:
        raise HTTPException(
            400,
            "Codigo de producto ya registrado en esta tienda",
        )

    costoUsd = float(entrada.costoUsd)
    precioUsd = float(entrada.precioUsd)

    nuevoProducto = {
        "idTienda": idTienda,
        "codigo": codigoFinal,
        "nombre": entrada.nombre,
        "costoUsd": costoUsd,
        "precioUsd": precioUsd,
        "stock": int(entrada.stock),
        "vendidos": 0,
    }

    try:
        await productos.insert_one(nuevoProducto)
    except DuplicateKeyError:
        raise HTTPException(
            400,
            "Codigo de producto ya registrado en esta tienda",
        )

    precioBs = round(precioUsd * tasaDia, 2)

    return {
        "codigo": codigoFinal,
        "nombre": entrada.nombre,
        "costoUsd": costoUsd,
        "precioUsd": precioUsd,
        "precioBs": precioBs,
        "stock": int(entrada.stock),
        "vendidos": 0,
    }


@enrutadorAlmacen.patch("/productos/{codigo}")
async def editarProducto(
    codigo: str,
    entrada: ModeloEditarProducto,
    tiendaSesion: dict = Depends(tiendaActual),
):
    idTienda = tiendaSesion.get("idTienda")
    tasaDia = float(tiendaSesion.get("tasa", 40.0))
    codigoLimpio = codigo.strip()

    cambios = {}
    if entrada.nombre is not None:
        cambios["nombre"] = entrada.nombre
    if entrada.costoUsd is not None:
        cambios["costoUsd"] = float(entrada.costoUsd)
    if entrada.precioUsd is not None:
        cambios["precioUsd"] = float(entrada.precioUsd)

    if not cambios:
        raise HTTPException(400, "No se enviaron campos para actualizar")

    actualizado = await productos.find_one_and_update(
        {"idTienda": idTienda, "codigo": codigoLimpio},
        {"$set": cambios},
        return_document=ReturnDocument.AFTER,
    )

    if not actualizado:
        raise HTTPException(404, "Producto no encontrado")

    costoUsd = float(actualizado.get("costoUsd", 0.0))
    precioUsd = float(actualizado.get("precioUsd", 0.0))
    precioBs = round(precioUsd * tasaDia, 2)

    return {
        "codigo": actualizado.get("codigo", ""),
        "nombre": actualizado.get("nombre", ""),
        "costoUsd": costoUsd,
        "precioUsd": precioUsd,
        "precioBs": precioBs,
        "stock": int(actualizado.get("stock", 0)),
        "vendidos": int(actualizado.get("vendidos", 0)),
    }


@enrutadorAlmacen.delete("/productos/{codigo}")
async def eliminarProducto(
    codigo: str,
    tiendaSesion: dict = Depends(tiendaActual),
):
    idTienda = tiendaSesion.get("idTienda")
    codigoLimpio = codigo.strip()

    producto = await productos.find_one({
        "idTienda": idTienda,
        "codigo": codigoLimpio,
    })

    if not producto:
        raise HTTPException(404, "Producto no encontrado")

    tieneVentas = await ventas.find_one({
        "idTienda": idTienda,
        "items.codigo": codigoLimpio,
        "estado": {"$ne": "anulada"},
    })

    if tieneVentas or int(producto.get("vendidos", 0)) > 0:
        raise HTTPException(
            400,
            "No se puede eliminar un producto que ya tiene ventas registradas",
        )

    await productos.delete_one({
        "idTienda": idTienda,
        "codigo": codigoLimpio,
    })

    return {
        "mensaje": "Producto eliminado correctamente",
        "codigo": codigoLimpio,
    }


@enrutadorAlmacen.patch("/mercancia")
async def registrarEntradaMercancia(
    entrada: ModeloEntradaMercancia,
    tiendaSesion: dict = Depends(tiendaActual),
):
    idTienda = tiendaSesion.get("idTienda")
    fechaMovimiento = datetime.now(timezone.utc)

    async def ejecutarEntrada(sesion=None):
        actualizacion = {"$inc": {"stock": entrada.cantidad}}
        if entrada.costoUsd is not None:
            actualizacion["$set"] = {"costoUsd": float(entrada.costoUsd)}

        productoAnterior = await productos.find_one_and_update(
            {"idTienda": idTienda, "codigo": entrada.codigo},
            actualizacion,
            return_document=ReturnDocument.BEFORE,
            session=sesion,
        )
        if not productoAnterior:
            raise HTTPException(404, "Producto no encontrado")

        stockAnterior = int(productoAnterior.get("stock", 0))
        stockNuevo = stockAnterior + entrada.cantidad
        try:
            await movimiento.insert_one(
                {
                    "idTienda": idTienda,
                    "codigo": entrada.codigo,
                    "tipo": "entrada",
                    "cantidad": entrada.cantidad,
                    "stockAnterior": stockAnterior,
                    "stockNuevo": stockNuevo,
                    "fecha": fechaMovimiento,
                },
                session=sesion,
            )
        except Exception:
            if sesion is None:
                reversa = {"$inc": {"stock": -entrada.cantidad}}
                filtroReversa = {
                    "idTienda": idTienda,
                    "codigo": entrada.codigo,
                    "stock": {"$gte": entrada.cantidad},
                }
                if entrada.costoUsd is not None:
                    reversa["$set"] = {
                        "costoUsd": productoAnterior.get("costoUsd", 0.0),
                    }
                    filtroReversa["costoUsd"] = float(entrada.costoUsd)
                await productos.update_one(filtroReversa, reversa)
            raise

        return {
            "mensaje": "Stock actualizado",
            "codigo": entrada.codigo,
            "stockAnterior": stockAnterior,
            "stockNuevo": stockNuevo,
        }

    if await soportaTransacciones():
        async with await cliente.start_session() as sesion:
            return await sesion.with_transaction(ejecutarEntrada)

    return await ejecutarEntrada()