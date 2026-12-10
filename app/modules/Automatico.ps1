#requires -version 5.1
<#
    TALLER PC - Mantenimiento automático (lo corre la tarea programada semanal)
    ---------------------------------------------------------------------------
    Sin ventanas y sin preguntar:
      1. Actualiza las firmas de Microsoft Defender.
      2. Borra solo lo más seguro: temporales con más de un día, informes de
         errores y volcados de memoria.
      3. Corre el diagnóstico (modo normal, con datos personales ocultos).
      4. Avisa con una notificación de Windows: puntaje y si algo necesita atención.
    Nunca instala, desinstala ni cambia configuraciones.
#>
$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
$AppDir = Split-Path -Parent $PSScriptRoot
. (Join-Path $AppDir 'core\Common.ps1')
. (Join-Path $AppDir 'core\Avisos.ps1')

Write-TallerLog 'Automático' 'Mantenimiento semanal iniciado'
$sync = [hashtable]::Synchronized(@{ Log = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'; Paso = 0; Total = 1; Estado = '' })

try { Update-MpSignature -ErrorAction Stop } catch {}

$liberado = ''
try {
    $sync.Resumen = $null
    & (Join-Path $PSScriptRoot 'Limpiar.ps1') -Modo Ejecutar -Ids @('cat:temp_usuario', 'cat:temp_windows', 'cat:wer', 'cat:dumps') -Sync $sync | Out-Null
    if ($sync.Resumen -and "$($sync.Resumen.Texto)" -match 'Liberaste ([\d\.,]+\s*[KMG]B)') { $liberado = $matches[1] }
} catch {}

$sync.Archivos = $null; $sync.Resultado = $null
try { & (Join-Path $PSScriptRoot 'Diagnostico.ps1') -Anonimizar -Sync $sync | Out-Null } catch {}

if ($sync.Archivos) {
    $p = $sync.Resultado.Puntaje
    $hist = @(Get-Historial -Max 2)
    $cambio = ''
    if ($hist.Count -ge 2) {
        $d = [int]$hist[0].Total - [int]$hist[1].Total
        if ($d -le -5) { $cambio = " Bajó $(-$d) puntos desde la última vez." } elseif ($d -ge 5) { $cambio = " Subió $d puntos." }
    }
    $atender = [int]$p.Cuenta.FALLA + [int]$p.Cuenta.REVISAR
    $texto = if ($atender) { "$atender cosa(s) para revisar.$cambio Tocá para ver el informe." } else { "Todo en orden.$cambio" }
    if ($liberado) { $texto += " Limpié $liberado de temporales." }
    Show-Aviso -Titulo "Taller PC: $($p.Total)/100 ($($p.Estado))" -Texto $texto -Abrir $sync.Archivos.Html
    Write-TallerLog 'Automático' "Terminado: $($p.Total)/100, $atender para revisar"
} else {
    Show-Aviso -Titulo 'Taller PC' -Texto 'El mantenimiento semanal no pudo terminar el diagnóstico. Abrí Taller PC para ver el detalle.'
    Write-TallerLog 'Automático' "El diagnóstico no terminó: $($sync.Error)"
}
