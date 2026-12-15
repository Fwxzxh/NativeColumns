# Alternar el foco en NativeColumns 0.11

Prueba local del 15 de diciembre de 2026 con Ardia y dos terminales Ghostty en un Space. El usuario percibió retraso al alternar ⌥← y ⌥→. Se tomaron muestras del proceso durante 35 segundos con un intervalo solicitado de 5 ms. La prueba incluyó tiempo de inactividad. Las muestras indican dónde se encontraba el hilo, incluidas las esperas. No cuentan llamadas ni fotogramas perdidos.

## Resultado

Se encontraron 317 muestras del hilo principal dentro de ScrollAnimation.tick, sumando las dos rutas del perfil.

| Operación | Muestras |
|---|---:|
| Cambiar la posición mediante Accesibilidad | 173 |
| Comprobar el Space de la ventana y el estado de la app | 109 |
| Leer el Space activo | 33 |
| Otros puntos del método | 2 |

Las pilas de las escrituras de posición muestran esperas en mach_msg. La inspección de ventanas de Manager.run también ocurre en el hilo principal por cada flecha. Las notificaciones de foco pueden iniciar otra inspección. El proceso alcanzó 14.5 % de CPU en las lecturas de ps. La memoria residente se estabilizó cerca de 63 MiB durante la prueba. En una comprobación posterior la CPU bajó a 0 %. Este intervalo no permite excluir problemas de memoria a largo plazo.

En una prueba aparte de solo lectura con las mismas tres ventanas se alternó el orden de ambas estrategias durante 200 iteraciones tras 20 de calentamiento. Consultar tres pertenencias a Spaces por separado costó 62.1 µs de mediana frente a 20.8 µs en conjunto. La consulta conjunta devolvió el mismo resultado al añadir un identificador inexistente. No sirve por sí sola como validación individual. Estas cifras corresponden únicamente a esa consulta, fuera de la prueba de estrés.

## Hipótesis y validación pendiente

El hilo principal comparte la entrada, la inspección de ventanas y la animación. La espera síncrona en otras aplicaciones puede retrasar las flechas. El perfil no mide cuánto tarda una pulsación en llegar a la pantalla ni demuestra que crezca una cola.

1. Medir tiempo de recepción de cada evento de navegación, primer desplazamiento y final de transición sin registrar contenido. Comparar medianas y percentiles 95 al principio y al final de la prueba.
2. Probar reutilizar los elementos de Accesibilidad entre flechas, con marcos actualizados e invalidación al cambiar ventanas, permisos, pantalla o Space. Evitar otra inspección cuando la notificación solo confirma el foco solicitado.
3. Si el siguiente fotograma ya está disponible, omitir posiciones intermedias obsoletas. Conservar cada comando de navegación y garantizar el destino final. Verificar que ninguna ventana se mueva en otro Space.
4. Repetir con animación instantánea y nativa para distinguir el coste del foco del coste de animar. Probar también un cambio de dirección, el cierre de una terminal y un cambio de Space durante el movimiento.
