#requires -version 5.1
<#
    TALLER PC - funciones compartidas por la app y los módulos
#>

$TallerVersion = '1.12.1'
$TallerRepo    = 'juancelularmotog-hash/taller-pc'
$TallerWeb     = 'https://juancelularmotog-hash.github.io/taller-pc/'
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

# Registro de todo lo que hace Taller PC (un archivo por mes)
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
