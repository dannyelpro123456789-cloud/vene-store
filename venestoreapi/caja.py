from datetime import datetime, timedelta, timezone
from typing import Literal

from bson import ObjectId
from bson.errors import InvalidId
from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from pymongo import ReturnDocument
from pymongo.errors import DuplicateKeyError

from db import cliente, productos, ventas, movimiento, cierre, soportaTransacciones
from seguridad import tiendaActual


enrutadorCaja = APIRouter()

# Una venta anulada se conserva con estado "anulada" (queda rastro), pero no
# cuenta para ventas de hoy, cierre ni cuaderno. Las ventas antiguas no tienen
# el campo, y `$ne` tambien las incluye.
FILTRO_VENTA_VIGENTE = {"estado": {"$ne": "anulada"}}


class ModeloArticuloVenta(BaseModel):
    codigo: str
    cantidad: int = Field(gt=0)


# Una venta hecha sin conexion puede enviarse hasta 7 dias despues; pasado ese
# tiempo se registra con la fecha del envio.
MAX_DIAS_VENTA_SIN_CONEXION = 7
ZONA_VENEZUELA = timezone(timedelta(hours=-4))


class ModeloCobrar(BaseModel):
    items: list[ModeloArticuloVenta]
    monedaPago: Literal["Bs", "USD"]
    # idLocal lo genera la app para cada venta: si el mismo cobro llega dos
    # veces (por ejemplo, se perdio la respuesta), no se registra dos veces.
    idLocal: str | None = Field(
        default=None,
        min_length=8,
        max_length=64,
        pattern=r"^[A-Za-z0-9_-]+$",
    )
    # Solo para ventas guardadas sin conexion y enviadas despues: la venta ya
    # ocurrio, asi que conserva su fecha real y se registra aunque el stock
    # haya cambiado desde entonces (el stock puede quedar en negativo y se avisa).
    sincronizada: bool = False
    fechaLocal: datetime | None = None


def _rangoHoyVenezuela() -> tuple[str, datetime, datetime]:
    zonaVenezuela = timezone(timedelta(hours=-4))
    ahoraLocal = datetime.now(zonaVenezuela)
    inicioLocal = ahoraLocal.replace(
        hour=0,
        minute=0,
        second=0,
        microsecond=0,
    )
    finLocal = inicioLocal + timedelta(days=1)
    return (
        inicioLocal.date().isoformat(),
        inicioLocal.astimezone(timezone.utc),
        finLocal.astimezone(timezone.utc),
    )


def _rangoDeDia(fechaDia: str) -> tuple[str, datetime, datetime]:
    """Inicio y fin (en UTC) de un dia calendario de Venezuela (AAAA-MM-DD)."""
    dia = datetime.strptime(fechaDia, "%Y-%m-%d")
    inicioLocal = dia.replace(tzinfo=ZONA_VENEZUELA)
    finLocal = inicioLocal + timedelta(days=1)
    return (
        fechaDia,
        inicioLocal.astimezone(timezone.utc),
        finLocal.astimezone(timezone.utc),
    )


def _fechaDeVenta(entrada: "ModeloCobrar", ahora: datetime) -> datetime:
    """Fecha con la que se registra la venta."""
    fecha = entrada.fechaLocal
    if not entrada.sincronizada or fecha is None:
        return ahora

    if fecha.tzinfo is None:
        fecha = fecha.replace(tzinfo=timezone.utc)
    fecha = fecha.astimezone(timezone.utc)

    if fecha > ahora:  # reloj del telefono adelantado
        return ahora
    if fecha < ahora - timedelta(days=MAX_DIAS_VENTA_SIN_CONEXION):
        return ahora
    return fecha


def _respuestaDeVenta(venta: dict, **extra) -> dict:
    return {
        "idVenta": str(venta.get("_id")),
        "mensaje": "Cobro exitoso",
        "totalUsd": float(venta.get("totalUsd", 0.0)),
        "totalBs": float(venta.get("totalBs", 0.0)),
        "gananciaUsd": float(venta.get("gananciaUsd", 0.0)),
        "monedaPago": venta.get("monedaPago", "Bs"),
        "montoPagado": float(venta.get("montoPagado", 0.0)),
        "items": venta.get("items", []),
        **extra,
    }


def _ventaEsDeHoy(fecha, inicioUTC: datetime, finUTC: datetime) -> bool:
    """True si la venta ocurrio dentro del dia actual de Venezuela."""
    if not isinstance(fecha, datetime):
        return False

    if fecha.tzinfo is None:
        fecha = fecha.replace(tzinfo=timezone.utc)

    return inicioUTC <= fecha < finUTC


async def _revertirCobroStandalone(
    idTienda: str,
    descontados: list[dict],
    idsMovimientos: list,
) -> None:
    """Revierte descuentos de stock y movimientos creados en modo standalone."""
    for dato in descontados:
        await productos.update_one(
            {"idTienda": idTienda, "codigo": dato["codigo"]},
            {
                "$inc": {
                    "stock": dato["cantidad"],
                    "vendidos": -dato["cantidad"],
                }
            },
        )
    if idsMovimientos:
        await movimiento.delete_many({"_id": {"$in": idsMovimientos}})


@enrutadorCaja.post("/cobrar")
async def cobrarVenta(
    entrada: ModeloCobrar,
    tiendaSesion: dict = Depends(tiendaActual),
):
    idTienda = tiendaSesion.get("idTienda")
    tasaDia = float(tiendaSesion.get("tasa", 40.0))

    if not entrada.items:
        raise HTTPException(400, "No hay productos para cobrar")

    if entrada.sincronizada and not entrada.idLocal:
        raise HTTPException(400, "Una venta sincronizada necesita idLocal")

    if entrada.idLocal:
        previa = await ventas.find_one(
            {"idTienda": idTienda, "idLocal": entrada.idLocal},
        )
        if previa:
            return _respuestaDeVenta(previa, yaRegistrada=True)

    cantidadesPorCodigo = {}

    for item in entrada.items:
        codigo = item.codigo.strip()

        if not codigo:
            raise HTTPException(
                400,
                "El codigo del producto no puede estar vacio",
            )

        cantidadesPorCodigo[codigo] = (
            cantidadesPorCodigo.get(codigo, 0) + item.cantidad
        )

    ahora = datetime.now(timezone.utc)
    fechaVenta = _fechaDeVenta(entrada, ahora)
    stockNegativo: list[str] = []

    async def ejecutarCobro(sesion=None):
        stockNegativo.clear()
        productosVerificados = []
        datosParaMovimiento = []
        totalUsd = 0.0
        gananciaUsd = 0.0

        for codigo, cantidad in cantidadesPorCodigo.items():
            producto = await productos.find_one(
                {
                    "idTienda": idTienda,
                    "codigo": codigo,
                },
                session=sesion,
            )

            if not producto:
                raise HTTPException(
                    404,
                    f"Producto no encontrado: {codigo}",
                )

            stockAnterior = int(producto.get("stock", 0))

            if stockAnterior < cantidad and not entrada.sincronizada:
                raise HTTPException(
                    400,
                    f"Stock insuficiente para "
                    f"{producto.get('nombre', codigo)}",
                )

            precioUsd = float(producto.get("precioUsd", 0.0))
            costoUsd = float(producto.get("costoUsd", 0.0))
            subtotalUsd = precioUsd * cantidad
            gananciaArticulo = (precioUsd - costoUsd) * cantidad
            stockNuevo = stockAnterior - cantidad
            if stockNuevo < 0:
                stockNegativo.append(codigo)

            totalUsd += subtotalUsd
            gananciaUsd += gananciaArticulo

            productosVerificados.append({
                "codigo": codigo,
                "nombre": producto.get("nombre", ""),
                "cantidad": cantidad,
                "precioUsd": precioUsd,
                "costoUsd": costoUsd,
                "subtotalUsd": round(subtotalUsd, 2),
            })

            datosParaMovimiento.append({
                "codigo": codigo,
                "cantidad": cantidad,
                "stockAnterior": stockAnterior,
                "stockNuevo": stockNuevo,
            })

        descontados = []
        idsMovimientos = []

        try:
            for dato in datosParaMovimiento:
                resultado = await productos.update_one(
                    {
                        "idTienda": idTienda,
                        "codigo": dato["codigo"],
                        "stock": dato["stockAnterior"],
                    },
                    {
                        "$inc": {
                            "stock": -dato["cantidad"],
                            "vendidos": dato["cantidad"],
                        }
                    },
                    session=sesion,
                )

                if resultado.modified_count != 1:
                    raise HTTPException(
                        409,
                        "El stock cambio mientras se procesaba la venta: "
                        f"{dato['codigo']}",
                    )

                descontados.append(dato)

                resMov = await movimiento.insert_one(
                    {
                        "idTienda": idTienda,
                        "codigo": dato["codigo"],
                        "tipo": "salida",
                        "cantidad": dato["cantidad"],
                        "stockAnterior": dato["stockAnterior"],
                        "stockNuevo": dato["stockNuevo"],
                        "fecha": fechaVenta,
                    },
                    session=sesion,
                )
                idsMovimientos.append(resMov.inserted_id)

            totalUsd = round(totalUsd, 2)
            gananciaUsd = round(gananciaUsd, 2)
            totalBs = round(totalUsd * tasaDia, 2)
            gananciaBs = round(gananciaUsd * tasaDia, 2)
            montoPagado = totalBs if entrada.monedaPago == "Bs" else totalUsd

            registroVenta = {
                "idTienda": idTienda,
                "items": productosVerificados,
                "totalUsd": totalUsd,
                "totalBs": totalBs,
                "gananciaUsd": gananciaUsd,
                "gananciaBs": gananciaBs,
                "tasaDia": tasaDia,
                "monedaPago": entrada.monedaPago,
                "montoPagado": montoPagado,
                "fecha": fechaVenta,
            }
            if entrada.idLocal:
                registroVenta["idLocal"] = entrada.idLocal
            if entrada.sincronizada:
                registroVenta["sincronizada"] = True
                registroVenta["registradaEn"] = ahora

            resultadoVenta = await ventas.insert_one(
                registroVenta,
                session=sesion,
            )

            return {
                "idVenta": str(resultadoVenta.inserted_id),
                "mensaje": "Cobro exitoso",
                "totalUsd": totalUsd,
                "totalBs": totalBs,
                "gananciaUsd": gananciaUsd,
                "monedaPago": entrada.monedaPago,
                "montoPagado": montoPagado,
                "items": productosVerificados,
            }
        except Exception:
            if sesion is None:
                await _revertirCobroStandalone(
                    idTienda,
                    descontados,
                    idsMovimientos,
                )
            raise

    try:
        if await soportaTransacciones():
            async with await cliente.start_session() as sesion:
                resultado = await sesion.with_transaction(ejecutarCobro)
        else:
            resultado = await ejecutarCobro(None)
    except DuplicateKeyError:
        # Dos envios del mismo cobro a la vez: gana uno y el otro devuelve
        # esa misma venta (el stock ya se revirtio en este intento).
        previa = (
            await ventas.find_one(
                {"idTienda": idTienda, "idLocal": entrada.idLocal},
            )
            if entrada.idLocal
            else None
        )
        if not previa:
            raise
        return _respuestaDeVenta(previa, yaRegistrada=True)

    if entrada.sincronizada:
        resultado["stockNegativo"] = list(stockNegativo)
        # Si el cierre de ese dia ya estaba guardado, se pone al dia.
        diaVenta = fechaVenta.astimezone(ZONA_VENEZUELA).date().isoformat()
        resultado["cierreActualizado"] = await _actualizarCierreSiExiste(
            tiendaSesion,
            diaVenta,
        )

    return resultado


@enrutadorCaja.get("/ventas/hoy")
async def listarVentasHoy(
    tiendaSesion: dict = Depends(tiendaActual),
):
    idTienda = tiendaSesion.get("idTienda")
    _, inicioUTC, finUTC = _rangoHoyVenezuela()
    zonaVenezuela = timezone(timedelta(hours=-4))

    cursor = ventas.find({
        "idTienda": idTienda,
        "fecha": {
            "$gte": inicioUTC,
            "$lt": finUTC,
        },
        **FILTRO_VENTA_VIGENTE,
    }).sort("fecha", -1)

    listaVentas = []
    async for doc in cursor:
        fechaUtc = doc.get("fecha")
        horaLocal = ""
        if isinstance(fechaUtc, datetime):
            if fechaUtc.tzinfo is None:
                fechaUtc = fechaUtc.replace(tzinfo=timezone.utc)
            horaLocal = fechaUtc.astimezone(zonaVenezuela).strftime("%H:%M")

        listaVentas.append({
            "idVenta": str(doc.get("_id")),
            "hora": horaLocal,
            "monedaPago": doc.get("monedaPago", "Bs"),
            "montoPagado": float(doc.get("montoPagado", 0.0)),
            "totalUsd": float(doc.get("totalUsd", 0.0)),
            "totalBs": float(doc.get("totalBs", 0.0)),
            "items": doc.get("items", []),
        })

    return listaVentas


@enrutadorCaja.delete("/ventas/{idVenta}")
async def anularVenta(
    idVenta: str,
    tiendaSesion: dict = Depends(tiendaActual),
):
    idTienda = tiendaSesion.get("idTienda")

    try:
        objectId = ObjectId(idVenta.strip())
    except InvalidId:
        raise HTTPException(400, "Identificador de venta invalido")

    fechaAnulacion = datetime.now(timezone.utc)
    _, inicioUTC, finUTC = _rangoHoyVenezuela()

    async def ejecutarAnulacion(sesion=None):
        venta = await ventas.find_one(
            {"_id": objectId, "idTienda": idTienda},
            session=sesion,
        )
        if not venta:
            raise HTTPException(404, "Venta no encontrada")

        # Anular una venta de un dia ya cerrado dejaria el cierre guardado
        # con totales que no coinciden con las ventas.
        if not _ventaEsDeHoy(venta.get("fecha"), inicioUTC, finUTC):
            raise HTTPException(
                400,
                "Solo se pueden anular ventas del dia actual",
            )

        # Se marca primero: si dos peticiones anulan a la vez, solo una gana
        # y el stock no se devuelve dos veces.
        marcada = await ventas.update_one(
            {"_id": objectId, "idTienda": idTienda, **FILTRO_VENTA_VIGENTE},
            {"$set": {"estado": "anulada", "anuladaEn": fechaAnulacion}},
            session=sesion,
        )
        if marcada.modified_count != 1:
            raise HTTPException(400, "La venta ya fue anulada")

        items = venta.get("items", [])
        devueltos = []
        idsMovimientos = []

        try:
            for item in items:
                codigo = item.get("codigo", "")
                cantidad = int(item.get("cantidad", 0))
                if not codigo or cantidad <= 0:
                    continue

                productoActual = await productos.find_one_and_update(
                    {"idTienda": idTienda, "codigo": codigo},
                    {
                        "$inc": {
                            "stock": cantidad,
                            "vendidos": -cantidad,
                        }
                    },
                    return_document=ReturnDocument.AFTER,
                    session=sesion,
                )

                if productoActual:
                    stockNuevo = int(productoActual.get("stock", 0))
                    stockAnterior = stockNuevo - cantidad
                    devueltos.append({"codigo": codigo, "cantidad": cantidad})

                    resMov = await movimiento.insert_one(
                        {
                            "idTienda": idTienda,
                            "codigo": codigo,
                            "tipo": "anulacion",
                            "cantidad": cantidad,
                            "stockAnterior": stockAnterior,
                            "stockNuevo": stockNuevo,
                            "fecha": fechaAnulacion,
                        },
                        session=sesion,
                    )
                    idsMovimientos.append(resMov.inserted_id)

            return {
                "mensaje": "Venta anulada y stock restaurado",
                "idVenta": idVenta,
            }
        except Exception:
            if sesion is None:
                await ventas.update_one(
                    {"_id": objectId, "idTienda": idTienda},
                    {"$unset": {"estado": "", "anuladaEn": ""}},
                )
                for dato in devueltos:
                    await productos.update_one(
                        {"idTienda": idTienda, "codigo": dato["codigo"]},
                        {
                            "$inc": {
                                "stock": -dato["cantidad"],
                                "vendidos": dato["cantidad"],
                            }
                        },
                    )
                if idsMovimientos:
                    await movimiento.delete_many({"_id": {"$in": idsMovimientos}})
            raise

    if await soportaTransacciones():
        async with await cliente.start_session() as sesion:
            resultado = await sesion.with_transaction(ejecutarAnulacion)
    else:
        resultado = await ejecutarAnulacion(None)

    resultado["cierreActualizado"] = await _actualizarCierreSiExiste(
        tiendaSesion,
    )
    return resultado


@enrutadorCaja.get("/cierre/resumen")
async def consultarResumenCierre(
    tiendaSesion: dict = Depends(tiendaActual),
):
    idTienda = tiendaSesion.get("idTienda")
    fechaDia, inicioUTC, finUTC = _rangoHoyVenezuela()
    return await _resumenDelDia(idTienda, fechaDia, inicioUTC, finUTC)


async def _resumenDelDia(
    idTienda: str,
    fechaDia: str,
    inicioUTC: datetime,
    finUTC: datetime,
) -> dict:
    resumen = {
        "fecha": fechaDia,
        "cantidadVentas": 0,
        "Bs": {
            "cantidadVentas": 0,
            "montoCobrado": 0.0,
            "ventasUsd": 0.0,
            "ventasBs": 0.0,
            "gananciaUsd": 0.0,
            "gananciaBs": 0.0,
        },
        "USD": {
            "cantidadVentas": 0,
            "montoCobrado": 0.0,
            "ventasUsd": 0.0,
            "ventasBs": 0.0,
            "gananciaUsd": 0.0,
            "gananciaBs": 0.0,
        },
    }

    cursor = ventas.find({
        "idTienda": idTienda,
        "fecha": {
            "$gte": inicioUTC,
            "$lt": finUTC,
        },
        **FILTRO_VENTA_VIGENTE,
    })

    async for venta in cursor:
        moneda = venta.get("monedaPago", "Bs")

        if moneda not in ("Bs", "USD"):
            continue

        grupo = resumen[moneda]
        grupo["cantidadVentas"] += 1
        grupo["montoCobrado"] += float(
            venta.get("montoPagado", venta.get("totalBs", 0.0))
        )
        grupo["ventasUsd"] += float(venta.get("totalUsd", 0.0))
        grupo["ventasBs"] += float(venta.get("totalBs", 0.0))
        grupo["gananciaUsd"] += float(venta.get("gananciaUsd", 0.0))
        grupo["gananciaBs"] += float(venta.get("gananciaBs", 0.0))
        resumen["cantidadVentas"] += 1

    for moneda in ("Bs", "USD"):
        for campo in (
            "montoCobrado",
            "ventasUsd",
            "ventasBs",
            "gananciaUsd",
            "gananciaBs",
        ):
            resumen[moneda][campo] = round(
                resumen[moneda][campo],
                2,
            )

    return resumen


async def _actualizarCierreSiExiste(
    tiendaSesion: dict,
    fechaDia: str | None = None,
) -> bool:
    """Recalcula el cierre de un dia (por defecto hoy) si ya estaba guardado.

    Asi un cierre guardado no queda con totales de una venta anulada o
    sincronizada despues. La venta ya esta registrada: si esto falla no se
    debe reportar error.
    """
    idTienda = tiendaSesion.get("idTienda")
    hoy, _, _ = _rangoHoyVenezuela()

    try:
        if not await cierre.find_one({"_id": f"{idTienda}_{fechaDia or hoy}"}):
            return False
        if fechaDia is None or fechaDia == hoy:
            await guardarCierre(tiendaSesion)
        else:
            await _guardarCierreDeDia(tiendaSesion, *_rangoDeDia(fechaDia))
        return True
    except Exception:
        return False


@enrutadorCaja.post("/cierre/guardar")
async def guardarCierre(
    tiendaSesion: dict = Depends(tiendaActual),
):
    idTienda = tiendaSesion.get("idTienda")

    if not idTienda:
        raise HTTPException(400, "La sesion no tiene una tienda asociada")

    return await _guardarCierreDeDia(tiendaSesion, *_rangoHoyVenezuela())


async def _guardarCierreDeDia(
    tiendaSesion: dict,
    fechaDia: str,
    inicioUTC: datetime,
    finUTC: datetime,
) -> dict:
    idTienda = tiendaSesion.get("idTienda")
    resumen = await _resumenDelDia(idTienda, fechaDia, inicioUTC, finUTC)
    fechaGuardado = datetime.now(timezone.utc)

    idCaja = str(tiendaSesion.get("idCaja") or f"{idTienda}_principal")
    idCierre = f"{idTienda}_{resumen['fecha']}"

    ventasUsd = round(
        resumen["Bs"]["ventasUsd"] + resumen["USD"]["ventasUsd"],
        2,
    )
    ventasBs = round(
        resumen["Bs"]["ventasBs"] + resumen["USD"]["ventasBs"],
        2,
    )
    gananciaUsd = round(
        resumen["Bs"]["gananciaUsd"] + resumen["USD"]["gananciaUsd"],
        2,
    )
    gananciaBs = round(
        resumen["Bs"]["gananciaBs"] + resumen["USD"]["gananciaBs"],
        2,
    )

    documentoCierre = {
        "idTienda": idTienda,
        "idCaja": idCaja,
        "ventasUsd": ventasUsd,
        "ventasBs": ventasBs,
        "gananciaUsd": gananciaUsd,
        "gananciaBs": gananciaBs,
        **resumen,
        "fecha": datetime.combine(
            datetime.strptime(resumen["fecha"], "%Y-%m-%d").date(),
            datetime.min.time(),
            tzinfo=timezone.utc,
        ),
        "fechaDia": resumen["fecha"],
        "guardadoEn": fechaGuardado,
    }

    await cierre.update_one(
        {"_id": idCierre},
        {"$set": documentoCierre},
        upsert=True,
    )

    return {
        "mensaje": "Cierre guardado correctamente",
        "cierre": documentoCierre,
    }


@enrutadorCaja.get("/cierre/historial")
async def consultarHistorialCierres(
    tiendaSesion: dict = Depends(tiendaActual),
    limite: int = Query(default=30, ge=1, le=100),
):
    idTienda = tiendaSesion.get("idTienda")

    if not idTienda:
        raise HTTPException(400, "La sesión no tiene una tienda asociada")

    cursor = (
        cierre.find(
            {"idTienda": idTienda},
            {"_id": 0},
        )
        .sort("fecha", -1)
        .limit(limite)
    )

    return await cursor.to_list(length=limite)


@enrutadorCaja.get("/cuaderno")
async def consultarCuaderno(
    tiendaSesion: dict = Depends(tiendaActual),
):
    idTienda = tiendaSesion.get("idTienda")
    tasaDia = float(tiendaSesion.get("tasa", 40.0))

    inversionUsd = 0.0
    cursorProductos = productos.find({"idTienda": idTienda})

    async for producto in cursorProductos:
        costo = float(producto.get("costoUsd", 0.0))
        stock = int(producto.get("stock", 0))
        vendidos = int(producto.get("vendidos", 0))
        inversionUsd += costo * (stock + vendidos)

    # La base suma las ventas; asi no se leen todas las de la historia en
    # cada consulta (el cuaderno se pide despues de cada cobro).
    totales = await ventas.aggregate([
        {"$match": {"idTienda": idTienda, **FILTRO_VENTA_VIGENTE}},
        {"$group": {
            "_id": None,
            "ventasUsd": {"$sum": "$totalUsd"},
            "gananciaUsd": {"$sum": "$gananciaUsd"},
        }},
    ]).to_list(length=1)

    ventasUsd = float(totales[0]["ventasUsd"]) if totales else 0.0
    gananciaUsd = float(totales[0]["gananciaUsd"]) if totales else 0.0

    inversionUsd = round(inversionUsd, 2)
    ventasUsd = round(ventasUsd, 2)
    gananciaUsd = round(gananciaUsd, 2)
    inversionBs = round(inversionUsd * tasaDia, 2)
    ventasBs = round(ventasUsd * tasaDia, 2)
    gananciaBs = round(gananciaUsd * tasaDia, 2)

    return {
        "tasaDia": tasaDia,
        "inversionUsd": inversionUsd,
        "inversionBs": inversionBs,
        "ventasUsd": ventasUsd,
        "ventasBs": ventasBs,
        "gananciaUsd": gananciaUsd,
        "gananciaBs": gananciaBs,
    }