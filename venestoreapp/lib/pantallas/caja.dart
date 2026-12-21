import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../servicios/errores.dart';
import '../servicios/sesion.dart';
import 'pendientes.dart';

class PantallaCaja extends StatefulWidget {
  const PantallaCaja({super.key});

  @override
  State<PantallaCaja> createState() => EstadoPantallaCaja();
}

class EstadoPantallaCaja extends State<PantallaCaja> {
  final TextEditingController controlBusqueda = TextEditingController();
  bool cobrando = false;
  bool codigoLeido = false;
  String monedaPago = 'Bs';

  void buscarYAgregar(EstadoSesion sesion, String texto) {
    final consulta = texto.trim().toLowerCase();
    if (consulta.isEmpty) return;

    try {
      final encontrado = sesion.productos.firstWhere(
        (producto) =>
            producto['codigo'].toString().toLowerCase() == consulta ||
            producto['nombre'].toString().toLowerCase().contains(consulta),
        orElse: () => null,
      );

      if (encontrado != null) {
        final agregado = sesion.agregarAlCarrito(
          Map<String, dynamic>.from(encontrado),
        );
        controlBusqueda.clear();
        if (!agregado) avisarSinStock(encontrado['nombre'].toString());
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Producto "$texto" no encontrado '
              '(${sesion.productos.length} productos cargados)',
            ),
          ),
        );
      }
    } catch (error) {
      // Que un dato raro de un producto no deje la búsqueda muda.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo buscar: $error')),
      );
    }
  }

  void avisarSinStock(String nombre) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('No hay más stock de "$nombre"')),
    );
  }

  void abrirEscaner(EstadoSesion sesion) {
    codigoLeido = false;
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
                  if (codigoLeido) return;
                  final codigo = captura.barcodes.firstOrNull?.rawValue;
                  if (codigo != null && codigo.isNotEmpty) {
                    codigoLeido = true;
                    HapticFeedback.selectionClick();
                    SystemSound.play(SystemSoundType.alert);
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
      final comprobante = await sesion.cobrarVenta(monedaPago: monedaPago);

      if (!mounted) return;

      await mostrarComprobante(comprobante);
    } on DioException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(mensajeDeError(error, 'Error al cobrar'))),
        );
      }
    } finally {
      if (mounted) setState(() => cobrando = false);
    }
  }

  Future<void> mostrarComprobante(Map<String, dynamic> comprobante) async {
    final articulos = (comprobante['items'] as List<dynamic>? ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
    final totalUsd = ((comprobante['totalUsd'] ?? 0) as num).toDouble();
    final totalBs = ((comprobante['totalBs'] ?? 0) as num).toDouble();
    final montoPagado = ((comprobante['montoPagado'] ?? 0) as num).toDouble();
    final moneda = comprobante['monedaPago']?.toString() ?? monedaPago;
    final pendiente = comprobante['pendiente'] == true;

    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(pendiente ? 'Venta guardada sin conexión' : 'Venta completada'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final item in articulos)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      '${item['nombre']} x${item['cantidad']}  '
                      r'$'
                      '${((item['subtotalUsd'] ?? 0) as num).toStringAsFixed(2)}',
                    ),
                  ),
                const Divider(),
                Text('Total: Bs. ${totalBs.toStringAsFixed(2)}'),
                Text('Referencia: \$${totalUsd.toStringAsFixed(2)}'),
                const SizedBox(height: 8),
                Text(
                  'Pagado: ${moneda == 'Bs' ? 'Bs. ' : r'$'}'
                  '${montoPagado.toStringAsFixed(2)}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                if (pendiente) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'No hay conexión: la venta quedó guardada en el teléfono '
                    'y se enviará sola cuando vuelva internet.',
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Listo'),
          ),
        ],
      ),
    );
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

    final porEnviar = sesion.ventasPendientes.length;
    final textoPendientes = porEnviar == 1
        ? '1 venta por enviar'
        : '$porEnviar ventas por enviar';
    final textoConexion = sesion.sinConexion
        ? (porEnviar > 0
              ? 'Sin conexión · $textoPendientes'
              : 'Sin conexión: las ventas se guardan en el teléfono')
        : (sesion.sincronizando ? 'Enviando ventas...' : textoPendientes);

    return Column(
      children: [
        if (sesion.sinConexion || porEnviar > 0)
          Material(
            color: esquema.tertiaryContainer,
            child: InkWell(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const PantallaPendientes()),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Icon(
                      sesion.sinConexion ? Icons.cloud_off : Icons.sync,
                      size: 20,
                      color: esquema.onTertiaryContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        textoConexion,
                        style: TextStyle(color: esquema.onTertiaryContainer),
                      ),
                    ),
                    Icon(Icons.chevron_right, color: esquema.onTertiaryContainer),
                  ],
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controlBusqueda,
                  textInputAction: TextInputAction.search,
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
                          'Bs. ${subtotalBs.toStringAsFixed(2)} · '
                          '\$${subtotalUsd.toStringAsFixed(2)}',
                        ),
                        trailing: SizedBox(
                          width: 126,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              IconButton(
                                tooltip: 'Disminuir cantidad; quita al llegar a cero',
                                visualDensity: VisualDensity.compact,
                                onPressed: () => sesion.cambiarCantidad(
                                  item['codigo'].toString(),
                                  (item['cantidad'] as int) - 1,
                                ),
                                icon: const Icon(Icons.remove_circle_outline),
                              ),
                              Text('${item['cantidad']}'),
                              IconButton(
                                tooltip: 'Aumentar cantidad',
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  final cambiado = sesion.cambiarCantidad(
                                    item['codigo'].toString(),
                                    (item['cantidad'] as int) + 1,
                                  );
                                  if (!cambiado) {
                                    avisarSinStock(item['nombre'].toString());
                                  }
                                },
                                icon: const Icon(Icons.add_circle_outline),
                              ),
                            ],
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