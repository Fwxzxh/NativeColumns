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
- `focusMain`, `focusWrite` y `focusRaise`: operaciones AX dentro de `focusApply`.
- `tabPreparation`: preparación de los grupos de pestañas sin consultar títulos.
- `tabTitleRead`: lectura individual de un título al mostrar una barra visible. Puede ocurrir sin pulsar una flecha. El gestor no guarda el texto del título en el diagnóstico.

Salvo `tabTitleRead`, estas etapas corresponden a los atajos de flecha izquierda y derecha. No todas se ejecutan en cada pulsación. No sumes sus percentiles para estimar la latencia total ni el tiempo hasta que la pantalla muestra el movimiento.

### Primer movimiento

`navigation.firstFrameMs` separa el arranque desde reposo (`idle`) del cambio de destino con el mismo `CADisplayLink` (`retarget`). Cada grupo conserva hasta 256 movimientos. El gestor registra los cinco intervalos juntos después de la primera escritura de posición exitosa.

| Campo | Intervalo en ms |
| --- | --- |
| `eventToReady` | Evento de teclado → animación preparada con el enlace de pantalla nuevo o reutilizado |
| `readyToHandlerEnd` | Animación preparada → fin del procesamiento del atajo |
| `handlerEndToTick` | Fin del procesamiento → inicio del primer cálculo de movimiento |
| `tickToWrite` | Inicio del primer cálculo → fin de la primera escritura de posición exitosa |
| `eventToWrite` | Evento de teclado → fin de esa escritura |

En las referencias, el primer cálculo comienza en el callback de pantalla. El experimento inicia ese cálculo al terminar el atajo, antes del callback. `navigation.immediateStarts` cuenta los arranques anticipados que registraron una escritura. El contador es acumulativo. No representa una medición de la frecuencia de pantalla. Para comparar versiones, usa `eventToWrite`.

En modo asíncrono se usa la hora de finalización del trabajador, no la de recogida del resultado. La escritura no mide la presentación del píxel. La espera del callback también incluye cualquier otra tarea del hilo principal. La métrica excluye movimientos instantáneos, cambios de foco sin desplazamiento y transiciones que no completaron la primera escritura. Usa `eventToWrite` para el total. No sumes las medianas ni los P95.

**Protocolo de referencia (0.64, Release, macOS 27.2.1, 2560 × 1440).** Usa un escritorio vacío. Crea seis ventanas AppKit del mismo proceso. Agrupa las dos primeras en pestañas. Usa cinco columnas de media pantalla, separación interna de 16 puntos y márgenes laterales de 12. Selecciona `spring`, `async` y velocidad `1.0`.

1. Inicia el gestor sin muestras previas para cada pasada. La telemetría de navegación es acumulativa. `telemetry reset` no la borra.
2. Enfoca la segunda columna. Pulsa Opción + derecha una vez. Confirma el foco en la tercera columna y espera dos segundos.
3. Repite seis veces la secuencia de flechas `→ → ← ← ← ← → →` con Opción. Usa una pausa de 450 ms entre pulsaciones para la pasada normal. Para la ráfaga usa 95 ms. Son retardos configurados en Cua, no intervalos exactos entre eventos.
4. Espera al menos dos segundos. Comprueba el foco en la tercera columna y el desplazamiento original. Captura el resultado con el binario del gestor instalado. Usa un archivo nuevo por pasada.

```sh
python3 Scripts/first-frame.py capture "$ncwm" .build/normal.json --arrows 49
python3 Scripts/first-frame.py report docs/baselines/first-frame-normal.json .build/normal.json
# Después del reinicio y de la pasada en ráfaga:
python3 Scripts/first-frame.py capture "$ncwm" .build/burst.json --arrows 49
python3 Scripts/first-frame.py report docs/baselines/first-frame-burst.json .build/burst.json
```

El script solo lee diagnósticos y guarda resúmenes. No genera pulsaciones. `capture` comprueba `savedSinceLaunch` y el recuento solicitado. `report` muestra las diferencias en ms (candidato menos referencia). Compara solo pasadas del mismo protocolo. Los archivos de referencia contienen una pasada por ritmo, con 49 confirmaciones de foco en cada una.

| Referencia | Muestras | Mediana `eventToWrite` | P95 |
| --- | ---: | ---: | ---: |
| Normal, desde reposo | 36 | 60,61 ms | 73,46 ms |
| Ráfaga, nuevo destino | 47 | 15,45 ms | 24,76 ms |

La ráfaga también incluye un arranque desde reposo. No lo mezcles con los 47 cambios de destino.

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
