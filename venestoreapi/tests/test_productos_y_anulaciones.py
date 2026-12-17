import os
import unittest
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock, patch

os.environ.setdefault("JWTSECRET", "test-secret-with-at-least-32-characters")

from fastapi import HTTPException

import almacen
import caja
from almacen import ModeloProducto

ID_VENTA = "a" * 24
SESION_TIENDA = {"idTienda": "tienda1", "rol": "tienda", "tasa": 40.0}


class ListaAsincrona:
    """Imita el cursor de Motor para `async for`."""

    def __init__(self, documentos):
        self.documentos = documentos

    def __aiter__(self):
        return self._recorrer()

    async def _recorrer(self):
        for documento in self.documentos:
            yield documento


async def registrarConCodigos(codigosExistentes, codigoNuevo=""):
    documentos = [{"codigo": codigo} for codigo in codigosExistentes]
    with (
        patch(
            "almacen.productos.find",
            new=MagicMock(return_value=ListaAsincrona(documentos)),
        ),
        patch("almacen.productos.find_one", new=AsyncMock(return_value=None)),
        patch("almacen.productos.insert_one", new=AsyncMock()),
    ):
        return await almacen.registrarProducto(
            ModeloProducto(
                codigo=codigoNuevo,
                nombre="Harina",
                costoUsd=1.0,
                precioUsd=2.0,
            ),
            SESION_TIENDA,
        )


class CorrelativoTests(unittest.IsolatedAsyncioTestCase):
    async def test_primer_producto_sin_codigo_es_00001(self):
        resultado = await registrarConCodigos([])
        self.assertEqual(resultado["codigo"], "00001")

    async def test_continua_despues_del_mayor_correlativo(self):
        # Aunque se hubiera borrado el 00002, no se vuelve a usar.
        resultado = await registrarConCodigos(["00001", "00003"])
        self.assertEqual(resultado["codigo"], "00004")

    async def test_codigo_de_barras_largo_no_altera_la_numeracion(self):
        resultado = await registrarConCodigos(["7591234567890"])
        self.assertEqual(resultado["codigo"], "00001")

    async def test_mezcla_de_barras_y_correlativos(self):
        resultado = await registrarConCodigos(
            ["7591234567890", "00007", "ABC123", "12345678"],
        )
        self.assertEqual(resultado["codigo"], "00008")

    async def test_codigo_escrito_por_el_usuario_se_respeta(self):
        resultado = await registrarConCodigos([], codigoNuevo="7591234567890")
        self.assertEqual(resultado["codigo"], "7591234567890")


class VentaEsDeHoyTests(unittest.TestCase):
    inicio = datetime(2026, 12, 17, 4, 0, tzinfo=timezone.utc)
    fin = inicio + timedelta(days=1)

    def test_el_inicio_del_dia_cuenta_y_el_fin_no(self):
        self.assertTrue(caja._ventaEsDeHoy(self.inicio, self.inicio, self.fin))
        self.assertFalse(caja._ventaEsDeHoy(self.fin, self.inicio, self.fin))
        self.assertFalse(
            caja._ventaEsDeHoy(
                self.inicio - timedelta(microseconds=1),
                self.inicio,
                self.fin,
            )
        )

    def test_fecha_sin_zona_se_toma_como_utc(self):
        sinZona = datetime(2026, 12, 17, 10, 0)
        self.assertTrue(caja._ventaEsDeHoy(sinZona, self.inicio, self.fin))

    def test_valores_que_no_son_fecha_no_son_de_hoy(self):
        for valor in (None, "2026-12-17", 12345):
            self.assertFalse(caja._ventaEsDeHoy(valor, self.inicio, self.fin))


class AnularVentaTests(unittest.IsolatedAsyncioTestCase):
    def ventaCon(self, fecha):
        return {
            "_id": ID_VENTA,
            "idTienda": "tienda1",
            "fecha": fecha,
            "items": [{"codigo": "00001", "cantidad": 2}],
        }

    async def anular(self, venta, yaAnulada=False, cierreGuardado=None):
        productoActualizado = {"stock": 8, "vendidos": 0}
        marcar = AsyncMock(
            return_value=SimpleNamespace(modified_count=0 if yaAnulada else 1),
        )
        self.guardarCierre = AsyncMock()
        with (
            patch("caja.soportaTransacciones", new=AsyncMock(return_value=False)),
            patch("caja.ventas.find_one", new=AsyncMock(return_value=venta)),
            patch(
                "caja.productos.find_one_and_update",
                new=AsyncMock(return_value=productoActualizado),
            ) as actualizar,
            patch(
                "caja.movimiento.insert_one",
                new=AsyncMock(return_value=SimpleNamespace(inserted_id=1)),
            ),
            patch("caja.ventas.update_one", new=marcar),
            patch("caja.ventas.delete_one", new=AsyncMock()) as borrar,
            patch("caja.cierre.find_one", new=AsyncMock(return_value=cierreGuardado)),
            patch("caja.guardarCierre", new=self.guardarCierre),
        ):
            try:
                resultado = await caja.anularVenta(ID_VENTA, SESION_TIENDA)
            except HTTPException as error:
                return error, actualizar, borrar
            self.marcar = marcar
            return resultado, actualizar, borrar

    async def test_venta_de_hoy_se_anula_y_devuelve_el_stock(self):
        resultado, actualizar, borrar = await self.anular(
            self.ventaCon(datetime.now(timezone.utc)),
        )
        self.assertEqual(resultado["mensaje"], "Venta anulada y stock restaurado")
        cambios = actualizar.await_args.args[1]
        self.assertEqual(cambios["$inc"], {"stock": 2, "vendidos": -2})
        # Se conserva la venta: se marca como anulada, no se borra.
        borrar.assert_not_awaited()
        filtro, cambios = self.marcar.await_args.args
        self.assertEqual(cambios["$set"]["estado"], "anulada")
        self.assertIn("anuladaEn", cambios["$set"])
        self.assertEqual(filtro["estado"], {"$ne": "anulada"})

    async def test_venta_ya_anulada_no_devuelve_stock_otra_vez(self):
        error, actualizar, _ = await self.anular(
            self.ventaCon(datetime.now(timezone.utc)),
            yaAnulada=True,
        )
        self.assertEqual(error.status_code, 400)
        self.assertIn("ya fue anulada", error.detail)
        actualizar.assert_not_awaited()

    async def test_si_hay_cierre_guardado_de_hoy_se_recalcula(self):
        resultado, _, _ = await self.anular(
            self.ventaCon(datetime.now(timezone.utc)),
            cierreGuardado={"_id": "x"},
        )
        self.guardarCierre.assert_awaited_once()
        self.assertTrue(resultado["cierreActualizado"])

    async def test_sin_cierre_guardado_no_se_crea_uno(self):
        resultado, _, _ = await self.anular(
            self.ventaCon(datetime.now(timezone.utc)),
        )
        self.guardarCierre.assert_not_awaited()
        self.assertFalse(resultado["cierreActualizado"])

    async def test_si_falla_recalcular_el_cierre_la_anulacion_sigue_valida(self):
        with patch("caja.cierre.find_one", new=AsyncMock(side_effect=RuntimeError)):
            self.assertFalse(await caja._actualizarCierreSiExiste(SESION_TIENDA))

    async def test_venta_de_otro_dia_no_se_puede_anular(self):
        for dias in (1, 2, 30):
            fecha = datetime.now(timezone.utc) - timedelta(days=dias)
            error, actualizar, borrar = await self.anular(self.ventaCon(fecha))
            self.assertIsInstance(error, HTTPException)
            self.assertEqual(error.status_code, 400)
            self.assertIn("dia actual", error.detail)
            # No debe tocar stock ni borrar nada.
            actualizar.assert_not_awaited()
            borrar.assert_not_awaited()

    async def test_venta_con_fecha_en_texto_no_se_anula(self):
        error, actualizar, borrar = await self.anular(self.ventaCon("2026-12-17"))
        self.assertEqual(error.status_code, 400)
        actualizar.assert_not_awaited()
        borrar.assert_not_awaited()

    async def test_venta_inexistente_da_404(self):
        error, actualizar, borrar = await self.anular(None)
        self.assertEqual(error.status_code, 404)
        borrar.assert_not_awaited()

    async def test_identificador_invalido_da_400(self):
        with self.assertRaises(HTTPException) as contexto:
            await caja.anularVenta("no-es-un-id", SESION_TIENDA)
        self.assertEqual(contexto.exception.status_code, 400)


if __name__ == "__main__":
    unittest.main()
