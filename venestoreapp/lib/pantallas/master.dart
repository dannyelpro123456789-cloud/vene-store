import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../servicios/errores.dart';
import '../servicios/sesion.dart';
import 'login.dart';

class PantallaMaster extends StatefulWidget {
  const PantallaMaster({super.key});

  @override
  State<PantallaMaster> createState() => EstadoPantallaMaster();
}

class EstadoPantallaMaster extends State<PantallaMaster> {
  /// Contraseña aleatoria fácil de dictar: sin letras ni números parecidos.
  String generarClave() {
    const caracteres = 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final azar = Random.secure();
    return List.generate(
      10,
      (_) => caracteres[azar.nextInt(caracteres.length)],
    ).join();
  }

  Future<void> cambiarClave(Map<String, dynamic> tienda) async {
    final sesion = context.read<EstadoSesion>();
    final nombre = tienda['nombreTienda']?.toString() ?? 'la tienda';

    final claveNueva = await showDialog<String>(
      context: context,
      builder: (_) => _DialogoClaveNueva(
        nombre: nombre,
        correo: tienda['correo']?.toString() ?? '',
        generarClave: generarClave,
      ),
    );
    if (claveNueva == null || !mounted) return;

    try {
      await sesion.cambiarClaveTienda(tienda['idTienda'].toString(), claveNueva);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogo) => AlertDialog(
          title: const Text('Contraseña cambiada'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(nombre),
              const SizedBox(height: 12),
              SelectableText(
                claveNueva,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(height: 8),
              const Text('Anótala y díctasela al dueño. No se vuelve a mostrar.'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Clipboard.setData(ClipboardData(text: claveNueva)),
              child: const Text('Copiar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogo),
              child: const Text('Listo'),
            ),
          ],
        ),
      );
    } on DioException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(mensajeDeError(error, 'No se pudo cambiar'))),
      );
    }
  }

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
                            '${tienda['correo'] ?? ''}\n'
                            'Tel: ${tienda['telefono'] ?? '-'} · Próximo cobro: ${tienda['proximoCobro'] ?? '-'}',
                          ),
                          isThreeLine: true,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Cambiar contraseña',
                                icon: const Icon(Icons.key),
                                onPressed: () => cambiarClave(
                                  Map<String, dynamic>.from(tienda as Map),
                                ),
                              ),
                              Switch(
                                value: activa,
                                activeThumbColor: Colors.green,
                                onChanged: (valor) =>
                                    sesion.cambiarEstadoTienda(
                                  tienda['idTienda'].toString(),
                                  valor ? 'activa' : 'suspendida',
                                ),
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


/// Pide la contraseña nueva. El campo de texto vive en este widget para que
/// se libere cuando el diálogo ya terminó de cerrarse.
class _DialogoClaveNueva extends StatefulWidget {
  const _DialogoClaveNueva({
    required this.nombre,
    required this.correo,
    required this.generarClave,
  });

  final String nombre;
  final String correo;
  final String Function() generarClave;

  @override
  State<_DialogoClaveNueva> createState() => _EstadoDialogoClaveNueva();
}

class _EstadoDialogoClaveNueva extends State<_DialogoClaveNueva> {
  final control = TextEditingController();

  @override
  void dispose() {
    control.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nueva contraseña'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${widget.nombre}\n${widget.correo}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: control,
            decoration: const InputDecoration(
              labelText: 'Contraseña nueva (mínimo 8)',
              border: OutlineInputBorder(),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              icon: const Icon(Icons.auto_fix_high),
              label: const Text('Generar una'),
              onPressed: () => setState(() {
                control.text = widget.generarClave();
              }),
            ),
          ),
          const Text(
            'Las contraseñas no se pueden ver, solo reemplazar. '
            'Díctasela al dueño y pídele que la cambie al entrar.',
            style: TextStyle(fontSize: 13),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            final texto = control.text.trim();
            if (texto.length < 8) return;
            Navigator.pop(context, texto);
          },
          child: const Text('Cambiar'),
        ),
      ],
    );
  }
}
