import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../servicios/datos_codigo.dart';
import '../servicios/errores.dart';
import '../servicios/sonido.dart';
import '../servicios/sesion.dart';
import 'cierre.dart';
import 'ventas_hoy.dart';

class PantallaAlmacen extends StatefulWidget {
  const PantallaAlmacen({super.key});

  @override
  State<PantallaAlmacen> createState() => EstadoPantallaAlmacen();
}

class EstadoPantallaAlmacen extends State<PantallaAlmacen> {
  void abrirNuevoProducto(EstadoSesion sesion) {
    final controlNombre = TextEditingController();
    final controlCodigo = TextEditingController();
    final controlCosto = TextEditingController();
    final controlPrecio = TextEditingController();
    final controlStock = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 20,
          bottom: MediaQuery.of(ctx).viewInsets.bottom +
                MediaQuery.of(ctx).padding.bottom +
                20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Registrar Producto',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controlNombre,
                decoration: const InputDecoration(
                  labelText: 'Nombre del producto',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controlCodigo,
                decoration: InputDecoration(
                  labelText: 'Código (vacío = correlativo automático)',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.qr_code_scanner),
                    onPressed: () => escanearParaCampo(
                      controlCodigo,
                      alLeer: (datos) => autocompletarProducto(
                        datos,
                        nombre: controlNombre,
                        costo: controlCosto,
                        precio: controlPrecio,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: controlCosto,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Costo USD',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: controlPrecio,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Venta USD',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controlStock,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Cantidad inicial',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: () async {
                    try {
                      await sesion.crearProducto(
                        nombre: controlNombre.text,
                        codigo: controlCodigo.text,
                        costoUsd:
                            double.tryParse(
                              controlCosto.text.replaceAll(',', '.'),
                            ) ??
                            0,
                        precioUsd:
                            double.tryParse(
                              controlPrecio.text.replaceAll(',', '.'),
                            ) ??
                            0,
                        stock: int.tryParse(controlStock.text) ?? 0,
                      );
                      await sesion.cargarCuaderno();
                      if (ctx.mounted) Navigator.pop(ctx);
                    } on DioException catch (error) {
                      final detalle =
                          error.response?.data?['detail'] ??
                          'Error al guardar producto';
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(detalle.toString())),
                        );
                      }
                    }
                  },
                  child: const Text('Guardar Producto'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void abrirEditarProducto(EstadoSesion sesion, Map<String, dynamic> prod) {
    final codigo = prod['codigo'].toString();
    final controlNombre = TextEditingController(text: '${prod['nombre']}');
    final controlCosto = TextEditingController(text: '${prod['costoUsd']}');
    final controlPrecio = TextEditingController(text: '${prod['precioUsd']}');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 20,
          bottom: MediaQuery.of(ctx).viewInsets.bottom +
                MediaQuery.of(ctx).padding.bottom +
                20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Editar producto [$codigo]',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controlNombre,
                decoration: const InputDecoration(
                  labelText: 'Nombre del producto',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: controlCosto,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Costo USD',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: controlPrecio,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Venta USD',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'El stock cambia con "Meter Stock" y con las ventas.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: () async {
                    final nombre = controlNombre.text.trim();
                    final costo = double.tryParse(
                      controlCosto.text.replaceAll(',', '.'),
                    );
                    final precio = double.tryParse(
                      controlPrecio.text.replaceAll(',', '.'),
                    );

                    if (nombre.isEmpty || costo == null || precio == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Revisa el nombre, el costo y el precio'),
                        ),
                      );
                      return;
                    }

                    try {
                      await sesion.editarProducto(
                        codigo: codigo,
                        nombre: nombre,
                        costoUsd: costo,
                        precioUsd: precio,
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                    } catch (error) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              mensajeDeError(error, 'No se pudo guardar'),
                            ),
                          ),
                        );
                      }
                    }
                  },
                  child: const Text('Guardar cambios'),
                ),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () async {
                  final confirmado = await confirmarEliminar(prod);
                  if (confirmado != true) return;

                  try {
                    await sesion.eliminarProducto(codigo);
                    if (ctx.mounted) Navigator.pop(ctx);
                  } catch (error) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            mensajeDeError(error, 'No se pudo eliminar'),
                          ),
                        ),
                      );
                    }
                  }
                },
                icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                label: const Text(
                  'Eliminar producto',
                  style: TextStyle(color: Colors.redAccent),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<bool?> confirmarEliminar(Map<String, dynamic> prod) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar producto?'),
        content: Text(
          '${prod['nombre']} [${prod['codigo']}] se quitará del almacén. '
          'Si ya tiene ventas registradas no se podrá eliminar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
  }

  void abrirEntradaMercancia(EstadoSesion sesion) {
    final controlCodigo = TextEditingController();
    final controlCantidad = TextEditingController();
    final controlCosto = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 20,
          bottom: MediaQuery.of(ctx).viewInsets.bottom +
                MediaQuery.of(ctx).padding.bottom +
                20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Meter Mercancía al Stock',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controlCodigo,
              decoration: InputDecoration(
                labelText: 'Código del producto (ej. 00001)',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.qr_code_scanner),
                  onPressed: () => escanearParaCampo(controlCodigo),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: controlCantidad,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Unidades que entran',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: controlCosto,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Nuevo costo USD (opcional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                onPressed: () async {
                  try {
                    await sesion.sumarStock(
                      codigo: controlCodigo.text,
                      cantidad: int.tryParse(controlCantidad.text) ?? 0,
                      costoUsd: double.tryParse(
                        controlCosto.text.replaceAll(',', '.'),
                      ),
                    );
                    await sesion.cargarCuaderno();
                    if (ctx.mounted) Navigator.pop(ctx);
                  } on DioException catch (error) {
                    final detalle =
                        error.response?.data?['detail'] ??
                        'Producto no encontrado';
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(detalle.toString())),
                      );
                    }
                  }
                },
                child: const Text('Sumar al Inventario'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Rellena nombre, costo y precio con lo que trae el código, sin pisar lo
  /// que el usuario ya escribió. Si es un código de barras de envase, intenta
  /// sugerir el nombre desde una base pública de productos.
  Future<void> autocompletarProducto(
    DatosCodigo datos, {
    required TextEditingController nombre,
    required TextEditingController costo,
    required TextEditingController precio,
  }) async {
    String formato(double valor) => valor.toString();

    if (datos.nombre != null && nombre.text.trim().isEmpty) {
      nombre.text = datos.nombre!;
    }
    if (datos.costoUsd != null && costo.text.trim().isEmpty) {
      costo.text = formato(datos.costoUsd!);
    }
    if (datos.precioUsd != null && precio.text.trim().isEmpty) {
      precio.text = formato(datos.precioUsd!);
    }

    if (nombre.text.trim().isNotEmpty) return;
    final sugerido = await buscarNombreEnCatalogo(datos.codigo);
    if (sugerido != null && nombre.text.trim().isEmpty) {
      nombre.text = sugerido;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Nombre sugerido desde la base de productos. Revísalo.'),
          ),
        );
      }
    }
  }

  void escanearParaCampo(
    TextEditingController destino, {
    void Function(DatosCodigo datos)? alLeer,
  }) {
    var codigoLeido = false;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Escanear código'),
        content: SizedBox(
          width: 320,
          height: 360,
          child: MobileScanner(
            onDetect: (captura) {
              if (codigoLeido) return;
              final codigo = captura.barcodes.firstOrNull?.rawValue;
              if (codigo != null && codigo.isNotEmpty) {
                codigoLeido = true;
                HapticFeedback.selectionClick();
                Sonido.beep();
                final datos = interpretarCodigo(codigo);
                destino.text = datos.codigo;
                Navigator.pop(ctx);
                alLeer?.call(datos);
              }
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sesion = context.watch<EstadoSesion>();
    final cuaderno = sesion.cuaderno;
    final inversionUsd = ((cuaderno['inversionUsd'] ?? 0) as num).toDouble();
    final inversionBs = ((cuaderno['inversionBs'] ?? 0) as num).toDouble();
    final ventasUsd = ((cuaderno['ventasUsd'] ?? 0) as num).toDouble();
    final ventasBs = ((cuaderno['ventasBs'] ?? 0) as num).toDouble();
    final gananciaUsd = ((cuaderno['gananciaUsd'] ?? 0) as num).toDouble();
    final gananciaBs = ((cuaderno['gananciaBs'] ?? 0) as num).toDouble();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              tarjetaMetrica(
                'Inversión',
                'Bs. ${inversionBs.toStringAsFixed(2)}',
                '\$${inversionUsd.toStringAsFixed(2)}',
                Colors.blueGrey,
              ),
              const SizedBox(width: 8),
              tarjetaMetrica(
                'Ventas',
                'Bs. ${ventasBs.toStringAsFixed(2)}',
                '\$${ventasUsd.toStringAsFixed(2)}',
                Colors.teal,
              ),
              const SizedBox(width: 8),
              tarjetaMetrica(
                'Ganancia',
                'Bs. ${gananciaBs.toStringAsFixed(2)}',
                '\$${gananciaUsd.toStringAsFixed(2)}',
                Colors.green,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => abrirNuevoProducto(sesion),
                  icon: const Icon(Icons.add),
                  label: const Text('Nuevo Producto'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => abrirEntradaMercancia(sesion),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Meter Stock'),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const PantallaVentasHoy(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('Ventas de hoy'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const PantallaCierreDia(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.summarize_outlined),
                  label: const Text('Cierre del Día'),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: sesion.productos.isEmpty
              ? const Center(child: Text('Aún no tienes productos registrados'))
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: sesion.productos.length,
                  itemBuilder: (_, indice) {
                    final prod = Map<String, dynamic>.from(
                      sesion.productos[indice] as Map,
                    );
                    return Card(
                      child: ListTile(
                        onTap: () => abrirEditarProducto(sesion, prod),
                        title: Text('${prod['nombre']}  [${prod['codigo']}]'),
                        subtitle: Text(
                          'Vendidos: ${prod['vendidos']}  |  '
                          'Te quedan: ${prod['stock']}\n'
                          'Costo: \$${prod['costoUsd']}',
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'Bs. ${prod['precioBs']}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              '\$${prod['precioUsd']}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget tarjetaMetrica(
    String titulo,
    String montoBs,
    String montoUsd,
    Color color,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Text(
              titulo,
              style: TextStyle(
                fontSize: 12,
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              montoBs,
              style: TextStyle(
                fontSize: 14,
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              montoUsd,
              style: TextStyle(fontSize: 11, color: color),
            ),
          ],
        ),
      ),
    );
  }
}
