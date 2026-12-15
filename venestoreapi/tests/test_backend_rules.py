import os
import unittest
from datetime import datetime, timedelta, timezone
from unittest.mock import patch

os.environ.setdefault("JWTSECRET", "test-secret-with-at-least-32-characters")

from fastapi import HTTPException
from pydantic import ValidationError
from starlette.requests import Request

from almacen import ModeloEntradaMercancia, ModeloTasa
from auth import debeRenovarCobro, normalizarCorreo
from db import _convertirFecha
from limites import limitarSolicitud
from seguridad import encriptarClave, suscripcionVencida, verificarClave


class ReglasBackendTests(unittest.TestCase):
    def test_normaliza_correo(self):
        self.assertEqual(normalizarCorreo("  TIENDA@EXAMPLE.COM "), "tienda@example.com")

    def test_convierte_fecha_iso_a_datetime_utc(self):
        fecha = _convertirFecha("2026-12-15T12:30:00-04:00")
        self.assertEqual(fecha, datetime(2026, 12, 15, 16, 30, tzinfo=timezone.utc))

    def test_convierte_fecha_dia_a_medianoche_utc(self):
        fecha = _convertirFecha("2026-12-15")
        self.assertEqual(fecha, datetime(2026, 12, 15, tzinfo=timezone.utc))

    def test_fecha_invalida_se_rechaza(self):
        with self.assertRaises(ValueError):
            _convertirFecha("fecha-invalida")

    def test_tienda_con_fecha_pasada_esta_vencida(self):
        ayer = datetime.now(timezone.utc) - timedelta(days=1)
        self.assertTrue(suscripcionVencida({"rol": "tienda", "cobro": ayer}))

    def test_master_y_demo_no_vencen(self):
        ayer = datetime.now(timezone.utc) - timedelta(days=2)
        self.assertFalse(suscripcionVencida({"rol": "master", "cobro": ayer}))
        self.assertFalse(suscripcionVencida({"idTienda": "demo", "rol": "tienda", "cobro": ayer}))

    def test_no_extiende_tienda_activa_antes_del_vencimiento(self):
        futuro = datetime.now(timezone.utc) + timedelta(days=5)
        tienda = {"estado": "activa", "rol": "tienda", "cobro": futuro}
        self.assertFalse(debeRenovarCobro(tienda, "activa"))

    def test_activa_renueva_pendiente_o_vencida(self):
        futuro = datetime.now(timezone.utc) + timedelta(days=5)
        ayer = datetime.now(timezone.utc) - timedelta(days=1)
        pendiente = {"estado": "pendiente", "rol": "tienda", "cobro": futuro}
        vencida = {"estado": "activa", "rol": "tienda", "cobro": ayer}
        self.assertTrue(debeRenovarCobro(pendiente, "activa"))
        self.assertTrue(debeRenovarCobro(vencida, "activa"))

    def test_tasa_cero_y_no_finita_se_rechaza(self):
        for tasa in (0, float("nan"), float("inf")):
            with self.subTest(tasa=tasa), self.assertRaises(ValidationError):
                ModeloTasa(tasaDia=tasa)

    def test_codigo_de_mercancia_se_limpia_y_no_acepta_vacio(self):
        self.assertEqual(ModeloEntradaMercancia(codigo=" 001 ", cantidad=1).codigo, "001")
        with self.assertRaises(ValidationError):
            ModeloEntradaMercancia(codigo="  ", cantidad=1)

    def test_no_acepta_clave_que_bcrypt_truncaria(self):
        claveValida = "a" * 72
        hashClave = encriptarClave(claveValida)
        self.assertTrue(verificarClave(claveValida, hashClave))
        self.assertFalse(verificarClave(claveValida + "b", hashClave))


class RateLimitTests(unittest.IsolatedAsyncioTestCase):
    async def test_limita_solicitudes_por_ip(self):
        class AlmacenFalso:
            def __init__(self):
                self.documentos = {}

            async def find_one_and_update(
                self,
                filtro,
                actualizacion,
                upsert=False,
                return_document=None,
            ):
                clave = filtro["_id"]
                documento = self.documentos.setdefault(clave, {"intentos": 0})
                documento["intentos"] += actualizacion["$inc"]["intentos"]
                if "$setOnInsert" in actualizacion:
                    documento.update(actualizacion["$setOnInsert"])
                return documento.copy()

        request = Request({
            "type": "http",
            "method": "POST",
            "path": "/login",
            "headers": [],
            "client": ("192.0.2.10", 12345),
            "server": ("testserver", 80),
            "scheme": "http",
            "query_string": b"",
        })
        almacenFalso = AlmacenFalso()

        with patch("limites.rateLimits", almacenFalso):
            await limitarSolicitud(request, "login-ip", 2, 60)
            await limitarSolicitud(request, "login-ip", 2, 60)
            with self.assertRaises(HTTPException) as error:
                await limitarSolicitud(request, "login-ip", 2, 60)

        self.assertEqual(error.exception.status_code, 429)
        self.assertIn("Retry-After", error.exception.headers)


if __name__ == "__main__":
    unittest.main()