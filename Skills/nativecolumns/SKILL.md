---
name: nativecolumns
description: Consulta y modifica NativeColumns en macOS. Úsala para gestionar tiling o flotante por escritorio nativo, comprobar el modo actual o ajustar márgenes y separación entre ventanas.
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
