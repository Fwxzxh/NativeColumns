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

## Vista previa sin mover ventanas

- `swift run native-columns` muestra en terminal las columnas calculadas, sin mover nada.
- `swift run native-columns --watch` actualiza la vista previa al cambiar de Space. Ctrl+C finaliza la observación.

## Integración continua

El [flujo de GitHub Actions](../.github/workflows/ci.yml) ejecuta [Scripts/ci.sh](../Scripts/ci.sh) en macOS 26 para pushes y pull requests. También admite ejecución manual desde la rama predeterminada. Una actualización de la misma referencia cancela su ejecución anterior.

El script ejecuta la suite Swift en serie, compila en Release y comprueba la firma ad hoc, el identificador, la versión, el icono y la CLI empaquetada con preferencias temporales. El resultado local es `.build/ci/NativeColumns-ci.zip`. Cada ejecución satisfactoria guarda el ZIP como artefacto de prueba durante siete días. La ruta `Scripts/package.sh --ci` evita consultar el llavero. Para instalar la app en tu Mac usa `Scripts/package.sh` sin ese argumento.

Las pruebas que necesitan ventanas visibles, el orden real de paneles o un botón de estado temporal quedan fuera de CI. Para incluirlas en una sesión gráfica desbloqueada con una sola pantalla y al menos una ventana normal, ejecuta el siguiente comando.

```sh
NC_TEST_MENU=1 NC_TEST_VISIBLE_MAP=1 NC_TEST_WINDOW_ORDER=1 swift test --no-parallel
```

Las comprobaciones de navegación y MCP con el gestor abierto se ejecutan por separado.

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

## Pruebas de Computer Use y MCP

Ejecuta con la aplicación firmada abierta, el navegador cerrado y el escritorio estable.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
python3 Scripts/check-mcp.py "$ncwm"
swift Scripts/check-navigator.swift
```

La primera prueba valida la negociación, los permisos y las respuestas de ambos modos sin ejecutar cambios de foco. Informa la mediana y el máximo de diez lecturas de todos los escritorios. Para comparar versiones conserva el mismo conjunto de ventanas y aplicaciones.

La segunda necesita Accesibilidad para el proceso de prueba. Abre el panel, revisa el foco del buscador y los roles AX, previsualiza otro escritorio con AXPress si hay varios, cierra el panel y comprueba que el escritorio y la ventana con foco se conservaron.

### Cliente MCP y T3 Code desde 0.53

Con la aplicación instalada y abierta, el SDK de Python comprueba la negociación del protocolo, las once herramientas anunciadas, la consulta de escritorios y la búsqueda de la ventana activa. Compara los bytes de JSON compacto para todos los escritorios, el escritorio actual y `context`. La comparación excluye el envoltorio MCP y no mide tokens. El script incluye la versión del SDK y se ejecuta con uv.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
uv run Scripts/check-mcp-client.py "$ncwm"
uv run Scripts/check-mcp-client.py "$ncwm" --navigate
```

La segunda variante necesita una ventana enfocada dentro de un mosaico con al menos dos columnas. Visita el escritorio actual, enfoca una columna vecina y vuelve al ID original si el foco continúa en la vecina. Compara las columnas y el foco al terminar. Verifica también que `ensure_visible` devuelve un punto en la ventana original. Puede modificar el historial de foco. La latencia impresa mide cada llamada desde el cliente local.

Para comprobar el registro en T3 Code, usa una sesión que muestre las herramientas de NativeColumns. Pide al agente que invoque directamente `overview`, localice la ventana activa mediante `find` y contraste su ID con `wait_settled`. El script anterior prueba el proceso por stdio independientemente del catálogo de herramientas del agente.

### Sesiones de navegación

Con dos columnas o una columna con varias pestañas, ejecuta `python3 Scripts/check-sessions.py "$ncwm"`. La prueba cambia el foco temporalmente. Una sesión observa un cambio de foco de otra, comprueba que no puede revertirlo y verifica el uso único del UUID. La segunda sesión recupera el origen. Al terminar se compara la distribución completa del escritorio. Evita usar el teclado o el ratón durante la prueba. La opción `--navigate` del cliente MCP también cubre inicio, cancelación y restauración.

Para verificar Mission Control, pasa como segundo argumento el número de otro escritorio con un atajo activo, por ejemplo `python3 Scripts/check-sessions.py "$ncwm" 10` desde el escritorio 4. Debe volver al origen sin confundir la pulsación sintética del atajo con actividad adicional.

### Orden del borde de foco

Ejecuta `NC_TEST_WINDOW_ORDER=1 swift test --filter focusOutlineStaysBelowOverlays` en una sesión con WindowServer. La prueba crea paneles temporales sin activarlos y comprueba el orden del borde respecto de un diálogo normal y un panel flotante al alternar las ventanas de destino, redibujar el mismo borde y volver a mostrarlo.

### Medir la búsqueda de ventanas

Requiere Swift, uv y una copia de NativeColumns 0.55 o posterior en ejecución con permiso de Accesibilidad. Selecciona entre 1 y 16 nombres de apps o fragmentos de identificador. Para comparar varias ejecuciones mantén estables las ventanas y el estado de bloqueo del Mac.

```sh
uv run Scripts/benchmark-agents.py Slack Discord --tokens
uv run Scripts/benchmark-agents.py Slack Discord --ax --runs 10 --tokens
```

La primera variante consulta WindowServer directamente. Puede incluir ventanas auxiliares y minimizadas. La segunda consulta las ventanas de Accesibilidad y requiere una sesión desbloqueada y permiso para el proceso de Swift. Ambas mantienen el gestor en marcha para que las tres estrategias observen la misma distribución. La consulta nativa no consume datos del gestor. El cliente MCP inicia el ejecutable instalado con `mcp --read-only`. Usa `--binary RUTA` para elegir otra copia.

La tarea consiste en enumerar los IDs candidatos de las apps indicadas. El adaptador de macOS admite una consulta por lote. MCP permite una consulta `find` por nombre o una consulta `context` por lote. Una ronda de calentamiento precede a cinco rondas medidas, con rotación del orden inicial. Se excluyen el arranque del intérprete y la negociación MCP. El proceso termina con error si cambia el conjunto de IDs de una estrategia, la lista queda truncada, no hay coincidencias en MCP o los dos métodos MCP discrepan.

- `ms` mide el tiempo de la consulta completa desde el cliente. `calls` cuenta solicitudes al adaptador o al servidor, no llamadas internas de macOS.
- `bytes` mide JSON compacto en UTF-8. `--tokens` cuenta ese mismo JSON con o200k_base, localmente. La primera ejecución puede descargar el vocabulario. Se excluyen las instrucciones del modelo, los esquemas, la envoltura RPC y copias duplicadas de la misma respuesta.
- `onlyHere` y `missingVsContext` cuentan diferencias de IDs con respecto a `context`. Una diferencia indica que los resultados tienen distinta cobertura. El recuento no determina qué IDs son correctos.
- No se guardan títulos ni contenido de ventanas. Las estrategias no toman capturas, no cambian el foco ni interactúan con los controles. Esta medición evalúa descubrimiento de ventanas, no una tarea visual completa ni el coste facturado por un agente.

### Probar la animación sin reinstalar

Con una sola pantalla y al menos una ventana normal visible propia del escritorio, `NC_TEST_VISIBLE_MAP=1 swift test --filter floatingMapReadsVisibleWindows` comprueba la lectura de geometría y el dibujo sin mover ventanas.

`NC_TEST_MENU=1 swift test --filter statusButtonRetargetsInFlight` crea un botón temporal en la barra y comprueba la inversión a mitad de recorrido, los cambios rápidos y la limpieza de capas.

Usa `swift run native-columns --menu-lab` para comparar A y B hasta cerrar el panel. Los dos indicadores usan el mismo renderizador de producción. El escritorio 4 incluye la barra del monitor, el 10 cambia el número a dos cifras y el 5 y el 6 simulan flotantes. Ejecuta `NC_TEST_MENU=1 swift test --no-parallel --filter MenuSlideTests` para comprobar las capas y la orientación.

Ejecuta `swift run native-columns --preview-menu` en una sesión gráfica. La compilación de depuración muestra un segundo indicador temporal con distribuciones de ejemplo que alternan entre los mosaicos 1 y 4, el escritorio flotante 5 con dos ventanas y el 6 vacío durante 18 segundos. Haz clic en el indicador de prueba para cerrarlo antes. Usa el estilo nativo a 1× y respeta Reducir movimiento. No cambia de escritorio ni arranca otro gestor. Sirve para evaluar la animación del botón. Para verificar la sincronización con Mission Control hace falta probar la aplicación instalada.
