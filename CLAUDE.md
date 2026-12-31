# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Puño y Letra (paquete `firma_movil`): app Flutter para firmar y verificar PDF con certificados `.p12`/`.pfx` de Ecuador.
Interfaz, comentarios, pruebas y commits están en español; la interfaz trata al usuario de «usted».

## Comandos
Requiere Flutter 3.44.8. Puede no estar en el PATH: con fvm está en `~/fvm/versions/3.44.8/bin/flutter`.

    flutter pub get
    flutter analyze
    flutter test --timeout 30s
    flutter test test/lock_test.dart --plain-name 'cancelar no repite el aviso solo'
    flutter build ios --simulator --debug
    flutter build apk --debug
    flutter build macos --debug

- Compilar para iPhone requiere `dart pub global activate flutterfire_cli`: una fase de Xcode sube los símbolos a Crashlytics.
- `tool/gen_fixtures.sh` regenera **todos** los certificados de `test/fixtures` (OpenSSL 3.4 o superior; clave `prueba123`).
- `tool/comprobar_escritorio.dart` es un punto de entrada (`-t`) que prueba en un computador real el almacén del sistema,
  firmar y verificar. `.github/workflows/windows.yml` lo ejecuta en Windows, sólo a mano.
- `flutter build appbundle` crea el archivo para Google Play. Necesita la clave de `tool/crear_clave_android.sh`; sin ella
  firma con la de depuración, que Google Play rechaza.
- `linux/packaging/crear_deb.sh` crea el instalador de Linux, con la política de polkit que necesita el bloqueo.

## Arquitectura
`lib/core` (criptografía y PDF, sin interfaz) ← `lib/data` (almacenes, isolates, ajustes) ← `lib/ui` (pantallas).

### Firmar y verificar
- El ASN.1, X.509, PKCS#12, CMS y OCSP/CRL son propios. `Der` conserva los bytes originales, porque las firmas se calculan
  sobre ellos: no recodificar una estructura para verificarla. Syncfusion sólo escribe el PDF firmado (`pdf_signer.dart`);
  `pdf_verifier.dart` lee los `/ByteRange` directamente, y rechaza cualquier hueco que contenga algo más que la firma.
- `signDocument` (`lib/data/services.dart`) lo hace todo en un isolate: abre el `.p12`, consulta la revocación, firma y
  vuelve a verificar. No entrega un PDF que no supere esa comprobación. La clave privada (`SigningIdentity`) no debe salir
  del isolate; a la interfaz sólo llega `PublicIdentity`.
- El veredicto tiene tres estados. Lo que no se pudo confirmar (emisor desconocido, revocación sin respuesta, contenido
  posterior sin firmar) es `indeterminate`, nunca `valid`.
- La posición del sello es una fracción del espacio libre de la página **tal como se ve**; `stampBounds` la convierte
  cuando la página está girada.

### Entidades de confianza
Todo `.cer` de `assets/cas` pasa a ser de confianza. Al agregar uno, comprobar su huella con el emisor y anotarla en
`assets/cas/LEEME.md`. `test/trust_store_test.dart` compara las huellas y la cantidad, que también está en
`tool/comprobar_escritorio.dart`.

### Bloqueo y contraseñas
- `AppLock` bloquea la app entera. `LockGate` va en el `builder` de `MaterialApp`, para tapar también diálogos y rutas sin
  perder su estado. Su observador se registra antes que `MaterialApp`, para recibir «atrás» primero.
- `PasswordVault` guarda la contraseña sólo si el usuario lo pide, y exige biometría en cada firma. El código nativo está en
  `PasswordVault.swift` (iOS y macOS) y `PasswordVault.kt`, por el canal `com.eliomartinezb.punoyletra/password_vault`; Windows y Linux no
  lo tienen. `PasswordVault.prompting` evita que el aviso biométrico cuente como salir de la app.
- El comportamiento cambia por plataforma (`isDesktop`, `defaultTargetPlatform`): los computadores no tapan la app al perder
  el foco y guardan el PDF en vez de compartirlo. Linux usa polkit y, sin instalar, entra sin bloqueo.

### Errores e informes de fallos
- Los errores previstos (`SigningError`, `WrongPassword`, `InvalidCertificateFile`, `VaultException`) llevan un mensaje para
  el usuario. `errorText` reemplaza los demás por uno genérico. Un tipo nuevo se agrega ahí y en `reportUnexpected`.
- Crashlytics sólo funciona en iPhone y Android, y está apagado hasta que el usuario lo activa. Usar `crashReports.record`,
  que envía el tipo y la traza pero no el mensaje; no llamar a `FirebaseCrashlytics` directamente.

### Privacidad
`PRIVACIDAD.md` es un recurso de la app (`lib/ui/privacy_page.dart`) y también la política que piden las tiendas. Actualizarla
si cambia lo que la app guarda o envía. `PrivacyPage` sólo entiende títulos, listas y párrafos de una línea.

### Tema
`themeSetting` sigue al sistema hasta que el usuario elige. Lo que se dibuja sobre la hoja del PDF usa `lightColors`, porque
la hoja es blanca también en modo oscuro.

## Pruebas
- Las pantallas se prueban con `FirmaMovilApp(lock: AppLock(authenticate: () async => true))`.
- En `testWidgets`, llamar a un canal nativo sin simular (como `CertificateStore.save`, que usa `PasswordVault`) no termina
  nunca: usar `t.runAsync` o `setMockMethodCallHandler`.

## Limitaciones conocidas
La lista completa está en «Pendiente» del `README.md`. Sólo se firma con claves RSA (verificar admite también ECDSA), no hay
sello de tiempo al firmar.
`syncfusion_flutter_pdf` exige licencia comercial o Community.
