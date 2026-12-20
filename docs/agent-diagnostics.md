# Diagnóstico para agentes

La interfaz del ejecutable devuelve un objeto JSON en stdout con `schema: 1` y `ok`. Los mensajes de macOS en stderr se leen por separado. Código de salida 0 para éxito, 1 para fallo operativo o prueba fallida y 2 para sintaxis o destino inválidos.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" --debug help
"$ncwm" --debug status
"$ncwm" --debug windows
"$ncwm" --debug watch 15
"$ncwm" --debug performance 10
"$ncwm" --debug test layout
```

## Qué observar

- **Estado.** `managerPID` identifica la app abierta. `cliAccessibility` describe exclusivamente al proceso que lanzó el agente. `moveAPIAvailable` comprueba la disponibilidad de los métodos de SkyLight. `reservedSendKeys` muestra los destinos cuyos atajos coinciden con reservas del sistema.
- **Ventanas.** `windows` devuelve marcos en puntos de las ventanas visibles de capa cero que publica WindowServer. Incluye ventanas flotantes. Los identificadores pueden reutilizarse. No se incluyen títulos, documentos, capturas ni teclas. `focus` puede ser un identificador, `null` si falta una ventana enfocada o `"unavailable"` si no se pudo consultar. Una aplicación frontal puede tener varias ventanas.
- **Seguimiento.** `watch N` devuelve la primera observación y los cambios posteriores con `elapsedMs` al finalizar. Espera 100 ms entre consultas. Puede omitir transiciones cortas. Una lectura con `unavailable` indica una muestra incompleta. Inicia el seguimiento antes de reproducir el fallo. Las observaciones se mantienen en memoria.
- **Rendimiento.** `performance N` mide el proceso del gestor durante N segundos, con un máximo residente observado cada 200 ms y CPU media donde 100 % equivale a un núcleo. Tanto `watch` como `performance` admiten de 1 a 120 segundos enteros. Sin duración, `performance` solo consulta el resumen guardado de navegación. El campo `navigation` es acumulativo y puede ser nulo o anterior al arranque. Revisa `savedAt` y `savedSinceLaunch`. Espera dos segundos después del último atajo. Consulta el [perfil local](navigation-profile-0.34.md) para interpretar tiempos y muestras.
- **Restauración.** `test layout` oculta dos de tres ventanas simuladas y las recupera después de 60 segundos simulados. Comprueba el orden final en las cuatro combinaciones. Esta prueba no toca el escritorio ni necesita Accesibilidad.

## Tiempos de navegación

`--debug performance` incluye `navigation.stagesMs` si el gestor guardó datos con esta versión. Cada etapa conserva hasta 256 muestras. `count` indica cuántas muestras contiene el resumen. Los tiempos están en milisegundos.

- `drain`: espera de escrituras pendientes antes de leer la geometría.
- `cacheRefresh` y `scan`: actualización desde WindowServer y escaneo completo, respectivamente. Una actualización fallida puede producir ambas muestras.
- `focusRead` y `focusApply`: consulta del foco y aplicación inmediata del foco. La segunda no incluye transferencias diferidas.
- `tabPreparation`: preparación de los grupos de pestañas sin consultar títulos.
- `tabTitleRead`: lectura individual de un título al mostrar una barra visible. Puede ocurrir sin pulsar una flecha. El gestor no guarda el texto del título en el diagnóstico.

Salvo `tabTitleRead`, estas etapas corresponden a los atajos de flecha izquierda y derecha. No todas se ejecutan en cada pulsación. No sumes sus percentiles para estimar la latencia total ni el tiempo hasta que la pantalla muestra el movimiento.

## Traslado entre escritorios

Para una prueba visual elige un destino existente distinto del escritorio actual en `status`. El número corresponde al orden de Mission Control.

```sh
"$ncwm" --debug test move 3
```

Se abre una ventana temporal sin activarla. En macOS 27 ejecuta la CLI desde el mismo paquete del gestor abierto. El gestor verifica que la ventana pertenece a otro proceso del mismo ejecutable, abre Mission Control y arrastra su miniatura. Mantén libre el puntero. La CLI espera hasta cinco segundos y exige ocho lecturas consecutivas en destino. En versiones anteriores se usa SkyLight con dos lecturas y hasta tres segundos. Si cambia el escritorio activo, el resultado se invalida. La ventana se cierra al finalizar. No se modifica la configuración ni se acepta un ID de ventana externa.

`requested` indica que se emitió la solicitud. Solo `confirmed` acredita la llegada. `observed` enumera los escritorios normales detectados en la última consulta. `route` distingue `missionControl` y `bridge`. Consulta la [validación en macOS 27.3](space-transfer-0.34.md).

Para comparar con el panel o el atajo real, consulta `--debug status` después del intento. `lastManagerMove` contiene el último envío del gestor de esta sesión, con tiempo Unix en segundos, PID, origen, destino, resultado y número de comprobaciones. Es nulo si no hay datos válidos. El gestor sustituye un único archivo de caché, `~/Library/Caches/NativeColumns-last-move.json`. El ensayo de la CLI es independiente y no sustituye este dato.

## Verificación en desarrollo

Ejecuta `swift test` y [empaqueta la app](SIGNING.md). Con el gestor abierto puedes comprobar la interfaz sin modificar escritorios mediante `python3 Scripts/check-diagnostics.py .build/NativeColumns.app/Contents/MacOS/NativeColumns`. El script no ejecuta traslados reales.
