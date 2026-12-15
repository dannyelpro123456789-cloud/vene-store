import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../servicios/sesion.dart';

class PantallaCaja extends StatefulWidget {
  const PantallaCaja({super.key});

  @override
  State<PantallaCaja> createState() => EstadoPantallaCaja();
}

class EstadoPantallaCaja extends State<PantallaCaja> {
  final TextEditingController controlBusqueda = TextEditingController();
  bool cobrando = false;
  String monedaPago = 'Bs';

  void buscarYAgregar(EstadoSesion sesion, String texto) {
    final consulta = texto.trim().toLowerCase();
    if (consulta.isEmpty) return;

    final encontrado = sesion.productos.firstWhere(
      (producto) =>
          producto['codigo'].toString().toLowerCase() == consulta ||
          producto['nombre'].toString().toLowerCase().contains(consulta),
      orElse: () => null,
    );

    if (encontrado != null) {
      sesion.agregarAlCarrito(Map<String, dynamic>.from(encontrado));
      controlBusqueda.clear();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Producto "$texto" no encontrado')),
      );
    }
  }

  void abrirEscaner(EstadoSesion sesion) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SizedBox(
        height: 360,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Apunta al código de barras',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            Expanded(
              child: MobileScanner(
                onDetect: (captura) {
                  final codigo = captura.barcodes.firstOrNull?.rawValue;
                  if (codigo != null && codigo.isNotEmpty) {
                    Navigator.pop(ctx);
                    buscarYAgregar(sesion, codigo);
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> procesarCobro(EstadoSesion sesion) async {
    if (sesion.carrito.isEmpty) return;

    setState(() => cobrando = true);

    try {
      await sesion.cobrarVenta(monedaPago: monedaPago);
      await sesion.cargarCuaderno();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Venta cobrada y stock actualizado')),
      );
    } on DioException catch (error) {
      final detalle = error.response?.data?['detail'] ?? 'Error al cobrar';

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(detalle.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => cobrando = false);
    }
  }

  @override
  void dispose() {
    controlBusqueda.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sesion = context.watch<EstadoSesion>();
    final esquema = Theme.of(context).colorScheme;

    final monedaEquivalente = monedaPago == 'Bs' ? 'USD' : 'Bs';
    final montoEquivalente =
        monedaPago == 'Bs' ? sesion.totalUsd : sesion.totalBs;
    final simboloEquivalente = monedaPago == 'Bs' ? r'$' : 'Bs.';
    final montoACobrar =
        monedaPago == 'Bs' ? sesion.totalBs : sesion.totalUsd;
    final simboloPago = monedaPago == 'Bs' ? 'Bs.' : r'$';

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controlBusqueda,
                  onSubmitted: (valor) => buscarYAgregar(sesion, valor),
                  decoration: InputDecoration(
                    hintText: 'Código (ej. 00001) o nombre...',
                    prefixIcon: const Icon(Icons.search),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filled(
                onPressed: () => abrirEscaner(sesion),
                icon: const Icon(Icons.qr_code_scanner, size: 28),
                style: IconButton.styleFrom(
                  padding: const EdgeInsets.all(14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: sesion.carrito.isEmpty
              ? const Center(
                  child: Text('Escanea o busca productos para cobrar'),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: sesion.carrito.length,
                  itemBuilder: (_, indice) {
                    final item = sesion.carrito[indice];
                    final subtotalUsd =
                        (item['precioUsd'] as double) *
                        (item['cantidad'] as int);
                    final subtotalBs = subtotalUsd * sesion.tasaDia;

                    return Card(
                      child: ListTile(
                        title: Text(
                          '${item['nombre']} (x${item['cantidad']})',
                        ),
                        subtitle: Text(
                          'Código: ${item['codigo']} · '
                          '\$${subtotalUsd.toStringAsFixed(2)}',
                        ),
                        trailing: Text(
                          'Bs. ${subtotalBs.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: esquema.surfaceContainerHighest,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(24),
            ),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Moneda recibida:'),
                  DropdownButton<String>(
                    value: monedaPago,
                    items: const [
                      DropdownMenuItem(
                        value: 'Bs',
                        child: Text('Bolívares (Bs)'),
                      ),
                      DropdownMenuItem(
                        value: 'USD',
                        child: Text('Dólares (USD)'),
                      ),
                    ],
                    onChanged: (valor) {
                      if (valor != null) {
                        setState(() => monedaPago = valor);
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Equivalente en $monedaEquivalente:'),
                  Text(
                    '$simboloEquivalente '
                    '${montoEquivalente.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'TOTAL A COBRAR EN $monedaPago:',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '$simboloPago ${montoACobrar.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: esquema.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  if (sesion.carrito.isNotEmpty)
                    IconButton.outlined(
                      onPressed: sesion.limpiarCarrito,
                      icon: const Icon(Icons.delete_outline),
                    ),
                  if (sesion.carrito.isNotEmpty) const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 52,
                      child: FilledButton.icon(
                        onPressed: sesion.carrito.isEmpty || cobrando
                            ? null
                            : () => procesarCobro(sesion),
                        icon: const Icon(Icons.check_circle_outline),
                        label: Text(
                          cobrando ? 'Procesando...' : 'COBRAR VENTA',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      ],
    );
  }
}