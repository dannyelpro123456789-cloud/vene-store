from datetime import date, datetime, timezone
from os import getenv

from dotenv import load_dotenv
from motor.motor_asyncio import AsyncIOMotorClient
from pymongo.errors import DuplicateKeyError

load_dotenv()

urlMongo = getenv("MONGOURL", "mongodb://localhost:27017")
nombreDb = getenv("DBNAME", "venestore")

cliente = AsyncIOMotorClient(urlMongo)
db = cliente[nombreDb]

tiendas = db["tiendas"]
productos = db["productos"]
ventas = db["ventas"]
movimiento = db["movimiento"]
cierre = db["cierre"]
caja = db["caja"]
rateLimits = db["rate_limits"]
migraciones = db["_migraciones"]


def _convertirFecha(valor):
    if isinstance(valor, datetime):
        return valor
    if isinstance(valor, date):
        return datetime(valor.year, valor.month, valor.day, tzinfo=timezone.utc)
    if not isinstance(valor, str) or not valor.strip():
        return valor

    texto = valor.strip()
    if texto.endswith("Z"):
        texto = texto[:-1] + "+00:00"

    try:
        fecha = datetime.fromisoformat(texto)
    except ValueError:
        try:
            fecha = datetime.combine(
                date.fromisoformat(texto),
                datetime.min.time(),
            )
        except ValueError as error:
            raise ValueError(f"Fecha Mongo inválida: {valor!r}") from error

    if fecha.tzinfo is None:
        return fecha.replace(tzinfo=timezone.utc)
    return fecha.astimezone(timezone.utc)


async def _migrarEsquema():
    idMigracion = "normalizar_correos_y_fechas_v2"
    if await migraciones.find_one({"_id": idMigracion}):
        return

    cursorTiendas = tiendas.find({})
    async for tienda in cursorTiendas:
        cambios = {}
        correo = tienda.get("correo")
        if isinstance(correo, str):
            correo = correo.strip().lower()
            if correo != tienda.get("correo"):
                cambios["correo"] = correo

        for campo in ("fecha", "cobro"):
            if campo in tienda:
                fecha = _convertirFecha(tienda[campo])
                if fecha != tienda[campo]:
                    cambios[campo] = fecha

        if cambios:
            await tiendas.update_one({"_id": tienda["_id"]}, {"$set": cambios})

    for coleccion, campos in (
        (ventas, ("fecha",)),
        (movimiento, ("fecha",)),
        (cierre, ("fecha", "guardadoEn")),
        (caja, ("fechaApertura", "fechaCierre")),
    ):
        cursor = coleccion.find({})
        async for documento in cursor:
            cambios = {}
            for campo in campos:
                if campo in documento:
                    fecha = _convertirFecha(documento[campo])
                    if fecha != documento[campo]:
                        cambios[campo] = fecha
            if cambios:
                await coleccion.update_one(
                    {"_id": documento["_id"]},
                    {"$set": cambios},
                )

    try:
        await migraciones.insert_one({
            "_id": idMigracion,
            "completadaEn": datetime.now(timezone.utc),
        })
    except DuplicateKeyError:
        pass


async def _ampliarValidadoresFecha():
    camposPorColeccion = {
        "tiendas": ("fecha", "cobro"),
        "ventas": ("fecha",),
        "movimiento": ("fecha",),
        "cierre": ("fecha",),
        "caja": ("fechaApertura", "fechaCierre"),
    }

    for nombre, campos in camposPorColeccion.items():
        respuesta = await db.command(
            "listCollections",
            filter={"name": nombre},
        )
        colecciones = respuesta["cursor"]["firstBatch"]
        coleccionInfo = colecciones[0] if colecciones else None
        if not coleccionInfo:
            continue

        validator = coleccionInfo["options"].get("validator")
        if not validator:
            continue

        esquema = validator["$jsonSchema"]
        propiedades = esquema["properties"]
        for campo in campos:
            if campo in propiedades:
                propiedades[campo] = {"bsonType": ["string", "date"]}

        await db.command(
            "collMod",
            nombre,
            validator=validator,
            validationLevel="strict",
            validationAction="error",
        )


async def _restringirValidadoresFecha():
    camposPorColeccion = {
        "tiendas": ("fecha", "cobro"),
        "ventas": ("fecha",),
        "movimiento": ("fecha",),
        "cierre": ("fecha",),
        "caja": ("fechaApertura", "fechaCierre"),
    }

    for nombre, campos in camposPorColeccion.items():
        respuesta = await db.command(
            "listCollections",
            filter={"name": nombre},
        )
        colecciones = respuesta["cursor"]["firstBatch"]
        if not colecciones:
            continue

        validator = colecciones[0]["options"].get("validator")
        if not validator:
            continue

        propiedades = validator["$jsonSchema"]["properties"]
        for campo in campos:
            if campo in propiedades:
                propiedades[campo] = {"bsonType": "date"}

        await db.command(
            "collMod",
            nombre,
            validator=validator,
            validationLevel="strict",
            validationAction="error",
        )


async def asegurarIndices():
    await _ampliarValidadoresFecha()
    await _migrarEsquema()
    await _restringirValidadoresFecha()
    await tiendas.create_index("correo", unique=True)
    await tiendas.create_index("idTienda", unique=True)
    await productos.create_index(
        [("idTienda", 1), ("codigo", 1)],
        unique=True,
    )
    await ventas.create_index([("idTienda", 1), ("fecha", -1)])
    # Un mismo cobro enviado dos veces (idLocal) no se registra dos veces.
    await ventas.create_index(
        [("idTienda", 1), ("idLocal", 1)],
        unique=True,
        partialFilterExpression={"idLocal": {"$type": "string"}},
    )
    await movimiento.create_index([("idTienda", 1), ("fecha", -1)])
    await cierre.create_index([("idTienda", 1), ("fecha", -1)])
    await caja.create_index([("idTienda", 1), ("fechaApertura", -1)])
    await rateLimits.create_index("expiraEn", expireAfterSeconds=0)


async def soportaTransacciones() -> bool:
    info = await cliente.admin.command("hello")
    return bool(info.get("setName")) or info.get("msg") == "isdbgrid"