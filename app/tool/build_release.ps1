[CmdletBinding()]
param(
    [string]$EnvFile = ""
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

# Daftar ketat kunci konfigurasi publik yang dibaca via fromEnvironment di kode klien.
$allowedPublicKeys = [System.Collections.Generic.HashSet[string]]::new([string[]]@(
    'SUPABASE_URL',
    'SUPABASE_PUBLISHABLE_KEY',
    'SUPABASE_ANON_KEY',
    'GOOGLE_WEB_CLIENT_ID',
    'GOOGLE_IOS_CLIENT_ID',
    'MAPBOX_ACCESS_TOKEN',
    'ENABLE_APPLE_SIGN_IN',
    'PRIVACY_POLICY_URL',
    'SENTRY_DSN',
    'PLUS_PUBLIC_KEY'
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
    if (($key -eq 'SUPABASE_ANON_KEY' -or $key -eq 'SUPABASE_PUBLISHABLE_KEY') -and $val.StartsWith('sb_secret_', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "$key tidak boleh memakai secret key (sb_secret_*)."
    }

    $publicVars[$key] = $val
}

if (-not $publicVars.ContainsKey('SUPABASE_URL')) {
    throw 'SUPABASE_URL wajib terisi di file .env.'
}
if (-not ($publicVars.ContainsKey('SUPABASE_PUBLISHABLE_KEY') -or $publicVars.ContainsKey('SUPABASE_ANON_KEY'))) {
    throw 'SUPABASE_PUBLISHABLE_KEY atau SUPABASE_ANON_KEY wajib terisi di file .env.'
}

$loadedNames = ($publicVars.Keys | Sort-Object) -join ', '
Write-Output "Kunci publik yang diteruskan via --dart-define: $loadedNames"

$flutterArgs = [System.Collections.Generic.List[string]]::new()
$flutterArgs.AddRange([string[]]@(
    'build',
    'appbundle',
    '--release',
    '--obfuscate',
    '--split-debug-info=build/symbols'
))

foreach ($key in ($publicVars.Keys | Sort-Object)) {
    $flutterArgs.Add("--dart-define=$key=$($publicVars[$key])")
}

Push-Location $appRoot
try {
    & flutter @flutterArgs
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build appbundle gagal dengan exit code $LASTEXITCODE."
    }
} finally {
    Pop-Location
}

$aabPath = Join-Path $appRoot 'build\app\outputs\bundle\release\app-release.aab'
$symbolsPath = Join-Path $appRoot 'build\symbols'
if (-not (Test-Path -LiteralPath $aabPath)) {
    throw "Build selesai tetapi file .aab tidak ditemukan di '$aabPath'."
}

$aabInfo = Get-Item -LiteralPath $aabPath
$sizeMb = [Math]::Round($aabInfo.Length / 1MB, 2)
Write-Output ''
Write-Output 'Build rilis berhasil!'
Write-Output "File AAB    : $aabPath ($sizeMb MB)"
Write-Output "Debug symbol: $symbolsPath"
