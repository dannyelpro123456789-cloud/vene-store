import 'package:flutter/material.dart';

import '../configuracion.dart';

/// Política de privacidad dentro de la app (también existe en una página web,
/// que es la dirección que piden Google Play y la App Store).
class PantallaPolitica extends StatelessWidget {
  const PantallaPolitica({super.key});

  @override
  Widget build(BuildContext context) {
    final estilos = Theme.of(context).textTheme;

    Widget seccion(String titulo, String texto) => Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            style: estilos.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(texto, style: estilos.bodyMedium?.copyWith(height: 1.5)),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Política de privacidad')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Text(
              'Última actualización: ${DatosLegales.ultimaActualizacion}',
              style: estilos.bodySmall,
            ),
            const SizedBox(height: 12),
            const Text(
              'Vene-Store es una aplicación para que los comercios (bodegas) '
              'lleven su caja, su inventario y su cuaderno de ventas. Aquí se '
              'explica qué datos se guardan, para qué, y cómo pedir que se '
              'borren.',
            ),
            seccion(
              '1. Responsable',
              'El responsable de los datos es ${DatosLegales.responsable}. '
                  'Para consultas de privacidad escribe a '
                  '${DatosLegales.correoContacto}.',
            ),
            seccion(
              '2. Qué datos se guardan',
              '• Correo y clave: para crear tu cuenta e iniciar sesión. La '
                  'clave se guarda cifrada y nadie puede leerla.\n'
                  '• Nombre del comercio, del encargado y teléfono: para '
                  'identificar tu tienda y contactarte sobre tu suscripción.\n'
                  '• Productos, existencias, costos y precios: para que el '
                  'almacén y la caja funcionen.\n'
                  '• Ventas, movimientos y cierres del día: para mostrarte tu '
                  'cuaderno y tus ganancias.\n'
                  '• Tasa del día y estado de la suscripción.\n'
                  '• Dirección IP, de forma temporal: para limitar intentos '
                  'repetidos de acceso y proteger las cuentas.\n\n'
                  'La app no recoge tu ubicación, contactos ni fotos.',
            ),
            seccion(
              '3. Cámara',
              'La cámara se usa solo para leer códigos de barras de tus '
                  'productos. Las imágenes no se guardan ni se envían; solo se '
                  'usa el número del código leído. Al crear un producto con un '
                  'código de barras, la app puede consultar ese número en Open '
                  'Food Facts (una base pública de productos) para sugerir el '
                  'nombre. Solo se envía el número del código, sin datos de tu '
                  'tienda ni de tu cuenta.',
            ),
            seccion(
              '4. Con quién se comparten',
              'No se venden ni se comparten tus datos para publicidad. La app '
                  'no tiene publicidad ni herramientas de seguimiento. Los '
                  'datos se guardan en servidores de proveedores de '
                  'infraestructura (base de datos en la nube y alojamiento de '
                  'la API), que los procesan solo para prestar el servicio.',
            ),
            seccion(
              '5. Cuánto tiempo se conservan',
              'Mientras tu cuenta esté activa. Si la eliminas, se borran tu '
                  'cuenta y todos sus datos. Las copias de seguridad '
                  'automáticas del proveedor pueden conservar una copia por '
                  'un tiempo limitado antes de eliminarse definitivamente.',
            ),
            seccion(
              '6. Cómo eliminar tu cuenta y tus datos',
              'Desde la app, de forma inmediata: inicia sesión, abre el menú '
                  'de tres puntos (arriba a la derecha), pulsa "Eliminar mi '
                  'cuenta" y confirma con tu clave. Se borran tu tienda, '
                  'productos, ventas y cierres, y no se puede deshacer.\n\n'
                  'Por correo, si no puedes entrar a la app: escribe a '
                  '${DatosLegales.correoContacto} desde el correo con el que te '
                  'registraste, con el asunto "Eliminar mi cuenta Vene-Store". '
                  'Se borrará en un máximo de 30 días.',
            ),
            seccion(
              '7. Tus derechos',
              'Puedes pedir acceso a tus datos, que se corrijan o que se '
                  'eliminen escribiendo al correo de contacto. Los datos del '
                  'comercio los puedes ver y editar tú desde la app.',
            ),
            seccion(
              '8. Seguridad',
              'Las claves se guardan cifradas, la comunicación con el '
                  'servidor usa conexión segura (HTTPS) y se limitan los '
                  'intentos de acceso. Ningún sistema es infalible, pero se '
                  'trabaja para proteger tus datos.',
            ),
            seccion(
              '9. Menores de edad',
              'Vene-Store está pensada para comerciantes adultos y no está '
                  'dirigida a menores de 18 años.',
            ),
            seccion(
              '10. Cambios',
              'Si esta política cambia, se actualizará la fecha de arriba y, '
                  'si el cambio es importante, se avisará en la app.',
            ),
          ],
        ),
      ),
    );
  }
}
