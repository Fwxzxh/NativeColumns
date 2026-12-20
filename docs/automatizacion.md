# CLI y MCP

[NativeColumns](../README.md) · [Guía de uso](uso.md) · [Diagnóstico para agentes](agent-diagnostics.md)

## Consultar el estado sin hacer cambios

Ejecuta estos comandos en Terminal con NativeColumns abierto. Los ejemplos siguientes usan la misma variable `ncwm`.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" --config show
"$ncwm" layout show
"$ncwm" windows list
```

Sin `--read-only`, un agente conectado por MCP puede cambiar el foco, mover ventanas y modificar tus preferencias. Para limitarlo a consultas, usa `mcp --read-only`.

## Configuración y reglas

La skill [nativecolumns](../Skills/nativecolumns/SKILL.md) documenta los comandos de inspección, reglas y captura. Consulta `--help` para ver la sintaxis completa. El ejecutable devuelve JSON y notifica los cambios a la app. Los ajustes se guardan en `~/Library/Application Support/NativeColumns/configuration.json`.

Para investigar un problema, usa `--debug help` y `--debug status`. La [guía de diagnóstico](agent-diagnostics.md) incluye pruebas de restauración y traslado, observación de ventanas y mediciones de CPU y memoria.

```sh
"$ncwm" --config gaps top=6
"$ncwm" --config mode current tiling
"$ncwm" --config mode 2 floating
```

Para investigar por qué una ventana flota, consulta la ventana enfocada o usa su ID numérico. Para modificar una regla usa el UUID que devuelve `rules list`. Los comandos de escritura devuelven las reglas guardadas y notifican al panel. Las consultas de ventanas requieren Accesibilidad y un escritorio normal. Los títulos completos solo se incluyen con `--titles`.

```sh
"$ncwm" apps list
"$ncwm" layout show
"$ncwm" windows list
"$ncwm" layout show --space 1
"$ncwm" windows list --space 1
"$ncwm" windows explain
"$ncwm" rules list
"$ncwm" rules add --app Ghostty --mode tiling --width 35
"$ncwm" windows watch --app Ardia --next --timeout 60
```

`layout show` y `windows list` admiten `--space N` según el orden de Mission Control. Sin argumento o con `--space current` consultan el escritorio activo. El JSON distingue el número (`spaceNumber`) del identificador interno (`space`). Los filtros de aplicación y `--titles` también funcionan al listar otro escritorio.

En el escritorio activo, `layout show` consulta la app abierta (`source=live`). Para otro escritorio cruza la última distribución guardada con las ventanas que siguen presentes en WindowServer (`source=snapshot`). Solo informa del último foco guardado si esa ventana sigue presente. Si no hay distribución aplicable, devuelve el modo configurado (`source=configuration`). El inventario puede incluir ventanas fuera de las columnas, incluso minimizadas. Si faltan datos de Accesibilidad, la clasificación puede aparecer como pendiente o proceder de la distribución guardada.

Los marcos se expresan en puntos y se identifican por ID de ventana. `windows watch` observa aperturas en el escritorio actual por muestreo cada 150 ms. Sin `--next`, imprime una línea JSON por ventana nueva durante el plazo. Puede omitir ventanas muy breves, compartidas entre escritorios o que no exponen datos de Accesibilidad. Al cambiar de escritorio termina la captura. Si la app aún no está abierta, usa `--bundle` con su identificador.

### Organizar ventanas por CLI

Con NativeColumns abierto, usa los IDs de `windows list`. Por ejemplo, para repartir dos ventanas al 60/40, sustituye 123 y 456 por los IDs reales. La primera queda a la izquierda. La proporción está sujeta a los mínimos de cada aplicación.

```sh
"$ncwm" layout pair --id 123 --with 456 --width 60
"$ncwm" layout show
```

| Acción | Comando |
|---|---|
| Enfocar una ventana | `windows focus --id 123` |
| Separar y reincorporar una ventana | `windows float --id 123` y `windows tile --id 123` |
| Trasladar del escritorio 10 al 2 | `windows move --space 10 --id 123 --to 2` |
| Unir a otra columna como pestaña o fila | `layout group --id 123 --with 456 --style tabs` o `rows` |
| Separar una fila o pestaña | `layout split --id 123 --side left` o `right` |
| Intercambiar columnas completas | `layout swap --id 123 --with 456` |
| Ajustar una columna | `layout width --id 123 --width 65` (5–95 o 100 para ancho completo) |
| Equilibrar todas las columnas y filas | `layout balance` |

El foco y la separación manual se controlan en el escritorio activo. Los traslados y las ediciones de columnas admiten `--space N` como origen. Las columnas requieren tiling. En un escritorio inactivo las ediciones se guardan para la próxima visita (`saved_for_visit`), cuando se validan las ventanas disponibles y sus mínimos. Los traslados se confirman en macOS. Si se recibe `unconfirmed`, consulta el estado antes de repetir la acción.

## Ajustes en caliente y atajos

Con el gestor abierto, la CLI y MCP leen y actualizan las mismas preferencias que el panel. Los valores persisten entre reinicios. Los cambios de movimiento afectan a la siguiente animación. Para volver a tu configuración, guarda primero el resultado de `appearance show` y vuelve a aplicar los valores anteriores.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" appearance show
"$ncwm" appearance set delayMS=140 slideMS=380 braking=0.34 rollDelayMS=90 rollMS=220
"$ncwm" shortcuts show
"$ncwm" shortcuts set navigator ctrl+alt+k
"$ncwm" shortcuts reset navigator
```

El icono del menú muestra de inmediato el foco, la pestaña activa y la zona visible. Las ventanas y los cambios de escritorio conservan sus animaciones. Si usas un perfil anterior con `appearance set`, elimina `focusMS`, `viewportMS` y `focusCurve` del comando. El gestor conserva esos valores guardados, pero ya no los usa.

| Ajuste | Valores |
|---|---|
| `delayMS`, `rollDelayMS` | 0–500 ms desde la llegada estimada del escritorio y desde el inicio del deslizamiento, respectivamente |
| `slideMS`, `rollMS` | 100–650 ms a velocidad normal |
| `braking` | 0.32–0.95, coordenada horizontal del segundo punto de control de la curva |
| `style`, `speed` | native, smooth, spring o instant y multiplicador 0.5–1.5 |
| `mode` | serial, parallel, adaptive o async |
| `accent` | blue, mint, orange, purple o pink |
| `thickness`, `manualRadius`, `borderGap` | 1–5, 0–48 y 0–8 puntos |
| `compactBar`, `showSpaceNumber`, `outline`, `animateOutline`, `automaticRadius`, `continuousCorners` | true o false |

MCP acepta valores de texto en `appearance_set` (por ejemplo, `{"delayMS":"140"}`). `shortcut_set` recibe `command` y `binding`. `shortcut_reset` recibe solo `command`. Consulta los nombres con `shortcuts_show`. El servidor de solo lectura incluye `appearance_show` y `shortcuts_show` y excluye las tres operaciones de escritura.

## MCP local para agentes

En T3 Code registra un servidor local llamado `nativecolumns` con la ruta absoluta del ejecutable instalado y el argumento `mcp`. Añade `--read-only` para limitarlo a consultas. Si una sesión abierta conserva su catálogo anterior, verifica las herramientas en una sesión nueva. Consulta las [pruebas con el SDK](DEVELOPMENT.md#cliente-mcp-y-t3-code-desde-053).

Desde la versión 0.53 los clientes compatibles reciben también `structuredContent`. Para `overview` lee `spaces`, para `find` lee `windows` y para las demás herramientas lee el objeto de estado directamente.

El ejecutable de la aplicación ofrece un servidor por entrada y salida estándar. Requiere el gestor abierto y autorizado en Accesibilidad. Configuración de ejemplo para clientes que usan `mcpServers` (sustituye USUARIO por tu cuenta local).

```json
{
  "mcpServers": {
    "nativecolumns": {
      "command": "/Users/USUARIO/Applications/NativeColumns.app/Contents/MacOS/NativeColumns",
      "args": ["mcp", "--read-only"]
    }
  }
}
```

El modo de solo lectura ofrece `appearance_show`, `shortcuts_show`, `context`, `overview` (opcionalmente `space`), `find` (`query`, opcionalmente `space`) y `wait_settled` (`timeout` de 1 a 30 segundos). Comparte con el cliente nombres de apps, identificadores, geometría y distribución. Quita `--read-only` solo si el agente puede cambiar el foco, el escritorio, la apariencia y los atajos. Se añaden `ensure_visible` y `focus` (`id` y opcionalmente `space`), `visit_space` (`space`) y `navigate` (`direction`). Ningún modo ofrece ejecución arbitraria de comandos ni edición de reglas.

### Medir la búsqueda de ventanas

Con el gestor abierto, ejecuta `uv run Scripts/benchmark-agents.py Slack Discord --tokens`. Puedes sustituir los nombres por otras apps abiertas. Usa `--ax` para comparar Accesibilidad con MCP cuando el Mac esté desbloqueado. El modo predeterminado consulta WindowServer. La prueba es de solo lectura y muestra estadísticas agregadas. Consulta la [metodología](DEVELOPMENT.md#medir-la-búsqueda-de-ventanas).

### Sesiones de agente

Para una tarea temporal que requiera cambiar el foco, llama a `session_begin {}` y conserva el UUID de `session`. Inclúyelo en cada llamada de navegación (`focus`, `ensure_visible`, `visit_space` o `navigate`). Las consultas de lectura funcionan igual que antes. Al finalizar, llama a `session_end {"session":"UUID"}` incluso si falló la tarea. Si quieres dejar el foco donde está, usa `session_cancel {"session":"UUID"}`. Las tres herramientas requieren modo de navegación.

Ejemplo equivalente en la CLI con un escritorio que tenga al menos dos columnas y una columna a la derecha.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
session=$("$ncwm" session begin | python3 -c 'import json,sys; print(json.load(sys.stdin)["session"])') || exit 1
"$ncwm" session run "$session" navigate right
"$ncwm" session end "$session"
```

El gestor conserva en memoria la identidad de la ventana enfocada al inicio, incluido el escritorio nativo y el proceso. En una columna de pestañas, enfocar esa ventana recupera la pestaña original. Solo restaura ese destino. Los cambios en otras columnas, documentos, pestañas internas de una app o tamaños quedan fuera de la sesión.

- `restored` confirma el regreso. `unchanged` indica que el origen seguía activo.
- `skipped` incluye un motivo, por ejemplo `session_interrupted` u `origin_unavailable`. Respeta el foco actual y evita reintentos automáticos. Una operación interrumpida tras cambiar de escritorio puede haber modificado el foco parcialmente.
- La sesión compara el foco con el último destino confirmado y comprueba contadores de teclas, pulsaciones del ratón y desplazamiento. No almacena texto, teclas ni coordenadas del cursor. La detección es conservadora y algunas entradas automatizadas también pueden interrumpir la sesión.
- El UUID caduca a los 15 minutos o al reiniciar el gestor. Cerrar una sesión consume el UUID aunque se omita el regreso. Una desconexión del agente no provoca cambios automáticos de foco.

### Contexto compacto

Empieza con `context` para localizar ventanas sin cambiar el foco. Está disponible en modo de solo lectura. Las consultas de apps aceptan hasta 16 fragmentos de nombre o identificador de paquete, sin distinguir mayúsculas. Basta una coincidencia. Un ID y una lista de apps son alternativas excluyentes.

| Objetivo | Argumentos de MCP para `context` | CLI |
|---|---|---|
| Resumir el escritorio actual | `{}` | `context` |
| Consultar el escritorio 10 | `{"space":10}` | `context --space 10` |
| Buscar varias apps en todos los escritorios | `{"apps":["Slack","Mail"]}` | `context Slack Mail` |
| Limitar resultados en un escritorio | `{"apps":["T3 Code"],"space":4,"limit":2}` | `context "T3 Code" --space 4 --limit 2` |
| Localizar un ID | `{"id":123}` | `context --id 123` |

Sin filtros de app o ID la consulta se limita al escritorio actual, salvo que indiques otro con `space`. La respuesta contiene `currentSpace`, `total`, `truncated` y `windows`. Devuelve hasta 8 coincidencias por defecto, ajustables entre 1 y 50. Prioriza la ventana con foco, las visibles y el resto del escritorio activo antes que las de otros escritorios. Si `truncated` es verdadero, concreta el escritorio o la app, o aumenta el límite antes de descartar coincidencias. Una lista vacía es válida.

Cada ventana incluye ID, app, escritorio, foco y visibilidad, además de columna, fila o pestaña cuando corresponde. En otros escritorios, la organización puede provenir de una instantánea. Usa `overview` cuando necesites toda la geometría y `ensure_visible` para preparar una interacción autorizada.

### Preparar una ventana para Computer Use

Busca con `find {"query":"Slack"}`. Con el ID y el escritorio de la coincidencia elegida, llama a `ensure_visible {"id":123,"space":10}`. La CLI equivalente es `ensure-visible --id 123 --space 10`. El escritorio es opcional y restringe la búsqueda. Un ID ambiguo requiere especificarlo.

La operación puede cambiar el escritorio, la columna o la pestaña activa. Espera a que el foco y la geometría se estabilicen, vuelve a leer el orden de las ventanas y verifica el punto mediante Accesibilidad. Devuelve `status: ready`, el ID, el escritorio, la app, el paquete, el marco, `visibility` y `visiblePoint` en puntos globales de macOS. Admite visibilidad parcial. El punto confirma que una zona pertenece a la ventana en ese instante. Identifica el control deseado antes de interactuar. El comando no hace clic ni garantiza que la aplicación haya terminado de cargar.

Si recibes `window_not_visible` o `point_unconfirmed`, comprueba si hay un panel encima y vuelve a consultar el estado. Un fallo puede ocurrir después de cambiar el foco. No reutilices coordenadas anteriores. Para clientes que solo necesitan el foco sigue disponible `focus`.

## Navegación para agentes

Con la app 0.44 o posterior abierta y Accesibilidad autorizada, la CLI devuelve JSON. La consulta global no activa ventanas ni cambia de escritorio.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" overview
"$ncwm" overview --space 10
"$ncwm" find Slack
"$ncwm" focus Slack
"$ncwm" focus --space 10 --column 3 --tab 1
"$ncwm" navigate next-tab
"$ncwm" wait --settled --timeout 4
```

- `overview` devuelve los escritorios de Mission Control, sus columnas y las ventanas detectadas. `source` distingue el escritorio activo (`live`), una distribución guardada (`snapshot`) y un escritorio sin distribución guardada (`configuration`). `focused` indica el foco actual y `lastFocused` el último guardado. Las apps ocultas, las ventanas minimizadas y las ventanas sin información suficiente de Accesibilidad pueden faltar.
- `find TEXTO` busca una parte del nombre o del identificador de aplicación sin distinguir mayúsculas. No lee títulos. Admite `--space current` o un número. Cada ventana incluye ID, escritorio, posición en la distribución cuando se conoce y marco en puntos de WindowServer. Las posiciones empiezan en 1.
- `visibility` distingue `full`, `partial`, `covered`, `offscreen`, `hiddenTab` e `inactiveSpace`. En otro escritorio consulta también `tab` y `selected`. La estimación usa rectángulos, incluidos los de ventanas transparentes. `visiblePoint` es una referencia geométrica interior cuando el gestor está en reposo y la zona está despejada. No garantiza que un clic sea inocuo. Prefiere las acciones de foco y comprueba el contenido antes de interactuar.
- `focus NOMBRE` exige un nombre o bundle exacto y único. Desambigua con `--space N` o `focus --id ID`. También puedes usar `focus --space N` para ir al escritorio, o `focus --column N` para activar su selección en el escritorio actual. Añade `--row N` o `--tab N` según la distribución. Se comprueban los IDs y la identidad de la ventana antes de activarla.
- Para cambiar de escritorio debe existir un atajo numerado habilitado en Mission Control con modificador y sin duplicados entre los atajos de escritorio. La CLI envía ese atajo y comprueba el destino. Admite los escritorios 1 a 10. Si falla la confirmación, consulta `overview` antes de repetir. Un cambio de escritorio puede haberse completado aunque falle la activación posterior.
- `navigate left|right|up|down|first|last|previous|next-tab|previous-tab` parte del foco del escritorio activo. Las pestañas se recorren de forma circular. Las flechas se detienen en el extremo.
- `focus` y `navigate` esperan al finalizar. `wait --settled` sirve también después de usar atajos. Comprueba que el gestor esté en reposo y que el foco y los marcos físicos estén estables durante al menos 120 ms. Compara las posiciones administradas con sus destinos, incluidos los bordes fuera de pantalla. El plazo de espera es de 1 a 30 segundos, 4 por defecto. Si recibe `settle_timeout`, el agente debe volver a consultar el estado. La estabilidad de las ventanas no garantiza que termine de cargar su contenido.

## Captura automática de passkeys en Ardia

Con el gestor abierto, ejecuta `"$ncwm" zorder auto show` para consultar las últimas tres capturas en memoria. La detección está activa inicialmente. `zorder auto clear` cancela la captura y borra el historial. `zorder auto off` también desactiva la detección hasta que uses `zorder auto on`. Solo se guarda la preferencia. Al reiniciar se pierden los informes.

- `enabled` indica la preferencia y `observing` si hay un observador de creación de ventanas de Ardia conectado. El gestor también comprueba las ventanas durante la clasificación habitual. No requiere iniciar una captura manual ni mantener una terminal abierta.
- `trigger=classification` indica que la ventana coincidió con la regla de passkey. `trigger=size` indica una coincidencia geométrica al abrir o activar Ardia, incluso en escritorios flotantes. Ninguna de las dos señales confirma la identidad de la extensión. Un cambio de dimensiones puede impedir la detección.
- Cada informe incluye hasta 64 eventos de NativeColumns relativos a Ardia de los tres segundos previos y hasta 15 segundos de observación desde la detección. Un panel nuevo termina la captura anterior. El orden previo a la detección no se reconstruye. `manager` contiene hasta 256 eventos, incluido el contexto anterior. `dropped` cuenta el exceso durante la captura y `errors` los sondeos fallidos. Los tiempos usan el mismo reloj monotónico. La ausencia de `end` indica que sigue en curso.
- Se comparan los cambios de presencia, orden y foco sin guardar títulos, URL, contenido de ventanas ni pulsaciones. El foco se consulta directamente en Accesibilidad. Si no se puede identificar la app activa, se omite `active` y se indica `focus=unavailable`.
