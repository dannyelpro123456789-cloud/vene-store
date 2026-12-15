import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../servicios/sesion.dart';
import 'master.dart';
import 'tienda.dart';

class PantallaLogin extends StatefulWidget {
  const PantallaLogin({super.key});

  @override
  State<PantallaLogin> createState() => EstadoPantallaLogin();
}

class EstadoPantallaLogin extends State<PantallaLogin> {
  final TextEditingController controlCorreo = TextEditingController();
  final TextEditingController controlClave = TextEditingController();
  bool cargando = false;
  bool ocultarClave = true;

  Future<void> ingresar() async {
    if (controlCorreo.text.isEmpty || controlClave.text.isEmpty) {
      mostrarMensaje('Completa tu correo y contraseña');
      return;
    }
    setState(() => cargando = true);
    try {
      final sesion = context.read<EstadoSesion>();
      await sesion.iniciarSesion(controlCorreo.text, controlClave.text);
      if (!mounted) return;
      final destino = sesion.rol == 'master'
          ? const PantallaMaster()
          : const PantallaTienda();
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => destino),
      );
    } on DioException catch (error) {
      final detalle =
          error.response?.data?['detail'] ?? 'No se pudo conectar al servidor';
      mostrarMensaje(detalle.toString());
    } finally {
      if (mounted) setState(() => cargando = false);
    }
  }

  void abrirRegistro() {
    final controlComercio = TextEditingController();
    final controlEncargado = TextEditingController();
    final controlTelefono = TextEditingController();
    final controlNuevoCorreo = TextEditingController();
    final controlNuevaClave = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 20,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Registrar Nueva Bodega',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controlComercio,
                decoration: const InputDecoration(
                  labelText: 'Nombre del comercio',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controlEncargado,
                decoration: const InputDecoration(
                  labelText: 'Nombre del encargado',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controlTelefono,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Teléfono / WhatsApp',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controlNuevoCorreo,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Correo electrónico',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controlNuevaClave,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Contraseña',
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
                      await context.read<EstadoSesion>().registrarTienda(
                        nombreComercio: controlComercio.text,
                        encargado: controlEncargado.text,
                        telefono: controlTelefono.text,
                        correo: controlNuevoCorreo.text,
                        clave: controlNuevaClave.text,
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      mostrarMensaje(
                        'Registro enviado. Espera activación del administrador.',
                      );
                    } on DioException catch (error) {
                      final detalle =
                          error.response?.data?['detail'] ??
                          'Error al registrar';
                      mostrarMensaje(detalle.toString());
                    }
                  },
                  child: const Text('Solicitar Acceso'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void mostrarMensaje(String texto) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(texto), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  void dispose() {
    controlCorreo.dispose();
    controlClave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final esquema = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: esquema.surface,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Card(
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.storefront_rounded,
                      size: 60,
                      color: esquema.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Vene-Store',
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: esquema.primary,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Caja rápida, inventario y cuaderno digital',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 28),
                    TextField(
                      controller: controlCorreo,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Correo electrónico',
                        prefixIcon: Icon(Icons.email_outlined),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: controlClave,
                      obscureText: ocultarClave,
                      decoration: InputDecoration(
                        labelText: 'Contraseña',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          icon: Icon(
                            ocultarClave
                                ? Icons.visibility
                                : Icons.visibility_off,
                          ),
                          onPressed: () =>
                              setState(() => ocultarClave = !ocultarClave),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: FilledButton(
                        onPressed: cargando ? null : ingresar,
                        child: cargando
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                'Entrar',
                                style: TextStyle(fontSize: 16),
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: abrirRegistro,
                      child: const Text('¿Eres bodega nueva? Regístrate aquí'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
