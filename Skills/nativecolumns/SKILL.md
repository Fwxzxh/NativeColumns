---
name: nativecolumns
description: Consulta y modifica NativeColumns en macOS. Úsala para inspeccionar ventanas, diagnosticar tiling y flotantes, capturar aperturas, administrar reglas por app o diálogo, consultar columnas y pestañas y ajustar escritorios y márgenes.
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
