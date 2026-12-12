#requires -version 5.1
<#
    MCKAY SYSTEM - funciones compartidas por la app y los módulos
    Copyright (c) 2026 Juan. Todos los derechos reservados. Licencia Orión 1.0.
#>

$McKayVersion = '3.6.0'
$McKayCopyright = '© 2026 Juan · Licencia Orión 1.0'
$McKayRepo    = 'juancelularmotog-hash/McKay-System'
$McKayWeb     = 'https://juancelularmotog-hash.github.io/McKay-System/'
# Correo al que llegan los reportes de problemas (los manda la persona desde su correo)
$McKaySoporte = 'mckaysystem.soporte@gmail.com'
# Números como se escriben acá: 1.234 y 370,1 (para mostrar; para guardar datos se usa la invariante)
$McKayEs = [Globalization.CultureInfo]::InvariantCulture
try { $McKayEs = [Globalization.CultureInfo]::GetCultureInfo('es-AR') } catch {}
# "1 driver" / "3 drivers": plural de verdad en lugar de "driver(s)"
function Plural { param([double]$N, [string]$Uno, [string]$Varios)
    $t = ([double]$N).ToString('N0', $McKayEs)
    if ([math]::Abs($N) -eq 1) { "$t $Uno" } else { "$t $Varios" }
}
# "2026-12-10 22:26" (como se guarda) a "10/12 a las 22:26" (como se lee)
function Format-Fecha { param([string]$Texto)
    $f = [datetime]::MinValue
    if (-not [datetime]::TryParseExact($Texto, [string[]]@('yyyy-MM-dd HH:mm', 'yyyy-MM-dd HH:mm:ss', 'yyyy-MM-dd'), [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$f)) { return $Texto }
    $hora = if ($Texto.Length -gt 10) { " a las $($f.ToString('HH:mm'))" } else { '' }
    $dias = ((Get-Date).Date - $f.Date).Days
    if ($dias -eq 0) { return "hoy$hora" }
    if ($dias -eq 1) { return "ayer$hora" }
    if ($f.Year -eq (Get-Date).Year) { return "el $($f.ToString('dd/MM'))$hora" }
    return "el $($f.ToString('dd/MM/yyyy'))$hora"
}
# Ajustes de la app (ajustes.json): nombre del saludo, avisos, sección al abrir, última versión vista
function Get-AjustesApp {
    $a = [ordered]@{ Nombre = ''; Avisos = $true; Abrir = 'Inicio'; Tema = 'Dedalo'; UltimaVersionVista = '' }
    $f = Join-Path $McKayDatos 'ajustes.json'
    if (Test-Path $f) { try { $j = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $a[$p.Name] = $p.Value } } catch {} }
    [pscustomobject]$a
}
function Save-AjustesApp { param($A)
    try {
        if (-not (Test-Path $McKayDatos)) { New-Item -ItemType Directory -Path $McKayDatos -Force | Out-Null }
        [IO.File]::WriteAllText((Join-Path $McKayDatos 'ajustes.json'), (ConvertTo-Json $A), (New-Object System.Text.UTF8Encoding($true)))
    } catch {}
}
# Logo para los informes HTML (el mismo dibujo que logo.png y McKaySystem.ico)
$McKayLogoSvg  = '<svg class="logo" viewBox="0 0 64 64" width="36" height="36" aria-hidden="true"><defs><linearGradient id="mkg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#245BE8"/><stop offset="1" stop-color="#0B1F5C"/></linearGradient></defs><rect width="64" height="64" rx="15" fill="url(#mkg)"/><path d="M17.3 46.7V19.8L32 37.1L46.7 19.8V46.7" fill="none" stroke="#fff" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/><circle cx="53.4" cy="10.6" r="3.5" fill="#4FE0FF"/></svg>'
# Modo portátil (pendrive): si la carpeta app tiene portable.txt, los datos van al pendrive, una carpeta por PC
$McKayAppDir   = Split-Path -Parent $PSScriptRoot
# Instalada desde Microsoft Store (carpeta WindowsApps): las actualizaciones las hace la Store
$McKayStore    = ($McKayAppDir -like '*\WindowsApps\*') -or ($env:MCKAY_STORE -eq '1')
$McKayPortatil = Test-Path (Join-Path $McKayAppDir 'portable.txt')
# Carpeta de datos. Hasta la 3.0 se llamaba TallerPC: si todavía existe, se pasa a McKaySystem
# (si no se puede renombrar porque está en uso, se mueven tus informes, historial y respaldos).
$McKayDatos    = if ($McKayPortatil) { Join-Path (Split-Path -Parent $McKayAppDir) (Join-Path 'datos' $env:COMPUTERNAME) } else {
    $nuevo = Join-Path $env:LOCALAPPDATA 'McKaySystem'
    $viejo = Join-Path $env:LOCALAPPDATA 'TallerPC'
    if (Test-Path -LiteralPath $viejo) {
        if (-not (Test-Path -LiteralPath $nuevo)) { try { Rename-Item -LiteralPath $viejo 'McKaySystem' -ErrorAction Stop } catch {} }
        if ((Test-Path -LiteralPath $nuevo) -and (Test-Path -LiteralPath $viejo)) {
            foreach ($x in @(Get-ChildItem -LiteralPath $viejo -Force -ErrorAction SilentlyContinue)) {
                if ($x.Name -in 'app', 'app.anterior') { continue }
                $d = Join-Path $nuevo $x.Name
                try {
                    if (-not (Test-Path -LiteralPath $d)) { Move-Item -LiteralPath $x.FullName $d -ErrorAction Stop }
                    elseif ($x.PSIsContainer) { Get-ChildItem -LiteralPath $x.FullName -Force | Where-Object { -not (Test-Path -LiteralPath (Join-Path $d $_.Name)) } | Move-Item -Destination $d -ErrorAction SilentlyContinue }
                } catch {}
            }
            # Lo viejo se borra cuando la app ya no corre desde ahí
            if (-not $McKayAppDir.StartsWith($viejo, [StringComparison]::OrdinalIgnoreCase)) { Remove-Item -LiteralPath $viejo -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }
    if (Test-Path -LiteralPath $nuevo) { $nuevo } elseif (Test-Path -LiteralPath $viejo) { $viejo } else { $nuevo }
}

foreach ($d in 'informes', 'historial', 'manual', 'logs') {
    $p = Join-Path $McKayDatos $d
    if (-not (Test-Path $p)) { New-Item -ItemType Directory -Path $p -Force | Out-Null }
}

function Test-Admin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Registro de todo lo que hace McKay System (un archivo por mes)
# Corre un script de la app sin consola. Con "McKay System.exe" (desde la 3.4) PowerShell arranca
# sin ventana propia: así no se abre Windows Terminal. Sin el .exe, como antes.
function Start-PSOculto { param([string]$Script, [string]$Argumentos = '', [switch]$Admin, [switch]$Esperar)
    $exe = Join-Path $McKayAppDir 'McKay System.exe'
    $extra = @{}; if ($Admin) { $extra.Verb = 'RunAs' }
    if (Test-Path -LiteralPath $exe) {
        $a = "--ps `"$Script`"" + $(if ($Esperar) { ' --esperar' } else { '' }) + $(if ($Argumentos) { " $Argumentos" } else { '' })
        Start-Process -FilePath $exe -ArgumentList $a -PassThru -ErrorAction Stop @extra
    } else {
        Start-Process powershell.exe -WindowStyle Hidden -PassThru -ErrorAction Stop @extra -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File `"$Script`" $Argumentos"
    }
}

function Write-McKayLog { param([string]$Modulo, [string]$Texto)
    try {
        $f = Join-Path $McKayDatos ('logs\{0:yyyy-MM}.log' -f (Get-Date))
        Add-Content -Path $f -Value ('{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}' -f (Get-Date), $Modulo, $Texto) -Encoding UTF8
    } catch {}
}

# Historial de diagnósticos de este equipo, del más nuevo al más viejo
function Get-Historial { param([int]$Max = 30)
    @(Get-ChildItem (Join-Path $McKayDatos 'historial') -Filter '*.json' -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First $Max | ForEach-Object {
            try { Get-Content $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
        })
}

# Resultado de las pruebas manuales si se hicieron hace menos de $Horas horas
function Get-PruebasManuales { param([int]$Horas = 24)
    $f = Join-Path $McKayDatos 'manual\ultimo.json'
    if (Test-Path $f) {
        try {
            $m = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json
            $fecha = [datetime]::ParseExact("$($m.FechaISO)", 'yyyy-MM-ddTHH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
            if ($fecha -gt (Get-Date).AddHours(-$Horas)) { return $m }
        } catch {}
    }
    return $null
}

function Save-PruebasManuales { param($Resultados, $Notas)
    $obj = [pscustomobject]@{
        FechaISO   = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
        Fecha      = (Get-Date).ToString('yyyy-MM-dd HH:mm')
        Resultados = $Resultados.ToArray()
        Notas      = $Notas.ToArray()
    }
    $f = Join-Path $McKayDatos 'manual\ultimo.json'
    [IO.File]::WriteAllText($f, ($obj | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($true)))
}
