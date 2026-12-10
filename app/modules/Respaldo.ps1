#requires -version 5.1
<#
    TALLER PC - Módulo Respaldo y migración
    ---------------------------------------
    Guarda lo necesario para dejar otra PC (o esta, después de formatear) igual:
      * lista de programas (se reinstalan solos con winget)
      * todos los drivers
      * redes Wi-Fi guardadas (con sus contraseñas: guardá el respaldo en un lugar seguro)
      * tus carpetas (Escritorio, Documentos, Imágenes...) a un disco externo
    En la carpeta del respaldo queda "Restaurar.ps1", que deja todo como estaba.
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

$Carpetas = [ordered]@{
    Escritorio = @{ P = [Environment]::GetFolderPath('Desktop'); M = $true }
    Documentos = @{ P = [Environment]::GetFolderPath('MyDocuments'); M = $true }
    Imagenes   = @{ P = [Environment]::GetFolderPath('MyPictures'); M = $true; T = 'Imágenes' }
    Descargas  = @{ P = (Join-Path $env:USERPROFILE 'Downloads'); M = $false }
    Videos     = @{ P = [Environment]::GetFolderPath('MyVideos'); M = $false }
    Musica     = @{ P = [Environment]::GetFolderPath('MyMusic'); M = $false; T = 'Música' }
}

# Discos donde se puede guardar: pendrives, discos externos y otros discos internos (no el de Windows)
function Get-Destinos {
    @(Get-CimInstance Win32_LogicalDisk | Where-Object { $_.DriveType -in 2, 3 -and $_.DeviceID -ne $env:SystemDrive -and $_.FreeSpace -gt 1GB } | ForEach-Object {
        [pscustomobject]@{ Letra = $_.DeviceID; Nombre = "$($_.VolumeName)"; Libre = [double]$_.FreeSpace; Extraible = ($_.DriveType -eq 2) }
    })
}

if ($Modo -eq 'Analizar') {
    $pasos = 3
    Paso 'Buscando dónde guardar el respaldo' $pasos
    $destinos = @(Get-Destinos)
    $primero = $true
    foreach ($d in ($destinos | Sort-Object { -[int]$_.Extraible })) {
        $tipo = if ($d.Extraible) { 'pendrive o disco extraíble' } else { 'otro disco' }
        Add-Item -Id "destino:$($d.Letra)" -Grupo 'Dónde guardar (elegí uno)' -Titulo ("{0} {1}" -f $d.Letra, $(if ($d.Nombre) { "($($d.Nombre))" } else { '' })).Trim() -Detalle "$tipo · libre: $(Format-Tamano $d.Libre)" -Marcado $primero
        $primero = $false
    }
    Add-Item -Id 'destino:local' -Grupo 'Dónde guardar (elegí uno)' -Titulo 'En esta PC (carpeta de Taller PC)' -Detalle 'Sirve para tener la lista de programas y drivers a mano, pero se pierde si formateás. Para migrar usá un disco externo.' -Marcado $primero
    if (-not $destinos.Count) { Log '   No hay discos externos conectados: si querés copiar tus carpetas, conectá uno y analizá de nuevo.' 'Yellow' }

    Paso 'Midiendo tus carpetas' $pasos
    foreach ($k in $Carpetas.Keys) {
        $c = $Carpetas[$k]
        if (-not (Test-Path $c.P)) { continue }
        $b = Get-TamanoCarpeta $c.P
        $nube = if ($c.P -match '(?i)OneDrive') { ' Está en OneDrive: los archivos que solo están en la nube se descargan al copiarlos.' } else { '' }
        $titulo = if ($c.T) { $c.T } else { $k }
        Add-Item -Id "carpeta:$k" -Grupo 'Tus carpetas (solo a un disco externo)' -Titulo $titulo -Detalle "$($c.P).$nube" -Tamano (Format-Tamano $b) -Marcado ($c.M -and $destinos.Count -gt 0)
    }

    Paso 'Preparando el resto' $pasos
    $nProg = @(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' | Where-Object { $_.DisplayName -and $_.SystemComponent -ne 1 }).Count
    Add-Item -Id 'programas' -Grupo 'Configuración' -Titulo 'Lista de programas instalados' -Detalle "$nProg programas. Los que están en winget se reinstalan solos con Restaurar.ps1; el resto queda listado para instalarlo a mano." -Marcado $true
    Add-Item -Id 'drivers' -Grupo 'Configuración' -Titulo 'Todos los drivers' -Detalle 'Para reinstalarlos después de formatear sin buscarlos uno por uno.' -Tamano '1-3 min' -Marcado $true
    $redes = @((& netsh.exe wlan show profiles) | Where-Object { $_ -match ':\s*\S' -and $_ -match '(?i)perfil|profile' }).Count
    if ($redes) { Add-Item -Id 'wifi' -Grupo 'Configuración' -Titulo "Redes Wi-Fi guardadas ($redes)" -Detalle 'Incluye las contraseñas en texto: guardá el respaldo en un lugar seguro y no lo compartas.' -Marcado $true }
    Publish-Items
    return
}

# ===================== EJECUTAR =====================
$dest = ($Ids | Where-Object { $_ -like 'destino:*' } | Select-Object -First 1)
if (-not $dest) { Set-Resumen -Titulo 'Falta elegir dónde guardar' -Texto 'Marcá uno de los destinos de la lista y volvé a aplicar.'; return }
$letra = $dest.Substring(8)
$esLocal = $letra -eq 'local'
$raiz = if ($esLocal) { Join-Path $TallerDatos 'respaldos' } else { "$letra\Respaldo Taller PC" }
$carpeta = Join-Path $raiz ('{0}_{1:yyyy-MM-dd_HHmm}' -f $env:COMPUTERNAME, (Get-Date))
New-Item -ItemType Directory -Path $carpeta -Force | Out-Null
$tareas = @($Ids | Where-Object { $_ -notlike 'destino:*' })
$total = $tareas.Count + 1
$res = New-Object System.Collections.Generic.List[string]
Log "   Guardando en: $carpeta"

if ('programas' -in $tareas) {
    Paso 'Guardando la lista de programas' $total
    $todos = @(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' |
        Where-Object { $_.DisplayName -and $_.SystemComponent -ne 1 } | Sort-Object DisplayName -Unique | Select-Object DisplayName, DisplayVersion, Publisher)
    ($todos | Format-Table -AutoSize | Out-String -Width 220) | Set-Content (Join-Path $carpeta 'programas_instalados.txt') -Encoding UTF8
    $winget = Get-WingetPath
    if ($winget) {
        $code = Invoke-Externo $winget "export -o `"$(Join-Path $carpeta 'programas_winget.json')`" --accept-source-agreements --disable-interactivity" -Silencioso
        $res.Add("Programas: $($todos.Count) listados; los de winget quedaron listos para reinstalarse solos.")
    } else { $res.Add("Programas: $($todos.Count) listados (sin winget no se pueden reinstalar solos).") }
}

if ('drivers' -in $tareas) {
    Paso 'Copiando los drivers (1 a 3 minutos)' $total
    try {
        $n = @(Export-WindowsDriver -Online -Destination (Join-Path $carpeta 'drivers') -ErrorAction Stop).Count
        $res.Add("Drivers: $n copiados.")
    } catch { $res.Add("Drivers: no se pudieron copiar ($($_.Exception.Message)).") }
}

if ('wifi' -in $tareas) {
    Paso 'Guardando las redes Wi-Fi' $total
    $w = Join-Path $carpeta 'wifi'
    New-Item -ItemType Directory -Path $w -Force | Out-Null
    [void](Invoke-Externo 'netsh.exe' "wlan export profile key=clear folder=`"$w`"" -Silencioso)
    $res.Add("Wi-Fi: $(@(Get-ChildItem $w -Filter *.xml).Count) red(es) guardadas (con contraseña).")
}

$carp = @($tareas | Where-Object { $_ -like 'carpeta:*' } | ForEach-Object { $_.Substring(8) })
if ($carp.Count -and $esLocal) {
    $res.Add('Carpetas: no se copiaron porque elegiste guardar en esta misma PC. Conectá un disco externo para eso.')
} else {
    foreach ($k in $carp) {
        $c = $Carpetas[$k]
        $nombre = if ($c.T) { $c.T } else { $k }
        Paso "Copiando $nombre" $total
        $code = Invoke-Externo 'robocopy.exe' ("`"{0}`" `"{1}`" /E /R:1 /W:1 /XJ /MT:8 /NFL /NDL /NP /NJH" -f $c.P, (Join-Path $carpeta "carpetas\$k"))
        # robocopy: menos de 8 = bien
        $res.Add($(if ($code -lt 8) { "${nombre}: copiada." } else { "${nombre}: algunos archivos no se pudieron copiar (código $code)." }))
    }
}

Paso 'Escribiendo Restaurar.ps1' $total
$restaurar = @'
# Restaura este respaldo de Taller PC. Clic derecho > "Ejecutar con PowerShell" (como administrador).
$aqui = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`""; exit
}
Write-Host 'Restaurando respaldo de Taller PC...' -ForegroundColor Cyan
$wifi = Join-Path $aqui 'wifi'
if (Test-Path $wifi) { Get-ChildItem $wifi -Filter *.xml | ForEach-Object { netsh wlan add profile filename="$($_.FullName)" user=all | Out-Null }; Write-Host 'Redes Wi-Fi: listo.' -ForegroundColor Green }
$drv = Join-Path $aqui 'drivers'
if (Test-Path $drv) { Write-Host 'Instalando drivers (puede tardar)...'; pnputil /add-driver "$drv\*.inf" /subdirs /install | Out-Null; Write-Host 'Drivers: listo.' -ForegroundColor Green }
$prog = Join-Path $aqui 'programas_winget.json'
if (Test-Path $prog) { Write-Host 'Reinstalando programas con winget (puede tardar bastante)...'; winget import -i "$prog" --accept-package-agreements --accept-source-agreements --ignore-unavailable }
$carp = Join-Path $aqui 'carpetas'
if (Test-Path $carp) {
    $r = Read-Host '¿Copiar también las carpetas de vuelta a tu usuario? Si un archivo ya existe, se reemplaza por el del respaldo. (S/N)'
    if ($r -match '^[sS]') {
        $mapa = @{ Escritorio = 'Desktop'; Documentos = 'MyDocuments'; Imagenes = 'MyPictures'; Videos = 'MyVideos'; Musica = 'MyMusic' }
        foreach ($d in Get-ChildItem $carp -Directory) {
            $destino = if ($d.Name -eq 'Descargas') { Join-Path $env:USERPROFILE 'Downloads' } else { [Environment]::GetFolderPath($mapa[$d.Name]) }
            robocopy "$($d.FullName)" "$destino" /E /R:1 /W:1 /NFL /NDL /NP | Out-Null
            Write-Host "$($d.Name): listo." -ForegroundColor Green
        }
    }
}
Write-Host 'Terminado. Conviene reiniciar la PC.' -ForegroundColor Green
Read-Host 'Enter para cerrar' | Out-Null
'@
[IO.File]::WriteAllText((Join-Path $carpeta 'Restaurar.ps1'), $restaurar, (New-Object System.Text.UTF8Encoding($true)))
$leeme = "Respaldo de Taller PC del $(Get-Date -Format 'dd/MM/yyyy HH:mm') (equipo $env:COMPUTERNAME).`r`n`r`nPara restaurar: clic derecho en Restaurar.ps1 > Ejecutar con PowerShell.`r`nLa carpeta wifi tiene las contraseñas de tus redes en texto: no compartas este respaldo.`r`n"
[IO.File]::WriteAllText((Join-Path $carpeta 'LEEME.txt'), $leeme, (New-Object System.Text.UTF8Encoding($true)))

$tam = Get-TamanoCarpeta $carpeta
Write-TallerLog 'Respaldo' ("Respaldo en {0} ({1})" -f $carpeta, (Format-Tamano $tam))
$res.Add("Total: $(Format-Tamano $tam) en $carpeta")
$res.Add('Para restaurar: clic derecho en Restaurar.ps1 > Ejecutar con PowerShell.')
Set-Resumen -Titulo 'Respaldo terminado' -Texto (($res.ToArray()) -join "`n")
