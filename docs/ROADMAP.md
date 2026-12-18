# Estado del proyecto

El [historial](../CHANGELOG.md) enumera lo entregado. La prioridad es que el cambio de foco y de modo sea predecible en los escritorios nativos. Estas tareas son propuestas abiertas.

## Estabilidad y experiencia de uso

- [x] Verificar el retorno de foco y la colocación con distintas apps al cerrar, minimizar, ocultar y restaurar.
- [x] Probar cambios rápidos de Space y foco en Mission Control, además de las simulaciones del motor.
- [ ] Verificar con el teclado físico los atajos de traslado al escritorio anterior y siguiente. El envío desde el panel y la CLI se comprobó en macOS 27.3.
- [ ] Comprobar la regla actual de Bitwarden cuando Ardia vuelva a solicitar una passkey.

## TODO · Reglas configurables (pendiente)

- [ ] Definir reglas por aplicación con modo flotante, tiling y ancho inicial opcional.
- [ ] Permitir excepciones por ventana o tipo de diálogo, como las solicitudes de Bitwarden en Ardia.
- [ ] Crear, editar y eliminar reglas desde la ventana enfocada en el panel.
- [ ] Explicar qué regla ganó y cómo interactúa con las excepciones manuales y el modo del escritorio.
- [ ] Guardar y aplicar los cambios sin recompilar. Probar ventanas normales y auxiliares de la misma app.

## Pestañas por columna

- [ ] Validar ⌘Tab, el Dock, Mission Control y cambios de Space con varias columnas de pestañas en aplicaciones reales.
- [ ] Evaluar la transparencia de Ghostty sobre otra ventana sin minimizarla ni ocultar la aplicación.
- [ ] Probar los mínimos de altura al cambiar la resolución y el tamaño del Dock.

## Fiabilidad

- [ ] Probar cierres, minimización, ventanas ocultas y cambios rápidos entre Spaces mientras una ventana está separada. Verificar que ninguna ventana quede fuera de alcance.
- [ ] Limpiar automáticamente las entradas de procesos terminados sin eliminar referencias de ventanas ocultas o de otros escritorios.
- [ ] Probar la combinación de tamaños mínimos, pilas y márgenes extremos. Avisar cuando una app rechace su nuevo tamaño.
- [ ] Detectar fallos al guardar y mostrar una explicación y una opción de recuperación en el panel.
- [ ] Comparar latencia y uso de CPU con los perfiles anteriores en sesiones largas de cambios de foco.

## Instalación y mantenimiento

- [x] [Firma estable por Mac](SIGNING.md) y continuidad de Accesibilidad comprobada con dos compilaciones distintas.
- [ ] Automatizar compilación y pruebas en macOS al configurar un repositorio remoto.
- [ ] Añadir pruebas de integración con ventanas de prueba y capturas reproducibles de las seis secciones.
- [ ] Definir licencia y revisar atribuciones antes de distribuir una versión pública.

## Funciones por evaluar

- [ ] Definir el comportamiento al conectar o retirar un segundo monitor.
- [ ] Permitir personalizar atajos y mostrar conflictos individuales.
- [ ] Exponer apariencia y movimiento a través de la interfaz de comandos y la skill.
- [ ] Evaluar la restauración tras reabrir apps sin confundir documentos distintos.
