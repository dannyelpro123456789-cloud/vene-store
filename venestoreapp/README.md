# Vene-Store Mobile

Aplicacion Flutter nativa para Android/iOS. Flutter Web se usa solo para desarrollo local; la distribucion final es mediante Play Store y App Store.

## Requisitos

- Flutter SDK compatible con `environment.sdk` en `pubspec.yaml`
- Backend Vene-Store accesible
- Android SDK para compilar APK/AAB Android
- macOS, Xcode y Apple Developer account para compilar/publicar iOS

## Desarrollo local

```powershell
cd F:\Vene-Store\venestoreapp
flutter pub get
flutter run -d chrome
```

La configuracion predeterminada de desarrollo apunta a la IP local `192.168.0.252:8000`. Puedes sobrescribirla al ejecutar:

```powershell
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:8000
```

## Pruebas

```powershell
flutter analyze
flutter test
```

El backend tiene pruebas unitarias en `venestoreapi` y un runner HTTP integral que usa una base Mongo temporal. Configura `MONGO_TEST_URL` con una MongoDB de pruebas antes de ejecutarlo; el runner crea y elimina una base aleatoria y no debe apuntar a produccion.

## Configuracion de API para release

Compila contra la URL HTTPS publica del backend:

```powershell
flutter build apk --release --dart-define=API_BASE_URL=https://TU-DOMINIO-DE-API
```

Para App Store, desde macOS:

```bash
flutter build ipa --release --dart-define=API_BASE_URL=https://TU-DOMINIO-DE-API
```

## Firma Android

No distribuyas un release firmado con la clave debug. Genera una keystore privada y respalda una copia segura:

```powershell
keytool -genkeypair -v -keystore android/venestore-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias venestore
```

Crea `android/key.properties` (esta excluido por Git) y completa los valores localmente:

```properties
storePassword=TU_CLAVE_DE_KEYSTORE
keyPassword=TU_CLAVE_DE_KEY
keyAlias=venestore
storeFile=venestore-release.jks
```

Gradle requiere ese archivo para `assembleRelease` o `bundleRelease`. No subas la keystore ni `key.properties` al repositorio. Usa siempre la misma keystore para futuras actualizaciones de la app.

## Identificadores y publicacion

El identificador actual de Android/iOS es `com.venestore.app.venestoreapp`. Confirma que sea el definitivo y que este disponible bajo tu cuenta antes de publicar; cambiarlo despues crea otra aplicacion para las tiendas.

Antes de publicar tambien hacen falta los datos de las cuentas de Play Console/App Store Connect, ficha de la app, politica de privacidad, declaraciones de datos/permisos, capturas e iconos finales. La firma iOS debe completarse con Xcode y el equipo Apple correspondiente.

## Modo sin conexión

La caja sigue funcionando sin internet:

- La app guarda en el teléfono una copia de los productos y el último perfil
  de sesión (`shared_preferences`), así que abre y vende sin señal.
- Si un cobro falla por falta de conexión, la venta queda guardada en el
  teléfono (con un `idLocal` único y su fecha real) y se ve un aviso
  "N ventas por enviar" arriba de la caja.
- Cada 30 segundos, y al abrir la tienda, la app intenta enviarlas. El servidor
  no las duplica aunque lleguen dos veces (`idLocal`), les conserva su fecha y
  actualiza el cierre de ese día si ya estaba guardado.
- Si dos teléfonos vendieron lo mismo sin conexión, el stock puede quedar en
  negativo: la venta ya ocurrió, así que se registra y el stock lo refleja.
- Editar productos, cambiar la tasa, anular ventas y ver el cierre sí necesitan
  conexión.
