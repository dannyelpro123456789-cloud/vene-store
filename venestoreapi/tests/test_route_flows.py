import os
import unittest
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import AsyncMock, patch

os.environ.setdefault("JWTSECRET", "test-secret-with-at-least-32-characters")

from fastapi import HTTPException
from starlette.requests import Request

import almacen
import auth
import caja
from almacen import ModeloEntradaMercancia
from auth import ModeloEstadoTienda, ModeloLogin, ModeloRegistro
from caja import ModeloArticuloVenta, ModeloCobrar


def solicitudPrueba():
    return Request({
        "type": "http",
        "method": "POST",
        "path": "/test",
        "headers": [],
        "client": ("127.0.0.1", 12345),
        "server": ("testserver", 80),
        "scheme": "http",
        "query_string": b"",
    })


class AuthRouteTests(unittest.IsolatedAsyncioTestCase):
    async def test_consultar_sesion_devuelve_perfil_actual(self):
        perfil = {
            "idTienda": "tienda1",
            "rol": "tienda",
            "tienda": "Bodega Uno",
            "tasa": 45.0,
        }
        resultado = await auth.consultarSesion(perfil)
        self.assertEqual(resultado, {
            "rol": "tienda",
            "nombreTienda": "Bodega Uno",
            "tasaDia": 45.0,
            "idTienda": "tienda1",
        })

    async def test_login_valido_emite_token(self):
        tienda = {
            "idTienda": "tienda1",
            "rol": "tienda",
            "estado": "activa",
            "cobro": datetime.now(timezone.utc) + timedelta(days=10),
            "clave": "hash",
            "tienda": "Bodega",
            "tasa": 40.0,
        }
        with (
            patch("auth.limitarSolicitud", new=AsyncMock()),
            patch("auth.buscarPorCorreo", new=AsyncMock(return_value=tienda)),
            patch("auth.verificarClave", return_value=True),
            patch("auth.suscripcionVencida", return_value=False),
            patch("auth.crearToken", return_value="token-prueba"),
        ):
            resultado = await auth.iniciarSesion(
                ModeloLogin(correo="user@example.com", clave="correcta"),
                solicitudPrueba(),
            )
        self.assertEqual(resultado["token"], "token-prueba")
        self.assertEqual(resultado["idTienda"], "tienda1")

    async def test_login_rechaza_tienda_vencida_y_la_suspenda(self):
        tienda = {
            "idTienda": "tienda1",
            "rol": "tienda",
            "estado": "activa",
            "clave": "hash",
        }
        with (
            patch("auth.limitarSolicitud", new=AsyncMock()),
            patch("auth.buscarPorCorreo", new=AsyncMock(return_value=tienda)),
            patch("auth.verificarClave", return_value=True),
            patch("auth.suscripcionVencida", return_value=True),
            patch("auth.tiendas.update_one", new=AsyncMock()) as update,
        ):
            with self.assertRaises(HTTPException) as error:
                await auth.iniciarSesion(
                    ModeloLogin(correo="user@example.com", clave="correcta"),
                    solicitudPrueba(),
                )
        self.assertEqual(error.exception.status_code, 403)
        update.assert_awaited_once()

    async def test_registro_normaliza_correo_y_guarda_fechas_datetime(self):
        entrada = ModeloRegistro(
            correo="  USER@Example.com ",
            clave="claveSegura123",
            nombreTienda="Bodega Uno",
            encargado="Persona Uno",
        )
        with (
            patch("auth.limitarSolicitud", new=AsyncMock()),
            patch("auth.buscarPorCorreo", new=AsyncMock(return_value=None)),
            patch("auth.tiendas.insert_one", new=AsyncMock()) as insert,
            patch("auth.encriptarClave", return_value="hash"),
        ):
            resultado = await auth.registrarTienda(entrada, solicitudPrueba())
        guardado = insert.await_args.args[0]
        self.assertEqual(guardado["correo"], "user@example.com")
        self.assertIsInstance(guardado["fecha"], datetime)
        self.assertIsInstance(guardado["cobro"], datetime)
        self.assertEqual(resultado["estado"], "pendiente")

    async def test_activar_tienda_activa_no_extiende_cobro(self):
        activa = {
            "idTienda": "tienda1",
            "estado": "activa",
            "rol": "tienda",
            "cobro": datetime.now(timezone.utc) + timedelta(days=10),
        }
        sesionMaster = {"idTienda": "master", "rol": "master"}
        with (
            patch("auth.tiendas.find_one", new=AsyncMock(return_value=activa)),
            patch("auth.tiendas.update_one", new=AsyncMock()) as update,
        ):
            await auth.cambiarEstadoTienda(
                "tienda1",
                ModeloEstadoTienda(estado="activa"),
                sesionMaster,
            )
        cambios = update.await_args.args[1]["$set"]
        self.assertEqual(cambios, {"estado": "activa"})


class InventoryAndSalesRouteTests(unittest.IsolatedAsyncioTestCase):
    async def test_entrada_usa_incremento_atomico_y_datetime(self):
        productoAnterior = {"stock": 7, "costoUsd": 2.0}
        sesionTienda = {"idTienda": "tienda1", "rol": "tienda"}
        with (
            patch("almacen.soportaTransacciones", new=AsyncMock(return_value=False)),
            patch(
                "almacen.productos.find_one_and_update",
                new=AsyncMock(return_value=productoAnterior),
            ) as update,
            patch("almacen.movimiento.insert_one", new=AsyncMock()) as insert,
        ):
            resultado = await almacen.registrarEntradaMercancia(
                ModeloEntradaMercancia(codigo=" 00001 ", cantidad=3),
                sesionTienda,
            )
        actualizacion = update.await_args.args[1]
        movimientoGuardado = insert.await_args.args[0]
        self.assertEqual(actualizacion["$inc"]["stock"], 3)
        self.assertIsInstance(movimientoGuardado["fecha"], datetime)
        self.assertEqual(resultado["stockNuevo"], 10)

    async def test_cobro_con_servicio_actualiza_stock_y_total(self):
        producto = {
            "stock": 5,
            "nombre": "Producto",
            "precioUsd": 2.5,
            "costoUsd": 1.0,
        }
        sesionTienda = {"idTienda": "tienda1", "rol": "tienda", "tasa": 40.0}
        with (
            patch("caja.soportaTransacciones", new=AsyncMock(return_value=False)),
            patch("caja.productos.find_one", new=AsyncMock(return_value=producto)),
            patch(
                "caja.productos.update_one",
                new=AsyncMock(return_value=SimpleNamespace(modified_count=1)),
            ) as update,
            patch("caja.movimiento.insert_one", new=AsyncMock()),
            patch("caja.ventas.insert_one", new=AsyncMock()),
        ):
            resultado = await caja.cobrarVenta(
                ModeloCobrar(
                    items=[ModeloArticuloVenta(codigo="00001", cantidad=2)],
                    monedaPago="Bs",
                ),
                sesionTienda,
            )
        self.assertEqual(resultado["totalUsd"], 5.0)
        self.assertEqual(resultado["totalBs"], 200.0)
        self.assertEqual(update.await_args.args[0]["stock"], 5)


if __name__ == "__main__":
    unittest.main()