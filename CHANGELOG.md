# Historial de NativeColumns

## 0.64 · 2026-12-19

- La miniatura de la barra de menús anima el foco y la pestaña seleccionada. Los cambios rápidos continúan desde la posición visible.
- El indicador inferior sigue el desplazamiento de las ventanas. Se pueden ajustar los tiempos y la curva en caliente con `focusMS`, `viewportMS` y `focusCurve`.

## 0.63 · 2026-12-19

- GitHub Actions ejecuta las pruebas de Swift y de la CLI en macOS, compila en Release y comprueba el paquete con firma ad hoc. El ZIP de prueba se conserva siete días.
- El empaquetado local conserva la firma estable y su ruta habitual.

## 0.62 · 2026-12-19

- Al cerrar la pestaña seleccionada, se conserva la vecina si macOS aún no indica un foco válido. Se descartan acciones de paneles obsoletos y retornos de foco de cambios de escritorio anteriores.
- Al terminar un proceso, se limpian sus excepciones flotantes por PID y fecha de inicio.

## 0.61 · 2026-12-19

- Edición de los 32 atajos de la app desde Ajustes, CLI y MCP. Se comprueban conflictos antes de liberar la combinación anterior.

## 0.60 · 2026-12-19

- Ajustes persistentes de apariencia y animación en caliente mediante CLI y MCP, con validación del conjunto y consultas en modo de solo lectura.

## 0.59.17 · 2026-12-19

- La miniatura empieza con un margen de 140 ms en lugar de 160 ms. Se mantienen las curvas y el giro del número.

## 0.59.16 · 2026-12-19

- El margen de inicio de la miniatura tras la llegada prevista del escritorio baja de 220 a 160 ms. Se mantienen la curva y el giro del número.

## 0.59.15 · 2026-12-19

- La miniatura calcula la barra inferior antes del deslizamiento. El recorrido arranca más rápido y dedica más tiempo al frenado, sin cambiar el giro del número.

## 0.59.14 · 2026-12-19

- La miniatura recorre todo su ancho en 340 ms. El escritorio anterior sale por el lado opuesto y el número conserva su giro independiente.

## 0.59.13 · 2026-12-19

- La miniatura espera 60 ms más. El número gira hacia arriba al avanzar y hacia abajo al retroceder, dentro de su propio espacio.

## 0.59.12 · 2026-12-19

- El frenado de la barra espera la señal de cambio de escritorio y el número cambia al completar el recorrido.

## 0.59.11 · 2026-12-19

- La barra reserva un frenado corto para cuando Mission Control vuelve a mostrar actualizaciones en vivo. El número y las columnas se mueven juntos dentro del indicador nativo.

## 0.59.10 · 2026-12-19

- El número y la miniatura frenan juntos hasta 60 ms después de la llegada prevista del escritorio. El recorrido se adapta al ancho disponible y alcanza 24 pt.

## 0.59.9 · 2026-12-19

- La barra ajusta el frenado a la llegada estimada de Mission Control con atajos numerados. Al navegar por gestos, actualiza el destino confirmado sin un segundo desplazamiento.

## 0.59.8 · 2026-12-19

- Al confirmar el escritorio, el indicador muestra solo la desaceleración final de 180 ms. Se anima una sola miniatura del destino y se conserva el ancho de la barra.

## 0.59.7 · 2026-12-19

- La barra inicia el deslizamiento al confirmar el escritorio activo con macOS. Se retiran la escucha de atajos y el retraso de 120 ms. Se mantienen el ancho fijo y la duración de 300 ms en estilo nativo a velocidad normal.

## 0.59.6 · 2026-12-19

- El deslizamiento de la barra empieza 120 ms después de anticipar un atajo numerado. Los gestos y las inversiones en curso mantienen el inicio inmediato.

## 0.59.5 · 2026-12-19

- La barra reserva un ancho estable al cambiar entre escritorios. Anticipa los atajos numerados de Mission Control cuando están disponibles y comprueba el escritorio real para corregir saltos cancelados.

## 0.59.4 · 2026-12-19

- El deslizamiento horizontal de la barra dura 300 ms en estilo nativo a velocidad normal. La barra obtiene el identificador y el número de escritorio en una sola consulta a WindowServer.

## 0.59.3 · 2026-12-19

- La barra se desplaza desde los primeros fotogramas. Si el mismo escritorio actualiza su distribución durante el recorrido, el botón conserva el ancho y la miniatura en movimiento hasta mostrar el estado más reciente al terminar.

## 0.59.2 · 2026-12-19

- La barra usa el deslizamiento directo de la variante B del laboratorio. El número y la miniatura viajan juntos en horizontal, con tamaño y opacidad constantes. La variante A sigue disponible en el laboratorio.

## 0.59.1 · 2026-12-19

- El número recorre una distancia menor en 390 ms con una entrada suave y un frenado progresivo. El límite de la animación sigue el rectángulo del texto de macOS para conservar el borde de la última columna.

## 0.59 · 2026-12-19

- El número del escritorio se desplaza verticalmente y la miniatura horizontalmente. Cada uno conserva su posición al invertir el sentido del cambio.
- General → Barra de menús incluye un laboratorio para comparar dos animaciones con escritorios simulados, ajustar tiempos y probar cambios rápidos.

## 0.58.7 · 2026-12-19

- Las miniaturas animadas mantienen la misma orientación que el botón en reposo. La barra que indica la porción visible del escritorio permanece debajo de las columnas durante la transición.

## 0.58.6 · 2026-12-19

- La barra reserva el ancho del botón sin dibujar la miniatura ni el número de destino debajo de la animación. Ambos reaparecen al terminar el desplazamiento.

## 0.58.5 · 2026-12-19

- Al cambiar de escritorio, la miniatura saliente se reduce y atenúa mientras la nueva entra y frena suavemente. Si cambias otra vez durante el recorrido, la animación continúa desde las posiciones visibles.
- Se conservan los 350 ms del estilo nativo a velocidad normal y el inicio sincronizado con el cambio de escritorio.

## 0.58.4 · 2026-12-19

- La barra muestra una miniatura de las ventanas flotantes con su posición, orden y foco. El marco punteado distingue los escritorios vacíos.
- El desplazamiento arranca al detectar el cambio de escritorio y dura 350 ms en estilo nativo y 380 ms en suave a velocidad normal.

## 0.58.3 · 2026-12-19

- La barra inicia el desplazamiento al detectar el escritorio de destino sin esperar al análisis de ventanas. Mientras llega la distribución en vivo puede mostrar brevemente la última miniatura guardada.

## 0.58.2 · 2026-12-19

- Al entrar a un escritorio flotante, el símbolo conserva el ancho del diagrama anterior y se desplaza con aceleración y frenado suaves.

- La transición del indicador comienza antes y mantiene su duración al alternar entre diagramas de distintos anchos. La compilación de depuración incluye una vista previa temporal con `--preview-menu`.

## 0.58.1 · 2026-12-19

- La barra de menús vuelve a usar la transición nativa de Core Animation para desplazar la miniatura y el número juntos en el sentido de Mission Control.

## 0.58 · 2026-12-19

- La miniatura de la barra de menús se desliza según el orden de Mission Control. Los cambios de foco y distribución durante el salto actualizan el destino sin interrumpir la animación.

## 0.57 · 2026-12-19

- Prueba de búsqueda de ventanas por WindowServer, Accesibilidad y MCP. Compara los identificadores, la latencia, las consultas y el tamaño de las respuestas.
- El borde de foco se coloca inmediatamente encima de su ventana para que los vídeos PiP y los diálogos superpuestos puedan cubrirlo.

## 0.56 · 2026-12-18

- Sesiones opcionales de CLI y MCP para recuperar el escritorio, la ventana y la pestaña originales al terminar una tarea. La navegación comprueba cambios de foco y actividad de entrada antes de continuar.

## 0.55 · 2026-12-18

- `context` en CLI y MCP resume el escritorio actual y busca varias apps en una sola consulta de solo lectura. Incluye límites y recuento de coincidencias sin títulos ni geometría.

## 0.54 · 2026-12-18

- `ensure_visible` en MCP y `ensure-visible` en la CLI verifican foco, estabilidad y un punto visible mediante Accesibilidad. Disponibles en modo de navegación.

## 0.53 · 2026-12-18

- Integración con T3 Code y prueba de navegación con el SDK de MCP.
- Respuestas estructuradas para clientes compatibles, conservando el JSON de texto.

## 0.52 · 2026-12-18

- Pruebas de integración del servidor local, latencia de consultas y navegación por Accesibilidad.

## 0.51 · 2026-12-18

- Servidor MCP local por stdio con seis herramientas y modo de solo lectura.

## 0.50 · 2026-12-18

- Identificadores de Accesibilidad para escritorios, columnas, ventanas, pestañas y búsqueda.

## 0.49 · 2026-12-18

- Navegador de ventanas con ⌃⌥Espacio, búsqueda global y activación desde la CLI o el menú.

## 0.48 · 2026-12-18

- El diagnóstico consulta el foco de Accesibilidad en cada muestra para seguir los cambios de aplicación durante capturas largas.
- Capturas automáticas en memoria de posibles paneles de passkey de Ardia y comandos `zorder auto show|clear|on|off`.

## 0.47 · 2026-12-18

- `zorder show` y `zorder watch` permiten contrastar el orden de ventanas de una app con el foco y las acciones de NativeColumns sin guardar títulos ni contenido.

## 0.46 · 2026-12-17

- El movimiento asíncrono limita la ventaja respecto a las posiciones confirmadas a 112 puntos lógicos. La telemetría cuenta los ciclos limitados con `leadLimitedFrames`.

## 0.45 · 2026-12-17

- Modo asíncrono experimental para desplazamientos horizontales, seleccionable en Apariencia o con `motion async`. Cada proceso avanza a su ritmo, sin acumular posiciones intermedias.
- Telemetría de ciclos asíncronos y propuestas omitidas por proceso ocupado.

## 0.44 · 2026-12-17

- Foco por aplicación, ID, columna, fila o pestaña. Navegación relativa y cambio de escritorio mediante los atajos habilitados de Mission Control.
- `wait --settled` compara el foco y los marcos de WindowServer con el estado del gestor.

## 0.43 · 2026-12-17

- `overview` y `find` reúnen escritorios, columnas, pestañas y ventanas con visibilidad estimada y puntos interiores en pantalla.

## 0.42 · 2026-12-17

- Modo experimental `adaptive` con prioridad direccional y ajuste según la latencia de cada proceso.
- Medición de la profundidad y la duración estimada de los solapamientos.

## 0.41 · 2026-12-17

- Movimiento paralelo experimental entre procesos durante la navegación horizontal. Se activa en Ajustes o mediante `motion parallel`. El modo predeterminado sigue siendo `serial`.
- La telemetría identifica el modo de cada ciclo y cuenta los ciclos paralelos.

## 0.40 · 2026-12-17

- Telemetría local de animaciones por aplicación y ciclo de pantalla. La CLI consulta y reinicia el historial en memoria con `telemetry show`, `frames` y `reset`.
- `telemetry sample` mide huecos y superposiciones transitorias entre columnas desde la CLI.

## 0.39 · 2026-12-17

- Al navegar desde Mail a otra app con desplazamiento animado, NativeColumns termina de mover las columnas antes de activar el destino. Si ya está visible y no se necesita animación, cambia el foco de inmediato.
- Las flechas consecutivas parten de la selección pendiente. Un clic, un cambio de escritorio o una nueva selección cancelan la activación anterior.

## 0.38 · 2026-12-17

- La CLI permite enfocar, separar, reincorporar y enviar ventanas por ID a otro escritorio.
- Agrupación en pestañas o filas, separación, intercambio, anchos, parejas proporcionales y equilibrio. Las ediciones en escritorios inactivos se guardan hasta visitarlos.
- Enviar una ventana de segundo plano conserva la selección de las demás pestañas.

## 0.37 · 2026-12-17

- `layout show --space N` y `windows list --space N` consultan otro escritorio sin activarlo. La salida indica el número de Mission Control, la procedencia de la distribución y el último foco guardado si sigue disponible.

## 0.36 · 2026-12-17

- La CLI y la skill permiten identificar apps, consultar la distribución en vivo y diagnosticar la ventana enfocada o una ventana por ID.
- Alta, edición y eliminación de reglas por UUID con validación y recarga del panel. Las reglas pueden partir de la ventana enfocada.
- Captura de aperturas con filtro por aplicación, límite de tiempo y títulos opcionales.

## 0.35 · 2026-12-17

- Nueva sección Reglas para crear, editar y eliminar reglas desde la ventana enfocada. Permite elegir flotante o columnas y un ancho inicial opcional.
- Las reglas distinguen ventanas normales, diálogos, solicitudes de Bitwarden en Ardia y fragmentos de título. El panel indica qué criterio se aplicó.
- Las ventanas que se minimizan u ocultan sucesivamente recuperan su orden, ancho y pestañas al volver por separado.
- En macOS 27, NativeColumns abre Mission Control y arrastra la miniatura de la ventana al destino. El puntero se mueve durante unos segundos. La distribución guardada se actualiza tras confirmar el traslado.
- La CLI y la skill incorporan diagnósticos JSON para observar ventanas, medir CPU y memoria, consultar latencias y probar la restauración y el traslado de una ventana temporal.

## 0.34 · 2026-12-17

- El foco puede volver durante la animación de cierre cuando Accesibilidad confirma que la app ya no tiene ventanas ni foco. Se vuelve a comprobar el escritorio, el destino y la interacción antes de activarlo.
- El desplazamiento al abrir y cerrar ventanas conserva el sentido del movimiento al aplicar las posiciones de las columnas.
- Una ventana minimizada u oculta que sigue registrada en WindowServer puede recuperar su columna después de 15 segundos. Se conservan hasta 32 referencias temporales en memoria y se valida la identidad de cada ventana antes de reincorporarla.

## 0.33 · 2026-12-16

- NativeColumns deja flotantes las solicitudes de passkey de Bitwarden en Ardia que coinciden con el tamaño del panel y tienen un título compatible o aún no disponible.

## 0.32 · 2026-12-16

- Al abrir una ventana enfocada a la derecha, su entrada sigue el borde de la columna que se desplaza o se estrecha para darle espacio. Usa la curva y la velocidad de desplazamiento configuradas.
- Si ya hay espacio, el estilo es instantáneo o macOS tiene activado Reducir movimiento, la ventana se coloca directamente.

## 0.31 · 2026-12-16

- La primera ventana de una aplicación recibe prioridad al aparecer. NativeColumns consulta los atributos de Accesibilidad en grupo y prepara los títulos e iconos de las pestañas después de solicitar la posición de la nueva ventana.

## 0.30 · 2026-12-16

- Al cerrar la ventana activa, el foco puede volver a la anterior mientras se confirma la distribución del escritorio.
- Las ausencias temporales consecutivas conservan referencias independientes durante 15 segundos para recuperar el orden y el ancho.

## 0.29 · 2026-12-16

- Recuperación del foco al cerrar la última ventana de una app que sigue activa. Cada escritorio guarda su historial de ventanas recientes y comprueba la identidad antes de reutilizarlo.
- Se respeta el foco de ventanas flotantes y diálogos. Un cambio de escritorio o un nuevo clic cancela la recuperación pendiente.

## 0.28 · 2026-12-16

- La ventana recién enfocada de una app nueva se observa desde la activación. Se solicita su posición final en cuanto está disponible y se reserva la animación para las ventanas existentes.
- Las aperturas con foco crean una columna junto al foco anterior. Se mantienen los grupos y el orden relativo de las demás columnas.
- Al reintentar una lectura parcial durante un cierre en el mismo escritorio se conserva la transición.

## 0.27 · 2026-12-16

- Al abrir o cerrar una ventana, las demás ajustan su posición y tamaño con el estilo y la velocidad elegidos. Se conservan los márgenes entre filas durante la transición.
- Cuando WindowServer confirma el cierre en el mismo escritorio, las ventanas restantes pueden ocupar el espacio sin esperar los 0.6 s de protección para cambios de escritorio.

## 0.26 · 2026-12-16

- Al cambiar de escritorio, se cancelan las sincronizaciones anteriores. Si faltan ventanas conocidas, NativeColumns espera 0.6 s de ausencia estable antes de reorganizar la distribución. Las lecturas completas se aplican de inmediato.
- Una copia temporal por escritorio permite recuperar durante 15 s la posición y el ancho de las ventanas que reaparecen con la misma identidad. Se excluyen las ventanas separadas manualmente.

## 0.25 · 2026-12-16

- La miniatura del centro de control deja 8 pt entre las pestañas y su ventana. La selección se resalta dentro de la tira y el pie muestra la posición de la pestaña.
- Se ajustaron los contornos, el contraste y el indicador de la parte visible de la distribución.

## 0.24 · 2026-12-16

- El indicador de la barra de menús distingue las columnas de pestañas de las filas de Fit en los modos Adaptable y Compacto.
- La miniatura permite elegir cada pestaña por su icono. La descripción accesible indica la posición de la pestaña enfocada.

## 0.23 · 2026-12-16

- Pestañas experimentales por columna con ⌃⌥T o desde el menú. Barra con iconos, títulos para distinguir ventanas de una app, selección animada y compatibilidad con Reducir movimiento.
- Selección por clic o ⌥↑ / ⌥↓. Al volver a filas se recuperan las proporciones. Los escritorios existentes siguen en su modo anterior.

## 0.22 · 2026-12-15

- Márgenes con vista previa de tres ventanas, controles deslizantes y ajuste de 1 pt. Arrastrar actualiza la vista previa y soltar aplica el cambio.
- Opción para vincular los cuatro bordes sin modificar la separación entre ventanas.

## 0.21 · 2026-12-15

- El indicador adaptable mide de 24 a 64 pt según las proporciones de la distribución y la pantalla. El panel mide de 332 a 400 pt.
- El indicador se desliza al cambiar de escritorio y hace un fundido al cambiar de distribución. Respeta el estilo, la velocidad y Reducir movimiento.

## 0.20 · 2026-12-15

- Indicador de ancho adaptable con hasta ocho columnas y una línea que marca la porción visible del escritorio. Se conserva la opción compacta.
- Centro de control de 480 pt en tiling. La miniatura conserva las proporciones medidas salvo cuando debe garantizar un tamaño mínimo de interacción.

## 0.19 · 2026-12-15

- Icono dinámico con distribución, foco y número de escritorio configurable.
- Centro de control con miniatura interactiva de columnas y pilas, lista de ventanas flotantes y acciones rápidas.
- Clic derecho para configurar y ⌥ + clic para alternar el modo del escritorio. Se conserva ⌃⌥, para abrir los ajustes.

## 0.18 · 2026-12-15

- Entrada del borde con variaciones breves de opacidad, grosor y color. Al navegar rápidamente se atenúa el efecto.
- Control independiente en Apariencia para desactivar la animación del borde.
- Menor espera al cambiar de aplicación dentro de un escritorio.

## 0.17 · 2026-12-15

- Borde de foco adaptativo con lectura de las cuatro esquinas y caché por ventana, proceso y tamaño.
- Nuevos controles de radio automático o manual, curvatura continua o circular y separación exterior.
- Al tocar un límite de pantalla, el contorno mantiene su posición exterior en los lados visibles.

## 0.16 · 2026-12-15

- Traslado de la ventana enfocada a un escritorio normal, con comprobación de pertenencia antes de actualizar la caché.
- Nueva vista de atajos con combinaciones agrupadas por función, envíos opcionales y una sección de Mission Control de solo lectura.
- Detección de conflictos con atajos reservados y controles individuales de envío. Los atajos ocupados se omiten de forma independiente.

## 0.15 · 2026-12-15

- ⌥⇧Espacio guarda una referencia por ventana. Al volver a tiling recupera la posición entre vecinas, el ancho de columna, la proporción de altura y el desplazamiento cuando el espacio lo permite.
- Al separar de nuevo una ventana se recuperan la posición y el tamaño que tenía en flotante.
- El panel incluye General, Escritorios, Márgenes, Apariencia, Atajos y Permisos. General permite alternar la ventana enfocada. Márgenes incluye una vista previa.
- Se añadieron cinco pruebas sobre restauración individual, incluidas ventanas separadas en distinto orden e identificadores reutilizados por otro proceso.

## 0.14 · Base del repositorio

La primera importación recoge el trabajo local previo. La etiqueta `v0.14` identifica esta base.

- Escritorios nativos con modos persistentes y estado en la barra de menús. Caché de la distribución del escritorio completo y restauración de los marcos anteriores.
- Columnas desplazables, pilas, proporciones, ancho completo, foco y atajos para agrupar o reordenar.
- Interpolación, recuperación de animaciones interrumpidas y reutilización de geometría para navegación rápida. Se conservan los perfiles de [0.11](docs/navigation-profile-0.11.md) y [0.12](docs/navigation-profile-0.12.md).
- Reglas de exclusión, tamaños mínimos, borde de foco y panel de permisos con icono arrastrable.
- Márgenes editables, interfaz de comandos JSON y skill local para agentes.
