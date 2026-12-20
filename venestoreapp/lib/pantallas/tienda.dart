import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../servicios/errores.dart';
import '../servicios/sesion.dart';
import 'caja.dart';
import 'almacen.dart';
import 'login.dart';
import 'master.dart';
import 'politica.dart';

class PantallaTienda extends StatefulWidget {
  const PantallaTienda({super.key});

  @override
  State<PantallaTienda> createState() => EstadoPantallaTienda();
}

class EstadoPantallaTienda extends State<PantallaTienda> {
  int indicePestana = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final sesion = context.read<EstadoSesion>();
      sesion.cargarInicio();
      sesion.iniciarSincronizacionAutomatica();
    });
  }

  @override
  Widget build(BuildContext context) {
    final sesion = context.watch<EstadoSesion>();
    final vistas = [const PantallaCaja(), const PantallaAlmacen()];

    return Scaffold(
      appBar: AppBar(
        title: Text(sesion.nombreTienda),
        actions: [
          if (sesion.enModoDemo)
            IconButton(
              tooltip: 'Volver al panel Master',
              icon: const Icon(Icons.admin_panel_settings_outlined),
              onPressed: () async {
                final navegador = Navigator.of(context);
                try {
                  await sesion.volverAMaster();
                } catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          mensajeDeError(error, 'No se pudo volver al panel'),
                        ),
                      ),
                    );
                  }
                  return;
                }
                navegador.pushReplacement(
                  MaterialPageRoute(builder: (_) => const PantallaMaster()),
                );
              },
            ),
          ActionChip(
            avatar: const Icon(Icons.currency_exchange, size: 18),
            label: Text('Bs. ${sesion.tasaDia.toStringAsFixed(2)}'),
            onPressed: () => abrirModalTasa(context, sesion),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              final navegador = Navigator.of(context);
              if (sesion.ventasPendientes.isNotEmpty) {
                final seguir = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Hay ventas por enviar'),
                    content: Text(
                      'Tienes ${sesion.ventasPendientes.length} venta(s) '
                      'guardadas sin conexión. No se pierden: se enviarán '
                      'cuando vuelvas a entrar con internet.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Quedarme'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Cerrar sesión'),
                      ),
                    ],
                  ),
                );
                if (seguir != true) return;
              }
              await sesion.cerrarSesion();
              navegador.pushReplacement(
                MaterialPageRoute(builder: (_) => const PantallaLogin()),
              );
            },
          ),
          PopupMenuButton<String>(
            onSelected: (valor) {
              if (valor == 'politica') {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const PantallaPolitica()),
                );
              }
              if (valor == 'eliminar') abrirEliminarCuenta(context, sesion);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'politica',
                child: Text('Política de privacidad'),
              ),
              PopupMenuItem(
                value: 'eliminar',
                child: Text('Eliminar mi cuenta'),
              ),
            ],
          ),
        ],
      ),
      body: vistas[indicePestana],
      bottomNavigationBar: NavigationBar(
        selectedIndex: indicePestana,
        onDestinationSelected: (indice) =>
            setState(() => indicePestana = indice),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.point_of_sale_outlined),
            selectedIcon: Icon(Icons.point_of_sale),
            label: 'Caja Rápida',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'Almacén y Cuaderno',
          ),
        ],
      ),
    );
  }

  void abrirEliminarCuenta(BuildContext context, EstadoSesion sesion) {
    final controlClave = TextEditingController();
    final navegador = Navigator.of(context);
    String? error;
    bool eliminando = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setEstado) => AlertDialog(
          title: const Text('Eliminar mi cuenta'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Se borrarán para siempre tu tienda, tus productos, tus '
                'ventas y tus cierres. Esta acción no se puede deshacer.',
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controlClave,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Escribe tu clave para confirmar',
                  border: OutlineInputBorder(),
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 10),
                Text(error!, style: const TextStyle(color: Colors.redAccent)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: eliminando ? null : () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: eliminando
                  ? null
                  : () async {
                      if (controlClave.text.isEmpty) {
                        setEstado(() => error = 'Escribe tu clave');
                        return;
                      }

                      setEstado(() {
                        eliminando = true;
                        error = null;
                      });

                      try {
                        await sesion.eliminarCuenta(controlClave.text);
                        if (ctx.mounted) Navigator.pop(ctx);
                        navegador.pushAndRemoveUntil(
                          MaterialPageRoute(
                            builder: (_) => const PantallaLogin(),
                          ),
                          (_) => false,
                        );
                      } catch (e) {
                        if (ctx.mounted) {
                          setEstado(() {
                            eliminando = false;
                            error = mensajeDeError(
                              e,
                              'No se pudo eliminar la cuenta',
                            );
                          });
                        }
                      }
                    },
              child: const Text('Eliminar para siempre'),
            ),
          ],
        ),
      ),
    );
  }

  void abrirModalTasa(BuildContext context, EstadoSesion sesion) {
    final controlTasa = TextEditingController(text: sesion.tasaDia.toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tasa del Día (Bs / USD)'),
        content: TextField(
          controller: controlTasa,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Nueva tasa en Bolívares',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () async {
              final valor = double.tryParse(
                controlTasa.text.replaceAll(',', '.'),
              );
              if (valor != null && valor > 0) {
                await sesion.cambiarTasa(valor);
                if (ctx.mounted) Navigator.pop(ctx);
              }
            },
            child: const Text('Actualizar'),
          ),
        ],
      ),
    );
  }
}
