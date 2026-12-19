param(
    [string]$ConfigPath = 'android/production-release.json'
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$configFile = Join-Path $projectRoot $ConfigPath
$signingFile = Join-Path $projectRoot 'android/key.properties'

if (-not (Test-Path -LiteralPath $configFile)) {
    throw "Falta $configFile. Copia tool/production-release.example.json y completa los valores reales."
}
if (-not (Test-Path -LiteralPath $signingFile)) {
    throw 'Falta android/key.properties y la clave de carga privada. Configura Play App Signing antes de generar AAB.'
}

$config = Get-Content -LiteralPath $configFile -Raw | ConvertFrom-Json
$required = @(
    'supabaseUrl', 'supabasePublishableKey', 'legalOperator', 'legalAddress',
    'legalEmail', 'legalPhone', 'routingUrl', 'mapTileUrl', 'mapTileAttribution',
    'privacyPolicyUrl', 'accountDeletionUrl', 'versionName', 'versionCode'
)
foreach ($name in $required) {
    $value = $config.$name
    if ($null -eq $value -or [string]::IsNullOrWhiteSpace([string]$value) -or
        [string]$value -match 'REEMPLAZAR|PENDIENTE|example\.com') {
        throw "Falta un valor real en '$name' dentro de $configFile."
    }
}

foreach ($name in @('supabaseUrl', 'routingUrl', 'mapTileUrl', 'privacyPolicyUrl', 'accountDeletionUrl')) {
    if (-not ([string]$config.$name).StartsWith('https://', [StringComparison]::OrdinalIgnoreCase)) {
        throw "'$name' debe usar HTTPS."
    }
}
if ([int]$config.versionCode -lt 1) { throw 'versionCode debe ser mayor que cero.' }
if ([string]$config.mapTileUrl -match 'tile\.openstreetmap\.org' -or
    [string]$config.routingUrl -match 'router\.project-osrm\.org') {
    throw 'No uses los servidores comunitarios de demostración para el AAB de producción; configura proveedores aptos para tu operación.'
}

& "$PSScriptRoot/Test-RegionalRouting.ps1" -RoutingUrl $config.routingUrl
$nativeMaps = $config.nativeGoogleMaps -ne $false
if ($nativeMaps) {
    $mapsFile = Join-Path $projectRoot 'android/maps.properties'
    if (-not $env:GOOGLE_MAPS_ANDROID_KEY -and -not (Test-Path -LiteralPath $mapsFile)) {
        throw 'nativeGoogleMaps está activo, pero falta GOOGLE_MAPS_ANDROID_KEY o android/maps.properties.'
    }
}

$defines = @(
    "--dart-define=SUPABASE_URL=$($config.supabaseUrl)"
    "--dart-define=SUPABASE_PUBLISHABLE_KEY=$($config.supabasePublishableKey)"
    '--dart-define=APP_CHANNEL=production'
    "--dart-define=LEGAL_OPERATOR=$($config.legalOperator)"
    "--dart-define=LEGAL_ADDRESS=$($config.legalAddress)"
    "--dart-define=LEGAL_EMAIL=$($config.legalEmail)"
    "--dart-define=LEGAL_PHONE=$($config.legalPhone)"
    "--dart-define=ROUTING_URL=$($config.routingUrl.TrimEnd('/'))"
    "--dart-define=MAP_TILE_URL=$($config.mapTileUrl)"
    "--dart-define=MAP_TILE_ATTRIBUTION=$($config.mapTileAttribution)"
)
$defines += "--dart-define=NATIVE_GOOGLE_MAPS=$($nativeMaps.ToString().ToLowerInvariant())"

$flutter = Get-Command flutter -ErrorAction SilentlyContinue
if (-not $flutter) { throw 'No se encontró Flutter en PATH.' }

Push-Location $projectRoot
try {
    foreach ($app in @('conductor', 'pasajero')) {
        $flavor = "${app}Production"
        $target = if ($app -eq 'conductor') { 'lib/main.dart' } else { 'lib/main_pasajero.dart' }
        $arguments = @(
            'build', 'appbundle', '--release', '--flavor', $flavor,
            '--target', $target,
            '--build-name', [string]$config.versionName,
            '--build-number', [string]$config.versionCode
        ) + $defines
        & $flutter.Source @arguments
        if ($LASTEXITCODE -ne 0) { throw "Falló el AAB de $app (código $LASTEXITCODE)." }
    }
    Write-Host 'AAB de producción generados en build/app/outputs/bundle.'
    Get-ChildItem 'build/app/outputs/bundle' -Recurse -Filter '*.aab' |
        ForEach-Object { Write-Host "  $($_.FullName)" }
} finally {
    Pop-Location
}
