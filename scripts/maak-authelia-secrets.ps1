<#
Maakt de geheimen voor Authelia aan in authelia\secrets\ en de OIDC-clientgeheimen in .env.
Bestaande geheimen worden nooit overschreven. Waarden worden nooit getoond.
Uitvoeren op homepc, vanuit de projectmap: .\scripts\maak-authelia-secrets.ps1
#>
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$secretsDir = Join-Path $root 'authelia\secrets'
$envPath = Join-Path $root '.env'
$image = 'authelia/authelia:4.39.28'
$utf8 = New-Object System.Text.UTF8Encoding $false

if (-not (Test-Path $envPath)) { throw '.env ontbreekt: kopieer eerst .env.example naar .env' }
New-Item -ItemType Directory -Force -Path $secretsDir | Out-Null

function Write-Secret([string]$name, [string]$value) {
    [System.IO.File]::WriteAllText((Join-Path $secretsDir $name), $value, $utf8)
    Write-Output "aangemaakt: authelia\secrets\$name"
}

function Get-RandomValue {
    $out = docker run --rm $image authelia crypto rand --length 64 --charset alphanumeric | Out-String
    $m = [regex]::Match($out, 'Random Value:\s*(\S+)')
    if (-not $m.Success) { throw 'onverwachte uitvoer van authelia crypto rand' }
    $m.Groups[1].Value
}

# Zet KEY=waarde in .env: vervangt een bestaande regel, of voegt die toe
function Set-EnvValue([string]$key, [string]$value) {
    $lines = [System.IO.File]::ReadAllLines($envPath)
    $found = $false
    $new = @(foreach ($line in $lines) {
        if ($line -match "^$key=") { $found = $true; "$key=$value" } else { $line }
    })
    if (-not $found) { $new += "$key=$value" }
    [System.IO.File]::WriteAllLines($envPath, [string[]]$new, $utf8)
}

foreach ($name in 'session_secret', 'storage_encryption_key') {
    if (-not (Test-Path (Join-Path $secretsDir $name))) { Write-Secret $name (Get-RandomValue) }
}

$jwks = Join-Path $secretsDir 'oidc_jwks.pem'
if (-not (Test-Path $jwks)) {
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('authelia-jwks-' + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        docker run --rm -v "${tmp}:/out" $image authelia crypto pair rsa generate --directory /out | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'authelia crypto pair rsa generate mislukt' }
        [System.IO.File]::Copy((Join-Path $tmp 'private.pem'), $jwks)
        Write-Output 'aangemaakt: authelia\secrets\oidc_jwks.pem'
    } finally {
        Remove-Item -Recurse -Force $tmp
    }
}

# Het clientgeheim staat plat in .env (de app stuurt het mee), de digest in secrets (Authelia controleert ertegen)
$clients = @(
    @{ Env = 'AIRTRAIL_OIDC_CLIENT_SECRET'; Digest = 'oidc_airtrail_digest' },
    @{ Env = 'TWOFAUTH_OIDC_CLIENT_SECRET'; Digest = 'oidc_twofauth_digest' }
)
foreach ($client in $clients) {
    if (Test-Path (Join-Path $secretsDir $client.Digest)) { continue }
    $out = docker run --rm $image authelia crypto hash generate pbkdf2 --variant sha512 --random --random.length 72 --random.charset alphanumeric | Out-String
    $plain = [regex]::Match($out, 'Random Password:\s*(\S+)')
    $digest = [regex]::Match($out, 'Digest:\s*(\S+)')
    if (-not ($plain.Success -and $digest.Success)) { throw 'onverwachte uitvoer van authelia crypto hash generate' }
    Set-EnvValue $client.Env $plain.Groups[1].Value
    Write-Secret $client.Digest $digest.Groups[1].Value
}

if (-not (Test-Path (Join-Path $root 'authelia\users_database.yml'))) {
    Write-Warning 'authelia\users_database.yml ontbreekt: kopieer users_database.yml.example en vul je gebruikers in (zie README).'
}
Write-Output 'Klaar. Waarden zijn niet getoond; geheimen staan in authelia\secrets (niet in git).'
