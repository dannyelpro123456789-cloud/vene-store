import os
import unittest
from unittest.mock import AsyncMock, MagicMock, patch

os.environ.setdefault("JWTSECRET", "test-secret-with-at-least-32-characters")

from fastapi import HTTPException

import auth
from seguridad import encriptarClave

CLAVE = "ClaveSegura123"


def tienda(**extra):
    return {
        "idTienda": "abc1234567",
        "rol": "tienda",
        "clave": encriptarClave(CLAVE),
        **extra,
    }


class EliminarCuentaTests(unittest.IsolatedAsyncioTestCase):
    async def eliminar(self, sesion, clave):
        colecciones = {}
        orden = []

        def falsa(nombre):
            coleccion = MagicMock()

            async def borrar_muchos(filtro, session=None):
                orden.append((nombre, filtro))

            async def borrar_uno(filtro, session=None):
                orden.append((nombre, filtro))

            coleccion.delete_many = borrar_muchos
            coleccion.delete_one = borrar_uno
            colecciones[nombre] = coleccion
            return coleccion

        with (
            patch("auth.limitarSolicitud", new=AsyncMock()),
            patch("auth.soportaTransacciones", new=AsyncMock(return_value=False)),
            patch("auth.productos", falsa("productos")),
            patch("auth.ventas", falsa("ventas")),
            patch("auth.movimiento", falsa("movimiento")),
            patch("auth.cierre", falsa("cierre")),
            patch("auth.caja", falsa("caja")),
            patch("auth.tiendas", falsa("tiendas")),
        ):
            try:
                resultado = await auth.eliminarCuenta(
                    auth.ModeloEliminarCuenta(clave=clave),
                    MagicMock(),
                    sesion,
                )
            except HTTPException as error:
                return error, orden
            return resultado, orden

    async def test_borra_todos_los_datos_de_la_tienda_y_la_tienda_al_final(self):
        resultado, orden = await self.eliminar(tienda(), CLAVE)
        self.assertEqual(resultado["mensaje"], "Cuenta eliminada")
        self.assertEqual(
            [nombre for nombre, _ in orden],
            ["productos", "ventas", "movimiento", "cierre", "caja", "tiendas"],
        )
        for _, filtro in orden:
            self.assertEqual(filtro, {"idTienda": "abc1234567"})

    async def test_clave_incorrecta_no_borra_nada(self):
        error, orden = await self.eliminar(tienda(), "otra-clave")
        self.assertEqual(error.status_code, 403)
        self.assertEqual(orden, [])

    async def test_master_y_demo_no_se_pueden_eliminar(self):
        for datos in (
            tienda(rol="master", idTienda="master"),
            tienda(idTienda="demo"),
        ):
            error, orden = await self.eliminar(datos, CLAVE)
            self.assertEqual(error.status_code, 403)
            self.assertEqual(orden, [])


if __name__ == "__main__":
    unittest.main()
