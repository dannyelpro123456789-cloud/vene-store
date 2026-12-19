import os
import unittest
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import AsyncMock, patch

os.environ.setdefault("JWTSECRET", "test-secret-with-at-least-32-characters")

from fastapi import HTTPException
from pydantic import ValidationError
from pymongo.errors import DuplicateKeyError

import caja
from caja import ModeloCobrar

SESION = {"idTienda": "tienda1", "rol": "tienda", "tasa": 40.0}
ITEMS = [{"codigo": "00001", "cantidad": 2}]
AHORA = datetime(2026, 12, 19, 15, 0, tzinfo=timezone.utc)


def entrada(**extra):
    return ModeloCobrar(items=ITEMS, monedaPago="USD", **extra)


class ModeloTests(unittest.TestCase):
    def test_id_local_debe_ser_simple_y_de_largo_razonable(self):
        entrada(idLocal="venta-0001_abc")
        for malo in ("corto", "con espacios en medio", "x" * 65, "ñandú-12345"):
            with self.assertRaises(ValidationError, msg=malo):
                entrada(idLocal=malo)


class FechaDeVentaTests(unittest.TestCase):
    def test_venta_normal_usa_la_hora_del_servidor(self):
        hace = (AHORA - timedelta(hours=3)).isoformat()
        self.assertEqual(
            caja._fechaDeVenta(entrada(idLocal="venta-0001", fechaLocal=hace), AHORA),
            AHORA,
        )

    def test_sincronizada_conserva_su_fecha(self):
        hace = AHORA - timedelta(hours=30)
        e = entrada(idLocal="venta-0001", sincronizada=True, fechaLocal=hace)
        self.assertEqual(caja._fechaDeVenta(e, AHORA), hace)

    def test_fecha_sin_zona_se_toma_como_utc(self):
        sinZona = datetime(2026, 12, 19, 10, 0)
        e = entrada(idLocal="venta-0001", sincronizada=True, fechaLocal=sinZona)
        self.assertEqual(
            caja._fechaDeVenta(e, AHORA),
            sinZona.replace(tzinfo=timezone.utc),
        )

    def test_futura_o_muy_antigua_usa_la_hora_del_servidor(self):
        for fecha in (AHORA + timedelta(minutes=1), AHORA - timedelta(days=8)):
            e = entrada(idLocal="venta-0001", sincronizada=True, fechaLocal=fecha)
            self.assertEqual(caja._fechaDeVenta(e, AHORA), AHORA)

    def test_justo_dentro_del_limite_se_respeta(self):
        fecha = AHORA - timedelta(days=7)
        e = entrada(idLocal="venta-0001", sincronizada=True, fechaLocal=fecha)
        self.assertEqual(caja._fechaDeVenta(e, AHORA), fecha)


class RangoDeDiaTests(unittest.TestCase):
    def test_dia_de_venezuela_en_utc(self):
        dia, inicio, fin = caja._rangoDeDia("2026-12-19")
        self.assertEqual(dia, "2026-12-19")
        self.assertEqual(inicio, datetime(2026, 12, 19, 4, 0, tzinfo=timezone.utc))
        self.assertEqual(fin, datetime(2026, 12, 20, 4, 0, tzinfo=timezone.utc))


class CobroIdempotenteTests(unittest.IsolatedAsyncioTestCase):
    previa = {
        "_id": "64b7f0c2a1b2c3d4e5f60718",
        "idTienda": "tienda1",
        "idLocal": "venta-0001",
        "totalUsd": 4.0,
        "totalBs": 160.0,
        "gananciaUsd": 2.0,
        "monedaPago": "USD",
        "montoPagado": 4.0,
        "items": [{"codigo": "00001", "cantidad": 2}],
    }

    async def test_si_ya_existe_devuelve_esa_venta_sin_tocar_el_stock(self):
        with (
            patch("caja.ventas.find_one", new=AsyncMock(return_value=self.previa)),
            patch("caja.productos.find_one", new=AsyncMock()) as producto,
            patch("caja.productos.update_one", new=AsyncMock()) as actualizar,
        ):
            r = await caja.cobrarVenta(entrada(idLocal="venta-0001"), SESION)

        self.assertTrue(r["yaRegistrada"])
        self.assertEqual(r["idVenta"], self.previa["_id"])
        self.assertEqual(r["totalUsd"], 4.0)
        producto.assert_not_awaited()
        actualizar.assert_not_awaited()

    async def test_sincronizada_sin_id_local_se_rechaza(self):
        with self.assertRaises(HTTPException) as contexto:
            await caja.cobrarVenta(entrada(sincronizada=True), SESION)
        self.assertEqual(contexto.exception.status_code, 400)

    async def test_envio_simultaneo_devuelve_la_venta_ganadora_y_revierte_el_stock(self):
        producto = {"codigo": "00001", "nombre": "Harina", "stock": 10,
                    "precioUsd": 2.0, "costoUsd": 1.0}
        # 1a lectura (comprobacion previa): no existe; 2a (tras el choque): existe.
        buscarVenta = AsyncMock(side_effect=[None, self.previa])
        with (
            patch("caja.soportaTransacciones", new=AsyncMock(return_value=False)),
            patch("caja.ventas.find_one", new=buscarVenta),
            patch("caja.ventas.insert_one", new=AsyncMock(side_effect=DuplicateKeyError("dup"))),
            patch("caja.productos.find_one", new=AsyncMock(return_value=producto)),
            patch("caja.productos.update_one",
                  new=AsyncMock(return_value=SimpleNamespace(modified_count=1))) as actualizar,
            patch("caja.movimiento.insert_one",
                  new=AsyncMock(return_value=SimpleNamespace(inserted_id=7))),
            patch("caja.movimiento.delete_many", new=AsyncMock()) as borrarMov,
        ):
            r = await caja.cobrarVenta(entrada(idLocal="venta-0001"), SESION)

        self.assertTrue(r["yaRegistrada"])
        self.assertEqual(r["idVenta"], self.previa["_id"])
        # descontó (1) y revirtió (2): el stock neto no cambia
        incrementos = [c.args[1]["$inc"]["stock"] for c in actualizar.await_args_list]
        self.assertEqual(incrementos, [-2, 2])
        borrarMov.assert_awaited_once()


if __name__ == "__main__":
    unittest.main()
