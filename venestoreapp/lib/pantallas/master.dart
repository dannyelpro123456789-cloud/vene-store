import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../servicios/sesion.dart';
import 'login.dart';

class PantallaMaster extends StatefulWidget {
  const PantallaMaster({super.key});

  @override
  State<PantallaMaster> createState() => EstadoPantallaMaster();
}

class EstadoPantallaMaster extends State<PantallaMaster> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<EstadoSesion>().cargarTiendasMaster();
    });
  }

  @override
  Widget build(BuildContext context) {
    final sesion = context.watch<EstadoSesion>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Control Maestro · Vene-Store'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => sesion.cargarTiendasMaster(),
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
      body: Column(
        children: [
          Expanded(
            child: sesion.tiendasMaster.isEmpty
                ? const Center(child: Text('No hay tiendas registradas'))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: sesion.tiendasMaster.length,
                    itemBuilder: (_, indice) {
                      final tienda = sesion.tiendasMaster[indice];
                      final activa = tienda['estado'] == 'activa';
                      return Card(
                        child: ListTile(
                          title: Text(
                            tienda['nombreTienda'] ?? '',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(
                            'Tel: ${tienda['telefono'] ?? '-'} · Próximo cobro: ${tienda['proximoCobro'] ?? '-'}',
                          ),
                          trailing: Switch(
                            value: activa,
                            activeThumbColor: Colors.green,
                            onChanged: (valor) => sesion.cambiarEstadoTienda(
                              tienda['idTienda'].toString(),
                              valor ? 'activa' : 'suspendida',
                            ),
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
