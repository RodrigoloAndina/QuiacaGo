param([Parameter(Mandatory)][string]$RoutingUrl)

$ErrorActionPreference = 'Stop'
$base = [Uri]$RoutingUrl
if (-not $base.IsAbsoluteUri -or $base.Scheme -ne 'https' -or
    $base.Host -eq 'router.project-osrm.org' -or $base.UserInfo -or
    $base.Query -or $base.Fragment) {
    throw 'Usá la URL base HTTPS del servidor OSRM regional.'
}

# Comprobar dos puntos públicos de La Quiaca con el perfil que usa el conductor.
$path = '/route/v1/driving/-65.597708,-22.110398;-65.595,-22.105'
$url = $RoutingUrl.TrimEnd('/') + $path + '?overview=full&geometries=geojson&steps=true'
$result = Invoke-RestMethod -Uri $url -TimeoutSec 10
if ($result.code -ne 'Ok' -or $result.routes[0].geometry.coordinates.Count -lt 2 -or
    $result.routes[0].legs[0].steps.Count -lt 1 -or
    $result.waypoints.Count -ne 2 -or
    ($result.waypoints | Where-Object { $_.distance -gt 500 })) {
    throw 'OSRM no devolvió una ruta válida con indicaciones en La Quiaca.'
}
