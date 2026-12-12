#requires -version 5.1
# MCKAY SYSTEM - arma el paquete MSIX para Microsoft Store (lo usa GitHub al publicar).
# Copyright (c) 2026 Juan. Todos los derechos reservados. Licencia Orión 1.0.
# Necesita "app\McKay System.exe" ya compilado. Deja dist\McKay-System-para-Store.msix.
# El paquete va sin firmar: la Store lo firma después de revisarlo.
param([string]$Salida = 'dist')
$ErrorActionPreference = 'Stop'
$raiz  = Split-Path -Parent $PSScriptRoot
$store = $PSScriptRoot
$id    = Get-Content (Join-Path $store 'identidad.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$real  = [bool]$id.Name
if (-not $real) {
    Write-Host '::notice::store\identidad.json todavía está vacío: se arma un paquete de prueba (no sirve para subir).'
    $id = [pscustomobject]@{ Name = 'Prueba.McKaySystem'; Publisher = 'CN=Prueba'; PublisherDisplayName = 'Juan' }
}
$v = (Get-Content (Join-Path $raiz 'app\version.txt') -Raw).Trim()
$partes = @($v.Split('.')) + @('0', '0', '0', '0')
$version = ($partes[0..2] -join '.') + '.0'   # la Store pide el último número en 0

$sdk = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin" -Directory -ErrorAction Stop |
       Where-Object { Test-Path (Join-Path $_.FullName 'x64\makeappx.exe') } | Sort-Object Name -Descending | Select-Object -First 1
if (-not $sdk) { throw 'No se encontró makeappx (Windows SDK).' }
$makeappx = Join-Path $sdk.FullName 'x64\makeappx.exe'
$makepri  = Join-Path $sdk.FullName 'x64\makepri.exe'

$tmp = Join-Path $env:TEMP ('mckay_msix_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory $tmp | Out-Null
try {
    Copy-Item (Join-Path $raiz 'app') (Join-Path $tmp 'app') -Recurse
    Remove-Item (Join-Path $tmp 'app\Iniciar McKay System.bat') -ErrorAction SilentlyContinue
    if (-not (Test-Path (Join-Path $tmp 'app\McKay System.exe'))) { throw 'Falta app\McKay System.exe.' }
    Copy-Item (Join-Path $store 'Assets') (Join-Path $tmp 'Assets') -Recurse
    $man = Get-Content (Join-Path $store 'AppxManifest.plantilla.xml') -Raw -Encoding UTF8
    $esc = { param($t) [Security.SecurityElement]::Escape("$t") }
    $man = $man.Replace('{{NAME}}', (& $esc $id.Name)).Replace('{{PUBLISHER}}', (& $esc $id.Publisher)).Replace('{{PUBLISHERDISPLAY}}', (& $esc $id.PublisherDisplayName)).Replace('{{VERSION}}', $version)
    [IO.File]::WriteAllText((Join-Path $tmp 'AppxManifest.xml'), $man, (New-Object System.Text.UTF8Encoding($false)))

    # Índice de recursos: elige el tamaño de logo según la escala de la pantalla
    $cfg = Join-Path $env:TEMP 'mckay_priconfig.xml'
    & $makepri createconfig /cf $cfg /dq es-AR /pv 10.0.0 /o | Out-Null
    & $makepri new /pr $tmp /cf $cfg /mn (Join-Path $tmp 'AppxManifest.xml') /of (Join-Path $tmp 'resources.pri') /o | Out-Null
    if ($LASTEXITCODE) { throw 'makepri falló.' }

    New-Item -ItemType Directory $Salida -Force | Out-Null
    $msix = Join-Path (Resolve-Path $Salida) $(if ($real) { 'McKay-System-para-Store.msix' } else { 'McKay-System-prueba.msix' })
    & $makeappx pack /d $tmp /p $msix /o
    if ($LASTEXITCODE) { throw 'makeappx falló.' }
    Write-Host "::notice::Paquete MSIX $version listo: $(Split-Path -Leaf $msix) ($([math]::Round((Get-Item $msix).Length / 1KB)) KB)"
} finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
