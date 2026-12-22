import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'servicios/api.dart';
import 'servicios/sesion.dart';
import 'pantallas/login.dart';
import 'pantallas/master.dart';
import 'pantallas/tienda.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // La app está pensada para usarse de pie (teléfono vertical).
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  final problema = Api.problemaDeConfiguracion();
  if (problema != null) {
    runApp(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(problema, textAlign: TextAlign.center),
            ),
          ),
        ),
      ),
    );
    return;
  }

  runApp(
    ChangeNotifierProvider(
      create: (_) => EstadoSesion(),
      child: const VeneStoreApp(),
    ),
  );
}

class VeneStoreApp extends StatelessWidget {
  const VeneStoreApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Vene-Store',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0F766E)),
        useMaterial3: true,
      ),
      home: const PantallaInicio(),
    );
  }
}

class PantallaInicio extends StatefulWidget {
  const PantallaInicio({super.key});

  @override
  State<PantallaInicio> createState() => _EstadoPantallaInicio();
}

class _EstadoPantallaInicio extends State<PantallaInicio> {
  late Future<bool> restauracion;

  @override
  void initState() {
    super.initState();
    restauracion = context.read<EstadoSesion>().restaurarSesion();
  }

  void reintentar() {
    setState(() {
      restauracion = context.read<EstadoSesion>().restaurarSesion();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: restauracion,
      builder: (context, resultado) {
        if (resultado.hasError) {
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('No se pudo comprobar la sesión.'),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: reintentar,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reintentar'),
                  ),
                ],
              ),
            ),
          );
        }

        if (!resultado.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (!resultado.data!) return const PantallaLogin();
        return context.watch<EstadoSesion>().rol == 'master'
            ? const PantallaMaster()
            : const PantallaTienda();
      },
    );
  }
}
