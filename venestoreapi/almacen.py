from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

from db import tiendas, productos, movimiento
from seguridad import tiendaActual
from pymongo.errors import DuplicateKeyError


enrutadorAlmacen = APIRouter()


class ModeloTasa(BaseModel):
    tasaDia: float = Field(ge=0)


class ModeloProducto(BaseModel):
    codigo: str = ""
    nombre: str
    costoUsd: float = Field(ge=0)
    precioUsd: float = Field(ge=0)
    stock: int = Field(default=0, ge=0)


class ModeloEntradaMercancia(BaseModel):
    codigo: str
    cantidad: int = Field(gt=0)
    costoUsd: float | None = Field(default=None, gt=0)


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
        totalProductos = await productos.count_documents({
            "idTienda": idTienda,
        })
        correlativo = totalProductos + 1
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


@enrutadorAlmacen.patch("/mercancia")
async def registrarEntradaMercancia(
    entrada: ModeloEntradaMercancia,
    tiendaSesion: dict = Depends(tiendaActual),
):
    idTienda = tiendaSesion.get("idTienda")

    producto = await productos.find_one({
        "idTienda": idTienda,
        "codigo": entrada.codigo,
    })

    if not producto:
        raise HTTPException(404, "Producto no encontrado")

    stockAnterior = int(producto.get("stock", 0))
    nuevoStock = stockAnterior + entrada.cantidad
    cambios = {"stock": nuevoStock}

    if entrada.costoUsd is not None:
        cambios["costoUsd"] = float(entrada.costoUsd)

    await productos.update_one(
        {
            "idTienda": idTienda,
            "codigo": entrada.codigo,
        },
        {"$set": cambios},
    )

    await movimiento.insert_one({
        "idTienda": idTienda,
        "codigo": entrada.codigo,
        "tipo": "entrada",
        "cantidad": entrada.cantidad,
        "stockAnterior": stockAnterior,
        "stockNuevo": nuevoStock,
        "fecha": datetime.now(timezone.utc).isoformat(),
    })

    return {
        "mensaje": "Stock actualizado",
        "codigo": entrada.codigo,
        "stockAnterior": stockAnterior,
        "stockNuevo": nuevoStock,
    }