import os
import unittest
from unittest.mock import AsyncMock, MagicMock, patch

os.environ.setdefault("JWTSECRET", "test-secret-with-at-least-32-characters")

import caja

SESION = {"idTienda": "tienda1", "rol": "tienda", "tasa": 40.0}


class ListaAsincrona:
    def __init__(self, documentos):
        self.documentos = documentos

    def __aiter__(self):
        return self._recorrer()

    async def _recorrer(self):
        for documento in self.documentos:
            yield documento


class CuadernoTests(unittest.IsolatedAsyncioTestCase):
    async def consultar(self, totales):
        agregacion = MagicMock()
        agregacion.to_list = AsyncMock(return_value=totales)
        productosTienda = [
            {"costoUsd": 1.0, "stock": 8, "vendidos": 2},
            {"costoUsd": 2.5, "stock": 4, "vendidos": 0},
        ]
        with (
            patch("caja.productos.find", new=MagicMock(return_value=ListaAsincrona(productosTienda))),
            patch("caja.ventas.aggregate", new=MagicMock(return_value=agregacion)) as agregar,
        ):
            return await caja.consultarCuaderno(SESION), agregar

    async def test_suma_ventas_con_una_agregacion_de_la_base(self):
        resultado, agregar = await self.consultar(
            [{"_id": None, "ventasUsd": 30.0, "gananciaUsd": 12.5}],
        )
        self.assertEqual(resultado["ventasUsd"], 30.0)
        self.assertEqual(resultado["gananciaUsd"], 12.5)
        self.assertEqual(resultado["ventasBs"], 1200.0)
        # inversion = 1.0 * (8+2) + 2.5 * (4+0)
        self.assertEqual(resultado["inversionUsd"], 20.0)

        tuberia = agregar.call_args.args[0]
        filtro = tuberia[0]["$match"]
        self.assertEqual(filtro["idTienda"], "tienda1")
        self.assertEqual(filtro["estado"], {"$ne": "anulada"})

    async def test_sin_ventas_todo_en_cero(self):
        resultado, _ = await self.consultar([])
        self.assertEqual(resultado["ventasUsd"], 0.0)
        self.assertEqual(resultado["gananciaUsd"], 0.0)


if __name__ == "__main__":
    unittest.main()
