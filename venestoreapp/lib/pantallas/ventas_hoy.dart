import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../servicios/errores.dart';
import '../servicios/sesion.dart';

/// Ventas del día actual, con la opción de anular una por error.
///
/// Anular devuelve el stock y deja la venta marcada como anulada en la API.
/// Solo se pueden anular ventas de hoy; las de días cerrados no se tocan.
class PantallaVentasHoy extends StatefulWidget {
  const PantallaVentasHoy({super.key});

  @override
  State<PantallaVentasHoy> createState() => _EstadoPantallaVentasHoy();
}

class _EstadoPantallaVentasHoy extends State<PantallaVentasHoy> {
  bool cargando = true;
  String? error;
  String? idAnulando;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => cargar());
  }

  Future<void> cargar() async {
    setState(() {
      cargando = true;
      error = null;
    });

    try {
      await context.read<EstadoSesion>().cargarVentasHoy();
    } catch (e) {
      error = mensajeDeError(e, 'No se pudieron cargar las ventas de hoy');
    } finally {
      if (mounted) setState(() => cargando = false);
    }
  }

  Future<void> confirmarAnulacion(Map<String, dynamic> venta) async {
    final sesion = context.read<EstadoSesion>();
    final idVenta = venta['idVenta'].toString();

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Anular esta venta?'),
        content: Text(
          'Venta de las ${venta['hora']}: ${textoMonto(venta)}.\n\n'
          'Los productos volverán al stock y la venta dejará de contar en '
          'el cierre del día.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sí, anular'),
          ),
        ],
      ),
    );

    if (confirmado != true || !mounted) return;

    setState(() => idAnulando = idVenta);
    final mensajero = ScaffoldMessenger.of(context);

    try {
      await sesion.anularVenta(idVenta);
      mensajero.showSnackBar(
        const SnackBar(content: Text('Venta anulada y stock restaurado')),
      );
    } catch (e) {
      mensajero.showSnackBar(
        SnackBar(content: Text(mensajeDeError(e, 'No se pudo anular la venta'))),
      );
      // Puede que ya estuviera anulada desde otro equipo: se refresca la lista.
      try {
        await sesion.cargarVentasHoy();
      } catch (_) {}
    } finally {
      if (mounted) setState(() => idAnulando = null);
    }
  }

  String textoMonto(Map<String, dynamic> venta) {
    final moneda = venta['monedaPago'] == 'USD' ? 'USD' : 'Bs';
    final monto = ((venta['montoPagado'] ?? 0) as num).toDouble();
    return moneda == 'USD'
        ? '\$${monto.toStringAsFixed(2)}'
        : 'Bs. ${monto.toStringAsFixed(2)}';
  }

  String textoArticulos(Map<String, dynamic> venta) {
    final items = (venta['items'] as List?) ?? const [];
    return items
        .map((item) => '${item['cantidad']} × ${item['nombre'] ?? item['codigo']}')
        .join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final ventas = context.watch<EstadoSesion>().ventasHoy;

    Widget cuerpo;
    if (cargando && ventas.isEmpty) {
      cuerpo = const Center(child: CircularProgressIndicator());
    } else if (error != null && ventas.isEmpty) {
      cuerpo = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: cargar, child: const Text('Reintentar')),
            ],
          ),
        ),
      );
    } else if (ventas.isEmpty) {
      cuerpo = const Center(child: Text('Hoy todavía no hay ventas'));
    } else {
      cuerpo = RefreshIndicator(
        onRefresh: cargar,
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: ventas.length,
          itemBuilder: (_, indice) {
            final venta = Map<String, dynamic>.from(ventas[indice] as Map);
            final anulando = idAnulando == venta['idVenta'].toString();

            return Card(
              child: ListTile(
                title: Text('${venta['hora']}  ·  ${textoMonto(venta)}'),
                subtitle: Text(textoArticulos(venta)),
                trailing: anulando
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : IconButton(
                        tooltip: 'Anular venta',
                        icon: const Icon(Icons.undo, color: Colors.redAccent),
                        onPressed: idAnulando == null
                            ? () => confirmarAnulacion(venta)
                            : null,
                      ),
              ),
            );
          },
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Ventas de hoy')),
      body: cuerpo,
    );
  }
}
