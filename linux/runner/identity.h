#ifndef RUNNER_IDENTITY_H_
#define RUNNER_IDENTITY_H_

#include <flutter_linux/flutter_linux.h>

// Canal «com.eliomartinezb.punoyletra/identity»: pide a polkit que el usuario se identifique
// (contraseña del equipo, o huella si el sistema la tiene configurada).
void identity_register(FlBinaryMessenger* messenger);

#endif  // RUNNER_IDENTITY_H_
