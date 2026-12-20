# NativeColumns 0.64

Gestor experimental para macOS con un monitor y escritorios de Mission Control. El icono de la barra de menús muestra la distribución y el número del escritorio actual. Haz clic para abrir el centro de control o usa ⌃⌥, para abrir Configuración.

[Historial](CHANGELOG.md) · [Trabajo pendiente](docs/ROADMAP.md) · [Guía técnica y pruebas](docs/DEVELOPMENT.md)

## Primeros pasos

Requiere macOS 14 o posterior, un monitor y Swift 6.2 o posterior. Sigue la [guía de firma e instalación en cada Mac](docs/SIGNING.md). Configura la identidad local una vez por equipo. Para actualizar, conserva esa misma identidad.

```sh
Scripts/setup-signing.sh
swift test
Scripts/package.sh
```

Cierra la versión anterior con **⌃⌥Q** antes de instalar. Mantén una sola copia en ejecución y concede Accesibilidad a la app instalada en la ruta que usa la skill.

```sh
mkdir -p "$HOME/Applications"
ditto .build/NativeColumns.app "$HOME/Applications/NativeColumns.app"
open "$HOME/Applications/NativeColumns.app"
```

## Integración continua

[GitHub Actions](.github/workflows/ci.yml) prueba cada push y pull request. Para reproducir la comprobación en macOS, ejecuta `Scripts/ci.sh`. El [ZIP de prueba](docs/DEVELOPMENT.md#integración-continua) tiene firma ad hoc. Para conservar los permisos de Accesibilidad usa la compilación local de **Primeros pasos**.

## Ajustes en caliente y atajos

Con el gestor abierto, la CLI y MCP leen y actualizan las mismas preferencias que el panel. Los valores persisten entre reinicios. Los cambios de movimiento afectan a la siguiente animación. Para volver a tu configuración, guarda primero el resultado de `appearance show` y vuelve a aplicar los valores anteriores.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" appearance show
"$ncwm" appearance set delayMS=140 slideMS=380 braking=0.34 rollDelayMS=90 rollMS=220
"$ncwm" appearance set focusMS=180 viewportMS=0 focusCurve=follow
"$ncwm" shortcuts show
"$ncwm" shortcuts set navigator ctrl+alt+k
"$ncwm" shortcuts reset navigator
```

| Ajuste | Valores |
|---|---|
| `delayMS`, `rollDelayMS` | 0–500 ms desde la llegada estimada del escritorio y desde el inicio del deslizamiento, respectivamente |
| `slideMS`, `rollMS` | 100–650 ms a velocidad normal |
| `focusMS` | 0–650 ms para el foco y las pestañas. Por defecto 180 ms. Con 0 el cambio es inmediato |
| `viewportMS` | Con 0 (predeterminado), la barra inferior sigue el desplazamiento real o usa `focusMS` si no hay desplazamiento. De 1 a 650 ms fija una duración independiente |
| `focusCurve` | `follow` usa el estilo global. También admite `native`, `smooth` y `spring` |
| `braking` | 0.32–0.95, coordenada horizontal del segundo punto de control de la curva |
| `style`, `speed` | native, smooth, spring o instant y multiplicador 0.5–1.5 |
| `mode` | serial, parallel, adaptive o async |
| `accent` | blue, mint, orange, purple o pink |
| `thickness`, `manualRadius`, `borderGap` | 1–5, 0–48 y 0–8 puntos |
| `compactBar`, `showSpaceNumber`, `outline`, `animateOutline`, `automaticRadius`, `continuousCorners` | true o false |

En **Atajos → NativeColumns**, pulsa el lápiz para editar o restablecer cada comando. Usa al menos uno de `ctrl`, `alt`, `cmd`, opcionalmente `shift` y una tecla física ANSI. Se aceptan letras, dígitos, puntuación y `left`, `right`, `up`, `down`, `space`, `tab`, `home`, `end`, `return`, `escape` y `delete`. Los atajos de esta guía son los predeterminados. La app comprueba duplicados, envíos habilitados, reservas del sistema y disponibilidad de registro global. Los atajos internos de otras apps pueden quedar ocultos a macOS. Las teclas propias de Mission Control se siguen configurando en macOS.

MCP acepta valores de texto en `appearance_set` (por ejemplo, `{"delayMS":"140"}`). `shortcut_set` recibe `command` y `binding`. `shortcut_reset` recibe solo `command`. Consulta los nombres con `shortcuts_show`. El servidor de solo lectura incluye `appearance_show` y `shortcuts_show` y excluye las tres operaciones de escritura.

## Navegador de ventanas y Computer Use

Abre **⌃⌥Espacio** o elige **Navegador de ventanas** en la barra de menús. También puedes usar `navigator show` y `navigator hide` desde la CLI. El panel muestra una instantánea. Pulsa Actualizar si cambió la distribución.

- Escribe el nombre de una app o parte de su identificador de paquete para buscar en todos los escritorios. La búsqueda omite títulos de documentos y páginas.
- Usa ← y → con la búsqueda vacía, o ⌘1…⌘9 y ⌘0 para explorar los escritorios 1 a 10. La marca inferior indica el escritorio actual. **Ir al escritorio** permite visitarlo incluso si está vacío.
- Usa ↑ y ↓ o Tab y ⇧Tab para seleccionar una ventana. Intro o un clic la enfoca. Esc cierra el panel. Los cambios de escritorio requieren los atajos correspondientes de Mission Control.
- Accesibilidad expone `nativecolumns.search`, `nativecolumns.space.N`, `nativecolumns.column.C` (0 para ventanas sin columna), `nativecolumns.window.N.ID` y `nativecolumns.visit`. Al buscar, los grupos son `nativecolumns.results.N`. Las barras de pestañas del escritorio exponen `nativecolumns.tab.ID`. Usa AXPress para los botones. Los números e identificadores pueden cambiar al reordenar escritorios o reabrir ventanas.

## MCP local para agentes

En T3 Code registra un servidor local llamado `nativecolumns` con la ruta absoluta del ejecutable instalado y el argumento `mcp`. Añade `--read-only` para limitarlo a consultas. Si una sesión abierta conserva su catálogo anterior, verifica las herramientas en una sesión nueva. Consulta las [pruebas con el SDK](docs/DEVELOPMENT.md#cliente-mcp-y-t3-code-desde-053).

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

### Medir la búsqueda de ventanas desde 0.57

Con el gestor abierto, ejecuta `uv run Scripts/benchmark-agents.py Slack Discord --tokens`. Puedes sustituir los nombres por otras apps abiertas. Usa `--ax` para comparar Accesibilidad con MCP cuando el Mac esté desbloqueado. El modo predeterminado consulta WindowServer. La prueba es de solo lectura y muestra estadísticas agregadas. Consulta la [metodología](docs/DEVELOPMENT.md#medir-la-búsqueda-de-ventanas).

### Sesiones de agente desde 0.56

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

### Contexto compacto desde 0.55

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

## Centro de control

| Interacción en la barra de menús | Acción |
|---|---|
| Clic | Abrir o cerrar el centro de control |
| Clic derecho o ⌃ + clic | Abrir Configuración |
| ⌥ + clic | Alternar tiling y flotante en el escritorio actual |

En tiling, la distribución **Adaptable** usa entre 24 y 64 pt según las proporciones de las columnas y el área útil de la pantalla. Muestra hasta ocho columnas y tres filas por columna alrededor del foco. La celda rellena identifica la ventana enfocada. Cuando parte de la distribución queda fuera de pantalla, la línea inferior marca el tramo visible. El panel mide entre 332 y 400 pt. Su miniatura usa la misma referencia y permite desplazarse por toda la distribución.

La miniatura anterior sale mientras la nueva entra por la derecha al avanzar o por la izquierda al retroceder. La miniatura arranca rápido y frena gradualmente durante un recorrido de 380 ms con el estilo nativo a velocidad normal. El número gira en su propio espacio hacia arriba al avanzar y hacia abajo al retroceder. El salto es directo, sin mostrar escritorios intermedios. El indicador hace un fundido al cambiar de modo o reorganizar columnas. Al cambiar de ventana, el relleno se desplaza y adopta el tamaño de la nueva celda. Al cambiar de pestaña se mueve la marca superior. Si vuelves a cambiar de foco durante la transición, el movimiento continúa desde la posición visible. La barra inferior sigue el desplazamiento de las ventanas. Las transiciones respetan la velocidad configurada. Se desactivan con Instantáneo o Reducir movimiento de macOS.

La barra reserva un ancho fijo para cada combinación de tamaño y número visible. Si macOS permite observar el teclado, la barra reconoce atajos numerados únicos de Mission Control por código y modificadores, sin leer texto ni guardar pulsaciones. Prepara el destino fuera del área visible de la miniatura y espera la notificación de cambio de escritorio para iniciar el frenado, con un margen de 140 ms desde la llegada prevista para la actualización de la barra y una espera máxima si falta la señal. Comprueba el escritorio real para corregir predicciones fallidas. Con gestos o sin acceso al teclado, actualiza el indicador al confirmar el escritorio sin añadir otro movimiento.

En **General → Barra de menús** puedes elegir **Compacta** para volver al icono de 22 pt y hasta tres columnas, u ocultar el número del escritorio. En modo flotante, la miniatura muestra la posición y superposición de hasta cinco ventanas del escritorio (tres en Compacta). La ventana enfocada aparece rellena y un marco punteado indica que no hay ventanas visibles propias del escritorio. Un triángulo de alerta indica que falta Accesibilidad.

En **General → Barra de menús → Laboratorio de movimiento** puedes comparar dos indicadores temporales. A muestra el deslizamiento completo de 300 ms. B muestra solo el frenado final. Puedes ajustar la duración y el frenado de B. Los cambios se ven en la siguiente transición. Pasa el cursor por los indicadores para identificarlos. El laboratorio usa escritorios simulados y descarta los ajustes al cerrar.

El centro de control usa la geometría de la distribución y los iconos de las apps. Haz clic en una miniatura para enfocar su ventana, incluso si está fuera del área visible. Desplázate por la miniatura cuando haya muchas columnas o filas. Las ventanas flotantes compatibles aparecen en una lista. El panel no captura imágenes del contenido.

El botón de modo alterna el escritorio. Las acciones rápidas permiten separar o reincorporar la ventana en foco, alternar el ancho completo y equilibrar la distribución. Para cerrar el panel también puedes hacer clic fuera.

### Posible retraso al mover columnas

Al abrir el centro de control, un aviso identifica las apps de las columnas que tienen activa la propiedad de accesibilidad `AXEnhancedUserInterface`. macOS puede añadirles una segunda animación y separar visualmente las ventanas al desplazarlas. El aviso indica un riesgo incluso si el movimiento se ve bien.

Durante el desplazamiento animado, NativeColumns intenta pausar esa propiedad una vez por aplicación y restaurarla al terminar o cancelar. Si VoiceOver está activo al iniciar el movimiento, conserva la propiedad. Otras herramientas de accesibilidad podrían notar una interrupción breve. Para evitar la intervención, elige **Instantáneo** en Desplazamiento. La propiedad no se cambia al abrir el panel.

## Separar una ventana

Con el escritorio en tiling, enfoca una ventana y pulsa **⌥⇧Espacio**. Muévela y redimensiónala en modo flotante. Repite el atajo para devolverla a su columna. También puedes usar **General → Ventana en foco**. Al separarla de nuevo recupera su último marco flotante.

La caché individual intenta recuperar la fila junto a las ventanas originales y conserva los cambios que hiciste en otras columnas. Si cerraste las compañeras de la pila, busca las columnas vecinas. El tamaño final depende del espacio disponible y de los mínimos de cada app.

## Escritorios y márgenes

En **Escritorios** elige el modo de cada Space. Se recuerda por identificador del escritorio, aunque cambie su número en Mission Control. Los escritorios nuevos empiezan en flotante. Los cambios en otros escritorios se aplican al visitarlos.

Al volver a un escritorio en tiling, NativeColumns intenta recuperar la última ventana gestionada que tenía el foco si macOS lo dejó sin destino o apuntando a una ventana desaparecida, por ejemplo tras cerrar un vídeo flotante. Durante el primer segundo comprueba que la ventana siga visible en ese escritorio y pertenezca al mismo proceso. Si otra ventana conserva el foco o haces clic al volver, respeta tu elección.

Al pasar a flotante se guardan las columnas, las pilas, sus tamaños, el foco y el desplazamiento. Al volver a tiling se recuperan las ventanas que siguen abiertas en ese escritorio y se añaden las nuevas al final. Mientras se usa tiling se guarda además una copia tras 0.8 segundos de inactividad. La caché se guarda en frames.json y no vuelve a abrir aplicaciones. Las excepciones individuales se recuerdan para esa ventana.

En **Márgenes** ajusta cada borde y la separación interior entre 0 y 80 pt. Los cinco valores empiezan en 12 pt y se aplican a todos los escritorios en tiling. El superior se cuenta desde el borde inferior de la barra de menús cuando está visible.

Arrastra un control para ver el cambio en la miniatura. Al soltarlo se guarda y se aplica al escritorio. Las flechas ajustan de punto en punto. Con **Vincular bordes**, el siguiente ajuste de un borde se aplica a los cuatro. La separación entre ventanas sigue siendo independiente. **Restablecer a 12 pt** devuelve los cinco valores a su estado inicial.

## Agentes

La skill [nativecolumns](Skills/nativecolumns/SKILL.md) documenta los comandos de inspección, reglas y captura. Consulta `--help` para ver la sintaxis completa. El ejecutable devuelve JSON y notifica los cambios a la app. Los ajustes se guardan en `~/Library/Application Support/NativeColumns/configuration.json`.

Para investigar un problema, usa `--debug help` y `--debug status`. La [guía de diagnóstico](docs/agent-diagnostics.md) incluye pruebas de restauración y traslado, observación de ventanas y mediciones de CPU y memoria.

```sh
ncwm="$HOME/Applications/NativeColumns.app/Contents/MacOS/NativeColumns"
"$ncwm" --config show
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

## Uso

Abre `~/Applications/NativeColumns.app` y concede Accesibilidad en Ajustes del Sistema → Privacidad y seguridad. Si macOS solicita reiniciar la app, vuelve a abrirla. Con dos o más ventanas normales en un mismo escritorio, usa los siguientes atajos.

| Atajo | Acción |
|---|---|
| ⌃ ⌥ , | Muestra u oculta el panel de configuración |
| ⌥ ⇧ L | Alterna tiling y flotante en el escritorio actual |
| ⌥ ⇧ Espacio | Alterna la ventana en foco dentro de un escritorio con tiling |
| ⌥ T | Activa o recalcula las columnas en este escritorio |
| ⌥ ← / → | Enfoca la columna izquierda o derecha |
| ⌥ ⇧ ← / → | Une la ventana a la columna vecina o la separa en una columna nueva |
| ⌃ ⌥ ⇧ ← / → | Intercambia columnas completas, conservando sus filas |
| ⌥ [ / ] | Apila en la columna de la izquierda o derecha. Si la ventana ya está apilada, la separa hacia ese lado |
| ⌥ ↑ / ↓ | Enfoca otra fila de la columna |
| ⌥ ⇧ ↑ / ↓ | Intercambia filas |
| ⌥ Tab | Vuelve al foco anterior del escritorio |
| ⌥ Inicio / Fin | Primera o última columna |
| ⌥ , / . | Ancho anterior o siguiente entre ⅓, ½ y ⅔ |
| ⌥ − / = | Ajusta el ancho en pasos de 5 % |
| ⌥ ⇧ − / = | Ajusta la altura en pasos de 5 % |
| ⌃ ⌥ R | Iguala las alturas de la columna |
| ⌥ ⇧ F | Alterna el ancho completo dentro del escritorio |
| ⌥ ⇧ B | Equilibra todas las columnas y filas del escritorio |
| ⌥ ⇧ T | Desactiva el escritorio actual y recupera sus posiciones |
| ⌃ ⌥ Q | Restaura el escritorio activo si está gestionado y sale |

Los atajos de navegación y tamaño se reservan solo en un escritorio gestionado con varias ventanas elegibles. Mientras estén reservados, sustituyen los atajos para saltar o seleccionar palabras. Al restaurar el escritorio se liberan. Los atajos de organización, restauración y salida son globales.

## Enviar una ventana a otro escritorio

Con una ventana normal enfocada, usa **⌃⌥⇧H** para enviarla al escritorio anterior o **⌃⌥⇧L** para enviarla al siguiente. La app solicita el traslado de esa ventana y comprueba su destino. El sistema sigue a cargo de los cambios de escritorio. Los extremos del recorrido no se conectan.

Abre **Atajos** con el panel de configuración (⌃⌥,).

- **NativeColumns** agrupa los atajos por función e indica las combinaciones ocupadas.
- **Enviar ventana** permite pulsar un destino o activar su combinación. Los envíos a los escritorios 1–10 con ⌥⇧⌘1–0 empiezan desactivados. Los dos atajos de escritorio adyacente empiezan activos. Cada interruptor es independiente.
- **macOS** muestra los atajos de navegación detectados en Mission Control en modo de solo lectura. El botón de actualización vuelve a comprobar las reservas. Si una combinación está ocupada, usa el botón del destino.

El destino sigue el orden actual de los escritorios normales de Mission Control en el monitor. El modo del destino se aplica cuando se visita. El envío requiere Accesibilidad. En macOS 27, NativeColumns abre Mission Control, arrastra la miniatura con el puntero y espera a que macOS confirme la llegada. Deja libre el ratón y el teclado durante unos segundos. Si hay escritorios a pantalla completa o no se puede identificar el destino, la operación puede cancelarse. En versiones anteriores se conserva el envío mediante SkyLight. Ante un error, consulta **Atajos → Enviar ventana** y comprueba la ubicación en Mission Control.

## Mover una ventana

Con Ardia a la izquierda y Ghostty a la derecha, enfoca Ghostty y pulsa ⌥⇧← para colocarla debajo de Ardia. ⌥⇧↑ la mueve arriba. ⌥⇧→ la devuelve a su propia columna a la derecha. El foco acompaña a la ventana. Las pestañas internas de una aplicación no cambian.

Si los mínimos de altura y los márgenes impiden apilar, ⌥⇧← y ⌥⇧→ intercambian las columnas completas. En ese caso los corchetes dejan intacta la distribución. No se salta al otro extremo ni se cambia de Space. Los atajos siguen la configuración local de OmniWM con `moveWindowStacksIntoColumn` activado y conservan la alternativa de [Niri](https://github.com/niri-wm/niri/blob/main/resources/default-config.kdl#L527-L531).

## Desplazamiento horizontal

Cada Space mantiene su propio desplazamiento y las columnas conservan su ancho al cambiar el foco. El área visible se desplaza lo justo para mostrar completa la columna activa. Las columnas cortadas por un borde conservan su tamaño. Todas las columnas se desplazan en la misma fila, incluidas las que entran y salen. Las que salen del área útil dejan entre 1 y 5 puntos en el margen para que macOS siga detectándolas. Al invertir la dirección se continúa desde la última posición de la animación. Una sola columna ocupa el área útil.

Para probarlo, deja Ghostty a la izquierda y Ardia a la derecha. Enfoca Ardia, pulsa ⌥⇧F y regresa a Ghostty con ⌥←. La mitad izquierda de Ardia debería seguir visible a la derecha. Vuelve con ⌥→. Usa ⌥⇧F de nuevo para recuperar su proporción anterior, o ⌥⇧B para equilibrar todas las columnas.

### Movimiento

Al cerrar la ventana enfocada, si macOS deja el foco vacío, NativeColumns busca la última ventana disponible en ese escritorio. Si ya hay otra ventana enfocada, respeta la selección.

Al abrir una ventana nueva con foco en un escritorio ya organizado, NativeColumns la coloca directamente a la derecha de la columna activa. Las demás ventanas se desplazan y ajustan su tamaño. El ajuste corto dura unos 190 ms en modo Nativo a 1× y los desplazamientos largos tienen más tiempo. Una app puede mostrar su posición inicial antes de que Accesibilidad permita moverla. El estilo Instantáneo y Reducir movimiento desactivan la transición. Las ventanas que requieren redimensionarse fuera del área útil se ajustan directamente.

El selector **Desplazamiento** ofrece cuatro estilos. Nativo usa la curva predeterminada de Core Animation. Spring usa un resorte amortiguado sin rebote. Suave conserva la curva simétrica anterior. Instantáneo omite la animación. Si ya habías desactivado las animaciones se conserva esa elección. «Reducir movimiento» de macOS tiene prioridad, tanto para las columnas como para el borde.

El control de velocidad va de 0.5× a 1.5×. A 1×, un recorrido de 1274 puntos tarda 250 ms en Nativo o Spring y 300 ms en Suave. Las distancias cortas reducen el tiempo y las largas lo incrementan hasta un 20 %. Al interrumpir un desplazamiento, el resorte continúa desde la posición y velocidad de la fila y limita el recorrido de frenado. La animación solo desplaza horizontalmente ventanas de tamaño constante. Los gestos del trackpad y el cambio de escritorio siguen a cargo de macOS.

## Foco y permisos

El panel muestra el nombre y el título de la ventana enfocada sin guardarlos en el respaldo. Para verlos, activa Accesibilidad desde el botón Ajustes. La app no necesita permisos de grabación de pantalla ni monitorización de entrada. Tras una actualización con firma local, macOS puede volver a solicitar Accesibilidad.

En Permisos, pulsa «Abrir Ajustes…» y arrastra el icono de NativeColumns del apartado Accesibilidad a la lista de aplicaciones. Activa el interruptor y confirma en macOS. El icono comparte la URL del paquete de la app en ejecución.

«Verificar de nuevo» consulta el permiso y actualiza el foco. La hora indica la última comprobación manual, apertura del panel o cambio de permiso detectado.

El borde requiere Accesibilidad y solo aparece al enfocar una ventana organizada cuando hay al menos dos ventanas del mismo mosaico en el Space. También cuentan las filas apiladas. Se oculta durante el desplazamiento y en escritorios libres. Se puede apagar o cambiar entre cinco colores y grosores de 1 a 5 puntos. Se oculta en pantalla completa, en ventanas de otras capas y en escritorios no compatibles. El panel se puede cerrar sin salir de la app. Para recuperarlo haz clic derecho en el icono de la barra, usa ⌃ ⌥ , o vuelve a abrir NativeColumns en Finder.

### Animación del foco

En **Apariencia → Ventana en foco**, desactiva **Animar al cambiar el foco** para mantener el borde estático sin cambiar la animación de las columnas. Con el estilo Nativo a 1×, el trazo aparece fino y ligeramente iluminado y recupera su color y grosor en 180 ms. Si el foco vuelve a cambiar antes de 160 ms, solo se ajusta la opacidad durante 75 ms. El modo Instantáneo y Reducir movimiento desactivan el efecto.

### Ajustar el contorno

En **Apariencia → Ventana en foco**, el radio automático sigue las cuatro esquinas que macOS comunica para cada ventana. Se conserva el grosor y el color elegidos. La curvatura predeterminada es continua y la separación inicial es de 0 pt.

- Usa **Manual** para establecer un radio global entre 0 y 48 pt. El valor 0 dibuja esquinas cuadradas.
- Selecciona **Circular** para contornos de arco simple. La curvatura se elige independientemente del radio.
- La separación entre ventana y borde admite de 0 a 8 pt. Si el espacio disponible es menor que la separación más el grosor, la pantalla recorta el borde exterior. Para verlo completo, aumenta el margen de ese lado.

La detección usa consultas privadas opcionales de SkyLight. Si fallan, se usa un radio de 16 pt en macOS 26 y posteriores o 9 pt en versiones anteriores. Las aplicaciones que dibujan su propio marco pueden mostrar una forma distinta a la comunicada por el sistema.

## Reglas de ventanas

Enfoca una ventana y abre **Configuración → Reglas → Crear regla**. El editor conserva la aplicación elegida aunque cambies de ventana. Elige ventanas normales, diálogos y paneles, un fragmento del título o, en Ardia, las solicitudes de passkey de Bitwarden. Puedes editar o eliminar la regla en la lista. Los cambios se guardan en `configuration.json` y se aplican al escritorio activo. Los demás se actualizan al visitarlos.

Por ejemplo, para que una app abra sus ventanas en columnas al 60 % y deje flotante su ventana de preferencias, crea una regla de **Ventanas normales** con **Columnas** y ancho inicial del 60 %. Añade otra de **El título contiene…** con el texto «Preferencias» y modo **Flotante**. Solo se guarda el fragmento que escribes. La comparación ignora mayúsculas. Si coinciden varios fragmentos, gana el más largo y, en caso de empate, el primero de la lista.

El modo flotante del escritorio suspende las reglas. En tiling, una separación manual tiene prioridad sobre la regla de título, seguida por la de tipo de ventana y los valores predeterminados. Las ventanas modales, fijas o demasiado grandes para el área útil no se fuerzan a entrar en columnas. El ancho opcional del 5 al 95 % se aplica a columnas nuevas. Se conservan los anchos ajustados o restaurados y una columna única ocupa el área disponible.

El panel indica la clasificación de la ventana enfocada y el motivo. «Columnas» indica que la ventana es compatible. Solo se organiza al activar el escritorio. Las ventanas flotantes conservan su marco y quedan sin borde. Las ignoradas quedan fuera del diseño y del borde. En un escritorio activo se reintenta la detección de ventanas pendientes hasta tres veces.

Ajustes del Sistema, Calculadora, Photo Booth, Simulador, Compartir Pantalla y Remote Desktop flotan. Se filtran capas superpuestas y ventanas secundarias. La detección de vídeo flotante por título se limita a navegadores conocidos y títulos en español e inglés. El panel ofrece una estimación parcial sin permiso de Accesibilidad.

En Ardia, NativeColumns identifica las solicitudes de passkey de Bitwarden por su altura de 570 puntos y su ancho de 380, 480 o 600 puntos. La ventana flota si el título contiene «Bitwarden», es «Ardia» o todavía está vacío. Es una heurística y puede coincidir con otra ventana de esas dimensiones. La regla no guarda títulos ni consulta el contenido de la página.

Los mínimos de 13 aplicaciones se definen en Sources/Columns/Rules/AppSizeConstraints.swift. Para las demás se usan 400 × 250 puntos. Cada columna respeta el mínimo de sus ventanas, aunque una vecina quede parcialmente visible. Si una ventana no cabe ni sola, queda flotante.

Implementación propia basada en el comportamiento y las referencias de tamaño de [OmniWM](https://github.com/OmniNull/OmniWM/tree/6809f789b6cf1f2b65d12c9dcf09a26e11481f86/Sources/OmniWM/Core). Los Spaces y la pantalla completa siguen a cargo de macOS.

## Recuperación

Para restaurar varios escritorios, pulsa ⌥ ⇧ T en cada uno antes de salir. Las posiciones previas al primer cambio se guardan en `~/Library/Application Support/NativeColumns/frames.json` sin títulos ni contenido. Tras volver a abrir NativeColumns puedes usar ⌥ ⇧ T en un escritorio pendiente. Deben seguir abiertas las mismas ventanas en el mismo Space y proceso. Desminimiza las ventanas que quieras restaurar. Las apps pueden imponer tamaños mínimos o rechazar cambios de marco.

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

## Captura automática de passkeys en Ardia desde 0.48

Con el gestor abierto, ejecuta `"$ncwm" zorder auto show` para consultar las últimas tres capturas en memoria. La detección está activa inicialmente. `zorder auto clear` cancela la captura y borra el historial. `zorder auto off` también desactiva la detección hasta que uses `zorder auto on`. Solo se guarda la preferencia. Al reiniciar se pierden los informes.

- `enabled` indica la preferencia y `observing` si hay un observador de creación de ventanas de Ardia conectado. El gestor también comprueba las ventanas durante la clasificación habitual. No requiere iniciar una captura manual ni mantener una terminal abierta.
- `trigger=classification` indica que la ventana coincidió con la regla de passkey. `trigger=size` indica una coincidencia geométrica al abrir o activar Ardia, incluso en escritorios flotantes. Ninguna de las dos señales confirma la identidad de la extensión. Un cambio de dimensiones puede impedir la detección.
- Cada informe incluye hasta 64 eventos de NativeColumns relativos a Ardia de los tres segundos previos y hasta 15 segundos de observación desde la detección. Un panel nuevo termina la captura anterior. El orden previo a la detección no se reconstruye. `manager` contiene hasta 256 eventos, incluido el contexto anterior. `dropped` cuenta el exceso durante la captura y `errors` los sondeos fallidos. Los tiempos usan el mismo reloj monotónico. La ausencia de `end` indica que sigue en curso.
- Se comparan los cambios de presencia, orden y foco sin guardar títulos, URL, contenido de ventanas ni pulsaciones. El foco se consulta directamente en Accesibilidad. Si no se puede identificar la app activa, se omite `active` y se indica `focus=unavailable`.

## Orden de ventanas desde 0.47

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

## Rendimiento de navegación

Cuando una flecha desplaza las columnas desde Mail hacia otra aplicación, Mail conserva el foco de teclado hasta el final del movimiento. Así puede responder a las peticiones de posición antes de actualizar sus controles al perder el foco. Otra flecha toma como referencia el destino pendiente. Un clic cancela la activación pendiente. Con Instantáneo o Reducir movimiento, el cambio de foco es directo.

Al usar ⌥← y ⌥→ se reutilizan durante un máximo de 1.5 segundos las referencias de Accesibilidad y la distribución de las filas. Se comprueban los marcos actuales, la identidad del proceso y la pertenencia al Space. Los cambios de pantalla, permisos o ventanas invalidan la caché. Si falta una fila se recalcula el diseño. La animación conserva el enlace con la pantalla al cambiar de dirección y puede omitir un fotograma intermedio si llega tarde.

Tras 1.2 segundos de inactividad de las flechas horizontales, la app reemplaza el resumen local en `~/Library/Caches/NativeColumns-navigation.json`. No envía datos ni guarda títulos, identificadores de ventana o secuencias de teclas. Los tiempos resumen las últimas 256 muestras de cada tipo del proceso actual, en milisegundos. Los contadores son acumulativos desde que se abrió la app.

- `queueMs` estima la espera antes de atender el evento.
- `handlerMs` mide el trabajo síncrono del atajo, incluidas las flechas que llegan a un extremo.
- `firstPositionWriteMs` va del evento a la primera escritura de posición confirmada por Accesibilidad. No mide la presentación física de píxeles. Cambiar de foco sin mover ventanas no genera esa muestra.
- `finishedMs` cubre las transiciones con movimiento que llegan al final. Las redirigidas se cuentan en `retargets`.
- `cacheHits`, `arrowScans`, `focusConfirmations` y `skippedFrames` miden reutilización, inspecciones completas, confirmaciones del foco y fotogramas omitidos por sobrecarga.

## Pestañas por columna · Experimental

Con dos ventanas en columnas contiguas, enfoca la derecha y pulsa **⌥⇧←** para apilarlas si caben. Pulsa **⌃⌥T** para alternar entre filas (Fit) y pestañas en esa columna. También puedes usar **Mostrar como pestañas** o **Volver a filas** en el menú de NativeColumns. Las demás columnas conservan su distribución.

- Haz clic en una pestaña o pulsa **⌥↑ / ⌥↓** para cambiar de ventana. **⌥⇧↑ / ⌥⇧↓** cambia el orden.
- **⌥← / ⌥→** cambia de columna. Al regresar se selecciona la última pestaña activa.
- **⌃⌥T** recupera las proporciones de altura de Fit. Los ajustes individuales de altura solo funcionan en Fit.
- **⌥⇧T** sigue restaurando las ventanas del escritorio.

En la barra de menús, una columna con pestañas se representa como una sola ventana con una tira superior. La marca más intensa indica la pestaña seleccionada, incluso cuando el foco pasa a otra columna. Si hay muchas pestañas, la marca se desplaza sobre una línea continua. Al posar el puntero sobre el indicador se muestra la posición de la pestaña enfocada. Abre el menú y pulsa el icono de una pestaña en la miniatura para enfocarla. El pie de la miniatura indica la posición de la pestaña enfocada o de la que está bajo el puntero.

La barra usa 40 pt sobre la columna y aparece con dos o más ventanas. Si una ventana necesita más altura de la disponible tras reservar ese espacio, se rechaza la activación. La selección y el modo se guardan con la distribución mientras las ventanas mantengan su identidad.

Las ventanas comparten posición y tamaño. La seleccionada pasa al frente y las demás permanecen abiertas detrás. Una app translúcida puede dejar ver la ventana inferior y Mission Control puede mostrar cada ventana por separado. La barra desaparece durante el desplazamiento horizontal. Las alturas predefinidas y el desplazamiento vertical continuo siguen fuera del alcance de esta versión.

## Desarrollo

- `swift test` ejecuta los tests del motor y la recuperación.
- `swift run native-columns` muestra en terminal las columnas calculadas, sin mover nada.
- `swift run native-columns --watch` actualiza la vista previa al cambiar de Space. Ctrl+C finaliza la observación.
- `Scripts/package.sh` genera y firma localmente `.build/NativeColumns.app`. Una recompilación puede requerir renovar el permiso de Accesibilidad.
- `.build/NativeColumns.app/Contents/MacOS/NativeColumns --check-hotkeys` verifica la disponibilidad de los atajos con la app cerrada.

## Límites

Solo admite un monitor y Spaces normales. Usa símbolos privados de SkyLight para leer los Spaces y enviar ventanas, y una API privada para asociar IDs con elementos de Accesibilidad. El sistema puede cambiar esas interfaces. La vista previa filtra por tamaño, capa y pertenencia al escritorio. La app exige además ventanas estándar movibles y redimensionables. Excluye paneles flotantes, diálogos, ventanas minimizadas y superficies compartidas entre escritorios. Algunas aplicaciones limitan el desplazamiento fuera del monitor. La caché identifica ventanas abiertas por escritorio, ventana, proceso y fecha de inicio. Cerrar y volver a abrir una app cambia esa identidad. Para recuperar las posiciones originales tras un cierre inesperado, usa ⌥⇧T en el escritorio correspondiente, aunque aparezca como libre. Los atajos se identifican por posición física del teclado estadounidense. Cuando las filas no caben por sus tamaños mínimos, solo se presenta la fila activa de esa columna y se puede navegar entre ellas con ⌥↑ y ⌥↓.
