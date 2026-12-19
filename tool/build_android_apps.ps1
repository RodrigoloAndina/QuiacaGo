param(
    [ValidateSet('beta', 'production')]
    [string]$Channel = 'beta',
    [switch]$NativeGoogleMaps = $true,
    [string]$RoutingUrl = $env:QUIACAGO_ROUTING_URL
)

$ErrorActionPreference = 'Stop'

$projectRoot = Split-Path -Parent $PSScriptRoot

function Invoke-Flutter {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Arguments)

    $flutterCommand = Get-Command flutter -ErrorAction SilentlyContinue
    $flutterExecutable = if ($flutterCommand) {
        $flutterCommand.Source
    } elseif (Test-Path 'E:\DevTools\flutter\bin\flutter.bat') {
        'E:\DevTools\flutter\bin\flutter.bat'
    } else {
        throw 'Flutter no está disponible en PATH ni en E:\DevTools\flutter.'
    }
    & $flutterExecutable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "Flutter falló: flutter $($Arguments -join ' ')"
    }
}

Push-Location $projectRoot
try {
    $environmentFlavor = if ($Channel -eq 'beta') { 'Beta' } else { 'Production' }
    $conductorFlavor = "conductor$environmentFlavor"
    $pasajeroFlavor = "pasajero$environmentFlavor"
    $defines = @()
    if ($NativeGoogleMaps) {
        if (-not $env:GOOGLE_MAPS_ANDROID_KEY -and
            -not (Test-Path -LiteralPath 'android/maps.properties')) {
            throw 'Falta GOOGLE_MAPS_ANDROID_KEY o android/maps.properties para el mapa nativo.'
        }
        $defines += '--dart-define=NATIVE_GOOGLE_MAPS=true'
    } else {
        $defines += '--dart-define=NATIVE_GOOGLE_MAPS=false'
    }
    if ($RoutingUrl) {
        & "$PSScriptRoot/Test-RegionalRouting.ps1" -RoutingUrl $RoutingUrl
        $defines += "--dart-define=ROUTING_URL=$($RoutingUrl.TrimEnd('/'))"
    } elseif ($Channel -eq 'production') {
        throw 'Falta QUIACAGO_ROUTING_URL para las rutas de producción.'
    } else {
        Write-Warning 'Beta sin servidor regional. Usará OSRM de demostración.'
    }

    Invoke-Flutter pub get
    Invoke-Flutter analyze
    Invoke-Flutter test
    Invoke-Flutter build apk --debug --flavor $conductorFlavor --target lib/main.dart @defines
    Invoke-Flutter build apk --debug --flavor $pasajeroFlavor --target lib/main_pasajero.dart @defines

    Write-Host ''
    Write-Host "APKs $Channel generados en build/app/outputs/flutter-apk:"
    Get-ChildItem 'build/app/outputs/flutter-apk' -Filter "*$Channel-debug.apk" |
        ForEach-Object { Write-Host "  $($_.FullName)" }
} finally {
    Pop-Location
}
