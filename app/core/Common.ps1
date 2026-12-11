#requires -version 5.1
<#
    MCKAY SYSTEM - funciones compartidas por la app y los módulos
#>

$TallerVersion = '2.3.1'
$TallerRepo    = 'juancelularmotog-hash/taller-pc'
$TallerWeb     = 'https://juancelularmotog-hash.github.io/taller-pc/'
# Números como se escriben acá: 1.234 y 370,1 (para mostrar; para guardar datos se usa la invariante)
$TallerEs = [Globalization.CultureInfo]::InvariantCulture
try { $TallerEs = [Globalization.CultureInfo]::GetCultureInfo('es-AR') } catch {}
# "1 driver" / "3 drivers": plural de verdad en lugar de "driver(s)"
function Plural { param([double]$N, [string]$Uno, [string]$Varios)
    $t = ([double]$N).ToString('N0', $TallerEs)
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
    $a = [ordered]@{ Nombre = ''; Avisos = $true; Abrir = 'Inicio'; UltimaVersionVista = '' }
    $f = Join-Path $TallerDatos 'ajustes.json'
    if (Test-Path $f) { try { $j = Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $a[$p.Name] = $p.Value } } catch {} }
    [pscustomobject]$a
}
function Save-AjustesApp { param($A)
    try {
        if (-not (Test-Path $TallerDatos)) { New-Item -ItemType Directory -Path $TallerDatos -Force | Out-Null }
        [IO.File]::WriteAllText((Join-Path $TallerDatos 'ajustes.json'), (ConvertTo-Json $A), (New-Object System.Text.UTF8Encoding($true)))
    } catch {}
}
# Logo para los informes HTML (el mismo dibujo que logo.png y TallerPC.ico)
$McKayLogoSvg  = '<svg class="logo" viewBox="0 0 64 64" width="36" height="36" aria-hidden="true"><defs><linearGradient id="mkg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#245BE8"/><stop offset="1" stop-color="#0B1F5C"/></linearGradient></defs><rect width="64" height="64" rx="15" fill="url(#mkg)"/><path d="M17.3 46.7V19.8L32 37.1L46.7 19.8V46.7" fill="none" stroke="#fff" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/><circle cx="53.4" cy="10.6" r="3.5" fill="#4FE0FF"/></svg>'
# Modo portátil (pendrive): si la carpeta app tiene portable.txt, los datos van al pendrive, una carpeta por PC
$TallerAppDir   = Split-Path -Parent $PSScriptRoot
$TallerPortatil = Test-Path (Join-Path $TallerAppDir 'portable.txt')
$TallerDatos    = if ($TallerPortatil) { Join-Path (Split-Path -Parent $TallerAppDir) (Join-Path 'datos' $env:COMPUTERNAME) } else { Join-Path $env:LOCALAPPDATA 'TallerPC' }

foreach ($d in 'informes', 'historial', 'manual', 'logs') {
    $p = Join-Path $TallerDatos $d
    if (-not (Test-Path $p)) { New-Item -ItemType Directory -Path $p -Force | Out-Null }
}

function Test-Admin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Registro de todo lo que hace McKay System (un archivo por mes)
function Write-TallerLog { param([string]$Modulo, [string]$Texto)
    try {
        $f = Join-Path $TallerDatos ('logs\{0:yyyy-MM}.log' -f (Get-Date))
        Add-Content -Path $f -Value ('{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}' -f (Get-Date), $Modulo, $Texto) -Encoding UTF8
    } catch {}
}

# Historial de diagnósticos de este equipo, del más nuevo al más viejo
function Get-Historial { param([int]$Max = 30)
    @(Get-ChildItem (Join-Path $TallerDatos 'historial') -Filter '*.json' -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First $Max | ForEach-Object {
            try { Get-Content $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
        })
}

# Resultado de las pruebas manuales si se hicieron hace menos de $Horas horas
function Get-PruebasManuales { param([int]$Horas = 24)
    $f = Join-Path $TallerDatos 'manual\ultimo.json'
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
    $f = Join-Path $TallerDatos 'manual\ultimo.json'
    [IO.File]::WriteAllText($f, ($obj | ConvertTo-Json -Depth 5), (New-Object System.Text.UTF8Encoding($true)))
}
