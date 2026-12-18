# NativeColumns 0.37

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

## Centro de control

| Interacción en la barra de menús | Acción |
|---|---|
| Clic | Abrir o cerrar el centro de control |
| Clic derecho o ⌃ + clic | Abrir Configuración |
| ⌥ + clic | Alternar tiling y flotante en el escritorio actual |

En tiling, la distribución **Adaptable** usa entre 24 y 64 pt según las proporciones de las columnas y el área útil de la pantalla. Muestra hasta ocho columnas y tres filas por columna alrededor del foco. La celda rellena identifica la ventana enfocada. Cuando parte de la distribución queda fuera de pantalla, la línea inferior marca el tramo visible. El panel mide entre 332 y 400 pt. Su miniatura usa la misma referencia y permite desplazarse por toda la distribución.

El indicador se desliza en la dirección del cambio de escritorio y hace un fundido al cambiar de modo o reorganizar columnas. Cambiar solo el foco actualiza la marca al instante. Las transiciones usan las curvas del borde y la velocidad configurada. Se desactivan con Instantáneo o Reducir movimiento de macOS.

En **General → Barra de menús** puedes elegir **Compacta** para volver al icono de 22 pt y hasta tres columnas, u ocultar el número del escritorio. Dos rectángulos superpuestos indican modo flotante y un triángulo de alerta indica que falta Accesibilidad.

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

## Rendimiento de navegación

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
