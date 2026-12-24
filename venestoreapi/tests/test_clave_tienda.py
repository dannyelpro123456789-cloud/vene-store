import os
import unittest
from unittest.mock import AsyncMock, MagicMock, patch

os.environ.setdefault("JWTSECRET", "test-secret-with-at-least-32-characters")

from fastapi import HTTPException
from pydantic import ValidationError

import auth
from seguridad import verificarClave


class ClaveTiendaTests(unittest.IsolatedAsyncioTestCase):
    async def cambiar(self, sesion, id_tienda, clave, existente):
        coleccion = MagicMock()
        coleccion.find_one = AsyncMock(return_value=existente)
        coleccion.update_one = AsyncMock()
        with patch.object(auth, "tiendas", coleccion):
            resultado = await auth.cambiarClaveTienda(
                id_tienda, auth.ModeloClaveTienda(clave=clave), sesion
            )
        return resultado, coleccion

    async def test_el_master_cambia_la_clave_y_se_guarda_cifrada(self):
        resultado, coleccion = await self.cambiar(
            {"rol": "master"}, "abc1234567", "NuevaClave123",
            {"idTienda": "abc1234567", "rol": "tienda"},
        )
        self.assertEqual(resultado["mensaje"], "Contraseña actualizada")
        cambios = coleccion.update_one.call_args.args[1]["$set"]
        self.assertNotEqual(cambios["clave"], "NuevaClave123")
        self.assertTrue(verificarClave("NuevaClave123", cambios["clave"]))
        self.assertIn("claveCambiadaEn", cambios)

    async def test_una_tienda_no_puede_cambiar_claves(self):
        with self.assertRaises(HTTPException) as error:
            await self.cambiar(
                {"rol": "tienda"}, "abc1234567", "NuevaClave123",
                {"idTienda": "abc1234567", "rol": "tienda"},
            )
        self.assertEqual(error.exception.status_code, 403)

    async def test_tienda_inexistente_o_master_da_404(self):
        for existente in (None, {"idTienda": "m", "rol": "master"}):
            with self.assertRaises(HTTPException) as error:
                await self.cambiar({"rol": "master"}, "m", "NuevaClave123", existente)
            self.assertEqual(error.exception.status_code, 404)

    def test_la_clave_debe_tener_8_a_72_caracteres(self):
        with self.assertRaises(ValidationError):
            auth.ModeloClaveTienda(clave="corta")
        with self.assertRaises(ValidationError):
            auth.ModeloClaveTienda(clave="a" * 73)
        with self.assertRaises(ValidationError):
            auth.ModeloClaveTienda(clave="ñ" * 40)


if __name__ == "__main__":
    unittest.main()
