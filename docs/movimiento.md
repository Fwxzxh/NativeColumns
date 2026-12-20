# Movimiento y rendimiento

[NativeColumns](../README.md) · [Guía de uso](uso.md) · [Guía técnica](DEVELOPMENT.md)

Ejecuta los scripts desde la raíz del repositorio. Antes de probar cambios de movimiento, guarda los [ajustes actuales](automatizacion.md#ajustes-en-caliente-y-atajos).

## Rendimiento de navegación

Cuando una flecha desplaza las columnas desde Mail hacia otra aplicación, Mail conserva el foco de teclado hasta el final del movimiento. Así puede responder a las peticiones de posición antes de actualizar sus controles al perder el foco. Otra flecha toma como referencia el destino pendiente. Un clic cancela la activación pendiente. Con Instantáneo o Reducir movimiento, el cambio de foco es directo.

Al usar ⌥← y ⌥→ se reutilizan durante un máximo de 1.5 segundos las referencias de Accesibilidad y la distribución de las filas. Se comprueban los marcos actuales, la identidad del proceso y la pertenencia al Space. Los cambios de pantalla, permisos o ventanas invalidan la caché. Si falta una fila se recalcula el diseño. La animación conserva el enlace con la pantalla al cambiar de dirección y puede omitir un fotograma intermedio si llega tarde.

Tras 1.2 segundos de inactividad de las flechas horizontales, la app reemplaza el resumen local en `~/Library/Caches/NativeColumns-navigation.json`. No envía datos ni guarda títulos, identificadores de ventana o secuencias de teclas. Los tiempos resumen las últimas 256 muestras de cada tipo del proceso actual, en milisegundos. Los contadores son acumulativos desde que se abrió la app.

- `queueMs` estima la espera antes de atender el evento.
- `handlerMs` mide el trabajo síncrono del atajo, incluidas las flechas que llegan a un extremo.
- `firstPositionWriteMs` va del evento a la primera escritura de posición confirmada por Accesibilidad. No mide la presentación física de píxeles. Cambiar de foco sin mover ventanas no genera esa muestra.
- `finishedMs` cubre las transiciones con movimiento que llegan al final. Las redirigidas se cuentan en `retargets`.
- `cacheHits`, `arrowScans`, `focusConfirmations` y `skippedFrames` miden reutilización, inspecciones completas, confirmaciones del foco y fotogramas omitidos por sobrecarga.

## Telemetría de movimiento

Con NativeColumns abierto, consulta el historial de animaciones en JSON. El historial nuevo es local y solo vive en memoria. Guarda los últimos 256 ciclos del enlace de pantalla, con tiempos, resultado e identificador de aplicación por escritura de posición o tamaño. No incluye títulos, contenido, coordenadas, pulsaciones ni IDs de ventana. Se vacía al reiniciar la app.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" telemetry show
"$ncwm" telemetry frames
"$ncwm" telemetry reset
"$ncwm" telemetry sample --seconds 6
```

- `show` resume la ventana de 256 ciclos. `apps` agrupa por identificador de aplicación las llamadas de Accesibilidad. `writeMs` incluye mediana, percentil 95, máximo y recuento. `totalMs` suma el tiempo de esas llamadas. `failures` cuenta errores al escribir. Solo se miden las escrituras de geometría dentro de la animación.
- `frames` devuelve los ciclos en orden con su número de transición y las escrituras en el orden planificado. `workMs` mide la preparación y el envío de geometría hasta la última escritura, antes del cambio de foco. `intervalMs` es el intervalo de pantalla previsto y `sincePreviousMs` mide la separación entre ciclos de una misma transición.
- `skipped` cuenta ciclos omitidos por el motor. `late` cuenta ciclos procesados que terminaron después del plazo previsto. `lateMs` indica el retraso. `missedEstimate` estima intervalos sin convocatoria del enlace de pantalla a partir de sus tiempos objetivo. Puede variar con el refresco adaptativo. Ninguna de estas cifras mide directamente los fotogramas presentados por el monitor.
- `reset` borra el historial en memoria. El resumen de navegación que se guarda en disco tiene contadores independientes.
- `sample` mide durante 1–30 segundos (5 por defecto) la separación horizontal entre ventanas de columnas vecinas. Inicia el comando antes de navegar. La CLI consulta WindowServer desde un proceso aparte, con una pausa de 8 ms entre consultas. Usa la ventana seleccionada al inicio de cada columna y solo registra cambios cuando ambas ventanas muestran más de 5 pt. Los índices empiezan en 1. `gapPt` mide el hueco, `absoluteErrorPt` su desviación respecto al margen interior y `overlaps` cuenta muestras con hueco negativo. `overlapDepthPt` mide la penetración en puntos en cada sondeo con solapamiento. `overlapDurationMs` mide episodios desde la primera muestra negativa hasta la siguiente sin cruce, la pérdida de visibilidad o el fin del muestreo. Su precisión depende de la frecuencia de consulta. Un recuento cero indica que no hubo muestras útiles. Puede observar escrituras parciales antes de que macOS presente la imagen. El muestreo añade carga al sistema mientras está activo.

## Movimiento paralelo experimental

En Ajustes → Apariencia → Movimiento, elige el modo de escritura. También puedes consultar y cambiar el modo con la app abierta.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" motion show
"$ncwm" motion parallel
"$ncwm" motion adaptive
"$ncwm" motion async
"$ncwm" motion serial
```

El modo inicial es `serial`. La preferencia se guarda y se aplica al siguiente desplazamiento. En `parallel`, las posiciones se calculan con el mismo progreso para todas las columnas. Cada proceso recibe sus escrituras en orden y distintos procesos pueden trabajar a la vez. El ciclo espera al más lento antes de continuar. Las aperturas, redistribuciones y cambios de tamaño siguen en serie.

El modo experimental `adaptive` conserva los destinos y da ventaja a la columna que va delante según la dirección del movimiento. Estima la latencia de cada proceso durante la transición y retrasa el inicio de las escrituras siguientes hasta un máximo de 1,25 ms o el 20 % del intervalo previsto, lo que sea menor. El último ciclo no introduce esperas. `adaptiveFrames` es un subconjunto de `parallelFrames`. La preferencia anterior de movimiento paralelo se conserva al actualizar.

En `async` (experimental, desde 0.45), el enlace de pantalla envía como máximo un lote a la vez por proceso, con prioridad de envío para la columna delantera. Si sigue ocupado, omite la propuesta y recalcula la posición en el próximo ciclo. Las demás apps pueden avanzar. Antes de finalizar espera a que terminen los últimos movimientos. Una interrupción puede esperar a que concluyan las escrituras en curso antes de volver a leer los marcos.

Desde 0.46, cuando se desplazan varias ventanas, el progreso compartido de `async` se limita a 112 puntos de avance respecto de las posiciones confirmadas por Accesibilidad. El cálculo reserva un punto para redondeos y se aplica antes de proyectar las columnas en los bordes. Si una app tarda, la animación puede durar más. El límite regula las órdenes de movimiento y no garantiza una distancia física en pantalla. Los clics y Reducir movimiento permiten terminar inmediatamente. `leadLimitedFrames` cuenta los ciclos en los que se restringió el avance y `leadLimited` identifica cada uno.

`asyncFrames` cuenta ciclos asíncronos dentro de `parallelFrames`. `deferredPositions` cuenta propuestas omitidas por proceso ocupado, incluso si se repite el mismo destino final. En modo asíncrono `workMs` mide trabajo del hilo principal. Las llamadas AX se contabilizan al recoger sus resultados, que pueden llegar en un ciclo posterior. Una interrupción entre ciclos puede dejar escrituras fuera del historial. Compara también la duración hasta `settled`, los huecos y los solapamientos.

Para comparar, reinicia la telemetría antes de cada recorrido. `parallelFrames` cuenta los ciclos del modo paralelo, incluidas las omisiones. En `telemetry frames`, `parallel` identifica la estrategia del ciclo aunque solo se mueva una ventana. Las duraciones de varias apps pueden solaparse. Usa `workMs` para medir el coste conjunto.

## Orden de ventanas

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" zorder show --app Ardia
"$ncwm" zorder watch --bundle com.ardia.browser --seconds 60
```

Usa `show` para una lectura puntual. Inicia `watch` antes de reproducir el problema. Acepta de 1 a 300 segundos (60 por defecto) y entrega un documento JSON al terminar. Funciona con el gestor abierto o cerrado. Con el gestor abierto debe estar en la versión 0.47 o posterior. Solo admite una captura simultánea por gestor. Si se interrumpe la CLI, la captura caduca automáticamente tras el plazo solicitado.

- `observations` incluye el estado inicial y los cambios en el escritorio activo, el foco y las ventanas de la app. `order.windows` sigue el orden de WindowServer de delante hacia atrás. `appeared` y `disappeared` son cambios de presencia en pantalla, también al cambiar de escritorio. La primera muestra incluye todas las ventanas presentes.
- `coveredBy` identifica la primera ventana de la misma app cuyo rectángulo contiene al de la ventana observada. Puede incluir zonas transparentes. `passkeySize` solo indica dimensiones compatibles con un panel de Bitwarden en Ardia. Contrasta el ID con los eventos `classify` del gestor si existen.
- `manager.events` recoge cambios de clasificación y llamadas de NativeColumns a `activate`, `AXMain`, `AXFocusedWindow` y `AXRaise`. Incluye el motivo, la ventana y el resultado de cada solicitud. `time` y `end` se expresan en segundos del mismo reloj monotónico que las observaciones. La captura pausa 25 ms entre consultas y puede omitir cambios breves. Las lecturas de foco y orden no son atómicas.
- Comprueba `manager.status` y los contadores `dropped`. Cada serie conserva hasta 1024 entradas. `complete` indica que se recuperó el registro, `absent` que no se detectó gestor al inicio ni al final y `lost` o `changed` que la comparación es incompleta. El registro no identifica llamadas de otros procesos. Una coincidencia temporal no prueba causalidad.
- No se incluyen títulos, URL, contenido ni teclas. La captura usa memoria y la CLI escribe el informe en la salida estándar. Para investigar un inicio de sesión, compara el instante en que aparece el panel con el primer cambio de orden y las solicitudes del gestor anteriores a cualquier navegación manual.
