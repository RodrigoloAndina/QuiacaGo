# Activación de las funciones de producción

Estos cambios todavía no afectan la base remota hasta ejecutarlos en el SQL
Editor de Supabase. Para una base ya existente, ejecutá los archivos en este
orden:

1. `compatibility_patch.sql` (si la instalación antigua tiene fechas como texto)
2. `migrate_existing.sql`
3. `registration_flow.sql`
4. `driver_messages_and_phone_verification.sql`
5. `admin_driver_notifications.sql`
6. `ratings.sql`
7. `tariff_settings.sql`
8. `app_release_control.sql`
9. `payment_disputes.sql`
10. `production_functionality.sql`
11. `complete_trip_flow.sql`
12. `cancellation_management.sql`
13. `production_hardening.sql`
14. `operations_and_privacy.sql`
15. `pilot_integration.sql`
16. `restore_runtime_permissions.sql`
17. `restore_driver_document_permissions.sql`
18. `verify_v1_backend.sql`
19. `profile_trust_history.sql`
20. `trip_driver_profile.sql`
21. `driver_location_realtime.sql`
22. `public_location_catalog.sql`
23. `driver_approval_validity.sql`
24. `single_start_code_flow.sql`
25. `automatic_no_show.sql`

`public_location_catalog.sql` crea el catálogo compartido que la app consulta
antes de Google Places. Cargar únicamente puntos públicos con coordenadas
verificadas; los favoritos e historiales privados nunca deben copiarse a esta
tabla.

Además del SQL, desplegar `functions/delete-account` siguiendo su README.
Los controles SQL no comprueban que una Edge Function esté desplegada.

Las APK beta usan Google Maps para buscar y confirmar puntos y previsualizar
rutas en Jujuy. En **Edge Functions → Secrets** se configuran dos claves
distintas. `GOOGLE_MAPS_API_KEY` se usa en el servidor para Places,
Geocoding v4 y Routes. `GOOGLE_MAPS_BROWSER_KEY` se usa en el mapa web de las
betas. Con la CLI autenticada, desde la raíz del proyecto en Windows:

```powershell
npx.cmd --yes supabase functions deploy search-destination --remote=xxqumxhdpjtjdcnnjmdm --no-verify-jwt
npx.cmd --yes supabase functions deploy pilot-trip-route --remote=xxqumxhdpjtjdcnnjmdm --no-verify-jwt
```

Ambas funciones validan la sesión con Supabase Auth. Los viajes de la beta
guardan el punto confirmado y una descripción genérica. Las direcciones se
resuelven al mostrar el pin, a partir de sus coordenadas. La selección manual
sigue disponible si el buscador no devuelve coincidencias.

### Mapa nativo de Android

En Google Cloud, habilitar **Maps SDK for Android** en un proyecto con
facturación. Crear una clave limitada a esa API y a los pares de paquete y
huella SHA-1 de firma. Los paquetes beta son `com.quiacago.pasajero.beta` y
`com.quiacago.conductor.beta`. Las compilaciones de Play usan los paquetes sin
`.beta` y la huella del certificado de firma de Google Play.

Guardar `GOOGLE_MAPS_ANDROID_KEY=...` en `android/maps.properties` (ignorado
por Git), o usar la variable de entorno del mismo nombre. Compilar con
`--dart-define=NATIVE_GOOGLE_MAPS=true`. Las betas sin esa opción mantienen el
mapa web. La clave del servidor sigue en Supabase y debe tener acceso a
Places API (New), Geocoding API v4 y Routes API.

El último archivo es de solo lectura. Todas sus filas deben devolver `OK`.

`operations_and_privacy.sql` debe ejecutarse después de `production_hardening.sql`
porque utiliza `passenger_paid_at` y las funciones de pago protegidas.

Después de aplicar los scripts, cambiá `support_phone` en `system_settings` por
el número real de soporte en formato internacional. `emergency_phone` queda en
`911`, pero también puede administrarse desde esa tabla.

Antes del primer viaje, reemplazá los datos pendientes de responsable, domicilio,
correo y teléfono en la compilación con `--dart-define=LEGAL_OPERATOR=...`,
`LEGAL_ADDRESS`, `LEGAL_EMAIL` y `LEGAL_PHONE`. La aceptación se guarda en
`legal_consents`; una nueva versión bloquea nuevas solicitudes hasta aceptarla.

Los servicios persistentes de Android usan una notificación visible, tal como
exige Android: el conductor la ve mientras está disponible y el pasajero
mientras posee un viaje activo.

Para cuentas de prueba, después de aplicar el backend, ejecutá desde PowerShell
`.\supabase\create_test_users.ps1 -Create`. El script pide de forma oculta una
clave secreta de administración, la usa solamente durante esa ejecución y no la
guarda. Los conductores quedan pendientes de aprobación documental.

## Firma y AAB para Google Play

Las entregas beta del repositorio son APK de depuración. Para preparar los AAB
de publicación:

1. Configurá una clave de carga privada y `android/key.properties`; no subas
   ninguno de esos archivos a Git. En Play Console elegí Play App Signing para
   la clave de firma de las instalaciones.
2. Copiá `tool/production-release.example.json` a
   `android/production-release.json` y completá Supabase, datos legales, el
   proveedor HTTPS de mapas/rutas, las URL públicas de privacidad y de baja, y
   la versión. El archivo local está excluido de Git.
3. Cargá en Supabase la URL, clave publicable, secretos de Edge Functions,
   tarifas y teléfonos de soporte/emergencia de producción. La clave
   `service_role` se queda en Supabase y nunca va en ese JSON ni dentro de la
   app.
4. Ejecutá `./tool/build_production_bundles.ps1`. El script genera los dos AAB
   `release` con `APP_CHANNEL=production` y rechaza valores pendientes y los
   servidores comunitarios de mapas/rutas.
5. Subí primero a una pista de prueba de Play Console y revisá manifiestos,
   permisos, formularios de ubicación y políticas antes de iniciar el despliegue
   público.

Android está configurado para API 36, el mínimo actual de Google Play para
nuevas aplicaciones y actualizaciones. Después del cambio hay que probar
navegación, ubicación y servicios persistentes en Android 16 antes de publicar.
### Perfiles, contacto e historial

`profile_trust_history.sql` agrega los campos estructurados del vehículo, el bucket privado para fotos, los lugares e historial del pasajero, las preferencias de contacto y la revisión de reseñas reportadas. Ya se aplicó al proyecto de producción `QuiacaGo` en Supabase; para instalaciones nuevas, ejecutar este archivo antes de `trip_driver_profile.sql`.
