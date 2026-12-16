# Hoja de ruta a producción de QuiacaGo

Objetivo operativo: 85.000 viajes mensuales, bajo consumo de APIs externas y
continuidad de seis meses con actualizaciones controladas.

## 1. Backend y catálogo regional

- Ejecutar los SQL en el orden indicado por `supabase/PRODUCTION_SETUP.md`.
- Ejecutar `supabase/public_location_catalog.sql`.
- Cargar solamente calles, barrios, organismos, centros de salud, escuelas,
  terminales, comercios y puntos turísticos públicos con coordenadas verificadas.
- En el panel administrativo, abrir `Catálogo regional`, pegar el enlace largo
  de Google Maps, extraer coordenadas y revisar nombre, dirección y alias antes
  de guardar. Este análisis es local y no consume la API de Google.
- No incorporar domicilios obtenidos de viajes ni lugares privados de pasajeros.
- Confirmar que `trips` y `driver_locations` estén en la publicación
  `supabase_realtime`.
- Desplegar `search-destination`, `pilot-trip-route` y `delete-account`.
- Ejecutar `supabase/verify_v1_backend.sql`; todos los controles deben quedar en
  `OK`.

## 2. Proveedores económicos

- Alojar OSRM o contratar un endpoint HTTPS con SLA. No usar
  `router.project-osrm.org` en producción.
- Mantener Google Routes solo como respaldo.
- Usar el catálogo regional, favoritos, viajes recientes y selección de pin antes
  de Google Places.
- Configurar alertas presupuestarias y cuotas diarias para Places, Geocoding y
  Routes.
- Mantener separadas las claves Android y servidor. La clave Android debe aceptar
  exclusivamente Maps SDK y los paquetes/firmas de las aplicaciones.

## 3. Configuración de lanzamiento

- Crear la clave privada de carga y `android/key.properties` fuera de Git.
- Copiar `tool/production-release.example.json` a
  `android/production-release.json` y completar valores reales.
- Usar `nativeGoogleMaps: true`, HTTPS y datos legales definitivos.
- Configurar las huellas de Play App Signing para
  `com.quiacago.conductor` y `com.quiacago.pasajero`.
- Incrementar `versionCode` en cada entrega.
- Ejecutar `./tool/build_production_bundles.ps1` y conservar los hashes de los
  AAB generados.

## 4. Validación antes de publicar

- Probar el flujo completo: registro, aprobación, conexión, pedido, asignación,
  llegada, PIN, viaje, cobro, calificación y cancelación.
- Probar pérdida de red, cierre de la app, reinicio del teléfono, GPS denegado y
  recuperación de sesión.
- Probar Android 13, 14, 15 y 16 con pantalla bloqueada y ahorro de batería.
- Ejecutar una prueba de carga con el pico esperado de pasajeros y conductores;
  verificar latencia de despacho, conexiones Realtime, CPU, IOPS y bloqueos SQL.
- Realizar un piloto cerrado de siete días antes de ampliar la operación.

## 5. Operación durante seis meses

- Revisar semanalmente viajes fallidos, errores, latencia y uso de Google y
  Supabase durante el primer mes; luego quincenalmente.
- Alertar al 50 %, 75 % y 90 % del presupuesto y de las cuotas.
- Verificar copias de seguridad y ensayar una restauración antes del lanzamiento.
- Mantener habilitado el control de versión mínima para forzar actualizaciones
  críticas.
- Rotar secretos ante cualquier exposición y revisar permisos administrativos.
- Publicar parches de compatibilidad y seguridad sin esperar al final del periodo.

## Criterio de salida

La versión puede pasar a producción cuando los AAB release estén firmados, el
backend remoto verificado, el proveedor de rutas productivo configurado, las
pruebas de carga aprobadas y el piloto cerrado complete siete días sin fallos
críticos ni pérdida de viajes.
