import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../servicios/sesion.dart';

/// Ventas hechas sin conexión que todavía no llegaron al servidor.
///
/// Se envían solas cuando vuelve la señal; aquí se puede forzar el envío y
/// revisar las que el servidor rechazó (por ejemplo, un producto que ya no
/// existe).
class PantallaPendientes extends StatelessWidget {
  const PantallaPendientes({super.key});

  String _fecha(dynamic valor) {
    final fecha = DateTime.tryParse(valor?.toString() ?? '')?.toLocal();
    if (fecha == null) return '';
    String dos(int n) => n.toString().padLeft(2, '0');
    return '${dos(fecha.day)}/${dos(fecha.month)} ${dos(fecha.hour)}:${dos(fecha.minute)}';
  }

  String _monto(Map<String, dynamic> venta) {
    final monto = ((venta['montoPagado'] ?? 0) as num).toDouble();
    return venta['monedaPago'] == 'USD'
        ? '\$${monto.toStringAsFixed(2)}'
        : 'Bs. ${monto.toStringAsFixed(2)}';
  }

  String _articulos(Map<String, dynamic> venta) {
    return (venta['items'] as List)
        .map((item) => '${item['cantidad']} × ${item['nombre'] ?? item['codigo']}')
        .join(', ');
  }

  Future<void> _enviar(BuildContext context, EstadoSesion sesion) async {
    final mensajero = ScaffoldMessenger.of(context);
    final enviadas = await sesion.sincronizarPendientes();

    if (enviadas > 0) {
      mensajero.showSnackBar(
        SnackBar(content: Text('Se enviaron $enviadas venta(s)')),
      );
    } else if (sesion.sinConexion) {
      mensajero.showSnackBar(
        const SnackBar(content: Text('Sigue sin conexión. Se reintentará sola.')),
      );
    }
  }

  Future<void> _descartar(
    BuildContext context,
    EstadoSesion sesion,
    Map<String, dynamic> venta,
  ) async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Descartar esta venta?'),
        content: const Text(
          'No se enviará al servidor y no contará en tus ventas ni en el '
          'cierre. Hazlo solo si ya la registraste de otra forma.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Descartar'),
          ),
        ],
      ),
    );

    if (confirmado == true) {
      await sesion.descartarVentaPendiente(venta['idLocal'].toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final sesion = context.watch<EstadoSesion>();
    final ventas = sesion.ventasPendientes;
    final esquema = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Ventas por enviar')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: ventas.isEmpty || sesion.sincronizando
                    ? null
                    : () => _enviar(context, sesion),
                icon: const Icon(Icons.sync),
                label: Text(sesion.sincronizando ? 'Enviando...' : 'Enviar ahora'),
              ),
            ),
          ),
          Expanded(
            child: ventas.isEmpty
                ? const Center(child: Text('No hay ventas por enviar'))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: ventas.length,
                    itemBuilder: (_, indice) {
                      final venta = ventas[indice];
                      final error = venta['error']?.toString();

                      return Card(
                        child: ListTile(
                          title: Text('${_fecha(venta['fechaLocal'])}  ·  ${_monto(venta)}'),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_articulos(venta)),
                              if (error != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    'No se pudo enviar: $error',
                                    style: TextStyle(color: esquema.error),
                                  ),
                                ),
                            ],
                          ),
                          trailing: error == null
                              ? null
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Reintentar',
                                      icon: const Icon(Icons.refresh),
                                      onPressed: () => sesion.reintentarVentaPendiente(
                                        venta['idLocal'].toString(),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Descartar',
                                      icon: Icon(Icons.delete_outline, color: esquema.error),
                                      onPressed: () => _descartar(context, sesion, venta),
                                    ),
                                  ],
                                ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
