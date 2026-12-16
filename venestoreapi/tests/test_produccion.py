import asyncio
import os
import unittest
from types import SimpleNamespace
from unittest.mock import AsyncMock, patch

os.environ.setdefault("JWTSECRET", "test-secret-with-at-least-32-characters")

from fastapi import HTTPException

import main


def clienteFalso(comando):
    return SimpleNamespace(admin=SimpleNamespace(command=comando))


class SaludTests(unittest.IsolatedAsyncioTestCase):
    async def test_salud_responde_ok_si_mongo_contesta(self):
        comando = AsyncMock(return_value={"ok": 1})
        with patch.object(main, "cliente", clienteFalso(comando)):
            resultado = await main.comprobarSalud()
        comando.assert_awaited_once_with("ping")
        self.assertEqual(resultado, {"estado": "activo", "baseDatos": "ok"})

    async def test_salud_da_503_si_mongo_falla(self):
        comando = AsyncMock(side_effect=RuntimeError("mongodb://usuario:clave@host"))
        with patch.object(main, "cliente", clienteFalso(comando)):
            with self.assertRaises(HTTPException) as contexto:
                await main.comprobarSalud()
        self.assertEqual(contexto.exception.status_code, 503)
        # No debe filtrar la cadena de conexion ni el error original.
        self.assertNotIn("mongodb", str(contexto.exception.detail))

    async def test_salud_da_503_si_mongo_no_responde_a_tiempo(self):
        async def colgado(*_args, **_kwargs):
            await asyncio.sleep(10)

        with (
            patch.object(main, "SEGUNDOS_ESPERA_SALUD", 0.05),
            patch.object(main, "cliente", clienteFalso(colgado)),
        ):
            with self.assertRaises(HTTPException) as contexto:
                await main.comprobarSalud()
        self.assertEqual(contexto.exception.status_code, 503)

    async def test_estado_sigue_sin_depender_de_mongo(self):
        resultado = await main.obtenerEstado()
        self.assertEqual(resultado["estado"], "activo")


class DocumentacionTests(unittest.TestCase):
    def test_produccion_apaga_docs_redoc_y_openapi(self):
        for entorno in ("produccion", "PRODUCCION", "  produccion "):
            self.assertEqual(
                main.opcionesDocumentacion(entorno),
                {"docs_url": None, "redoc_url": None, "openapi_url": None},
            )

    def test_desarrollo_conserva_la_documentacion(self):
        for entorno in ("desarrollo", "", "pruebas"):
            self.assertEqual(main.opcionesDocumentacion(entorno), {})

    def test_la_app_de_pruebas_mantiene_docs(self):
        self.assertEqual(main.app.openapi_url, "/openapi.json")


if __name__ == "__main__":
    unittest.main()
