import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'servicios/sesion.dart';
import 'pantallas/login.dart';

void main() {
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
      home: const PantallaLogin(),
    );
  }
}
