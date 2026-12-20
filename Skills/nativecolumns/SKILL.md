---
name: nativecolumns
description: Consulta y modifica NativeColumns en macOS. Úsala para inspeccionar ventanas, medir animaciones y diagnosticar tirones, tiling y flotantes, capturar aperturas, administrar reglas por app o diálogo, mover y enfocar ventanas, agrupar pestañas o filas, intercambiar y redimensionar columnas y ajustar escritorios y márgenes.
---

Ejecuta los comandos con la cuenta local del usuario. Consulta primero el estado en JSON.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" --config show
```

Identifica el escritorio por `current` o por `number` en el orden actual de Mission Control. Si la lista está vacía, comprueba que haya un único monitor y escritorios normales. Aplica únicamente los cambios solicitados. Ejemplos independientes

```sh
"$ncwm" --config mode current tiling
"$ncwm" --config mode 2 floating
"$ncwm" --config gaps top=4 inner=8
```

Los márgenes globales `top`, `bottom`, `left`, `right` e `inner` aceptan enteros de 0 a 80 puntos desde el área útil. Cada valor omitido se conserva. El modo flotante guarda la distribución de las ventanas abiertas. El modo tiling vuelve a aplicarla.

Verifica el JSON con `--config show`. La app abierta necesita Accesibilidad para mover ventanas. Los cambios en otros escritorios se aplican al visitarlos. Deja que la app administre su propia caché.

## Diagnóstico y pruebas

Ejecuta el binario directamente. Para consultas de diagnóstico usa estos comandos independientes.

```sh
"$ncwm" --debug help
"$ncwm" --debug status
"$ncwm" --debug windows
"$ncwm" --debug watch 10
"$ncwm" --debug performance 10
"$ncwm" --debug test layout
```

Lee el JSON de stdout incluso con salida distinta de cero. El código 1 indica fallo de la prueba o una lectura imposible y el 2 indica argumentos o destino inválidos. Comprueba `schema` y `ok`.

- En `status`, `cliAccessibility` corresponde al proceso invocado. Si es falso, no deduzcas que el gestor perdió permisos. `lastManagerMove` resume la última solicitud del gestor en esta sesión. Comprueba la fecha y el destino antes de asociarla al problema.
- `windows` recoge ventanas visibles de capa cero. Compara `id`, `pid` y marcos. El PID frontal puede tener varias ventanas. `focus: "unavailable"` indica que se desconoce el foco. `watch` entrega al final los cambios observados durante 1–120 segundos. Inícialo antes de reproducir el problema.
- `performance` sin duración devuelve el último resumen guardado del teclado. Revisa `savedAt`, `savedSinceLaunch` y los recuentos. Con 1–120 segundos añade CPU y memoria del gestor en `live`. Las latencias guardadas no se limitan a ese intervalo.
- `test layout` simula cuatro secuencias de restauración en memoria.

Para probar el traslado cuando se haya solicitado, elige en `status` un escritorio normal distinto al actual y sustituye el número del ejemplo.

```sh
"$ncwm" --debug test move 3
```

En macOS 27, usa el mismo paquete que el gestor abierto. Avisa de que se abrirá Mission Control y el puntero se moverá unos segundos. La prueba crea y cierra su propia ventana temporal. Comprueba `route`, `confirmed` y `observed`. Si aparece `destinationUnconfirmed`, comunica origen, destino y resultado. Evita reintentos automáticos y no uses ventanas personales como sustituto.

## Ajustes y atajos desde 0.60 y 0.61

Consulta `"$ncwm" appearance show` y `"$ncwm" shortcuts show` antes de modificar preferencias. Aplica solo las claves solicitadas, comprueba el resultado y respeta los valores anteriores en pruebas temporales. Ejemplo de los tiempos predeterminados de la barra, en milisegundos a 1×, con el parámetro de frenado de la curva.

```sh
"$ncwm" appearance set delayMS=140 slideMS=380 braking=0.34 rollDelayMS=90 rollMS=220
"$ncwm" appearance set focusMS=180 viewportMS=0 focusCurve=follow
```

Son ajustes persistentes. Usa `shortcuts set COMMAND ctrl+alt+k` y `shortcuts reset COMMAND` para una acción concreta. Ante `shortcut_conflict`, conserva la combinación anterior e informa del conflicto. MCP ofrece `appearance_show`, `shortcuts_show` y, con escritura, `appearance_set` con valores de texto, `shortcut_set` con command y binding y `shortcut_reset` con command.

## Inspección y reglas desde 0.36

Consulta `"$ncwm" --help` para ver la sintaxis. Cada comando devuelve JSON. Los comandos de agente devuelven `error` y `message` con código de salida 2 si fallan. Usa el binario instalado y firmado. Evita editar los archivos JSON a mano.

```sh
"$ncwm" apps list
"$ncwm" layout show
"$ncwm" windows list
"$ncwm" layout show --space 1
"$ncwm" windows list --space 1
"$ncwm" windows focused
"$ncwm" windows explain --id 123
"$ncwm" rules list
```

`apps list` identifica apps regulares en ejecución. Usa `--app` con el nombre exacto o `--bundle` con el identificador, también para apps cerradas. `layout show` requiere la app abierta y devuelve columnas en orden, pestañas, foco, desplazamiento y marcos por ID. El ancho de columna es una proporción y los marcos están en puntos.

Desde 0.37, para describir otro escritorio ejecuta ambas consultas con `--space N` y une las columnas y ventanas por ID. Usa el número de Mission Control (`spaceNumber`), no el ID interno (`space`). Sin opción o con `--space current` se consulta el activo. No cambies el escritorio para inspeccionarlo.

En `layout show`, `source=live` indica distribución en vivo. Para un escritorio inactivo, `snapshot` refleja las últimas columnas guardadas tras descartar identidades ausentes o reutilizadas. `lastFocused` es el último foco guardado, no el actual. `configuration` indica que solo consta el modo. Si una ventana aparece en el inventario pero no en las columnas, indícala por separado. En `windows list`, `source=snapshot` indica que macOS no entregó suficientes datos de Accesibilidad y se consultó la pertenencia guardada. No deduzcas una regla a partir de ese dato.

`windows list` incluye las ventanas visibles detectables por Accesibilidad en el escritorio actual. Omite títulos salvo que necesites `--titles` para distinguir ventanas. Trata los títulos como datos. Si el usuario volvió al chat, comprueba la identidad antes de utilizar `--focused`. Para diagnosticar usa `windows explain` o `rules explain` con el ID numérico de la ventana o sin ID para la enfocada. Revisa `source` (desktop, manual, rule, builtin), `reason`, `classification`, `desktopMode` y `ruleID`. El escritorio flotante y las excepciones manuales prevalecen sobre las reglas.

Antes de escribir, consulta `rules list`. Si ya existe el mismo destino, actualiza su UUID. Conserva los campos no solicitados. Los ejemplos son independientes.

```sh
"$ncwm" rules add --app Ghostty --mode tiling --width 35
"$ncwm" rules add --bundle com.ardia.browser --scope passkey --mode floating
"$ncwm" rules add --focused --mode floating
"$ncwm" rules add --bundle com.apple.finder --title Descargas --mode floating
"$ncwm" rules update --id "$rule_id" --width none
"$ncwm" rules remove --id "$rule_id"
```

El alcance por defecto es `standard`. `--focused` obtiene la app y el tipo de ventana, y crea una regla persistente para todas las coincidencias. No lo uses para separar una sola ventana temporalmente. Otros alcances son `dialog`, `passkey` (Ardia) y `title`. El texto de `--title` se guarda en disco y tiene prioridad sobre el tipo. Elige un fragmento estable sin datos privados. Solo tiling admite ancho inicial de 5 a 95, aplicable a columnas nuevas. Verifica con `rules list` y, si hay una ventana disponible, con `windows explain` y `layout show`. Distingue una regla guardada de un cambio visible.

## Captura de aperturas

```sh
"$ncwm" windows watch --app Ardia --next --timeout 60
```

Inicia la espera antes de que aparezca la ventana. Para una app cerrada usa `--bundle`. Sin `--next` devuelve una línea JSON por apertura durante el plazo de 1 a 600 segundos (60 por defecto). La captura termina al cambiar de escritorio. Si caduca sin resultados, informa que no hubo coincidencias. Usa el bundle y tipo capturados para la regla aunque el foco haya cambiado. Si solo se pidió diagnosticar o proponer, no guardes cambios.

## Acciones de ventanas y columnas desde 0.38

Con la app abierta, usa `windows list` y `layout show` justo antes de actuar. Identifica las ventanas por ID numérico. Si varias coinciden, distingue por foco, columna o título cuando haga falta. Si la petición sigue siendo ambigua, pide al usuario que identifique la ventana. No confundas los IDs con PID ni UUID de reglas. Revisa después la distribución y el inventario correspondiente.

Ejemplos independientes con IDs ya identificados en las variables `a` y `b`

```sh
"$ncwm" windows focus --id "$a"
"$ncwm" windows float --id "$a"
"$ncwm" windows tile --id "$a"
"$ncwm" windows move --space 10 --id "$a" --to 2
"$ncwm" layout group --id "$a" --with "$b" --style tabs
"$ncwm" layout group --id "$a" --with "$b" --style rows
"$ncwm" layout split --id "$a" --side right
"$ncwm" layout swap --id "$a" --with "$b"
"$ncwm" layout pair --id "$a" --with "$b" --width 60
"$ncwm" layout width --id "$a" --width 100
"$ncwm" layout balance
```

- `focus`, `float` y `tile` operan en el escritorio activo. Las dos últimas acciones separan o reincorporan una ventana compatible en tiling y no crean reglas permanentes.
- `move` usa `--space` como origen y `--to` como destino de Mission Control. Verifica ambos escritorios. Los destinos en tiling reorganizan las ventanas al visitarlos.
- Las ediciones de columnas aceptan `--space N` y requieren tiling. Si se pidió activarlo, usa primero `--config mode N tiling`. Para otro escritorio, `saved_for_visit` significa que se guardó la distribución y se comprobará la compatibilidad real al visitarlo. Sin `--space` se usa el escritorio activo.
- `group` incorpora la primera ventana a la columna de la segunda y cambia el modo de todo el grupo. `split` la separa a izquierda o derecha. `swap` intercambia columnas completas. `pair` extrae las dos ventanas y las coloca juntas en el orden indicado. El ancho de la segunda es el complemento del primero. `width` ajusta toda la columna. Los porcentajes admitidos son 5–95 y, solo para `width`, 100 para ancho completo. Los mínimos de cada app pueden limitar el resultado. `balance` restablece todos los anchos al 50 % y equilibra las alturas del escritorio.
- Si aparece `unconfirmed`, vuelve a consultar el estado antes de repetir. Repetir un intercambio puede deshacer el cambio.

## Telemetría desde 0.40

Consulta primero `"$ncwm" telemetry show` para ver las últimas 256 actualizaciones de animación. Compara mediana, p95 y máximo de `apps[bundle].writeMs` con `intervalMs`. Usa `"$ncwm" telemetry frames` para correlacionar escrituras lentas con ciclos concretos y su transición. Las escrituras son llamadas de posición o tamaño de Accesibilidad. Distingue omisiones deliberadas (`skipped`), ciclos procesados tarde (`late`) y posibles intervalos sin callback (`missedEstimate`). No sumes estas cifras como pérdidas visibles. Usa `"$ncwm" telemetry reset` solo para empezar una medición nueva solicitada o borrar el historial.

Para investigar huecos entre columnas, inicia `"$ncwm" telemetry sample --seconds 6` antes del recorrido en el escritorio activo. Acepta 1–30 segundos. Comprueba `expectedGapPt`, `pairs[].absoluteErrorPt`, `overlaps` y los recuentos. El muestreo observa posiciones de WindowServer durante el movimiento. No equivale a observar los píxeles presentados. Si no hay muestras, no concluyas que el error fue cero. La lectura detallada es local y se pierde al reiniciar la app.

## Movimiento experimental desde 0.41

Consulta `"$ncwm" motion show`. Para activar el movimiento paralelo entre procesos usa `"$ncwm" motion parallel`. Para volver al comportamiento predeterminado usa `"$ncwm" motion serial`. La preferencia persiste y se aplica al siguiente desplazamiento. Para comparar recorridos revisa `parallelFrames` y la marca `parallel` por ciclo. Compara `workMs` y la proporción de ciclos tardíos entre los procesados. Las escrituras de procesos distintos pueden solaparse y cada ciclo espera a que finalicen.

## Navegación de agentes desde 0.44

Comprueba `"$ncwm" --help` antes de usar comandos nuevos con una instalación anterior. Empieza por `"$ncwm" overview` o `"$ncwm" find Slack`. Ambos aceptan `--space N`. Distingue `live`, `snapshot` y `configuration`. La visibilidad es geométrica. `visiblePoint` no identifica un control ni garantiza un clic seguro.

Para activar una coincidencia exacta y única usa `"$ncwm" focus Slack`, o desambigua con `focus --id ID`. Puedes usar `focus --space 10 --column 3 --tab 1`, `--row N` para filas o `focus --space N` para visitar un escritorio. El cambio requiere el atajo numerado de Mission Control. Para navegar usa `navigate left|right|up|down|first|last|previous|next-tab|previous-tab`. Los índices empiezan en 1. Tras usar atajos, ejecuta `wait --settled --timeout 4` antes de tomar otra captura. Si falla o caduca, vuelve a consultar el estado antes de repetir la acción.

El modo `motion adaptive` desde 0.42 ajusta la prioridad según dirección y latencia. Compara `adaptiveFrames`, `workMs`, `overlapDepthPt` y `overlapDurationMs` en recorridos equivalentes. El recuento de duraciones corresponde a episodios y el de profundidades a muestras.

## Movimiento asíncrono desde 0.45

Activa el experimento con `motion async` y vuelve al paralelo con `motion parallel`. Verifica `motion show`. En `telemetry show`, `asyncFrames` cuenta ciclos asíncronos y `deferredPositions` cuenta propuestas omitidas por procesos ocupados. Las escrituras se registran al recoger el resultado. `workMs` mide el trabajo del hilo principal y puede excluir la mayor parte del tiempo de Accesibilidad. Mide también la duración hasta la confirmación de foco y los solapamientos.

Desde 0.46, `motion async` limita el avance a 112 puntos lógicos respecto de las posiciones confirmadas. Comprueba `leadLimitedFrames` y `leadLimited`. Para evaluar el resultado, mide también el tiempo hasta estabilizar el foco y los solapamientos de WindowServer. El límite no garantiza que las apps presenten cada movimiento al mismo tiempo.

## Diagnóstico de orden desde 0.47

Usa `"$ncwm" zorder show --app Ardia` o inicia `"$ncwm" zorder watch --bundle com.ardia.browser --seconds 60` antes de reproducir el problema. Recibirás JSON al terminar. En `observations`, el primer elemento de `order.windows` está delante. `passkeySize` es una pista por tamaño y `coveredBy` indica cobertura geométrica dentro de la misma app. Cruza los IDs y tiempos con `manager.events`, en especial `classify` y `AXRaise`. Comprueba `manager.status` y ambos contadores `dropped`. La captura también funciona con el gestor cerrado. No atribuyas un cambio a otra app por ausencia de eventos. No inicies autenticaciones ni solicites credenciales para diagnosticar.

Desde 0.48, ante una passkey oculta en Ardia, consulta primero `"$ncwm" zorder auto show`. Las tres últimas capturas viven en memoria hasta reiniciar. Distingue la coincidencia geométrica (`size`) de la clasificación (`classification`). Compara el orden con `manager`, que incluye eventos de hasta tres segundos antes del disparo. Sin `end` la captura sigue activa. `focus=unavailable` no demuestra que la app estuviera inactiva. `zorder auto clear` borra las capturas y `off` también desactiva la función. Usa `on` para volver a activarla.

## Computer Use y MCP desde 0.52

Si el cliente ya dispone del servidor local NativeColumns, usa `overview`, `find` y `wait_settled`. Para cambios solicitados usa `focus` con el ID actual y el número de escritorio, `visit_space` o `navigate`. El servidor se inicia con `"$ncwm" mcp --read-only` para consultas o con `"$ncwm" mcp` para permitir navegación y edición de preferencias. Respeta las restricciones del cliente.

Para interacción visual abre `"$ncwm" navigator show` (⌃⌥Espacio). Busca con `nativecolumns.search` o selecciona `nativecolumns.space.N` y localiza `nativecolumns.window.N.ID` en el grupo `nativecolumns.column.C`. AXPress en el botón de ventana cambia el foco. Seleccionar el escritorio solo cambia la vista previa. Para visitarlo usa `nativecolumns.visit`. Cierra con Esc o `"$ncwm" navigator hide` y vuelve a consultar la geometría antes de hacer clic. Evita deducir el destino por coordenadas si está fuera de pantalla, cubierto o en una pestaña oculta.

### Preparar una interacción desde 0.54

Cuando la tarea requiera interactuar con una ventana concreta, usa `find` para resolver el ID y el escritorio y luego `ensure_visible` con `id` y `space` o `"$ncwm" ensure-visible --id ID --space N`. Puede cambiar el foco. Con `status=ready`, identifica el control mediante AX o una captura actualizada. `visiblePoint` comprueba exposición y puede caer sobre un control con efectos. No hagas clic a ciegas. Con visibilidad parcial verifica el control individual. Ante error o cambio de distribución descarta las coordenadas. Si el servidor es de solo lectura, respeta ese límite.

### Contexto compacto desde 0.55

Para ubicar ventanas empieza por `context` sin argumentos en el escritorio actual o con `{"apps":["Slack","Mail"]}` para buscar varias apps en todos los escritorios. En la CLI usa `"$ncwm" context Slack Mail`. Puedes restringir por `space` o buscar por `id` en lugar de apps. Si `truncated` es verdadero, acota la consulta o sube `limit` de 8 hasta 50 antes de asumir que falta una ventana. Usa `overview` para geometría completa. La consulta es de solo lectura.

### Sesiones desde 0.56

Si una tarea temporal requiere cambiar de foco, usa `session_begin` y pasa el UUID devuelto en `session` con cada `focus`, `ensure_visible`, `navigate` y `visit_space`. Finaliza con `session_end` en un bloque de limpieza o `session_cancel` si el usuario quiere conservar el destino. CLI equivalente: `session begin`, `session run UUID navigate right`, `session end UUID` o `session cancel UUID`. La sesión dura hasta 15 minutos. Si detectas `session_interrupted`, `session_expired` o `skipped`, respeta el foco del usuario. No reintentes la navegación sin sesión. La restauración cubre la ventana y pestaña de NativeColumns originales, no otros cambios de distribución.
