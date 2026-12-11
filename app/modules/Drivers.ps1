#requires -version 5.1
<#
    MCKAY SYSTEM - Módulo Drivers
    --------------------------
    Analizar: dispositivos con problemas, drivers nuevos en Windows Update,
              BIOS instalado y links directos a la web de soporte del fabricante
              y de la placa de video. No cambia nada.
    Ejecutar: respalda TODOS los drivers actuales, crea un punto de restauración,
              instala los drivers marcados de Windows Update y vuelve a buscar
              dispositivos.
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

function Get-WebSoporte { param([string]$Fabricante)
    switch -Regex ($Fabricante) {
        'ASUS'                { 'https://www.asus.com/support/download-center/' }
        'Lenovo'              { 'https://pcsupport.lenovo.com/' }
        'HP|Hewlett'          { 'https://support.hp.com/drivers' }
        'Dell'                { 'https://www.dell.com/support/home' }
        'Acer'                { 'https://www.acer.com/support' }
        'Micro-Star|MSI'      { 'https://www.msi.com/support' }
        'Gigabyte'            { 'https://www.gigabyte.com/Support' }
        'ASRock'              { 'https://www.asrock.com/support/' }
        'Samsung'             { 'https://www.samsung.com/support/' }
        'Toshiba|Dynabook'    { 'https://support.dynabook.com/' }
        'Huawei'              { 'https://consumer.huawei.com/support/' }
        'Microsoft'           { 'https://support.microsoft.com/surface' }
        default               { '' }
    }
}
function Url-Busqueda { param([string]$Texto) 'https://www.google.com/search?q=' + [uri]::EscapeDataString("$Texto drivers soporte") }

if ($Modo -eq 'Analizar') {
    Paso 'Identificando el equipo' 3
    $cs = Get-CimInstance Win32_ComputerSystem; $bb = Get-CimInstance Win32_BaseBoard; $bios = Get-CimInstance Win32_BIOS
    $encl = Get-CimInstance Win32_SystemEnclosure
    $esNotebook = [bool](@($encl.ChassisTypes) | Where-Object { $_ -in 8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32 })
    # En notebooks importa el modelo del equipo; en PCs armadas, el de la placa madre
    $marca  = if ($esNotebook -or $cs.Manufacturer -notmatch 'System manufacturer|To be filled|Default string') { "$($cs.Manufacturer)" } else { "$($bb.Manufacturer)" }
    $modelo = if ($esNotebook -or $cs.Model -notmatch 'System Product Name|To be filled|Default string') { "$($cs.Model)" } else { "$($bb.Product)" }
    $modelo = $modelo.Trim(); $marca = $marca.Trim()
    $web = Get-WebSoporte $marca
    Log "   $marca $modelo"
    Add-Item -Id 'link:soporte' -Grupo 'Web del fabricante' -Titulo "Drivers y BIOS de $marca $modelo" -Detalle $(if ($web) { 'Abrí la página de soporte y buscá tu modelo: ahí están los drivers oficiales.' } else { 'Búsqueda de la página de soporte de tu modelo.' }) -Url $(if ($web) { $web } else { Url-Busqueda "$marca $modelo" }) -Marcado $false
    $fBios = if ($bios.ReleaseDate) { ([datetime]$bios.ReleaseDate).ToString('dd/MM/yyyy') } else { '?' }
    $viejo = $bios.ReleaseDate -and ([datetime]$bios.ReleaseDate) -lt (Get-Date).AddYears(-2)
    Add-Item -Id 'link:bios' -Grupo 'Web del fabricante' -Titulo "BIOS versión $($bios.SMBIOSBIOSVersion) del $fBios" -Detalle $(if ($viejo) { 'Tiene más de 2 años: fijate si hay una versión nueva. Actualizar el BIOS es delicado: seguí las instrucciones del fabricante y no apagues la PC.' } else { 'Es reciente.' }) -Url (Url-Busqueda "$marca $modelo BIOS") -Marcado $false

    foreach ($v in @(Get-CimInstance Win32_VideoController)) {
        $n = "$($v.Name)"
        $u = if ($n -match 'NVIDIA') { 'https://www.nvidia.com/es-la/drivers/' } elseif ($n -match 'AMD|Radeon') { 'https://www.amd.com/es/support/download/drivers.html' } elseif ($n -match 'Intel') { 'https://www.intel.com/content/www/us/en/support/detect.html' } else { '' }
        if ($u) {
            $f = if ($v.DriverDate) { ([datetime]$v.DriverDate).ToString('dd/MM/yyyy') } else { '?' }
            Add-Item -Id 'link:video' -Grupo 'Placa de video' -Titulo "Driver de $n" -Detalle "Instalado: versión $($v.DriverVersion) del $f. La página oficial detecta tu placa y te da el último." -Url $u -Marcado $false
        }
    }

    Paso 'Buscando dispositivos con problemas' 3
    $prob = @(Get-CimInstance Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0' | Where-Object { $_.ConfigManagerErrorCode -ne 45 -and $_.ConfigManagerErrorCode -ne 22 })
    foreach ($d in $prob) {
        Add-Item -Id "info:dev" -Grupo 'Dispositivos con problemas' -Titulo "$($d.Name)" -Detalle ("Código de error {0}. ID de hardware: {1}" -f $d.ConfigManagerErrorCode, (@($d.HardwareID) | Select-Object -First 1)) -Marcado $false
    }
    if ($prob.Count) { Add-Item -Id 'rescan' -Grupo 'Dispositivos con problemas' -Titulo 'Volver a buscar dispositivos y drivers' -Detalle 'Windows revisa de nuevo el hardware e intenta instalar lo que falta.' -Marcado $true }
    Log ("   {0} con problemas." -f (Plural $prob.Count 'dispositivo' 'dispositivos'))

    Paso 'Buscando drivers nuevos en Windows Update' 3
    try {
        $wd = @(Get-WUPendientes 'Driver')
        foreach ($u in $wd) {
            $f = if ($u.DriverVerDate) { ([datetime]$u.DriverVerDate).ToString('dd/MM/yyyy') } else { '' }
            Add-Item -Id "wu:$($u.Identity.UpdateID)" -Grupo 'Drivers en Windows Update' -Titulo $u.Title -Detalle $(if ($f) { "Versión del $f · $($u.DriverClass)" } else { "$($u.DriverClass)" }) -Tamano (Format-Tamano ([double]$u.MaxDownloadSize)) -Marcado $true
        }
        Log ("   {0} en Windows Update." -f (Plural $wd.Count 'driver nuevo' 'drivers nuevos'))
    } catch { Log "   No se pudo consultar Windows Update: $($_.Exception.Message)" 'Yellow' }

    Add-Item -Id 'respaldo' -Grupo 'Respaldo' -Titulo 'Respaldar todos los drivers instalados' -Detalle 'Copia los drivers actuales a la carpeta de McKay System, para reinstalarlos si algo sale mal o después de formatear. Se hace siempre antes de instalar drivers.' -Tamano '1-3 min' -Marcado $true
    Publish-Items
    Write-TallerLog 'Drivers' ("Análisis: {0} con problemas, {1}" -f $prob.Count, (Plural $Items.Count 'ítem' 'ítems'))
    return
}

# ===================== EJECUTAR =====================
$wuIds = @($Ids | Where-Object { $_ -like 'wu:*' } | ForEach-Object { $_.Substring(3) })
$hacerRespaldo = ('respaldo' -in $Ids) -or $wuIds.Count
$total = [int]$hacerRespaldo + [int]([bool]$wuIds.Count) * 2 + [int]('rescan' -in $Ids)
$res = New-Object System.Collections.Generic.List[string]
$reinicio = $false

if ($hacerRespaldo) {
    Paso 'Respaldando los drivers actuales' $total
    $dest = Join-Path $TallerDatos ('respaldos\drivers_{0:yyyy-MM-dd_HHmm}' -f (Get-Date))
    try {
        New-Item -ItemType Directory -Path $dest -Force | Out-Null
        $n = @(Export-WindowsDriver -Online -Destination $dest -ErrorAction Stop).Count
        $res.Add("Respaldo: $(Plural $n 'driver guardado' 'drivers guardados') en $dest")
        Log "   $(Plural $n 'driver respaldado' 'drivers respaldados')." 'Green'
        Write-TallerLog 'Drivers' "Respaldo de $n drivers en $dest"
    } catch { Add-Aviso $_.Exception.Message 'Copia de respaldo de los drivers'; Log "   Error: $($_.Exception.Message)" 'Red' }
}

if ($wuIds.Count) {
    Paso 'Creando punto de restauración' $total
    [void](New-PuntoRestauracion 'McKay System - antes de instalar drivers')
    Paso 'Instalando drivers de Windows Update' $total
    try {
        $r = Install-WUActualizaciones $wuIds
        $res.Add(("Drivers: {0}, {1} con error." -f (Plural $r.Ok 'instalado' 'instalados'), $r.Error))
        if ($r.Reinicio) { $reinicio = $true }
        Write-TallerLog 'Drivers' ("Windows Update: {0} bien, {1} con error" -f $r.Ok, $r.Error)
    } catch { Add-Aviso $_.Exception.Message 'Drivers desde Windows Update'; Log "   Error: $($_.Exception.Message)" 'Red' }
}

if ('rescan' -in $Ids) {
    Paso 'Buscando dispositivos de nuevo' $total
    [void](Invoke-Externo 'pnputil.exe' '/scan-devices')
    Start-Sleep -Seconds 5
    $quedan = @(Get-CimInstance Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0' | Where-Object { $_.ConfigManagerErrorCode -notin 22, 45 }).Count
    $res.Add($(if ($quedan) { "$(if ($quedan -eq 1) { 'Queda 1 dispositivo' } else { "Quedan $quedan dispositivos" }) con problemas: buscá su driver en la web del fabricante." } else { 'Todos los dispositivos funcionan.' }))
}

Set-Resumen -Titulo 'Drivers: terminado' -Texto ($res -join "`n") -Reinicio $reinicio
