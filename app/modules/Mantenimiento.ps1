#requires -version 5.1
<#
    MCKAY SYSTEM - Mantenimiento completo (en un clic)
    -----------------------------------------------
    Junta el análisis de Seguridad, Limpiar, Actualizar, Drivers, Reparar y
    Optimizar en una sola lista, con lo recomendado ya marcado, y lo aplica en
    el orden correcto. Reutiliza los módulos tal cual: no hace nada que cada
    módulo no haga por su cuenta.
    Los Ids de la lista tienen la forma "Modulo|id-del-módulo".
#>
[CmdletBinding()]
param(
    [ValidateSet('Analizar', 'Ejecutar')][string]$Modo = 'Analizar',
    [string[]]$Ids = @(),
    [string[]]$Desmarcados = @(),
    $Sync
)
$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
$AppDir = Split-Path -Parent $PSScriptRoot
. (Join-Path $AppDir 'core\Common.ps1')
. (Join-Path $AppDir 'core\Tareas.ps1')

# Orden de ejecución: primero lo que protege, al final lo que pide reiniciar
$Orden = @('Seguridad', 'Limpiar', 'Actualizar', 'Drivers', 'Reparar', 'Optimizar')
$Nombres = @{ Seguridad = 'Seguridad'; Limpiar = 'Limpiar'; Actualizar = 'Actualizar'; Drivers = 'Drivers'; Reparar = 'Reparar Windows'; Optimizar = 'Optimizar' }

# Llama a un módulo compartiendo el log de la app; devuelve lo que el módulo dejó en $Sync
function Invoke-Modulo { param([string]$Nombre, [string]$ModoSub, [string[]]$IdsSub = @())
    if (-not $Sync) { $Sync = [hashtable]::Synchronized(@{ Log = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]' }) }
    $Sync.Items = $null; $Sync.Resumen = $null
    & (Join-Path $PSScriptRoot "$Nombre.ps1") -Modo $ModoSub -Ids $IdsSub -Sync $Sync | Out-Null
    [pscustomobject]@{ Items = $Sync.Items; Resumen = $Sync.Resumen }
}

# Qué queda marcado en el mantenimiento completo (más prudente que cada módulo por separado)
function Test-Recomendado { param([string]$Modulo, $Item, $Hermanos)
    if (-not $Item.Marcado -or $Item.Url -or "$($Item.Id)" -like 'info:*') { return $false }
    $id = "$($Item.Id)"
    switch ($Modulo) {
        'Reparar' {
            if ($id -eq 'restauracion') { return $false }   # Actualizar ya crea uno
            if ($id -eq 'sfc') { return [bool](@($Hermanos | Where-Object { $_.Id -eq 'dism' -and $_.Marcado }).Count) }
            return $id -in 'dism', 'chkdsk', 'wu_reset'
        }
        'Limpiar'   { return $id -notlike 'resto:*' }   # las carpetas de programas desinstalados las decidís vos en Limpiar
        'Drivers'   { if ($id -eq 'respaldo') { return [bool](@($Hermanos | Where-Object { "$($_.Id)" -like 'wu:*' }).Count) }; return $true }
        'Optimizar' { return ($id -like 'reg:*' -and $id -ne 'reg:edge_fondo') -or $id -eq 'wintareas' }   # inicio, tareas de programas y Edge los decidís vos en Optimizar
        'Actualizar' { return $id -notlike 'quitar:*' -and $id -notlike 'volver:*' }   # desinstalar o volver atrás lo decidís vos
        default     { return $true }
    }
}

if ($Modo -eq 'Analizar') {
    $todos = New-Object System.Collections.Generic.List[object]
    $i = 0
    foreach ($m in $Orden) {
        $i++
        Log ''
        Log "==== $($Nombres[$m]) ($i de $($Orden.Count)) ====" 'Cyan'
        $r = Invoke-Modulo $m 'Analizar'
        $lista = @($r.Items)
        foreach ($it in $lista) {
            if ($it.Url -or "$($it.Id)" -like 'info:*') { continue }   # links e información quedan en cada módulo
            $todos.Add([pscustomobject]@{
                Id = "$m|$($it.Id)"; Grupo = "$($Nombres[$m]) · $($it.Grupo)"; Titulo = $it.Titulo; Detalle = $it.Detalle
                Tamano = $it.Tamano; Marcado = (Test-Recomendado $m $it $lista); Url = ''
            })
        }
    }
    if ($Sync) { $Sync.Items = $todos.ToArray(); $Sync.Paso = 1; $Sync.Total = 1 }
    Write-TallerLog 'Mantenimiento' ("Análisis: {0}, {1} recomendados" -f (Plural $todos.Count 'ítem' 'ítems'), @($todos | Where-Object { $_.Marcado }).Count)
    return
}

# ===================== EJECUTAR =====================
$resumenes = New-Object System.Collections.Generic.List[string]
$reinicio = $false
foreach ($m in $Orden) {
    $mios = @($Ids | Where-Object { $_ -like "$m|*" } | ForEach-Object { $_.Substring($m.Length + 1) })
    if (-not $mios.Count) { continue }
    Log ''
    Log "==== $($Nombres[$m]) ====" 'Cyan'
    $r = Invoke-Modulo $m 'Ejecutar' $mios
    if ($r.Resumen) {
        $resumenes.Add("$($Nombres[$m]): " + ("$($r.Resumen.Texto)" -replace "`r?`n", ' · '))
        if ($r.Resumen.Reinicio) { $reinicio = $true }
        foreach ($av in @($r.Resumen.Avisos | Where-Object { $_ })) { $Avisos.Add("$($Nombres[$m]) · $av") }
    }
}
Write-TallerLog 'Mantenimiento' 'Mantenimiento completo terminado'
Set-Resumen -Titulo 'Mantenimiento completo terminado' -Texto (($resumenes.ToArray()) -join "`n`n") -Reinicio $reinicio
if ($Sync) { $Sync.Resumen = [pscustomobject]@{ Titulo = 'Mantenimiento completo terminado'; Texto = (($resumenes.ToArray()) -join "`n`n"); Reinicio = $reinicio; Avisos = $Avisos.ToArray() } }
