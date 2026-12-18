# Traslado de ventanas en macOS 27.3

## Corrección verificada el 17 de diciembre de 2026

NativeColumns usa la vista de Mission Control en macOS 27. El gestor identifica la miniatura por su atributo `wid`, comprueba el propietario y el marco de WindowServer y localiza el destino por el orden horizontal de los escritorios. La posición de cada escritorio en el árbol de Accesibilidad de WindowManager representa su centro. La barra se expande durante el arrastre. El gestor sigue su geometría y espera a que se confirme el traslado antes de cerrar la vista o devolver el puntero. Si la pertenencia al destino no se confirma, se conserva la distribución guardada.

| Prueba | Destino | Resultado |
|---|---|---|
| Panel con NcC, una aplicación independiente | 1 → 2, flotante | Confirmado por el gestor y por un observador externo |
| Panel con NcC | 1 → 3, columnas | Confirmado por el gestor y por un observador externo |
| CLI con ventana temporal | 1 → 2 | Ocho lecturas en destino, 2.415 s |
| CLI con ventana temporal | 1 → 3 | Ocho lecturas en destino, 2.497 s |

El escritorio 1 permaneció activo. Los tiempos de la CLI incluyen la verificación. La prueba del panel usó los botones de envío. Los atajos globales comparten la ruta del gestor y quedan pendientes de validación física.

Referencias para la compatibilidad con macOS 27. El [informe de Hammerspoon](https://github.com/Hammerspoon/hammerspoon/issues/3897) describe el cambio del árbol de Accesibilidad. [Spaceballs](https://github.com/moltenbits/spaceballs/blob/main/Sources/SpaceballsCore/MissionControlAX.swift) documenta las coordenadas de las miniaturas y [la confirmación de la llegada](https://github.com/moltenbits/spaceballs/blob/main/Sources/SpaceballsCore/MissionControlDropVerifier.swift).

## Diagnóstico anterior a la corrección

El 17 de diciembre de 2026 se reprodujo el fallo desde NativeColumns 0.34 con la corrección local de restauración de columnas. El escritorio 1 estaba en modo columnas y el 2 en modo flotante. El monitor de prueba consultó la pertenencia de una única ventana de AppKit a los escritorios de Mission Control cada 100 ms.

## Reproducción desde la app instalada

1. Abrir una ventana temporal estándar y comprobar en General que figura como la ventana enfocada en columnas.
2. Elegir **Atajos → Enviar ventana → Escritorio siguiente**.
3. Comprobar si la ventana pertenece exclusivamente al escritorio 2 y si el escritorio 1 permanece activo.

El panel mostró «Enviando al escritorio 2…» y luego «No se pudo confirmar el destino. Comprueba Mission Control.». La ventana permaneció en el escritorio 1 hasta el cierre. La prueba usó el botón del panel. El atajo global queda sin verificar.

## Diagnóstico

En esta versión, `NCRequestMove` devuelve verdadero si pudo crear la operación y solicitar su ejecución sin una excepción. `Manager.confirmMove` consulta el destino de inmediato y hasta 12 veces más a intervalos de 80 ms. Solo actualiza el registro de la distribución cuando confirma la pertenencia al destino.

En dos ensayos independientes, la propia app de prueba solicitó el mismo traslado con el código de SpaceBridge. Uno conservó la liberación original y el otro mantuvo viva la operación durante cinco segundos. Ambos devolvieron verdadero. En los seis segundos posteriores a la solicitud, la ventana permaneció en el escritorio 1 hasta su cierre. La demora adicional y la retención de la operación no bastaron para corregir el fallo.

Se repitió el envío desde el panel eligiendo directamente el escritorio 3, también en modo columnas. El panel mostró el mismo error y la ventana siguió en el escritorio 1 hasta su cierre. El fallo se reprodujo con ambos modos de destino.

La operación privada anterior sigue disponible pero no trasladó las ventanas de otra aplicación en este equipo. Se conserva para versiones anteriores a macOS 27. Las pruebas no requirieron modificar SIP.
