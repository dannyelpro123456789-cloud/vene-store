from os import getenv

from dotenv import load_dotenv
from motor.motor_asyncio import AsyncIOMotorClient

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
async def asegurarIndices():
    await tiendas.create_index("correo", unique=True)
    await tiendas.create_index("idTienda", unique=True)
    await productos.create_index(
        [("idTienda", 1), ("codigo", 1)],
        unique=True,
    )
    await ventas.create_index([("idTienda", 1), ("fecha", -1)])
    await movimiento.create_index([("idTienda", 1), ("fecha", -1)])
    await cierre.create_index([("idTienda", 1), ("fecha", -1)])