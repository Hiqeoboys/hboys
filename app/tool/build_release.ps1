[CmdletBinding()]
param(
    [string]$EnvFile = "",
    [ValidateSet('appbundle', 'apk')]
    [string]$Target = 'appbundle'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$appRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($EnvFile)) {
    $EnvFile = Join-Path $appRoot '.env'
}

$keyPropertiesPath = Join-Path $appRoot 'android\key.properties'
if (-not (Test-Path -LiteralPath $keyPropertiesPath)) {
    throw "android/key.properties tidak ditemukan di '$keyPropertiesPath'. Setup keystore release terlebih dahulu."
}

if (-not (Test-Path -LiteralPath $EnvFile)) {
    throw "File .env tidak ditemukan di '$EnvFile'."
}

# Daftar kunci konfigurasi publik client (identik antara Android dan iOS CI).
$allowedPublicKeys = [System.Collections.Generic.HashSet[string]]::new([string[]]@(
    'HIQEO_API_BASE_URL',
    'MAPBOX_ACCESS_TOKEN',
    'GOOGLE_WEB_CLIENT_ID',
    'GOOGLE_IOS_CLIENT_ID',
    'ENABLE_APPLE_SIGN_IN',
    'SENTRY_DSN',
    'PLUS_PUBLIC_KEY',
    'PRIVACY_POLICY_URL'
), [System.StringComparer]::Ordinal)

$publicVars = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)

foreach ($rawLine in [System.IO.File]::ReadAllLines($EnvFile)) {
    $line = $rawLine.Trim()
    if ([string]::IsNullOrWhiteSpace($line) -or $line.StartsWith('#')) {
        continue
    }
    $eqIdx = $line.IndexOf('=')
    if ($eqIdx -le 0) {
        continue
    }
    $key = $line.Substring(0, $eqIdx).Trim()
    if (-not $allowedPublicKeys.Contains($key)) {
        continue
    }

    $val = $line.Substring($eqIdx + 1).Trim()
    if ($val.Length -ge 2 -and (
        ($val.StartsWith('"') -and $val.EndsWith('"')) -or
        ($val.StartsWith("'") -and $val.EndsWith("'"))
    )) {
        $val = $val.Substring(1, $val.Length - 2)
    }

    if ([string]::IsNullOrWhiteSpace($val)) {
        continue
    }
    if ($key -eq 'MAPBOX_ACCESS_TOKEN' -and $val.StartsWith('sk.', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw 'MAPBOX_ACCESS_TOKEN harus menggunakan public token (pk.*), dilarang secret token (sk.*).'
    }

    $publicVars[$key] = $val
}

if (-not $publicVars.ContainsKey('HIQEO_API_BASE_URL')) {
    throw 'HIQEO_API_BASE_URL wajib terisi di file .env (mis. https://api.hiqeo.com).'
}

$apiBase = $publicVars['HIQEO_API_BASE_URL']
if (-not $apiBase.StartsWith('https://', [System.StringComparison]::OrdinalIgnoreCase) -or
    $apiBase.ToLowerInvariant().Contains('supabase.co')) {
    throw 'HIQEO_API_BASE_URL harus mengarah ke URL HTTPS backend AWS Hiqeo, bukan host lama.'
}

$loadedNames = ($publicVars.Keys | Sort-Object) -join ', '
Write-Output "Kunci publik yang diteruskan via --dart-define: $loadedNames"

$flutterArgs = [System.Collections.Generic.List[string]]::new()
$flutterArgs.AddRange([string[]]@(
    'build',
    $Target,
    '--release',
    '--obfuscate',
    '--split-debug-info=build/symbols-android'
))

foreach ($key in ($publicVars.Keys | Sort-Object)) {
    $flutterArgs.Add("--dart-define=$key=$($publicVars[$key])")
}

Push-Location $appRoot
try {
    & flutter @flutterArgs
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build $Target gagal dengan exit code $LASTEXITCODE."
    }
} finally {
    Pop-Location
}

$artifactPath = if ($Target -eq 'apk') {
    Join-Path $appRoot 'build\app\outputs\flutter-apk\app-release.apk'
} else {
    Join-Path $appRoot 'build\app\outputs\bundle\release\app-release.aab'
}
$symbolsPath = Join-Path $appRoot 'build\symbols-android'
if (-not (Test-Path -LiteralPath $artifactPath)) {
    throw "Build selesai tetapi artefak tidak ditemukan di '$artifactPath'."
}

$artifactInfo = Get-Item -LiteralPath $artifactPath
$sizeMb = [Math]::Round($artifactInfo.Length / 1MB, 2)
Write-Output ''
Write-Output 'Build rilis Android berhasil!'
Write-Output "Artefak     : $artifactPath ($sizeMb MB)"
Write-Output "Debug symbol: $symbolsPath"
