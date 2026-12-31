# Puño y Letra: firma electrónica

App Flutter (iOS, Android, macOS y Windows; Linux sin probar) para firmar y verificar PDF con certificados `.p12`/`.pfx`.
Proyecto independiente; no es la aplicación oficial FirmaEC.

## Uso
Requiere Flutter 3.44.8.

    flutter pub get
    flutter run
    flutter test

`tool/gen_fixtures.sh` regenera los certificados de prueba (requiere OpenSSL 3.4 o superior).

## Estructura
- `lib/core`: ASN.1, X.509, PKCS#12, CMS, revocación (OCSP/CRL), firma y verificación. Sin interfaz.
- `lib/data`: almacén seguro de certificados y operaciones en segundo plano.
- `lib/ui`: pantallas Firmar, Verificar y Certificados.
- Tema claro, oscuro o igual que el sistema: se elige en «Ajustes», en la barra superior (`lib/data/theme_setting.dart`).
- `assets/cas`: certificados de las entidades de confianza (ver `LEEME.md`).

## Acceso y contraseñas
- La app se abre con biometría o el código del teléfono, y se bloquea tras 2 minutos fuera (`lib/data/app_lock.dart`).
- La contraseña del certificado sólo se guarda si el usuario lo pide. La entrega el Keychain o el Keystore tras la
  biometría, en cada firma; el código del teléfono no sirve y se pierde si se registra otra cara o huella
  (`lib/data/password_vault.dart`, `ios/Runner/PasswordVault.swift` y `PasswordVault.kt`).
- En Android sólo se guarda si el teléfono protege la clave por hardware (los emuladores sirven en modo de depuración).
- La clave privada se descifra en un isolate aparte, que se destruye al terminar de firmar.
- La contraseña a medio escribir se borra al salir de la app y no se puede copiar. En iOS no se admiten teclados de otras
  apps; en Android no hay capturas de pantalla ni ventanas de otras apps encima.

## Informes de fallos
En iPhone y Android, y sólo si el usuario los activa en «Ajustes», los fallos se envían a Firebase Crashlytics (proyecto
`puno-y-letra-ec`). De los errores de Dart va el tipo y el lugar del código, nunca el mensaje, que podría tener datos
personales (`lib/data/crash_reports.dart`). Los fallos nativos los arma Crashlytics y sí pueden incluir su mensaje.

Compilar para iPhone requiere `dart pub global activate flutterfire_cli`, que sube los símbolos para leer los informes.

## Computadores
| | Bloqueo al entrar | Guardar la contraseña |
|---|---|---|
| macOS 12+ | Touch ID o contraseña de la Mac | Sí, con Touch ID (`macos/Runner/PasswordVault.swift`) |
| Windows | Windows Hello (huella, rostro o PIN) | No: se escribe en cada firma |
| Linux | Contraseña del equipo, o huella si el sistema la usa (polkit; sólo con la app instalada) | No: se escribe en cada firma |

En los tres se bloquea a los 5 minutos de estar en otra ventana, y el PDF firmado se guarda con «Guardar».
Cada versión se compila en su sistema: `flutter build macos`, `flutter build windows`, `flutter build linux`. Linux
necesita `libsecret-1-dev`, y un llavero activo (GNOME Keyring o KWallet) para guardar certificados. Windows necesita
Visual Studio con C++ y ATL.

En Debian, Ubuntu y derivados, `linux/packaging/crear_deb.sh` compila y crea el instalador en `build/`. Incluye la
política de polkit que necesita el bloqueo; con `flutter run` la app entra sin pedir nada.

Sin un Windows a mano, `.github/workflows/windows.yml` la compila en GitHub y la prueba ahí con
`tool/comprobar_escritorio.dart` (que también sirve en macOS y Linux).

## Publicar
- El identificador es `com.eliomartinezb.punoyletra` en todas las plataformas. No se puede cambiar después de publicar.
- Google Play: `tool/crear_clave_android.sh` crea la clave de publicación una sola vez, fuera del repositorio. Después,
  `flutter build appbundle` crea el archivo que se sube. Sin esa clave firma con la de depuración, que Google Play rechaza.
- App Store: `flutter build ipa` crea el archivo que se sube, con el equipo de Apple `C5E5MAYM8X`.
- `PRIVACIDAD.md` es la política de privacidad: la app la muestra en «Ajustes» y el mismo texto sirve para la web. Hay que
  actualizarla si cambia lo que la app guarda o envía.

## Pendiente
- Reemplazar la imagen de inicio de iPhone, que todavía es la de Flutter.
- Responder en App Store Connect las preguntas sobre cifrado: la app trae el suyo, además del que ofrece el sistema.
- Declarar los informes de fallos en App Store y Google Play.
- Crear el paquete MSIX para Microsoft Store.
- Compilar y probar en Linux: el código está, pero nunca se ha ejecutado ahí.
- Para repartir la versión de Mac fuera de la Mac App Store hay que firmarla con «Developer ID» y notarizarla con Apple.
- Probar la biometría en teléfonos reales: el simulador de iPhone sólo la imita, y en Android no se ha probado guardar la
  contraseña ni firmar con huella (sí la entrada con el código).
- Probar con un certificado real y contrastar el resultado con FirmaEC.
- Sello de tiempo (TSA) al firmar, y abrir PDF desde otras apps.
- Sólo firma con claves RSA; no admite token USB ni otros formatos (XML, Office).

## Licencia
El código de este proyecto usa la licencia [MIT](LICENSE). No cubre las bibliotecas de terceros ni los certificados de
`assets/cas`, que pertenecen a sus emisores.

## Licencia de terceros
`syncfusion_flutter_pdf` exige licencia comercial o Community (ingresos menores a
USD 1 millón al año y menos de 5 desarrolladores).
