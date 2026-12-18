# Guía técnica

El paquete requiere Swift 6.2 o posterior, macOS 14 o posterior y las herramientas de Xcode. Antes del primer empaquetado en cada Mac, configura la [identidad de firma local](SIGNING.md). Consulta la [guía de uso](../README.md) para compilar y ejecutar.

## Arquitectura

| Ruta | Responsabilidad |
|---|---|
| [Columns](../Sources/Columns) | Motor de geometría, reglas, navegación y movimiento. No necesita permisos de Accesibilidad para las pruebas. |
| [Manager.swift](../Sources/Preview/Manager.swift) | Coordina atajos, observadores, cambios de Space, caché y aplicación de marcos. |
| [Windows.swift](../Sources/Preview/Windows.swift) | Identifica ventanas, comprueba el escritorio y aplica cambios mediante Accesibilidad. |
| [Focus.swift](../Sources/Preview/Focus.swift) | Seguimiento del foco, borde e icono de estado. |
| [SettingsView.swift](../Sources/Preview/SettingsView.swift) | Panel SwiftUI alojado en un NSPanel que no activa la app. |
| [Configuration.swift](../Sources/Preview/Configuration.swift) | Preferencias por Space, validación de márgenes y comandos JSON. |
| [Keyboard.swift](../Sources/Preview/Keyboard.swift) | Lee combinaciones del sistema y conserva las preferencias de envío en el dominio de la app. |
| [SpaceBridge](../Sources/SpaceBridge/SpaceBridge.m) | Solicita el traslado mediante SkyLight. Manager comprueba el resultado frente al Space de destino. |
| [Skill](../Skills/nativecolumns/SKILL.md) | Instrucciones para que agentes lean y editen los ajustes compatibles. |

## Estado local

En `~/Library/Application Support/NativeColumns/`, `configuration.json` contiene los modos, los márgenes y las reglas opcionales por aplicación. El comando `--config` usa bloqueo de archivo, escritura atómica y notificación a la app. Las preferencias visuales usan UserDefaults.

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


## Comprobaciones de la CLI

Tras `swift test`, ejecuta `python3 Scripts/test-agent.py`. La prueba usa una carpeta temporal con `CFFIXED_USER_HOME` y verifica el aislamiento antes de escribir reglas. Acepta la ruta del ejecutable firmado como argumento opcional. Comprueba en macOS `layout show` con la app abierta, una columna con pestañas y una de ancho completo. Para probar la captura, inicia `windows watch --bundle ID --timeout 10` y abre dos ventanas de esa aplicación. Repite con `--next` y verifica que solo se devuelve la primera.

## Prueba de reglas

En un escritorio en tiling, crea una regla para ventanas normales de una app de prueba con ancho inicial del 60 %. Abre otra ventana, ajusta su ancho y comprueba que se conserva al cambiar de foco. Crea una regla flotante por fragmento de título y verifica que solo salga de las columnas la ventana correspondiente. Cambia el título y prueba también un diálogo modal. Separa una ventana manualmente, edita la regla general y comprueba el motivo en Reglas. Repite tras reiniciar y elimina las reglas de prueba.

## Prueba de integración de escritorios

Usar una ventana temporal de una aplicación distinta a NativeColumns. Verificar que los atajos detectados en **Atajos → macOS** coincidan con Mission Control antes y después de la prueba. Enviar la ventana al siguiente escritorio y comprobar que el escritorio activo permanezca fijo. Visitar el destino con el atajo de macOS y enviarla de vuelta. Comprobar los límites del primer y último escritorio y desactivar un atajo opcional para confirmar que se libera. Evitar pruebas con documentos sin guardar.

## Apertura y retorno del foco

Conservar el mismo escritorio y la misma columna enfocada entre corridas. Activar una app de prueba sin ventanas y mostrar una ventana estándar centrada tras 400 ms. Muestrear su marco en WindowServer cada 6 ms. Medir desde la primera aparición hasta que la posición horizontal y el ancho estén a menos de 20 puntos de sus valores finales. Registrar también si la posición cambia antes del ancho. AppKit puede seguir animando unos puntos después de la colocación.

Cerrar la ventana sin terminar la app y medir hasta que la aplicación previa vuelva al frente. Repetir desde una columna de ancho completo y desde una con pestañas. Al terminar, comparar orden, grupos, anchos y modo de pestañas de los escritorios guardados.

Para una apertura animada, separar el tiempo hasta el borde de entrada del tiempo hasta el final de la animación. Comprobar que el marco no aparezca brevemente en la columna de destino antes de alcanzar el borde. La nueva ventana debe mantener su ancho mientras se desplaza junto a la anterior. Si la app limita el tamaño fuera de pantalla, se permite el ajuste intermedio dentro del escritorio. Repetir con Reducir movimiento para verificar la colocación directa.

## Minimización y cambios de escritorio

Con dos aplicaciones en tiling, anotar el marco de una ventana temporal y minimizarla. Volver a activarla desde el Dock y comparar el marco. Repetir ocultando la app con ⌘H. Si la ventana regresa en segundo plano, su columna puede quedar al borde hasta que reciba el foco. Repetir después de más de 15 segundos y con cambios de Space. Comprobar que un clic en otra ventana o un diálogo activo impida la recuperación automática del foco.

Las pruebas de WorkspaceTests simulan 1.000 cambios entre cuatro escritorios y una ausencia de una hora con ventanas agrupadas. La integración con Mission Control se comprueba por separado en macOS.

## Desplazamiento desde Mail

Usar tres columnas al 50 % con Spotify, Mail y una columna de pestañas de Slack y Discord. Empezar con Spotify y Mail visibles. Registrar la posición horizontal en WindowServer al pulsar ⌥→ dos veces y luego ⌥← dos veces, dejando terminar cada transición. El primer cambio en cada dirección solo mueve el foco. En el segundo, comprobar que Mail recorre posiciones intermedias y que el destino recibe el foco al terminar. Medir por separado la espera anterior al primer movimiento y las pausas entre posiciones.

Repetir desde Mail e invertir la dirección antes del último fotograma. Debe conservar el foco en Mail. Repetir con un clic sobre un panel que no se active y comprobar que el destino pendiente no robe el foco. Probar también al cambiar de escritorio y con Reducir movimiento.

## Comprobaciones de navegación y movimiento en 0.44

Con la sesión desbloqueada, instala una compilación firmada según [SIGNING.md](SIGNING.md). Verifica la identidad y que la app abierta y la CLI correspondan a la misma versión. Usa un escritorio de pruebas con tres columnas y dos pestañas en la tercera. Guarda el escritorio, el foco, la pestaña y el modo de escritura originales antes de comenzar.

1. Contrasta `overview` con `layout show --space N`. Comprueba que `find` devuelva todas las coincidencias sin cambiar de escritorio y que una búsqueda ambigua por nombre con `focus` devuelva `ambiguous_window`.
2. Activa una pestaña con `focus --space N --column 3 --tab 1`. Confirma con `overview --space current` el foco y la selección. Prueba `navigate next-tab` y `navigate previous-tab`. Verifica que las pestañas ocultas y las columnas fuera de pantalla carezcan de `visiblePoint`.
3. Recorre las tres columnas en ambos sentidos. Comprueba `wait --settled` tras una inversión de dirección y durante una transferencia de foco desde Mail. Verifica que el foco real, la selección y las posiciones coincidan al terminar.
4. Alterna los modos en orden paralelo, adaptativo, adaptativo, paralelo. Reinicia la telemetría antes de cada recorrido e inicia `telemetry sample --seconds 10` en otra terminal. Mantén el mismo orden, intervalos y selección de pestañas. Registra las muestras útiles, episodios, profundidad y duración de solapamientos junto con `workMs`, errores de escritura y proporción de ciclos tardíos. No compares únicamente recuentos brutos ni interpretes los sondeos como fotogramas presentados.
5. Restaura el modo de escritura, las pestañas y el foco originales. Comprueba el escritorio activo y el orden de las columnas.
