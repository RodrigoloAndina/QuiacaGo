# LaQuiacaGo · Atardecer Puneño

Pasajero y Conductor comparten el tema de Flutter. Pasajero prioriza el destino, el precio y la identificación del taxi. Conductor prioriza disponibilidad, tiempo para aceptar y montos cobrados.

## Paleta

| Uso | Token | Color |
| --- | --- | --- |
| Marca, rutas y estados activos | primary / primaryPressed | #C84B31 / #A83A24 |
| Seguridad y verificación | secondary / secondarySoft | #2C5F7C / #E6EEF3 |
| Acción principal | accent / accentPressed | #F4B942 / #D99F2E |
| Texto, apoyo y elementos inactivos | ink / inkSoft / inkMuted | #2E2E2E / #5C5C5C / #8A8A8A |
| Fondo, tarjetas y divisores | surface / card / border | #F7F5F0 / #FFFFFF / #E5E1D8 |
| Estados | success / warning / danger / info | #3A7D44 / #E08A1E / #B93A2E / #2C5F7C |
| Fondo de modales | overlay | Gris Piedra al 55% |

Usá un solo botón amarillo visible por pantalla. Los botones secundarios, destructivos y de cancelación tienen su propio tratamiento. Las estrellas, el logo, el taxi en el mapa y el día actual del gráfico usan amarillo como elemento gráfico, según el diseño. La marca terracota y el gris inactivo tienen variantes más oscuras para texto de tamaño normal. Usá texto `ink` sobre amarillo y `inkSoft` para textos de ayuda. El wordmark se identifica mediante su etiqueta accesible.

## Tipografía y composición

Montserrat 600/700 para títulos e Inter 400/500/600 para texto y controles. Ambas familias están incluidas localmente con su licencia OFL. La escala es 12, 14, 16, 18, 20, 24 y 32, con interlineado de 1,2 en títulos y 1,4 en texto. Los títulos usan tracking de −0,01 em.

Usá el grid de cuatro, 16 de margen y padding de tarjeta y 24 entre secciones. Radios de 8, 12, 16 y 20. Usá 999 para píldoras y bordes de 1 salvo el avatar verificado. Las sombras de tarjetas y elementos flotantes son negras al 6% y 12%. Los íconos de interfaz son Lucide, de 20 en línea y 24 en navegación. Escribí en estilo oración y usá fundidos de 200 ms cuando aporten contexto.

Los tokens viven en `lib/core/theme/tokens.dart`. Las dos apps usan `AppTheme.lightTheme`. Los componentes están en `lib/core/widgets/brand.dart`. Los assets nativos de Android usan los mismos valores de marca.

## Ejemplos

```dart
BrandScreen(
  header: const BrandHeader(title: 'Viajes', subtitle: 'La Quiaca'),
  child: BrandCard(
    child: Column(children: [
      const BrandBadge(label: 'Chofer verificado'),
      const BrandAvatar(verified: true),
      const RatingStars(value: 4.5),
      const SizedBox(height: BrandSpace.md),
      BrandButton(onPressed: confirmar, child: const Text('Confirmar viaje')),
      BrandButton(
        variant: BrandButtonVariant.ghost,
        size: BrandButtonSize.sm,
        onPressed: volver,
        child: const Text('Volver'),
      ),
    ]),
  ),
);

const BrandMapMarker(type: MapMarkerType.driver);
const CardonLogo(size: 40);
const LaQuiacaGoWordmark();
const BrandSplash(role: 'Pasajero');
```

Para un estado de sistema usá `BadgeTone`. Para otros mapas, mantené la misma señal visual de `MapMarkerType` sin depender solo del color. El ícono de Android tiene el cardón blanco sobre terracota.

