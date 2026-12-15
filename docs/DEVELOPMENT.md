# Guía técnica

El paquete requiere Swift 6.2 o posterior, macOS 14 o posterior y las herramientas de Xcode. Consulta la [guía de uso](../README.md) para compilar y ejecutar.

## Arquitectura

| Ruta | Responsabilidad |
|---|---|
| [Columns](../Sources/Columns) | Motor de geometría, reglas, navegación y movimiento. No necesita permisos de Accesibilidad para las pruebas. |
| [Manager.swift](../Sources/Preview/Manager.swift) | Coordina atajos, observadores, cambios de Space, caché y aplicación de marcos. |
| [Windows.swift](../Sources/Preview/Windows.swift) | Identifica ventanas, comprueba el escritorio y aplica cambios mediante Accesibilidad. |
| [Focus.swift](../Sources/Preview/Focus.swift) | Seguimiento del foco, borde e icono de estado. |
| [SettingsView.swift](../Sources/Preview/SettingsView.swift) | Panel SwiftUI alojado en un NSPanel que no activa la app. |
| [Configuration.swift](../Sources/Preview/Configuration.swift) | Preferencias por Space, validación de márgenes y comandos JSON. |
| [Skill](../Skills/nativecolumns/SKILL.md) | Instrucciones para que agentes lean y editen los ajustes compatibles. |

## Estado local

En `~/Library/Application Support/NativeColumns/`, `configuration.json` contiene los modos y los márgenes. El comando `--config` usa bloqueo de archivo, escritura atómica y notificación a la app. Las preferencias visuales usan UserDefaults.

En `frames.json`, Journal separa los marcos originales, las instantáneas de escritorios, las excepciones y las referencias individuales. El motor valida la identidad antes de reutilizar una referencia. Al reincorporar una ventana, [Floating.swift](../Sources/Columns/Floating.swift) inserta la fila o columna ausente en el diseño actual. El motor recalcula los marcos con los márgenes y mínimos vigentes. Los campos opcionales permiten leer respaldos anteriores.

Los datos de sesión, binarios, perfiles locales en bruto y registros quedan fuera del control de versiones. Los perfiles de navegación publicados en esta carpeta son resúmenes.

## Verificación de cambios

1. Ejecutar `swift test` y `Scripts/package.sh`. Verificar la firma con `codesign --verify --strict .build/NativeColumns.app`.
2. Con la app cerrada, ejecutar `.build/NativeColumns.app/Contents/MacOS/NativeColumns --check-hotkeys`. Comparar el recuento registrado con el total.
3. Abrir la app y verificar Accesibilidad. Confirmar que el icono cambia al alternar ⌥⇧L y que el modo de otro escritorio permanece intacto.
4. Apilar dos ventanas junto a una columna de ancho completo. Modificar alturas, separar una fila con ⌥⇧Espacio, moverla y reincorporarla. Comprobar orden, alturas y desplazamiento. Separarla de nuevo para comprobar el marco flotante.
5. Separar ambas filas y devolverlas en orden inverso. Repetir tras reiniciar la app y tras cerrar una vecina.
6. Alternar el foco rápidamente, probar Reducir movimiento y comprobar que el borde se oculta al flotar o quedarse una sola ventana.
7. Verificar el panel con y sin permiso, con apariencia clara y oscura. Comprobar los márgenes con `--config show` y devolver los valores previos.
