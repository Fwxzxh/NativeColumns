# Cambios de foco en NativeColumns 0.34

Prueba local del 17 de diciembre de 2026 en macOS 27.3. Se usó la compilación de producción de la etiqueta v0.34 con la corrección local del orden de columnas tras ausencias sucesivas.

## Activación de aplicaciones

Se abrieron tres aplicaciones temporales de AppKit con una ventana estándar cada una en el escritorio 1. Se alternó la activación de las dos aplicaciones de los extremos 60 veces, cada 460 ms. Las tres ventanas conservaron su orden y sus anchos de 1,262 puntos al terminar.

Los tiempos parten de la solicitud de activación. Se consultó la aplicación activa y la posición horizontal de la ventana en WindowServer con una pausa de 8 ms entre consultas. Las 60 activaciones alcanzaron el destino dentro de los 450 ms de observación por intento.

| Medida | Mediana | P95 | Mediana de los primeros 30 | Mediana de los últimos 30 |
|---|---:|---:|---:|---:|
| Aplicación activa | 18.3 ms | 25.2 ms | 18.3 ms | 18.2 ms |
| Desplazamiento superior a 1 punto | 62.3 ms | 76.9 ms | 61.7 ms | 64.6 ms |
| Llegada a 2 puntos o menos del destino | 216.4 ms | 229.7 ms | 216.0 ms | 216.7 ms |

La posición de destino se obtuvo de las columnas visibles antes de alternar el foco. El muestreo incluye el coste de consultar WindowServer y no mide la presentación de píxeles en pantalla.

## CPU y memoria

Se dividió el incremento del tiempo de CPU del proceso NativeColumns entre el tiempo transcurrido. Un 100 % equivale a un núcleo. Se consultó `ps` aproximadamente cada 450 ms.

| Intervalo | CPU media | Máximo de CPU observado en ps | Memoria residente máxima |
|---|---:|---:|---:|
| Reposo previo, 6 s | 0.62 % | 0.8 % | 21.3 MiB |
| Apertura, activaciones y cierre, 33.8 s | 13.01 % | 19.1 % | 44.5 MiB |
| Reposo posterior, 5 s | 0.59 % | 4.0 % | 44.3 MiB |

La CPU volvió al nivel inicial. Cinco segundos de reposo son insuficientes para evaluar la memoria a largo plazo.

## Comparación con perfiles anteriores

El [perfil 0.11](navigation-profile-0.11.md) registró un máximo de 14.5 % de CPU y unos 63 MiB residentes con Ardia y Ghostty. Cambiaron las aplicaciones, la cadencia y el método de activación. La diferencia entre máximos no permite atribuir una regresión a NativeColumns.

El [perfil 0.12](navigation-profile-0.12.md) midió atajos con el reloj interno de la aplicación. En la sesión de 0.34 previa a esta prueba había cuatro atajos con una mediana de procesamiento de 15.57 ms y tres transiciones con medianas de 24.19 ms hasta la primera escritura y 258.63 ms hasta terminar. La muestra es pequeña y está separada de las 60 activaciones externas. Para comparar versiones hace falta repetir la misma secuencia de atajos, aplicaciones y configuración de movimiento.
