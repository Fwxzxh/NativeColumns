# Firma estable de NativeColumns en cada Mac

El objetivo es conservar Accesibilidad al instalar una compilación nueva. Cada Mac genera una identidad local de desarrollo. Comparte el código fuente entre equipos y compila en cada uno. Dos certificados con el mismo nombre tienen huellas distintas. Copiar la app firmada de una Mac a otra cambia la identidad que conoce el equipo de destino.

## Primera instalación o migración desde firma ad hoc

Abre Terminal en la raíz del repositorio. Necesitas macOS 14 o posterior, Swift 6.2 o posterior y el llavero de inicio de sesión desbloqueado. Usa tu cuenta habitual, sin `sudo`.

```sh
swift --version
xcode-select -p
Scripts/setup-signing.sh
```

1. Si macOS pide confirmar la confianza, comprueba que el certificado se llama **NativeColumns Development** y que su huella SHA-256 coincide con la impresa por el script. Autoriza en el diálogo del sistema.
2. Comprueba que aparece una identidad válida con ese nombre. Ejecutar de nuevo el script reutiliza la identidad existente.
3. Compila y verifica el paquete.

```sh
security find-identity -v -p codesigning | grep -F '"NativeColumns Development"'
Scripts/package.sh
codesign --verify --strict --verbose=2 .build/NativeColumns.app
codesign -dr - .build/NativeColumns.app
```

La última línea debe incluir `identifier "local.nativecolumns.manager"` y `certificate leaf = H"..."`. Si solo aparece `cdhash`, detente. Esa copia está firmada de forma ad hoc.

4. Cierra NativeColumns con **⌃⌥Q** si ya está abierta. Esto restaura las posiciones del escritorio activo. Instala en la ruta estable de tu usuario.

```sh
mkdir -p "$HOME/Applications"
ditto .build/NativeColumns.app "$HOME/Applications/NativeColumns.app"
codesign --verify --strict "$HOME/Applications/NativeColumns.app"
open "$HOME/Applications/NativeColumns.app"
```

5. Ve a **Ajustes del Sistema → Privacidad y seguridad → Accesibilidad** y activa NativeColumns. Si aparece una entrada antigua activada y el icono sigue mostrando un triángulo, quita únicamente esa entrada con **−**. Pulsa **+**, luego **⌘⇧G**, pega `~/Applications/NativeColumns.app` y vuelve a añadirla. Reinicia la app si macOS lo solicita.

## Actualizaciones

Conserva el certificado, su clave y el identificador de la app. Ejecuta `Scripts/package.sh`, comprueba que terminó correctamente y repite el paso 4. El empaquetado exige una sola identidad válida con el nombre esperado y verifica el identificador y la huella del firmante. Se detiene si falta la identidad o hay varias. Evita abrir la copia de `.build` o firmarla de nuevo con `codesign --sign -`.

## Comprobar Accesibilidad entre dos versiones

Con NativeColumns **cerrada**, ejecuta lo siguiente antes y después de actualizar. Si hay una instancia abierta, `open -W` puede quedarse esperando. La consulta se ejecuta desde el paquete instalado y termina sin pedir permisos ni organizar ventanas.

```sh
app="$HOME/Applications/NativeColumns.app"
codesign -dr - "$app"
codesign -dv --verbose=4 "$app" 2>&1 | grep '^CDHash='
out=$(mktemp)
open -W --stdout "$out" "$app" --args --check-accessibility
cat "$out"
rm -f "$out"
```

El resultado esperado es `authorized` en ambas versiones, con el mismo requisito `designated`. El `CDHash` puede cambiar. Para probar dos binarios distintos sin editar el código, genera el primero con `Scripts/package.sh -Xswiftc -Osize` y el segundo con `Scripts/package.sh`. Instala cada uno antes de medir y concede Accesibilidad solo al primero. Abre de nuevo la app con `open "$HOME/Applications/NativeColumns.app"`.

En la prueba del 16 de diciembre de 2026 con macOS 27.2.1 y Swift 6.4.4, la primera migración desde firma ad hoc requirió autorización. Tras concederla, ambas compilaciones devolvieron `authorized` con el mismo requisito y distintos valores de `CDHash`.

## Qué guarda el script

El script genera una clave RSA de 3072 bits y un certificado autofirmado de unos diez años, limitado a firma de código. Usa un directorio temporal privado fuera del proyecto y elimina los archivos de intercambio al salir. Importa la clave como no exportable en el llavero de inicio de sesión y autoriza a `/usr/bin/codesign` a usarla. La confianza se limita a la política de firma de código del usuario. No se modifica el llavero del sistema. No compartas claves, archivos de intercambio ni contraseñas.

Esta identidad sirve para desarrollo local. La distribución pública requiere evaluar Developer ID y notarización. Al sustituir el certificado por pérdida, caducidad o cambio de equipo, hay que volver a conceder Accesibilidad.

## Si algo falla

- **Certificado sin identidad válida.** Abre Acceso a Llaveros → Inicio de sesión → Mis certificados. Comprueba que el certificado tiene clave privada y está vigente. Si cancelaste el diálogo de confianza, verifica su huella y ajusta únicamente la confianza de firma de código de ese certificado. Evita habilitar confianza general. Repite `Scripts/setup-signing.sh`.
- **Varias identidades.** Compara las huellas con el requisito de la copia instalada antes de decidir cuál conservar. No borres la clave en uso.
- **SwiftUIMacros con Command Line Tools.** En equipos con las herramientas independientes, SDK 27 sin el complemento y SDK 26.5 disponible, el empaquetado selecciona el SDK 26.5 automáticamente. Si no tienes ese SDK y faltan complementos, selecciona una instalación completa de Xcode compatible.
- **Permiso ausente tras actualizar.** Compara ambos requisitos, revisa que estés abriendo la copia de `~/Applications` y comprueba el paso 5. No hace falta restablecer los permisos de otras aplicaciones.

Apple explica cómo se identifica el código entre versiones en [TN3127](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements) y trata los certificados propios en [TN2206](https://developer.apple.com/library/archive/technotes/tn2206/_index.html).


### Pruebas con las herramientas independientes

Con Xcode completo, ejecuta `swift test`. En esta Mac, las Command Line Tools incluían el SDK 26.5 y el complemento de pruebas en una ruta que Swift no detectaba. Esta variante permitió ejecutar las 74 pruebas.

```sh
developer=$(xcode-select -p)
swift test --sdk "$developer/SDKs/MacOSX26.5.sdk" --scratch-path .build/check26 \
    -Xswiftc -plugin-path -Xswiftc "$developer/usr/lib/swift/host/plugins/testing"
```

## Evitar solicitudes repetidas durante el desarrollo

Si el llavero está desbloqueado pero cada firma requiere confirmación, revisa el diálogo de macOS durante una compilación que hayas iniciado. Comprueba que identifica a `/usr/bin/codesign` y la clave local de `NativeColumns Development`. Si confías en ese uso, puedes seleccionar **Permitir siempre** y autorizar en macOS. Esta decisión permite que otras invocaciones de `codesign` usen la misma clave, incluso para firmar otros binarios. No habilites el acceso para todas las aplicaciones.

Vuelve a ejecutar `Scripts/package.sh` para comprobar el resultado. La autorización es local a la clave y al llavero de esa cuenta. Un llavero bloqueado o una identidad nueva pueden requerir otra autorización. Consulta [Control de acceso al llavero de Apple](https://support.apple.com/es-mx/guide/mac-help/kychn002/mac).
