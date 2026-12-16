import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../servicios/sesion.dart';
import 'caja.dart';
import 'almacen.dart';
import 'login.dart';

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
      sesion.cargarProductos();
      sesion.cargarCuaderno();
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
          ActionChip(
            avatar: const Icon(Icons.currency_exchange, size: 18),
            label: Text('Bs. ${sesion.tasaDia.toStringAsFixed(2)}'),
            onPressed: () => abrirModalTasa(context, sesion),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              final navegador = Navigator.of(context);
              await sesion.cerrarSesion();
              navegador.pushReplacement(
                MaterialPageRoute(builder: (_) => const PantallaLogin()),
              );
            },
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
