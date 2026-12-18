---
name: nativecolumns
description: Configura y diagnostica NativeColumns en macOS. Úsala para gestionar columnas y márgenes, observar el foco y los escritorios, medir CPU y latencia o probar restauración y traslados.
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
