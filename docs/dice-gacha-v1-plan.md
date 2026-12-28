# Dice Gacha — Plan de implementación V1

Estado: desarrollo aislado en GEO ARMY V2. Documento de coordinación, no evidencia de implementación ni autorización para abrir el sistema.

## Alcance

- Tablero de aventura original de calidad visual de videojuego, sin combate, HP, armas ni curación.
- Un escenario por temporada mensual, 80 casillas de avance y punto de inicio.
- El sitio muestra el personaje, posición y trayectoria del jugador autenticado; un mismo escenario compartido con progreso individual.
- La tirada se origina exclusivamente en el canje de Twitch: una tirada válida por stream, como máximo una al día, sin acumulación ni compras adicionales. El dado tiene seis caras.
- OBS muestra nombre, animación del dado y resultado, sin mostrar todo el mapa.
- El backend resuelve una sola tirada y publica el resultado canónico; el navegador nunca determina un movimiento ni acredita un premio.
- Cambiar de zona dentro del mismo escenario no implica cambiar de ambientación. Bloqueos temporales semanales y conservación de movimiento sobrante: propuesta por validar.

## Distribución candidata

65 casillas ordinarias, 10 eventos/desafíos sencillos, 5 posibilidades de premio. Cofres propuestos en 15, 30, 45, 60 y 80; probabilidades candidatas 10%, 10%, 15%, 15%, 25%. No se garantiza una victoria. Cantidades, moneda, reglas exactas de activación (cruce o caída), disposición y desafíos pendientes de aprobación. Ningún premio real habilitado en V2.

## Contrato técnico propuesto

Separar catálogo versionado del mapa, estado individual por ID estable de Twitch, recepción/deduplicación durable del identificador del canje, resolución única, y entrega de eventos con cursor monotónico al overlay. El perfil autenticado accede exclusivamente a su estado. La vista de OBS es de solo lectura mediante capacidad revocable; no contiene credenciales administrativas. El canje repetido, reconexión o recarga web jamás vuelve a tirar ni acredita por segunda vez. Si OBS no está visible, el progreso ya confirmado sigue válido. No reutilizar la RPC de pérdidas ni afectar saldos en ausencia de premio.

Antes de definir rutas finales, validar la infraestructura Twitch EventSub/Helix, proxy y servicios existentes del VPS. No introducir cargos de Supabase, proyectos adicionales, procesos recurrentes o dependencias económicas sin autorización específica. Elegir transporte de eventos según medición real, manteniendo compatibilidad con OBS Browser Source.

## Plan de pruebas

- Catálogo: 80 casillas alcanzables y ordenadas, cinco cofres, rutas sin ambigüedad ni salida del mapa.
- Identidad y límites: usuario ajeno, canje duplicado, dos canjes simultáneos, segundo stream del día, límite estacional y cambio de mes en zona horaria America/New_York.
- Recuperación: reinicio del proceso, fallo entre recepción y confirmación, reconexión de OBS, web cerrada y posterior sincronización.
- Economía: pruebas aisladas, sin créditos reales; premios deshabilitados hasta autorización y verificación de idempotencia.
- Visual: escritorio y móvil, zoom y desplazamiento, estados de carga/error, nombre largo, movimiento por casillas y overlay transparente.
- Latencia: medir recepción EventSub → resolución persistida → entrega a OBS → estado web. Registrar p50/p95 y eventos omitidos/duplicados; objetivo provisional de recepción del resultado por OBS en menos de 2 s p95 desde la resolución persistida, sujeto a medición. Separar el tiempo de animación de la latencia técnica y reportar cola bajo concurrencia.

## Entornos y lanzamiento

Desarrollo: feature/dice-gacha de geoarmy-v2. Revisión visual: V2, con datos aislados si son imprescindibles. Solo después de aprobación visual y técnica evaluar integración en producción bajo OWNER real. No modificar el repositorio de producción ni desactivar los slots existentes durante el desarrollo. PUBLIC requiere autorización explícita; premios y canjes reales permanecen bloqueados hasta aprobación específica. Mantener reversión y actualizar documentación central tras verificar cada cambio.

Objetivo de calendario: revisión y validación antes del 2 de enero de 2027; no se garantiza publicación en esa fecha si faltan pruebas o autorizaciones.

## Dirección artística — requisito del propietario

El trabajo visual precede a la programación de la presentación. El propietario y este chat creativo definen y aprueban los originales, escenarios, personajes, atlas de sprites, estados de cofres, dados, iconos, marcos y capas de efectos. Codex y Claude integran, optimizan, animan y posicionan los recursos suministrados; no inventan ni reemplazan su diseño visual. Pueden programar transiciones, secuencias y composición en el motor, siguiendo el manifiesto aprobado. Los efectos se suministran como sprites/capas, no como vídeos prerenderizados. Los recursos se entregan por separado con transparencia cuando corresponda, proporciones, puntos de anclaje, orden de capas, dimensiones, fotogramas y coordenadas exactas de las 80 casillas. No confundir una imagen conceptual con un tablero funcional.

Precedente: Raid del Grinch (documentación oficial), donde se integraron arte de arena, hojas de poses y atlas de magia con Phaser; reutilizar la metodología de recursos separados, no las mecánicas de combate ni restaurar su servicio archivado. La imagen de concepto del nuevo mundo y la primera placa de entorno limpia son propuestas de arte aún por aprobar; ninguna licencia para desplegar o activar recompensas. No iniciar programación visual definitiva hasta validar los recursos y la ruta.

## Identidad aprobada — 27 de diciembre de 2026

Nombre comercial de la dinámica: **GEO Odyssey**. Dice Gacha es la descripción técnica/denominación interna anterior. Dirección visual preferida: escenario 3D estilizado con personajes anime chibi, ruta lineal de casillas cuadradas y sin cuadrícula completa. Dos avatares elegibles con idénticas reglas; cada personaje muestra el nombre real de Twitch de su usuario, no nombres prefijados. El cristal verde no forma parte de la mecánica aprobada. Las imágenes son referencias artísticas pendientes de convertirse en recursos modulares; no constituyen implementación.
