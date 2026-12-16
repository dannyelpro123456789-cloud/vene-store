import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../servicios/sesion.dart';

/// Fecha de un cierre lista para mostrar (por ejemplo `2026-12-16`).
///
/// La API devuelve `fecha` como instante ISO (`2026-12-16T00:00:00+00:00`),
/// que no debe mostrarse tal cual ni convertirse a hora local: medianoche UTC
/// en Lima cae el día anterior. Por eso se prefiere `fechaDia`, y para los
/// cierres antiguos que no la tienen se toma solo la parte anterior a la `T`.
String fechaDelCierre(Map<String, dynamic> cierre) {
  final dia = cierre['fechaDia']?.toString().trim() ?? '';
  if (dia.isNotEmpty) return dia;

  final fecha = cierre['fecha']?.toString().trim() ?? '';
  if (fecha.isEmpty) return '—';

  return fecha.split('T').first;
}

class PantallaCierreDia extends StatefulWidget {
  const PantallaCierreDia({super.key});

  @override
  State<PantallaCierreDia> createState() => _EstadoPantallaCierreDia();
}

class _EstadoPantallaCierreDia extends State<PantallaCierreDia> {
  bool cargando = true;
  bool guardando = false;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => cargarResumen());
  }

  Future<void> cargarResumen() async {
    setState(() {
      cargando = true;
      error = null;
    });

    try {
      final sesion = context.read<EstadoSesion>();
      await sesion.cargarResumenCierre();
      await sesion.cargarHistorialCierres();
    } on DioException catch (e) {
      error = _detalleError(e, 'No se pudo cargar el cierre del día');
    } catch (_) {
      error = 'No se pudo cargar el cierre del día';
    } finally {
      if (mounted) setState(() => cargando = false);
    }
  }

  Future<void> guardarCierre() async {
    setState(() {
      guardando = true;
      error = null;
    });

    try {
      final sesion = context.read<EstadoSesion>();
      await sesion.guardarCierreDia();
      await sesion.cargarHistorialCierres();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cierre del día guardado')),
      );
    } on DioException catch (e) {
      if (mounted) {
        setState(() => error = _detalleError(e, 'No se pudo guardar el cierre'));
      }
    } catch (_) {
      if (mounted) setState(() => error = 'No se pudo guardar el cierre');
    } finally {
      if (mounted) setState(() => guardando = false);
    }
  }

  String _detalleError(DioException e, String defecto) {
    final data = e.response?.data;
    if (data is Map && data['detail'] != null) {
      return data['detail'].toString();
    }
    return defecto;
  }

  Map<String, dynamic> _mapa(Object? valor) {
    if (valor is Map) return Map<String, dynamic>.from(valor);
    return <String, dynamic>{};
  }

  double _numero(Map<String, dynamic> datos, String campo) {
    final valor = datos[campo];
    return valor is num ? valor.toDouble() : 0.0;
  }

  String _usd(double valor) => '\$${valor.toStringAsFixed(2)}';

  String _bs(double valor) => 'Bs. ${valor.toStringAsFixed(2)}';

  @override
  Widget build(BuildContext context) {
    final sesion = context.watch<EstadoSesion>();
    final resumen = sesion.resumenCierre;
    final historial = sesion.historialCierres;
    final bs = _mapa(resumen['Bs']);
    final usd = _mapa(resumen['USD']);

    final cantidadVentas = (resumen['cantidadVentas'] as num?)?.toInt() ?? 0;
    final ventasUsd = _numero(bs, 'ventasUsd') + _numero(usd, 'ventasUsd');
    final ventasBs = _numero(bs, 'ventasBs') + _numero(usd, 'ventasBs');
    final gananciaUsd =
        _numero(bs, 'gananciaUsd') + _numero(usd, 'gananciaUsd');
    final gananciaBs =
        _numero(bs, 'gananciaBs') + _numero(usd, 'gananciaBs');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cierre del Día'),
        actions: [
          IconButton(
            tooltip: 'Actualizar resumen',
            onPressed: cargando ? null : cargarResumen,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: cargando
          ? const Center(child: CircularProgressIndicator())
          : error != null && resumen.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: cargarResumen,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Reintentar'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: cargarResumen,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Text(
                        'Fecha: ${resumen['fecha'] ?? '—'}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$cantidadVentas ventas',
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              const SizedBox(height: 12),
                              _fila('Ventas', _usd(ventasUsd), _bs(ventasBs)),
                              const Divider(),
                              _fila(
                                'Ganancia',
                                _usd(gananciaUsd),
                                _bs(gananciaBs),
                              ),
                            ],
                          ),
                        ),
                      ),
                      _tarjetaMoneda('Cobros en Bolívares', bs, 'Bs'),
                      _tarjetaMoneda('Cobros en dólares', usd, 'USD'),
                      _tarjetaHistorial(historial),
                      if (error != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: FilledButton.icon(
          onPressed: cargando || guardando || resumen.isEmpty
              ? null
              : guardarCierre,
          icon: guardando
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_outlined),
          label: Text(guardando ? 'Guardando…' : 'Guardar cierre del día'),
        ),
      ),
    );
  }

  Widget _fila(String titulo, String usd, String bs) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(titulo)),
          Text(
            '$usd  ·  $bs',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _tarjetaMoneda(
    String titulo,
    Map<String, dynamic> datos,
    String moneda,
  ) {
    final cantidad = (datos['cantidadVentas'] as num?)?.toInt() ?? 0;
    final monto = _numero(datos, 'montoCobrado');
    final etiquetaMonto = moneda == 'Bs' ? _bs(monto) : _usd(monto);

    return Card(
      child: Column(
        children: [
          ListTile(
            title: Text(titulo),
            subtitle: Text('$cantidad ventas'),
            trailing: Text(
              etiquetaMonto,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: _fila(
              'Ganancia',
              _usd(_numero(datos, 'gananciaUsd')),
              _bs(_numero(datos, 'gananciaBs')),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tarjetaHistorial(List<dynamic> historial) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Historial de cierres',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (historial.isEmpty)
              const Text('Aún no hay cierres guardados')
            else
              ...historial.map((registro) {
                final cierre = Map<String, dynamic>.from(registro as Map);
                final fecha = fechaDelCierre(cierre);
                final cantidad =
                    (cierre['cantidadVentas'] as num?)?.toInt() ?? 0;
                final ventasUsd =
                    (cierre['ventasUsd'] as num?)?.toDouble() ?? 0.0;
                final ventasBs =
                    (cierre['ventasBs'] as num?)?.toDouble() ?? 0.0;

                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  onTap: () => _mostrarDetalleCierre(cierre),
                  title: Text(fecha),
                  subtitle: Text('$cantidad ventas'),
                  trailing: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(_usd(ventasUsd)),
                      Text(_bs(ventasBs)),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }

  void _mostrarDetalleCierre(Map<String, dynamic> cierre) {
    final bs = _mapa(cierre['Bs']);
    final usd = _mapa(cierre['USD']);
    final cantidad = (cierre['cantidadVentas'] as num?)?.toInt() ?? 0;

    showDialog<void>(
      context: context,
      builder: (contextDialogo) => AlertDialog(
        title: Text('Cierre ${fechaDelCierre(cierre)}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$cantidad ventas'),
              const Divider(height: 24),
              _detalleMoneda('Cobros en Bolívares', bs, 'Bs'),
              const Divider(height: 24),
              _detalleMoneda('Cobros en dólares', usd, 'USD'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(contextDialogo),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
  }

  Widget _detalleMoneda(
    String titulo,
    Map<String, dynamic> datos,
    String moneda,
  ) {
    final cantidad = (datos['cantidadVentas'] as num?)?.toInt() ?? 0;
    final cobrado = _numero(datos, 'montoCobrado');
    final ventasUsd = _numero(datos, 'ventasUsd');
    final ventasBs = _numero(datos, 'ventasBs');
    final gananciaUsd = _numero(datos, 'gananciaUsd');
    final gananciaBs = _numero(datos, 'gananciaBs');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titulo, style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Text('$cantidad ventas'),
        Text(
          'Cobrado: ${moneda == 'Bs' ? _bs(cobrado) : _usd(cobrado)}',
        ),
        Text('Ventas: ${_usd(ventasUsd)} · ${_bs(ventasBs)}'),
        Text('Ganancia: ${_usd(gananciaUsd)} · ${_bs(gananciaBs)}'),
      ],
    );
  }
}
