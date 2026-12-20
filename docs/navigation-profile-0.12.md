# Navegación con NativeColumns 0.12

Prueba del 15 de diciembre de 2026 con Ardia y dos ventanas de Ghostty. El usuario alternó ⌥← y ⌥→ y confirmó que el resultado se sentía como esperaba. Se conservaron el estilo de animación y los atajos.

| Medida | Muestras | Mediana | Percentil 95 | Mediana inicial | Mediana final |
|---|---:|---:|---:|---:|---:|
| Espera del evento | 63 | 0.11 ms | 0.21 ms | 0.10 ms | 0.12 ms |
| Procesamiento del atajo | 63 | 21.99 ms | 43.10 ms | 17.52 ms | 29.42 ms |
| Primera escritura de posición | 52 | 24.98 ms | 51.19 ms | 22.20 ms | 32.35 ms |
| Transición completada | 31 | 247.77 ms | 296.76 ms | 244.43 ms | 250.86 ms |

Se reutilizó la caché 51 veces y se hicieron 12 inspecciones completas. Se reconocieron 61 confirmaciones de foco. El contador de redirecciones o cancelaciones llegó a 22. Se omitieron 498 actualizaciones intermedias por falta de tiempo en el fotograma. No se midió la presentación de píxeles en pantalla ni se contó cada fotograma efectivamente presentado.

La cola de entrada se mantuvo corta, aunque aumentó la mediana de tiempo hasta la primera escritura en la segunda mitad. Las métricas agrupan recorridos y destinos diferentes. La versión 0.11 no recogía estos mismos tiempos, por lo que su [perfil anterior](navigation-profile-0.11.md) no permite calcular un porcentaje de mejora de latencia.

Para repetir la medición usa el mismo escritorio, las mismas aplicaciones y el mismo estilo. Inicia una sesión nueva del gestor para reiniciar los contadores. Tras la última flecha espera dos segundos y consulta el resumen indicado en la [guía de movimiento](movimiento.md#rendimiento-de-navegación).
