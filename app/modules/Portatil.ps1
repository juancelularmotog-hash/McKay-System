#requires -version 5.1
<#
    TALLER PC - Llevar Taller PC en un pendrive
    -------------------------------------------
    Copia la app a un pendrive en modo portátil: los informes de cada PC que
    revises quedan en el mismo pendrive, en una carpeta por equipo, y en la PC
    del otro no queda nada instalado.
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

if ($Modo -eq 'Analizar') {
    Paso 'Buscando pendrives y discos externos' 1
    $hay = $false
    foreach ($d in @(Get-CimInstance Win32_LogicalDisk | Where-Object { $_.DriveType -eq 2 -and $_.FreeSpace -gt 20MB })) {
        $ya = Test-Path "$($d.DeviceID)\TallerPC\app\TallerPC.ps1"
        Add-Item -Id "usb:$($d.DeviceID)" -Grupo 'Elegí el pendrive' -Titulo ("{0} {1}" -f $d.DeviceID, $(if ($d.VolumeName) { "($($d.VolumeName))" } else { '' })).Trim() -Detalle $(if ($ya) { 'Ya tiene Taller PC: se actualiza a esta versión (los informes guardados no se tocan).' } else { "Libre: $(Format-Tamano ([double]$d.FreeSpace)). Ocupa menos de 1 MB." }) -Marcado (-not $hay)
        $hay = $true
    }
    if (-not $hay) { Add-Item -Id 'info:nousb' -Grupo 'Elegí el pendrive' -Titulo 'No hay ningún pendrive conectado' -Detalle 'Conectá uno y tocá "Analizar de nuevo".' -Marcado $false }
    Publish-Items
    return
}

# ===================== EJECUTAR =====================
$usb = $Ids | Where-Object { $_ -like 'usb:*' } | Select-Object -First 1
if (-not $usb) { Set-Resumen -Titulo 'Falta elegir el pendrive' -Texto 'Marcá uno de la lista.'; return }
$letra = $usb.Substring(4)
$destino = "$letra\TallerPC"
Paso "Copiando Taller PC a $letra" 1
New-Item -ItemType Directory -Path "$destino\app" -Force | Out-Null
$code = Invoke-Externo 'robocopy.exe' ("`"{0}`" `"{1}`" /MIR /R:1 /W:1 /NFL /NDL /NP /NJH /XF portable.txt" -f $AppDir, "$destino\app") -Silencioso
if ($code -ge 8) { Set-Resumen -Titulo 'No se pudo copiar' -Texto "robocopy terminó con código $code. ¿El pendrive tiene espacio y no está protegido contra escritura?"; return }
Set-Content -Path "$destino\app\portable.txt" -Value 'Modo portátil: los datos se guardan en la carpeta "datos" del pendrive.' -Encoding UTF8
$bat = "@echo off`r`nrem Abre Taller PC desde el pendrive (pide permiso de administrador)`r`nstart `"`" powershell.exe -NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File `"%~dp0app\TallerPC.ps1`"`r`n"
[IO.File]::WriteAllText("$destino\Abrir Taller PC.bat", $bat, (New-Object System.Text.ASCIIEncoding))
$leeme = "TALLER PC PORTATIL`r`n`r`nEn cualquier PC: doble clic en 'Abrir Taller PC.bat' y acepta el permiso.`r`nLos informes de cada equipo quedan en la carpeta 'datos', una subcarpeta por PC.`r`nEn la PC no queda nada instalado.`r`n"
[IO.File]::WriteAllText("$destino\LEEME.txt", $leeme, (New-Object System.Text.UTF8Encoding($true)))
Write-TallerLog 'Pendrive' "Copiado a $destino"
Set-Resumen -Titulo 'Taller PC quedó en el pendrive' -Texto "En cualquier PC: abrí $letra\TallerPC y hacé doble clic en 'Abrir Taller PC.bat'.`nLos informes de cada equipo se guardan en $letra\TallerPC\datos, en una carpeta por PC."
