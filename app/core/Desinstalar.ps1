#requires -version 5.1
<#
    MCKAY SYSTEM - Desinstalador
    -------------------------
    Lo abre Windows desde Configuración > Aplicaciones > Aplicaciones instaladas.
    Borra la app, los accesos directos (menú Inicio y Escritorio) y su entrada en
    la lista de aplicaciones. Pregunta si también querés borrar tus informes,
    el historial y las copias de respaldo.
    No deshace los cambios que la app ya hizo en la PC (eso se hace antes, con
    "Deshacer" en Optimizar).
#>
$ErrorActionPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.Application]::EnableVisualStyles()

$base    = Join-Path $env:LOCALAPPDATA 'McKaySystem'
if (-not (Test-Path $base) -and (Test-Path (Join-Path $env:LOCALAPPDATA 'TallerPC'))) { $base = Join-Path $env:LOCALAPPDATA 'TallerPC' }   # nombre anterior
$appDir  = Join-Path $base 'app'
$clave   = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\McKaySystem'
$accesos = @(
    (Join-Path ([Environment]::GetFolderPath('Programs')) 'McKay System.lnk'),
    (Join-Path ([Environment]::GetFolderPath('Desktop')) 'McKay System.lnk'),
    (Join-Path ([Environment]::GetFolderPath('Programs')) 'Taller PC.lnk'),      # nombre anterior
    (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Taller PC.lnk')
)

# Los carteles salen adelante de Configuración
$duenio = New-Object System.Windows.Forms.Form
$duenio.TopMost = $true; $duenio.ShowInTaskbar = $false; $duenio.Opacity = 0
$duenio.StartPosition = 'CenterScreen'; $duenio.Size = New-Object System.Drawing.Size(1, 1)
$duenio.Show()
function Preguntar { param([string]$Texto, [string]$Botones = 'YesNo', [string]$Icono = 'Question')
    [System.Windows.Forms.MessageBox]::Show($duenio, $Texto, 'Desinstalar McKay System', [System.Windows.Forms.MessageBoxButtons]$Botones, [System.Windows.Forms.MessageBoxIcon]$Icono)
}
function Test-Abierta { [bool](Get-Process powershell -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -in 'McKay System', 'Taller PC' }) }

$r = Preguntar ("¿Desinstalar McKay System?`n`nSe borran la app y sus accesos directos del menú Inicio y del Escritorio.`n`n" +
    "Lo que ya hiciste en la PC (limpieza, optimización, etc.) queda como está. Si querés volver atrás algo de Optimizar, cancelá y usá ""Deshacer"" en Optimizar antes de desinstalar.")
if ($r -ne 'Yes') { $duenio.Close(); exit }

while (Test-Abierta) {
    $r = Preguntar 'McKay System está abierto. Cerralo y tocá Reintentar.' 'RetryCancel' 'Warning'
    if ($r -ne 'Retry') { $duenio.Close(); exit }
}

$borrarDatos = (Preguntar ("¿Borrar también tus informes, el historial y las copias de respaldo?`n`n" +
    "Sí: se borra todo.`nNo: quedan guardados en $base por si la volvés a instalar.")) -eq 'Yes'

Set-Location $env:TEMP   # para poder borrar la carpeta de la app (este archivo incluido)
foreach ($a in $accesos) { Remove-Item -LiteralPath $a -Force -ErrorAction SilentlyContinue }
$objetivo = if ($borrarDatos) { $base } else { $appDir }
Remove-Item -LiteralPath $objetivo -Recurse -Force -ErrorAction SilentlyContinue

if (Test-Path -LiteralPath $appDir) {
    Preguntar "No se pudo borrar todo: algún archivo está en uso. Reiniciá la PC y volvé a desinstalar desde Aplicaciones instaladas.`n`nCarpeta: $appDir" 'OK' 'Warning' | Out-Null
} else {
    Remove-Item -Path $clave, 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\TallerPC' -Recurse -Force -ErrorAction SilentlyContinue
    $fin = if ($borrarDatos) { 'McKay System se desinstaló.' } else { "McKay System se desinstaló. Tus informes y copias de respaldo quedaron en $base." }
    Preguntar $fin 'OK' 'Information' | Out-Null
}
$duenio.Close()
