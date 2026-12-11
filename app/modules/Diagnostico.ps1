#requires -version 5.1
<#
    MCKAY SYSTEM - Módulo Diagnóstico (motor)
    ---------------------------------------
    * Solo LEE información: no instala, no borra y no cambia configuraciones.
    * Lo usa la app (TallerPC.ps1) en segundo plano, pero también se puede
      ejecutar solo en una consola:  .\Diagnostico.ps1 -Completo -Anonimizar
    * Genera un informe HTML (puntaje de salud y prioridades), un TXT listo
      para una IA y un registro en el historial del equipo.
#>
[CmdletBinding()]
param(
    [switch]$Completo,      # además verifica los archivos de Windows (sfc /verifyonly)
    [switch]$Anonimizar,    # oculta nombre de equipo, usuario y números de serie en el informe
    [string]$Salida,        # carpeta para los informes (por defecto %LOCALAPPDATA%\TallerPC\informes)
    $Sync                   # hashtable sincronizada que pasa la app (log y progreso)
)

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference    = 'SilentlyContinue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
Add-Type -AssemblyName System.Windows.Forms
$AppDir = Split-Path -Parent $PSScriptRoot
. (Join-Path $AppDir 'core\Common.ps1')
. (Join-Path $PSScriptRoot 'Puntaje.ps1')
. (Join-Path $PSScriptRoot 'Informe.ps1')

# Si una prueba falla, se anota la línea exacta en el registro y el análisis sigue con la próxima
trap {
    $msg = '{0} | {1}' -f $_.Exception.Message, ("$($_.InvocationInfo.PositionMessage)" -replace '\s+', ' ')
    Write-TallerLog 'Diagnóstico' "ERROR: $msg"
    if ($Sync) { $Sync.Error = $msg }
    continue
}


$Inicio    = Get-Date
$ScriptDir = Split-Path -Parent $PSCommandPath
$EsAdmin   = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$Desde90   = (Get-Date).AddDays(-90)
$Desde180  = (Get-Date).AddDays(-180)

# =====================================================================
#  UTILIDADES
# =====================================================================
$Hallazgos = New-Object System.Collections.Generic.List[object]
$Sensibles = New-Object System.Collections.Generic.List[string]
$Secciones = New-Object System.Collections.Generic.List[object]
$SecActual = $null
$CatActual = 'Windows'
$NumSec    = 0
$PasosTotales = 17

function Log { param([string]$Texto = '', [string]$Color = 'Gray')
    if ($Sync) { $Sync.Log.Enqueue($Texto) } else { Write-Host $Texto -ForegroundColor $Color }
}

function Paso { param([int]$N, [string]$Titulo)
    if ($Sync) { $Sync.Paso = $N; $Sync.Total = $PasosTotales; $Sync.Estado = $Titulo }
}

function Seccion { param([string]$Titulo, [string]$Cat = 'Windows')
    $script:SecActual = [pscustomobject]@{ Titulo = $Titulo; Lineas = (New-Object System.Collections.Generic.List[string]) }
    $Secciones.Add($script:SecActual)
    $script:CatActual = $Cat
    $script:NumSec++
    Paso $script:NumSec ($Titulo -replace '^[A-Z0-9]+\.\s*', '')
    Log ''
    Log ">> $Titulo" 'Cyan'
}

function Out-R { param([string]$Texto = '') if ($script:SecActual) { $script:SecActual.Lineas.Add($Texto) } }

function Sub { param([string]$Titulo) Out-R ''; Out-R "--- $Titulo ---" }

# Niveles: FALLA, REVISAR, MEJORA (limpieza/optimización), INFO, OK
# Categorías: Hardware, Windows, Seguridad, Rendimiento (para el puntaje)
# Modulo: módulo de McKay System que lo resuelve (Limpiar, Reparar, Drivers, Actualizar, Optimizar, Seguridad, Rendimiento)
function Hallazgo { param([string]$Componente, [string]$Nivel, [string]$Detalle, [string]$Accion = '', [string]$Modulo = '', [string]$Cat = '')
    if (-not $Cat) { $Cat = $script:CatActual }
    $Hallazgos.Add([pscustomobject]@{ Componente = $Componente; Nivel = $Nivel; Detalle = $Detalle; Accion = $Accion; Modulo = $Modulo; Categoria = $Cat })
    $color = switch ($Nivel) { 'FALLA' { 'Red' } 'REVISAR' { 'Yellow' } 'MEJORA' { 'Cyan' } 'OK' { 'Green' } default { 'Gray' } }
    Log ("   [{0}] {1}: {2}" -f $Nivel, $Componente, $Detalle) $color
}

# Saca caracteres basura que a veces traen los chips (ej. "KHX3466C16ÿ4/8GX")
function Limpio { param($t) ("$t" -replace '[^\x20-\x7EÀ-þ]', '').Trim() }

# Velocidad nominal de un módulo de RAM según su número de parte (null si no se reconoce)
function VelocidadNominalRAM { param([string]$PN)
    if (-not $PN) { return $null }
    if ($PN -match 'KF\d(\d{2})C\d{2}') { return [int]$matches[1] * 100 }           # Kingston Fury: KF432C16 = 3200
    if ($PN -match '(?<!\d)([2-8]\d{3})C\d{2}') { return [int]$matches[1] }        # KHX3466C16, CMK...3200C16, F4-3600C18
    if ($PN -match '(?i)DDR[45]-([2-8]\d{3})') { return [int]$matches[1] }
    return $null
}

function Tabla { param($Datos)
    $Datos = @($Datos)
    if ($Datos.Count) {
        (($Datos | Format-Table -AutoSize -Wrap | Out-String -Width 230).TrimEnd()) -split "`r?`n" | ForEach-Object { Out-R $_ }
    } else { Out-R '(sin datos)' }
}

function Sens { param($Valor)
    $v = "$Valor".Trim()
    if ($v.Length -ge 3 -and $v -notmatch '^(0+|To be filled.*|Default string|None|N/A|System Serial Number|Not Specified|Unknown)$') { $Sensibles.Add($v) }
}

function CIM { param([string]$Clase, [string]$NS = 'root/cimv2', [string]$Filtro)
    try {
        if ($Filtro) { Get-CimInstance -ClassName $Clase -Namespace $NS -Filter $Filtro -ErrorAction Stop }
        else         { Get-CimInstance -ClassName $Clase -Namespace $NS -ErrorAction Stop }
    } catch { $null }
}

function Eventos { param([hashtable]$Filtro, [int]$Max = 1000)
    try { @(Get-WinEvent -FilterHashtable $Filtro -MaxEvents $Max -ErrorAction Stop) } catch { @() }
}

function Corto { param($Texto, [int]$Largo = 150)
    $t = ("$Texto" -replace '\s+', ' ').Trim()
    if ($t.Length -gt $Largo) { $t.Substring(0, $Largo) + '...' } else { $t }
}

function Agrupar { param($Lista, [scriptblock]$Clave, [int]$Top = 15)
    @($Lista) | Group-Object $Clave | Sort-Object Count -Descending | Select-Object -First $Top | ForEach-Object {
        $ult = ($_.Group | Sort-Object TimeCreated -Descending | Select-Object -First 1).TimeCreated
        [pscustomobject]@{ Veces = $_.Count; 'Última vez' = $ult.ToString('yyyy-MM-dd HH:mm'); Detalle = (Corto $_.Name 120) }
    }
}

function DatosEvento { param($Evento)
    $d = @{}
    try { $x = [xml]$Evento.ToXml(); foreach ($n in @($x.Event.EventData.Data)) { if ($n.Name) { $d[$n.Name] = $n.'#text' } } } catch {}
    return $d
}

function Fecha { param($d) if ($d) { try { ([datetime]$d).ToString('yyyy-MM-dd') } catch { "$d" } } else { '' } }
function GB { param($Bytes) if ($Bytes) { [math]::Round([double]$Bytes / 1GB, 1) } else { 0 } }
function ND { param($v) if ($null -ne $v -and "$v" -ne '') { $v } else { 'no informado' } }

function Peor { param([string]$A, [string]$B)
    $o = @{ 'OK' = 0; 'INFO' = 1; 'MEJORA' = 2; 'REVISAR' = 3; 'FALLA' = 4 }
    if ($o[$B] -gt $o[$A]) { $B } else { $A }
}

# Extrae la ruta del ejecutable de una línea de comando
function RutaExe { param([string]$Cmd)
    if (-not $Cmd) { return $null }
    $c = [Environment]::ExpandEnvironmentVariables($Cmd.Trim())
    $c = $c -replace '^\\\?\?\\', ''
    $c = $c -replace '^\\SystemRoot', $env:windir
    if ($c -match '^"([^"]+)"') { $c = $matches[1] }
    elseif ($c -match '^(.+?\.(exe|dll|sys|com|bat|cmd|ps1|vbs|js|msc|cpl|scr))(\s|,|$)') { $c = $matches[1] }
    else { $c = ($c -split '\s+')[0] }
    if ($c -match '^(system32|syswow64)\\') { $c = "$env:windir\$c" }
    return $c
}

function EsRutaCompleta { param([string]$p) return [bool]($p -and $p -match '^[A-Za-z]:\\') }



function EstadoCargador {
    try { return [System.Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus.ToString() } catch { return 'Unknown' }
}

# =====================================================================
#  INICIO
# =====================================================================
Log '================================================================='
Log '   MCKAY SYSTEM - Diagnóstico (solo lectura)' 'Cyan'
Log '================================================================='
Log ' Este análisis NO instala, NO borra y NO cambia nada.'
if ($EsAdmin) { Log ' Permisos de administrador: SÍ (análisis completo)' 'Green' }
else          { Log ' Permisos de administrador: NO (algunas pruebas se van a saltear)' 'Yellow' }
Log $(if ($Completo) { ' Modo: Completo (incluye verificación de archivos de Windows)' } else { ' Modo: Normal' })
Log ' Preparando...'
Paso 0 'Preparando'

# Datos base que se usan en varias secciones
$cs   = CIM Win32_ComputerSystem
$os   = CIM Win32_OperatingSystem
$bios = CIM Win32_BIOS
$bb   = CIM Win32_BaseBoard
$encl = CIM Win32_SystemEnclosure
$csp  = CIM Win32_ComputerSystemProduct
$bat  = @(CIM Win32_Battery)
$pnp  = @(Get-PnpDevice -PresentOnly)
$EsLaptop = [bool](@($encl.ChassisTypes) | Where-Object { $_ -in 8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32 }) -or ($bat.Count -gt 0)

Sens $env:COMPUTERNAME; Sens $env:USERNAME; Sens $bios.SerialNumber; Sens $bb.SerialNumber
Sens $encl.SerialNumber; Sens $csp.IdentifyingNumber; Sens $csp.UUID
try { Sens ((Get-CimInstance Win32_UserAccount -Filter "Name='$env:USERNAME' AND LocalAccount=True" -ErrorAction Stop).FullName) } catch {}

# Búsqueda en Windows Update en segundo plano (tarda; se consulta al final)
$jobWU = Start-Job -ScriptBlock {
    try {
        $ses = New-Object -ComObject Microsoft.Update.Session
        $bus = $ses.CreateUpdateSearcher()
        $res = $bus.Search("IsInstalled=0 and IsHidden=0")
        foreach ($u in $res.Updates) {
            if ($u.Type -eq 2) {
                [pscustomobject]@{ Tipo = 'Driver'; Titulo = $u.Title; Clase = $u.DriverClass; Fecha = $u.DriverVerDate }
            } else {
                [pscustomobject]@{ Tipo = 'Software'; Titulo = $u.Title; Clase = ''; Fecha = $u.LastDeploymentChangeTime }
            }
        }
    } catch { [pscustomobject]@{ Tipo = 'ERROR'; Titulo = $_.Exception.Message; Clase = ''; Fecha = $null } }
}

# =====================================================================
#  A. PRUEBAS MANUALES (se incluyen si se hicieron en las últimas 24 h)
#     Se hacen aparte con PruebasManuales.ps1 (botón en la app).
# =====================================================================
$Manual = Get-PruebasManuales
if ($Manual) {
    Seccion ("A. PRUEBAS MANUALES (hechas {0})" -f (Format-Fecha "$($Manual.Fecha)")) 'Hardware'
    foreach ($r in @($Manual.Resultados)) {
        Hallazgo $r.Componente $r.Nivel $r.Detalle -Accion "$($r.Accion)"
        Out-R ("{0,-30}: [{1}] {2}" -f $r.Componente, $r.Nivel, $r.Detalle)
    }
    foreach ($n in @($Manual.Notas)) { Out-R $n }
}


# =====================================================================
#  1. EQUIPO Y WINDOWS
# =====================================================================
Seccion '1. EQUIPO Y WINDOWS' 'Windows'
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$uptime = (Get-Date) - $os.LastBootUpTime
Out-R ("Equipo              : {0} {1}" -f $cs.Manufacturer, $cs.Model)
Out-R ("Tipo                : {0}" -f $(if ($EsLaptop) { 'Portátil' } else { 'Escritorio / otro' }))
Out-R ("Nº de serie / Tag   : {0}" -f $bios.SerialNumber)
Out-R ("Windows             : {0} {1} - versión {2}, compilación {3}.{4}" -f $os.Caption, $os.OSArchitecture, $cv.DisplayVersion, $os.BuildNumber, $cv.UBR)
Out-R ("Windows instalado   : {0}" -f (Fecha $os.InstallDate))
Out-R ("Último encendido    : {0}  (hace {1} días y {2} horas)" -f $os.LastBootUpTime, $uptime.Days, $uptime.Hours)
Out-R ("BIOS                : {0} versión {1}, fecha {2}" -f $bios.Manufacturer, $bios.SMBIOSBIOSVersion, (Fecha $bios.ReleaseDate))
Out-R ("Placa madre         : {0} {1}" -f $bb.Manufacturer, $bb.Product)
Out-R ("Modo de arranque    : {0}" -f $(if ($env:firmware_type) { $env:firmware_type } else { 'desconocido' }))
Out-R ("Análisis como admin : {0}" -f $(if ($EsAdmin) { 'Sí' } else { 'No (datos parciales)' }))

if ($os.Caption -match 'Windows (7|8)') { Hallazgo 'Windows' 'FALLA' 'Sistema operativo sin soporte ni actualizaciones de seguridad.' -Accion 'Pasar a Windows 11 si el equipo lo permite.' }
elseif ($os.Caption -match 'Windows 10') { Hallazgo 'Windows' 'REVISAR' 'Windows 10 dejó de recibir actualizaciones de seguridad gratuitas el 14/10/2025.' -Accion 'Pasar a Windows 11 si el equipo es compatible, o anotarse en las actualizaciones extendidas (ESU).' }
else { Hallazgo 'Windows' 'OK' ("{0} {1}" -f $os.Caption, $cv.DisplayVersion) }

if ($bios.ReleaseDate -and $bios.ReleaseDate -lt (Get-Date).AddYears(-3)) {
    Hallazgo 'BIOS' 'INFO' ("Versión {0} del {1}." -f $bios.SMBIOSBIOSVersion, (Fecha $bios.ReleaseDate)) -Accion 'Comparar con la última versión en la web del fabricante de la placa o notebook.' -Modulo 'Drivers'
} else { Hallazgo 'BIOS' 'OK' ("Versión {0} del {1}." -f $bios.SMBIOSBIOSVersion, (Fecha $bios.ReleaseDate)) }

if ($uptime.TotalDays -gt 14) { Hallazgo 'Reinicio' 'MEJORA' ("Hace {0} días que no se reinicia." -f $uptime.Days) -Accion 'Reiniciar (no apagar): con el inicio rápido, apagar no limpia la memoria.' -Cat 'Rendimiento' }

Sub 'Activación de Windows'
Log '   Consultando la licencia (puede tardar unos segundos)...'
$lic = @(CIM SoftwareLicensingProduct -Filtro "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL") | Where-Object { $_.Name -match 'Windows' } | Select-Object -First 1
$estLic = @{ 0 = 'Sin licencia'; 1 = 'Activado'; 2 = 'Período de gracia inicial'; 3 = 'Período de gracia adicional'; 4 = 'Período de gracia no genuino'; 5 = 'Notificación (NO activado)'; 6 = 'Período de gracia extendido' }
if ($lic) {
    Out-R ("Licencia: {0}" -f $lic.Description)
    Out-R ("Estado  : {0}" -f $estLic[[int]$lic.LicenseStatus])
    if ([int]$lic.LicenseStatus -eq 1) { Hallazgo 'Activación de Windows' 'OK' 'Windows está activado.' }
    else { Hallazgo 'Activación de Windows' 'REVISAR' ("Windows NO está activado: {0}." -f $estLic[[int]$lic.LicenseStatus]) -Accion 'Activar Windows con una licencia válida (Configuración > Sistema > Activación).' }
} else { Out-R 'No se pudo consultar la licencia.' }

$reinicioPend = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
                (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
Out-R ("Reinicio pendiente por actualizaciones: {0}" -f $(if ($reinicioPend) { 'SÍ' } else { 'No' }))
if ($reinicioPend) { Hallazgo 'Actualizaciones' 'REVISAR' 'Hay un reinicio pendiente para terminar de instalar actualizaciones.' -Accion 'Reiniciar la PC.' }

# =====================================================================
#  2. PROCESADOR
# =====================================================================
Seccion '2. PROCESADOR' 'Hardware'
foreach ($c in @(CIM Win32_Processor)) {
    Out-R ("Modelo             : {0}" -f "$($c.Name)".Trim())
    Out-R ("Núcleos / hilos    : {0} / {1}" -f $c.NumberOfCores, $c.NumberOfLogicalProcessors)
    Out-R ("Velocidad nominal  : {0} MHz" -f $c.MaxClockSpeed)
    Out-R ("Estado             : {0}" -f $c.Status)
    if ($c.Status -and $c.Status -ne 'OK') { Hallazgo 'Procesador' 'FALLA' "Windows informa estado '$($c.Status)'." }
}

Sub 'Medición de 20 segundos: velocidad y limitaciones'
Log '   Midiendo el procesador durante 20 segundos...'
$m = @()
for ($i = 0; $i -lt 20; $i++) {
    $p = CIM Win32_PerfFormattedData_Counters_ProcessorInformation -Filtro "Name='_Total'"
    if ($p) { $m += [pscustomobject]@{ Uso = [double]$p.PercentProcessorTime; Rend = [double]$p.PercentProcessorPerformance; Limite = [double]$p.PercentPerformanceLimit } }
    Start-Sleep -Milliseconds 900
}
if ($m.Count) {
    $usoProm = [math]::Round(($m | Measure-Object Uso -Average).Average)
    $rendProm = [math]::Round(($m | Measure-Object Rend -Average).Average)
    $limProm = [math]::Round(($m | Measure-Object Limite -Average).Average)
    $limMin = [math]::Round(($m | Measure-Object Limite -Minimum).Minimum)
    $alim = EstadoCargador
    Out-R ("Uso promedio                 : {0} %" -f $usoProm)
    Out-R ("Rendimiento promedio         : {0} % de la velocidad nominal (más de 100 % = turbo)" -f $rendProm)
    Out-R ("Alimentación en la medición  : {0}" -f $(switch ($alim) { 'Online' { 'Cargador conectado' } 'Offline' { 'Batería' } default { 'Desconocida' } }))
    if ($limProm -gt 0) {
        Out-R ("Límite de rendimiento        : {0} % promedio, {1} % mínimo (100 % = sin limitaciones)" -f $limProm, $limMin)
        if ($limProm -lt 75) { Hallazgo 'Procesador (velocidad)' 'REVISAR' "Trabajó limitado al $limProm %." -Accion 'Limpiar polvo y revisar la pasta térmica; usar el cargador original; plan de energía Equilibrado o superior.' }
        elseif ($limProm -lt 95) { Hallazgo 'Procesador (velocidad)' 'INFO' "Limitación leve ($limProm %), probablemente por el plan de energía o por estar a batería." }
        else { Hallazgo 'Procesador (velocidad)' 'OK' 'Sin limitaciones de velocidad durante la medición.' }
    } else { Out-R 'Límite de rendimiento        : este equipo no lo informa.' }
} else { Out-R 'No se pudo medir el procesador.' }

Sub 'Temperatura'
$tz = @(CIM MSAcpi_ThermalZoneTemperature -NS 'root/wmi')
$tzOk = $false
foreach ($z in $tz) {
    $t = [math]::Round(($z.CurrentTemperature / 10) - 273.15, 1)
    if ($t -gt 5 -and $t -lt 125) {
        $tzOk = $true
        Out-R ("Sensor ACPI ({0}): {1} °C" -f ($z.InstanceName -replace '.*\\', ''), $t)
        if ($t -ge 90) { Hallazgo 'Temperatura (sensor ACPI)' 'REVISAR' "Un sensor marca $t °C (dato referencial)." }
    }
}
if ($tzOk) { Out-R 'Nota: este sensor no siempre es el del procesador y en muchas portátiles marca un valor fijo. Es solo referencial.' }
else { Out-R 'Windows no expone la temperatura en este equipo (es normal). Para medirla hace falta un programa como HWMonitor o Core Temp.' }

Sub 'Errores de hardware registrados (WHEA, últimos 180 días)'
$whea = Eventos @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger'; StartTime = $Desde180 } 500
if ($whea.Count) {
    Tabla (Agrupar $whea { "ID $($_.Id): " + (Corto $_.Message 110) })
    $graves = @($whea | Where-Object { $_.Level -le 2 })
    if ($graves.Count) { Hallazgo 'Errores de hardware' 'FALLA' "Windows registró $(Plural $graves.Count 'error grave' 'errores graves') de hardware en los últimos 6 meses. Pueden venir del procesador, la RAM o la placa madre." -Accion 'Probar la RAM y revisar temperaturas; si se repite, llevar a servicio técnico.' }
    else { Hallazgo 'Errores de hardware' 'REVISAR' "Windows corrigió solo $(Plural $whea.Count 'error' 'errores') de hardware en los últimos 6 meses. Si se repiten mucho, conviene investigar." }
} else { Out-R 'Ninguno.'; Hallazgo 'Errores de hardware' 'OK' 'Sin errores de hardware en los últimos 6 meses.' }

Sub 'Limitaciones de velocidad impuestas por el BIOS (últimos 90 días)'
$thr = Eventos @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Processor-Power'; Id = 37; StartTime = $Desde90 } 2000
Out-R ("Veces registradas: {0}" -f $thr.Count)
if ($thr.Count) {
    Out-R ("Última vez: {0}" -f ($thr | Sort-Object TimeCreated -Descending | Select-Object -First 1).TimeCreated)
    $nivelThr = if ($thr.Count -ge 20) { 'REVISAR' } else { 'INFO' }
    Hallazgo 'Procesador (limitaciones del BIOS)' $nivelThr "El BIOS bajó la velocidad del procesador $($thr.Count) veces en 90 días." -Accion 'Suele ser temperatura: limpiar ventiladores y disipador, cambiar pasta térmica.'
}

# =====================================================================
#  3. MEMORIA RAM
# =====================================================================
Seccion '3. MEMORIA RAM' 'Hardware'
$mods = @(CIM Win32_PhysicalMemory)
$arr  = CIM Win32_PhysicalMemoryArray | Select-Object -First 1
$instalada = [double](($mods | Measure-Object Capacity -Sum).Sum)
$visible   = [double]$os.TotalVisibleMemorySize * 1KB
$libre     = [double]$os.FreePhysicalMemory * 1KB
$tipos = @{ 20 = 'DDR'; 21 = 'DDR2'; 24 = 'DDR3'; 26 = 'DDR4'; 29 = 'LPDDR3'; 30 = 'LPDDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }
Out-R ("Instalada           : {0} GB" -f (GB $instalada))
Out-R ("Utilizable          : {0} GB" -f (GB $visible))
if ($visible) { Out-R ("En uso ahora        : {0} % ({1} GB libres)" -f [math]::Round((1 - $libre / $visible) * 100), (GB $libre)) }
if ($arr) {
    Out-R ("Ranuras             : {0} de {1} ocupadas" -f $mods.Count, $arr.MemoryDevices)
    $maxKB = if ($arr.MaxCapacityEx) { $arr.MaxCapacityEx } else { $arr.MaxCapacity }
    if ($maxKB) { Out-R ("Máximo según placa  : {0} GB (dato del BIOS; a veces no es exacto)" -f [math]::Round($maxKB / 1MB)) }
}
Sub 'Módulos instalados'
Tabla ($mods | ForEach-Object {
    [pscustomobject]@{ Ranura = $_.DeviceLocator; Fabricante = (Limpio $_.Manufacturer); Modelo = (Limpio $_.PartNumber)
        GB = (GB $_.Capacity); Tipo = $tipos[[int]$_.SMBIOSMemoryType]; 'MHz' = $_.Speed; 'MHz en uso' = $_.ConfiguredClockSpeed }
})
foreach ($mm in $mods) { Sens $mm.SerialNumber }

$nivelRam = 'OK'; $txtRam = "{0} GB en {1}" -f (GB $instalada), (Plural $mods.Count 'módulo' 'módulos')
if ($instalada -and $visible -lt ($instalada * 0.85)) { $nivelRam = Peor $nivelRam 'REVISAR'; $txtRam += ". Windows solo puede usar $(GB $visible) GB de $(GB $instalada) GB (módulo mal reconocido o mucha reserva para video)" }
if ($instalada -and $instalada -lt 4GB) { $nivelRam = Peor $nivelRam 'REVISAR'; $txtRam += '. Poca RAM para Windows actual' }
elseif ($instalada -and $instalada -lt 8.5GB) { $nivelRam = Peor $nivelRam 'INFO'; $txtRam += '. Justa para uso con muchos programas o pestañas; 16 GB sería lo ideal' }
if ($mods.Count -ge 2 -and (@($mods | Select-Object -ExpandProperty Capacity -Unique).Count -gt 1 -or @($mods | Select-Object -ExpandProperty Speed -Unique).Count -gt 1)) { $txtRam += '. Los módulos son distintos entre sí (funciona, pero lo ideal es que sean iguales)' }
Hallazgo 'Memoria RAM' $nivelRam $txtRam

# Velocidad real vs. nominal (perfil XMP/DOCP sin activar)
$ramVel = @($mods | ForEach-Object { [pscustomobject]@{ Nominal = (VelocidadNominalRAM (Limpio $_.PartNumber)); Actual = [int]$_.ConfiguredClockSpeed } })
$nomMin = ($ramVel | Where-Object { $_.Nominal } | Measure-Object Nominal -Minimum).Minimum
$actMax = ($ramVel | Measure-Object Actual -Maximum).Maximum
if ($nomMin -and $actMax -and $nomMin -ge ($actMax * 1.1)) {
    $perfil = if ("$((CIM Win32_Processor | Select-Object -First 1).Manufacturer)" -match 'AMD') { 'DOCP / EXPO' } else { 'XMP' }
    Out-R ("Velocidad           : los módulos son de {0} MHz pero funcionan a {1} MHz." -f $nomMin, $actMax)
    Hallazgo 'Velocidad de la RAM' 'MEJORA' ("Los módulos son de {0} MHz y funcionan a {1} MHz: se pierde rendimiento." -f $nomMin, $actMax) -Accion ("Activar el perfil {0} en el BIOS. Si el equipo queda inestable, elegir una velocidad intermedia." -f $perfil) -Modulo 'Rendimiento' -Cat 'Rendimiento'
}

Sub 'Resultados del Diagnóstico de memoria de Windows'
$md = Eventos @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-MemoryDiagnostics-Results' } 10
if ($md.Count) {
    Tabla ($md | ForEach-Object { [pscustomobject]@{ Fecha = $_.TimeCreated.ToString('yyyy-MM-dd'); ID = $_.Id; Resultado = (Corto $_.Message 140) } })
    $ult = $md | Sort-Object TimeCreated -Descending | Select-Object -First 1
    if ($ult.Message -match '(?i)no errors|ning.n error|no detect. errores|sin errores|no se detectaron') { Hallazgo 'Prueba de RAM' 'OK' ("La última prueba de memoria ({0}) no encontró errores." -f $ult.TimeCreated.ToString('yyyy-MM-dd')) }
    elseif ($ult.Message -match '(?i)hardware errors|errores de hardware|detect. errores') { Hallazgo 'Prueba de RAM' 'FALLA' ("La última prueba de memoria ({0}) encontró errores: la RAM puede estar fallando." -f $ult.TimeCreated.ToString('yyyy-MM-dd')) }
    else { Hallazgo 'Prueba de RAM' 'INFO' 'Hay resultados de prueba de memoria; ver el detalle.' }
} else {
    Out-R 'Nunca se ejecutó el Diagnóstico de memoria de Windows en este equipo.'
    Out-R 'Para probar la RAM a fondo: Inicio > "Diagnóstico de memoria de Windows" > "Reiniciar ahora y comprobar".'
    Hallazgo 'Prueba de RAM' 'INFO' 'Nunca se probó la RAM a fondo.' -Accion 'Inicio > "Diagnóstico de memoria de Windows" > Reiniciar ahora y comprobar.'
}

# =====================================================================
#  4. DISCO
# =====================================================================
Seccion '4. DISCO (ALMACENAMIENTO)' 'Hardware'
$discos = @(Get-PhysicalDisk)
$nombresRep = @($discos | Group-Object FriendlyName | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name })
$iDisco = 0
foreach ($d in $discos) {
    $iDisco++
    $nomD = if ($d.FriendlyName -in $nombresRep) { "{0} ({1} GB, #{2})" -f $d.FriendlyName, (GB $d.Size), $iDisco } else { $d.FriendlyName }
    Sens $d.SerialNumber
    Sub ("Disco: {0}" -f $nomD)
    Out-R ("Tipo / conexión      : {0} / {1}" -f $d.MediaType, $d.BusType)
    Out-R ("Capacidad            : {0} GB" -f (GB $d.Size))
    Out-R ("Estado de salud      : {0}  (operativo: {1})" -f $d.HealthStatus, (@($d.OperationalStatus) -join ', '))
    Out-R ("Firmware             : {0}" -f $d.FirmwareVersion)
    $rc = $null
    try { $rc = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch {}
    if ($rc) {
        Out-R ("Temperatura          : {0}" -f $(if ($rc.Temperature) { "$($rc.Temperature) °C (máxima registrada: $(ND $rc.TemperatureMax) °C)" } else { 'no informada' }))
        Out-R ("Desgaste             : {0}" -f $(if ($null -ne $rc.Wear) { "$($rc.Wear) %" } else { 'no informado' }))
        Out-R ("Horas encendido      : {0}" -f (ND $rc.PowerOnHours))
        Out-R ("Errores de lectura   : total {0}, sin corregir {1}" -f (ND $rc.ReadErrorsTotal), (ND $rc.ReadErrorsUncorrected))
        Out-R ("Errores de escritura : total {0}, sin corregir {1}" -f (ND $rc.WriteErrorsTotal), (ND $rc.WriteErrorsUncorrected))
    } elseif (-not $EsAdmin) { Out-R 'Contadores detallados: requieren permisos de administrador.' }
    else { Out-R 'Contadores detallados: este disco no los informa a Windows.' }

    $nivel = 'OK'; $txt = "$($d.MediaType) de $(GB $d.Size) GB, salud: $($d.HealthStatus)"
    switch ("$($d.HealthStatus)") {
        'Warning'   { $nivel = 'REVISAR'; $txt += '. Windows marca una advertencia: hacer copia de seguridad' }
        'Unhealthy' { $nivel = 'FALLA';   $txt += '. Windows marca el disco como NO sano: hacer copia de seguridad YA y reemplazarlo' }
    }
    if ($rc) {
        if ($rc.Wear -ge 90) { $nivel = Peor $nivel 'FALLA'; $txt += ". Desgaste $($rc.Wear) %: casi al final de su vida útil" }
        elseif ($rc.Wear -ge 70) { $nivel = Peor $nivel 'REVISAR'; $txt += ". Desgaste alto ($($rc.Wear) %)" }
        if (([int]$rc.ReadErrorsUncorrected + [int]$rc.WriteErrorsUncorrected) -gt 0) { $nivel = Peor $nivel 'REVISAR'; $txt += '. Tiene errores de lectura/escritura sin corregir' }
        if ($rc.Temperature -ge 65) { $nivel = Peor $nivel 'REVISAR'; $txt += ". Temperatura alta ($($rc.Temperature) °C)" }
    }
    Hallazgo ("Disco {0}" -f $nomD) $nivel $txt -Accion $(if ($nivel -in 'FALLA', 'REVISAR') { 'Hacer ya una copia de seguridad de tus archivos y planear el reemplazo del disco.' } else { '' })
}

$fp = @(CIM MSStorageDriver_FailurePredictStatus -NS 'root/wmi')
if ($fp.Count) {
    $malosS = @($fp | Where-Object { $_.PredictFailure })
    Out-R ''
    Out-R ("Predicción de falla SMART: {0}" -f $(if ($malosS.Count) { '¡SÍ! El disco anticipa una falla' } else { 'sin alertas' }))
    if ($malosS.Count) { Hallazgo 'Disco (SMART)' 'FALLA' 'El propio disco anticipa una falla.' -Accion 'Copia de seguridad inmediata y reemplazo del disco.' }
    else { Hallazgo 'Disco (SMART)' 'OK' 'El disco no anticipa fallas.' }
}

Sub 'Errores de disco y del sistema de archivos (últimos 90 días)'
$de = Eventos @{ LogName = 'System'; ProviderName = @('disk', 'Ntfs', 'Microsoft-Windows-Ntfs', 'storahci', 'stornvme', 'iaStorA', 'iaStorAC', 'iaStorAVC', 'volmgr', 'partmgr'); Level = @(1, 2, 3); StartTime = $Desde90 } 500
if ($de.Count) {
    Tabla (Agrupar $de { "$($_.ProviderName) ID $($_.Id): " + (Corto $_.Message 100) })
    $bad = @($de | Where-Object { $_.ProviderName -eq 'disk' -and $_.Id -eq 7 })
    $io  = @($de | Where-Object { ($_.ProviderName -eq 'disk' -and $_.Id -in 51, 153, 154) -or ($_.ProviderName -match 'stor' -and $_.Id -in 9, 11, 129) })
    $fs  = @($de | Where-Object { $_.ProviderName -match 'Ntfs' -and $_.Id -in 55, 98, 137, 140 })
    $algo = $false
    if ($bad.Count) { $algo = $true; Hallazgo 'Errores de disco' 'FALLA' "Se registraron $(Plural $bad.Count 'sector dañado' 'sectores dañados')." -Accion 'Copia de seguridad inmediata; revisar el disco con chkdsk (módulo Reparar).' -Modulo 'Reparar' }
    if ($io.Count -ge 5) { $algo = $true; Hallazgo 'Errores de disco' 'REVISAR' "$($io.Count) errores o reintentos de lectura/escritura. Puede ser el disco, el cable/conector o el driver." }
    if ($fs.Count) { $algo = $true; Hallazgo 'Sistema de archivos' 'REVISAR' "$(Plural $fs.Count 'aviso' 'avisos') de daño en el sistema de archivos." -Accion 'Revisar el disco con chkdsk (módulo Reparar).' -Modulo 'Reparar' }
    if (-not $algo) { Hallazgo 'Errores de disco' 'OK' 'Solo avisos menores, sin errores de disco relevantes.' }
} else { Out-R 'Ninguno.'; Hallazgo 'Errores de disco' 'OK' 'Sin errores de disco en 90 días.' }

Sub 'Unidades'
$vols = @(Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' })
Tabla ($vols | Sort-Object DriveLetter | ForEach-Object {
    [pscustomobject]@{ Unidad = "$($_.DriveLetter):"; Etiqueta = $_.FileSystemLabel; Formato = $_.FileSystem; Salud = $_.HealthStatus
        'Total GB' = (GB $_.Size); 'Libre GB' = (GB $_.SizeRemaining); 'Libre %' = $(if ($_.Size) { [math]::Round($_.SizeRemaining / $_.Size * 100) } else { 0 }) }
})
foreach ($v in $vols) {
    if ($v.Size) {
        $pct = $v.SizeRemaining / $v.Size
        if ("$($v.DriveLetter):" -eq $env:SystemDrive -and $pct -lt 0.05) { Hallazgo "Unidad $($v.DriveLetter):" 'FALLA' ("Casi llena: quedan {0} GB ({1} %). Windows puede fallar al actualizarse y se pone muy lento." -f (GB $v.SizeRemaining), [math]::Round($pct * 100)) -Accion 'Liberar espacio y mover juegos o archivos grandes a otro disco.' -Modulo 'Limpiar' -Cat 'Rendimiento' }
        elseif ($pct -lt 0.10) { Hallazgo "Unidad $($v.DriveLetter):" 'REVISAR' ("Queda poco espacio libre: {0} GB ({1} %)." -f (GB $v.SizeRemaining), [math]::Round($pct * 100)) -Accion 'Liberar espacio: con menos del 10 % libre el disco se pone lento.' -Modulo 'Limpiar' -Cat 'Rendimiento' }
    }
}
$trim = (fsutil behavior query DisableDeleteNotify 2>&1) -join ' '
if ($trim -match 'DisableDeleteNotify') {
    Out-R ("TRIM (mantenimiento de SSD): {0}" -f (Corto $trim 200))
    if ($trim -match 'NTFS DisableDeleteNotify\s*=\s*1' -and ($discos | Where-Object { "$($_.MediaType)" -eq 'SSD' })) { Hallazgo 'TRIM del SSD' 'REVISAR' 'TRIM está desactivado.' -Accion 'Activarlo para mantener el rendimiento del SSD (módulo Rendimiento).' -Modulo 'Rendimiento' -Cat 'Rendimiento' }
}

# =====================================================================
#  5. BATERÍA
# =====================================================================
Seccion '5. BATERÍA Y CARGADOR' 'Hardware'
if (-not $bat.Count) {
    Out-R 'No se detectó batería.'
    if ($EsLaptop) { Hallazgo 'Batería' 'INFO' 'Es una portátil pero Windows no detecta la batería: puede estar sacada o agotada. Si la usás siempre enchufada, no es un problema.' }
} else {
    $xmlPath = Join-Path $env:TEMP ("diag_bateria_{0}.xml" -f (Get-Random))
    $null = powercfg /batteryreport /xml /output "$xmlPath" 2>&1
    $br = $null
    if (Test-Path $xmlPath) { try { [xml]$br = Get-Content $xmlPath -Raw -Encoding UTF8 } catch {}; Remove-Item $xmlPath -Force }
    $bateriasXml = @()
    if ($br) { $bateriasXml = @($br.BatteryReport.Batteries.Battery) }
    if ($bateriasXml.Count) {
        foreach ($b in $bateriasXml) {
            Sens $b.SerialNumber
            $dis = [double]$b.DesignCapacity; $full = [double]$b.FullChargeCapacity
            $salud = if ($dis -gt 0) { [math]::Round($full / $dis * 100) } else { $null }
            Out-R ("Identificación        : {0}" -f $b.Id)
            Out-R ("Fabricante (chip)     : {0}" -f $b.Manufacturer)
            Out-R ("Química               : {0}" -f $b.Chemistry)
            Out-R ("Capacidad de fábrica  : {0:N0} mWh" -f $dis)
            Out-R ("Capacidad real hoy    : {0:N0} mWh" -f $full)
            if ($null -ne $salud) { Out-R ("Salud                 : {0} % de la capacidad original (desgaste {1} %)" -f $salud, (100 - $salud)) }
            Out-R ("Ciclos de carga       : {0}" -f $(if ([int]$b.CycleCount -gt 0) { $b.CycleCount } else { 'no informado' }))

            if ($null -eq $salud) { Hallazgo 'Batería' 'INFO' 'La batería no informa su capacidad.' }
            elseif ($salud -gt 105) { Hallazgo 'Batería' 'INFO' "Informa más capacidad que la de fábrica ($salud %). Típico de baterías genéricas o con el medidor descalibrado: sus datos pueden no ser reales." }
            elseif ($salud -ge 80) { Hallazgo 'Batería' 'OK' "Salud $salud % (buen estado)." }
            elseif ($salud -ge 60) { Hallazgo 'Batería' 'INFO' "Salud $salud %: desgaste moderado, dura bastante menos que nueva." }
            elseif ($salud -ge 30) { Hallazgo 'Batería' 'INFO' "Salud $salud %: dura menos de la mitad que nueva." -Accion 'Si usás la portátil sin enchufar, conviene reemplazarla (original o de buena marca). Si siempre está enchufada, no hace falta.' }
            else { Hallazgo 'Batería' 'INFO' "Salud $salud %: prácticamente agotada." -Accion 'Si usás la portátil sin enchufar, hay que reemplazarla. Si siempre está enchufada, no hace falta.' }
        }
        try {
            $hist = @($br.BatteryReport.History.HistoryEntry | Where-Object { $_.FullChargeCapacity })
            if ($hist.Count -ge 2) {
                Out-R ("Evolución             : {0} mWh ({1}) -> {2} mWh ({3})" -f $hist[0].FullChargeCapacity, (Fecha $hist[0].LocalStartDate), $hist[-1].FullChargeCapacity, (Fecha $hist[-1].LocalStartDate))
            }
        } catch {}
        try {
            $rt = $br.BatteryReport.RuntimeEstimates.FullChargeCapacity.ActiveRuntime
            if ($rt) { $ts = [System.Xml.XmlConvert]::ToTimeSpan($rt); Out-R ("Autonomía estimada    : {0} h {1} min con carga completa y uso activo (estimación de Windows)" -f [math]::Floor($ts.TotalHours), $ts.Minutes) }
        } catch {}
    } else {
        Out-R 'No se pudo generar el informe de batería de Windows.'
        Hallazgo 'Batería' 'INFO' 'No se pudo leer la capacidad de la batería.'
    }
    $bsd = @(CIM BatteryStaticData -NS 'root/wmi')
    foreach ($s in $bsd) { Sens $s.SerialNumber; Out-R ("Datos del chip        : fabricante '{0}', modelo '{1}'" -f $s.ManufactureName, $s.DeviceName) }
    Out-R ("Carga actual          : {0} %" -f $bat[0].EstimatedChargeRemaining)
    Out-R ("Cargador ahora        : {0}" -f $(switch (EstadoCargador) { 'Online' { 'conectado' } 'Offline' { 'desconectado' } default { 'desconocido' } }))
}

# =====================================================================
#  6. COMPONENTES
# =====================================================================
Seccion '6. COMPONENTES (¿ESTÁN PRESENTES Y FUNCIONANDO?)' 'Hardware'

function Comp { param([string]$Nombre, $Devs, [string]$SiFalta = 'INFO', [string]$MsgFalta = 'No se detectó.')
    Sub $Nombre
    $Devs = @($Devs | Where-Object { $_ })
    if (-not $Devs.Count) { Out-R $MsgFalta; if ($SiFalta -ne 'NADA') { Hallazgo $Nombre $SiFalta $MsgFalta }; return }
    Tabla ($Devs | Select-Object @{ n = 'Dispositivo'; e = { $_.FriendlyName } }, @{ n = 'Estado'; e = { $_.Status } }, @{ n = 'Código de error'; e = { $_.ConfigManagerErrorCode } })
    $desh = @($Devs | Where-Object { $_.ConfigManagerErrorCode -eq 22 })
    $mal  = @($Devs | Where-Object { $_.Status -ne 'OK' -and $_.ConfigManagerErrorCode -ne 22 })
    if ($mal.Count) { Hallazgo $Nombre 'FALLA' ('Con error: ' + (($mal | ForEach-Object { "$($_.FriendlyName) (código $($_.ConfigManagerErrorCode))" }) -join '; ')) -Accion 'Reinstalar el driver del dispositivo (módulo Drivers).' -Modulo 'Drivers' }
    elseif ($desh.Count -eq $Devs.Count) { Hallazgo $Nombre 'REVISAR' 'Está deshabilitado en Windows.' }
    else { Hallazgo $Nombre 'OK' ('Funcionando: ' + ((@($Devs | Where-Object { $_.Status -eq 'OK' }) | Select-Object -First 3 -ExpandProperty FriendlyName) -join '; ')) }
}

$excl = 'Virtual|Miniport|Wi-Fi Direct|Kernel Debug|Hyper-V|VPN|TAP-|WAN |Loopback|Personal Area'
$wifiDev = $pnp | Where-Object { $_.Class -eq 'Net' -and $_.FriendlyName -match 'Wi-?Fi|Wireless|WLAN|802\.11|Centrino|Killer' -and $_.FriendlyName -notmatch $excl }
Comp 'Placa Wi-Fi' $wifiDev $(if ($EsLaptop) { 'FALLA' } else { 'INFO' }) 'No se detectó placa Wi-Fi.'
$ethDev = $pnp | Where-Object { $_.Class -eq 'Net' -and $_.FriendlyName -match 'Ethernet|GbE|Gigabit|Family Controller|LAN' -and $_.FriendlyName -notmatch "$excl|Wireless|Wi-?Fi|WLAN|Bluetooth" }
Comp 'Placa de red por cable' $ethDev 'NADA' 'No tiene placa de red por cable (normal en muchas portátiles).'
$btDev = $pnp | Where-Object { $_.Class -eq 'Bluetooth' -and ($_.InstanceId -like 'USB\*' -or $_.InstanceId -like 'PCI\*' -or $_.FriendlyName -match 'Adapter|Adaptador|Radio|Wireless Bluetooth') }
Comp 'Bluetooth' $btDev 'REVISAR' 'No se detectó Bluetooth (puede no tenerlo, estar apagado desde el BIOS o fallar).'
$camDev = $pnp | Where-Object { $_.Class -in 'Camera', 'Image' -and $_.FriendlyName -notmatch 'scan|esc.ner|print|impres' }
Comp 'Cámara' $camDev $(if ($EsLaptop) { 'REVISAR' } else { 'NADA' }) 'No se detectó cámara (puede estar deshabilitada en el BIOS, desconectada o rota).'
$audDev = $pnp | Where-Object { $_.Class -eq 'MEDIA' }
Comp 'Placa de sonido' $audDev 'FALLA' 'No se detectó placa de sonido.'
$endp = @($pnp | Where-Object { $_.Class -eq 'AudioEndpoint' })
Comp 'Parlantes y micrófonos' $endp 'REVISAR' 'No hay salidas ni entradas de audio activas.'
if ($EsLaptop -and $endp.Count) {
    if (-not ($endp | Where-Object { $_.FriendlyName -match 'Micr|Mic\b' })) { Hallazgo 'Micrófono' 'REVISAR' 'No se detectó micrófono interno.' }
    if (-not ($endp | Where-Object { $_.FriendlyName -match 'Speaker|Altavo|Parlante|Headphone|Auricular' })) { Hallazgo 'Parlantes' 'REVISAR' 'No se detectaron parlantes.' }
}
$tpDev = $pnp | Where-Object { $_.Class -eq 'Mouse' }
Comp 'Touchpad / mouse' $tpDev $(if ($EsLaptop) { 'REVISAR' } else { 'INFO' }) 'No se detectó touchpad ni mouse.'
$touch = $pnp | Where-Object { $_.Class -eq 'HIDClass' -and $_.FriendlyName -match 'touch ?screen|pantalla t.ctil' }
Comp 'Pantalla táctil' $touch 'NADA' 'No tiene pantalla táctil (o no se detecta).'
$kbDev = $pnp | Where-Object { $_.Class -eq 'Keyboard' }
Comp 'Teclado' $kbDev 'FALLA' 'No se detectó teclado.'
$usbDev = $pnp | Where-Object { $_.Class -eq 'USB' -and $_.FriendlyName -match 'Host Controller|Controlador(a)? de host|xHCI|eXtensible|Root Hub|Concentrador ra.z|USB4|Thunderbolt' }
Comp 'Controladoras USB' $usbDev 'FALLA' 'No se detectaron controladoras USB.'
$cardDev = $pnp | Where-Object { $_.FriendlyName -match 'Card ?Reader|Lector de tarjetas|SD Host|SDHC|SDXC|RTS5\d{3}|Memory Card' }
Comp 'Lector de tarjetas' $cardDev 'NADA' 'No se detectó lector de tarjetas (puede no tener).'
$bioDev = $pnp | Where-Object { $_.Class -eq 'Biometric' }
Comp 'Lector de huellas' $bioDev 'NADA' 'No tiene lector de huellas (o no se detecta).'
$batDev = $pnp | Where-Object { $_.Class -eq 'Battery' }
Comp 'Batería y cargador (dispositivos)' $batDev 'NADA' 'Sin dispositivos de batería.'
$senDev = $pnp | Where-Object { $_.Class -in 'Sensor', 'SensorDevice' }
Comp 'Sensores (giro de pantalla, luz, etc.)' $senDev 'NADA' 'No se detectaron sensores.'

Sub 'Todos los dispositivos con problemas (Administrador de dispositivos)'
$codigos = @{ 1 = 'Mal configurado'; 3 = 'Driver dañado o falta memoria'; 10 = 'No puede iniciar'; 12 = 'Sin recursos suficientes'; 14 = 'Requiere reiniciar'
    18 = 'Hay que reinstalar el driver'; 19 = 'Registro dañado'; 21 = 'Windows lo está quitando'; 22 = 'Deshabilitado'; 24 = 'No presente o sin driver'
    28 = 'Driver no instalado'; 29 = 'Deshabilitado por el BIOS'; 31 = 'No funciona correctamente'; 32 = 'Servicio del driver deshabilitado'; 37 = 'El driver falló al iniciar'
    39 = 'Driver dañado o faltante'; 43 = 'Windows lo detuvo por fallas informadas'; 48 = 'Bloqueado por incompatibilidad'; 52 = 'Firma digital no verificada' }
$prob = @(CIM Win32_PnPEntity -Filtro 'ConfigManagerErrorCode <> 0' | Where-Object { $_.ConfigManagerErrorCode -ne 45 -and $_.Present -ne $false })
if ($prob.Count) {
    Tabla ($prob | ForEach-Object {
        $cod = [int]$_.ConfigManagerErrorCode
        [pscustomobject]@{ Dispositivo = (Corto $_.Name 50); Clase = $_.PNPClass; Código = $cod
            Significado = $(if ($codigos.ContainsKey($cod)) { $codigos[$cod] } else { 'Otro' }); 'ID de hardware' = (Corto (@($_.HardwareID) | Select-Object -First 1) 60) }
    })
    $rotos  = @($prob | Where-Object { [int]$_.ConfigManagerErrorCode -in 3, 10, 12, 19, 21, 31, 32, 37, 39, 43, 48, 52 })
    $sinDrv = @($prob | Where-Object { [int]$_.ConfigManagerErrorCode -in 1, 14, 18, 24, 28 })
    $deshab = @($prob | Where-Object { [int]$_.ConfigManagerErrorCode -in 22, 29 })
    if ($rotos.Count)  { Hallazgo 'Dispositivos con error' 'FALLA' ("{0}: {1}" -f $(if ($rotos.Count -eq 1) { '1 dispositivo no funciona' } else { "$($rotos.Count) dispositivos no funcionan" }), ((@($rotos) | ForEach-Object { $_.Name }) -join '; ')) -Accion 'Reinstalar o actualizar el driver; si sigue, puede ser una falla del componente.' -Modulo 'Drivers' -Cat 'Hardware' }
    if ($sinDrv.Count) { Hallazgo 'Dispositivos sin driver' 'REVISAR' ("{0} sin driver o pendientes: {1}" -f (Plural $sinDrv.Count 'dispositivo' 'dispositivos'), ((@($sinDrv) | ForEach-Object { $_.Name }) -join '; ')) -Accion 'Instalar el driver desde Windows Update o la web del fabricante.' -Modulo 'Drivers' -Cat 'Hardware' }
    if ($deshab.Count) { Hallazgo 'Dispositivos deshabilitados' 'INFO' ((@($deshab) | ForEach-Object { $_.Name }) -join '; ') }
} else { Out-R 'Ninguno.'; Hallazgo 'Administrador de dispositivos' 'OK' 'Ningún dispositivo con error.' }

# =====================================================================
#  7. WI-FI Y BLUETOOTH
# =====================================================================
Seccion '7. WI-FI Y BLUETOOTH (DETALLE)' 'Hardware'
$wad = @(Get-NetAdapter -Physical | Where-Object { $_.PhysicalMediaType -match '802\.11' -or $_.InterfaceDescription -match 'Wi-?Fi|Wireless|WLAN|802\.11' })
foreach ($w in $wad) {
    Out-R ("Placa                : {0}" -f $w.InterfaceDescription)
    Out-R ("Estado               : {0}" -f $w.Status)
    Out-R ("Velocidad de enlace  : {0}" -f $w.LinkSpeed)
    Out-R ("Driver               : {0}, versión {1}, fecha {2}" -f $w.DriverProvider, $w.DriverVersionString, $w.DriverDate)
}

Sub 'Capacidades de la placa Wi-Fi'
$drvTxt = @(netsh wlan show drivers 2>&1)
$drvTxt | Where-Object { "$_" -match ':' } | ForEach-Object { Out-R ("  " + "$_".Trim()) }

Sub 'Estado de la radio'
$ifTxt = @(netsh wlan show interfaces 2>&1)
$ifTxt | Where-Object { "$_" -match '(?i)^\s*(State|Estado|Radio type|Tipo de radio|Band|Banda|Channel|Canal|Receive rate|Velocidad de recepci|Transmit rate|Velocidad de transmisi|Signal|Se.{1,2}al)\s*:' -or "$_" -match '(?i)\b(hardware|software)\b' } |
    ForEach-Object { Out-R ("  " + "$_".Trim()) }
$radioApagada = ($ifTxt -join ' ') -match '(?i)hardware\s+(off|apagad|desactivad)'
if ($radioApagada) { Hallazgo 'Wi-Fi' 'REVISAR' 'La radio Wi-Fi está apagada por hardware.' -Accion 'Desactivar el modo avión o la tecla/llave de Wi-Fi.' }

Sub 'Redes detectadas alrededor (prueba de antena)'
$netTxt = @(netsh wlan show networks mode=bssid 2>&1)
$senales = @(); $bandas = @()
foreach ($l in $netTxt) {
    if ("$l" -match '^\s*(Signal|Se.{1,2}al|Sinal)\s*:\s*(\d+)\s*%') { $senales += [int]$matches[2] }
    if ("$l" -match '^\s*(Band|Banda)\s*:\s*(.+)$') { $bandas += $matches[2].Trim() }
}
$nSSID = @($netTxt | Where-Object { "$_" -match '^SSID\s+\d+\s*:' }).Count
if (-not $wad.Count) { Out-R 'No hay placa Wi-Fi para probar.' }
elseif ($nSSID -eq 0 -and (($netTxt -join ' ') -match '(?i)location|ubicaci')) {
    Out-R 'Windows no permitió buscar redes porque la "Ubicación" está desactivada.'
    Out-R 'Para esta prueba: Configuración > Privacidad y seguridad > Ubicación > activar, y volver a ejecutar el diagnóstico.'
    Hallazgo 'Antena Wi-Fi' 'INFO' 'No se pudo probar: activar la Ubicación de Windows y repetir.'
} else {
    Out-R ("Redes detectadas         : {0} (puntos de acceso: {1})" -f $nSSID, $senales.Count)
    if ($senales.Count) {
        $ord = @($senales | Sort-Object -Descending)
        Out-R ("Mejor señal              : {0} %" -f $ord[0])
        Out-R ("Promedio 5 mejores       : {0} %" -f [math]::Round(($ord | Select-Object -First 5 | Measure-Object -Average).Average))
        Out-R ("Con señal buena (>=60 %) : {0}" -f @($senales | Where-Object { $_ -ge 60 }).Count)
        foreach ($g in ($bandas | Group-Object)) { Out-R ("Banda {0,-18}: {1}" -f $g.Name, (Plural $g.Count 'punto de acceso' 'puntos de acceso')) }
    }
    Out-R '(Por privacidad no se listan los nombres de las redes.)'
    if ($radioApagada) { }
    elseif ($nSSID -eq 0) { Hallazgo 'Antena Wi-Fi' 'REVISAR' 'No detecta ninguna red. Si hay redes cerca, puede ser la antena, el driver o la radio apagada.' }
    elseif (-not $senales.Count) { Hallazgo 'Antena Wi-Fi' 'INFO' ("Detecta {0} redes, pero no se pudo leer la intensidad de señal." -f $nSSID) }
    elseif ($ord[0] -lt 50) { Hallazgo 'Antena Wi-Fi' 'REVISAR' ("La mejor señal es de solo {0} %." -f $ord[0]) -Accion 'Probar cerca del router; si sigue igual, revisar las antenas internas.' }
    else {
        $txt5 = if ($bandas -match '^5') { ' Recibe redes de 5 GHz.' } else { '' }
        Hallazgo 'Antena Wi-Fi' 'OK' ("Detecta {0} redes, mejor señal {1} %.{2}" -f $nSSID, $ord[0], $txt5)
    }
}

Sub 'Bluetooth'
$bts = Get-Service bthserv
if ($bts) { Out-R ("Servicio de Bluetooth: {0} (inicio: {1})" -f $bts.Status, $bts.StartType) }
$btRadios = @($pnp | Where-Object { $_.Class -eq 'Bluetooth' })
Out-R ("Dispositivos Bluetooth registrados: {0}" -f $btRadios.Count)

# =====================================================================
#  8. VIDEO Y PANTALLA
# =====================================================================
Seccion '8. VIDEO Y PANTALLA' 'Hardware'
$vc = @(CIM Win32_VideoController)
Tabla ($vc | ForEach-Object {
    [pscustomobject]@{ Placa = $_.Name; Estado = $_.Status; 'Versión driver' = $_.DriverVersion; 'Fecha driver' = (Fecha $_.DriverDate)
        Resolución = "$($_.CurrentHorizontalResolution)x$($_.CurrentVerticalResolution)"; Hz = $_.CurrentRefreshRate }
})
foreach ($v in $vc) {
    if ($v.Name -match 'Basic Display|B.sico de Microsoft|Microsoft Basic') { Hallazgo 'Video' 'FALLA' 'Usa el driver básico de Microsoft: falta el driver de la placa de video.' -Accion 'Instalar el driver de la placa de video (NVIDIA, AMD o Intel).' -Modulo 'Drivers' }
    elseif ($v.Status -and $v.Status -ne 'OK') { Hallazgo "Video ($($v.Name))" 'FALLA' "Estado: $($v.Status)" }
    else { Hallazgo "Video ($($v.Name))" 'OK' 'Funcionando con su driver.' }
}
Sub 'Pantallas conectadas'
$mon  = @(CIM WmiMonitorID -NS 'root/wmi')
$monB = @(CIM WmiMonitorBasicDisplayParams -NS 'root/wmi')
foreach ($mo in $mon) {
    $nom = -join (@($mo.UserFriendlyName) | Where-Object { $_ -ne 0 } | ForEach-Object { [char]$_ })
    $fab = -join (@($mo.ManufacturerName) | Where-Object { $_ -ne 0 } | ForEach-Object { [char]$_ })
    $bp  = $monB | Where-Object { $_.InstanceName -eq $mo.InstanceName } | Select-Object -First 1
    $pulg = if ($bp -and $bp.MaxHorizontalImageSize) { [math]::Round([math]::Sqrt([math]::Pow($bp.MaxHorizontalImageSize, 2) + [math]::Pow($bp.MaxVerticalImageSize, 2)) / 2.54, 1) } else { '?' }
    Out-R ("Pantalla: {0} {1} - aprox. {2} pulgadas - fabricada semana {3} de {4}" -f $fab, $nom, $pulg, $mo.WeekOfManufacture, $mo.YearOfManufacture)
}
if (-not $mon.Count) { Out-R '(sin datos)' }

# =====================================================================
#  9. DRIVERS
# =====================================================================
Seccion '9. DRIVERS' 'Windows'
Log '   Leyendo drivers instalados...'
$drv = @(CIM Win32_PnPSignedDriver | Where-Object { $_.DeviceName })
$claves = 'Wi-?Fi|Wireless|WLAN|802\.11|Bluetooth|Ethernet|GbE|Graphics|Gr.fic|Radeon|GeForce|NVIDIA|Audio|Sonido|Realtek|Camera|C.mara|Webcam|Touchpad|Precision|Synaptics|ELAN|Alps|I2C HID|Management Engine|Serial IO|Chipset|Dynamic Platform|Dynamic Tuning|Thermal|DPTF|Card ?Reader|RTS5|Fingerprint|Huella|Thunderbolt|Rapid Storage|NVMe|AHCI|Battery|Bater'
$principales = @($drv | Where-Object { $_.DeviceName -match $claves -and "$($_.DeviceClass)" -notmatch 'AUDIOENDPOINT|VOLUME|PRINTQUEUE|SOFTWARECOMPONENT' } | Sort-Object DeviceName -Unique)
Sub 'Drivers de los componentes principales'
Tabla ($principales | ForEach-Object {
    [pscustomobject]@{ Dispositivo = (Corto $_.DeviceName 55); Proveedor = (Corto $_.DriverProviderName 25); Versión = $_.DriverVersion; Fecha = (Fecha $_.DriverDate); Firmado = $(if ($_.IsSigned) { 'Sí' } else { 'NO' }) }
})
$genericos = @($pnp | Where-Object { $_.FriendlyName -match '^High Definition Audio Device$|^Dispositivo de High Definition Audio$' })
if ($genericos.Count) { Hallazgo 'Drivers genéricos' 'REVISAR' ("Usan el driver genérico de Windows: {0}." -f (($genericos | ForEach-Object { $_.FriendlyName }) -join '; ')) -Accion 'Instalar el driver de audio del fabricante (módulo Drivers).' -Modulo 'Drivers' }

Sub 'Drivers de fabricante con más de 6 años'
$viejos = @($drv | Where-Object { $_.DriverDate -and $_.DriverDate -lt (Get-Date).AddYears(-6) -and $_.DriverProviderName -and $_.DriverProviderName -notmatch 'Microsoft' -and "$($_.DeviceClass)" -notmatch 'SOFTWARECOMPONENT|PRINTQUEUE' } | Sort-Object DriverDate)
if ($viejos.Count) {
    Tabla ($viejos | Select-Object -First 30 | ForEach-Object { [pscustomobject]@{ Dispositivo = (Corto $_.DeviceName 55); Proveedor = (Corto $_.DriverProviderName 25); Versión = $_.DriverVersion; Fecha = (Fecha $_.DriverDate) } })
    Hallazgo 'Drivers antiguos' 'INFO' "$(Plural $viejos.Count 'driver' 'drivers') de más de 6 años. En equipos viejos puede ser normal (ya es la última versión)." -Accion 'Comparar con la web del fabricante.' -Modulo 'Drivers'
} else { Out-R 'Ninguno.' }

Sub 'Drivers sin firma digital'
$nofirm = @($drv | Where-Object { $_.IsSigned -eq $false })
if ($nofirm.Count) {
    Tabla ($nofirm | ForEach-Object { [pscustomobject]@{ Dispositivo = (Corto $_.DeviceName 55); Proveedor = $_.DriverProviderName; Versión = $_.DriverVersion; Fecha = (Fecha $_.DriverDate) } })
    Hallazgo 'Drivers sin firma' 'REVISAR' "$(Plural $nofirm.Count 'driver' 'drivers') sin firma digital: pueden causar inestabilidad." -Accion 'Reemplazarlos por los oficiales del fabricante.' -Modulo 'Drivers'
} else { Out-R 'Ninguno.'; Hallazgo 'Firma de drivers' 'OK' 'Todos los drivers están firmados.' }

# =====================================================================
#  10. HISTORIAL DE PROBLEMAS
# =====================================================================
Seccion '10. HISTORIAL DE PROBLEMAS (ÚLTIMOS 90 DÍAS)' 'Windows'

Sub 'Pantallazos azules (BSOD)'
$bsod = Eventos @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001; StartTime = $Desde90 } 100
if ($bsod.Count) { Tabla ($bsod | Select-Object -First 15 | ForEach-Object { [pscustomobject]@{ Fecha = $_.TimeCreated.ToString('yyyy-MM-dd HH:mm'); Detalle = (Corto $_.Message 170) } }) }
else { Out-R 'Ninguno.' }
$dumps = @(Get-ChildItem "$env:windir\Minidump" -Filter *.dmp -ErrorAction SilentlyContinue)
if ($dumps.Count) { Out-R ("Archivos de volcado (minidump): {0}; el último del {1}" -f $dumps.Count, ($dumps | Sort-Object LastWriteTime -Descending | Select-Object -First 1).LastWriteTime.ToString('yyyy-MM-dd')) }
if ($bsod.Count -ge 3) { Hallazgo 'Pantallazos azules' 'FALLA' "$($bsod.Count) pantallazos azules en 90 días." -Accion 'El código de error del detalle indica la causa: casi siempre un driver, la RAM o el disco.' -Cat 'Hardware' }
elseif ($bsod.Count) { Hallazgo 'Pantallazos azules' 'REVISAR' "$(Plural $bsod.Count 'pantallazo azul' 'pantallazos azules') en los últimos 3 meses." -Accion 'Revisar el código de error en el detalle.' -Cat 'Hardware' }
else { Hallazgo 'Pantallazos azules' 'OK' 'Ninguno en 90 días.' -Cat 'Hardware' }

Sub 'Apagados inesperados'
$kp41 = Eventos @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41; StartTime = $Desde90 } 300
$ev6008 = Eventos @{ LogName = 'System'; ProviderName = 'EventLog'; Id = 6008; StartTime = $Desde90 } 300
$forzados = 0
foreach ($e in $kp41) { $dd = DatosEvento $e; if ($dd['PowerButtonTimestamp'] -and $dd['PowerButtonTimestamp'] -ne '0') { $forzados++ } }
$sinCausa = $kp41.Count - $forzados
Out-R ("Apagados sin cierre correcto (Kernel-Power 41) : {0}" -f $kp41.Count)
Out-R ("   de esos, apagados manteniendo el botón       : {0}" -f $forzados)
Out-R ("Apagados inesperados registrados (6008)        : {0}" -f $ev6008.Count)
if ($kp41.Count) { Out-R ("Fechas recientes: " + ((@($kp41) | Select-Object -First 10 | ForEach-Object { $_.TimeCreated.ToString('yyyy-MM-dd HH:mm') }) -join ', ')) }
if ($sinCausa -ge 5) { Hallazgo 'Apagados inesperados' 'REVISAR' "Se apagó de golpe $sinCausa veces sin que se presionara el botón." -Accion 'Revisar cortes de luz, temperatura, la fuente o la batería.' -Cat 'Hardware' }
elseif ($sinCausa -gt 0) { Hallazgo 'Apagados inesperados' 'INFO' "$(Plural $sinCausa 'apagado inesperado' 'apagados inesperados') en los últimos 3 meses." -Cat 'Hardware' }
else { Hallazgo 'Apagados inesperados' 'OK' 'Ninguno sin explicación.' -Cat 'Hardware' }

Sub 'Programas que se cerraron solos (más frecuentes)'
$crash = Eventos @{ LogName = 'Application'; ProviderName = 'Application Error'; Id = 1000; StartTime = $Desde90 } 1000
if ($crash.Count) { Tabla (Agrupar $crash { $_.Properties[0].Value }) } else { Out-R 'Ninguno.' }
Sub 'Programas que se colgaron (dejaron de responder)'
$hang = Eventos @{ LogName = 'Application'; ProviderName = 'Application Hang'; Id = 1002; StartTime = $Desde90 } 500
if ($hang.Count) { Tabla (Agrupar $hang { $_.Properties[0].Value }) } else { Out-R 'Ninguno.' }
$peorApp = @($crash) + @($hang) | Group-Object { $_.Properties[0].Value } | Sort-Object Count -Descending | Select-Object -First 1
if ($peorApp -and $peorApp.Count -ge 10) { Hallazgo 'Programas inestables' 'REVISAR' ("'{0}' falló o se colgó {1} veces en 90 días." -f $peorApp.Name, $peorApp.Count) -Accion 'Actualizar o reinstalar ese programa.' -Modulo 'Actualizar' }
elseif (($crash.Count + $hang.Count) -gt 0) { Hallazgo 'Programas inestables' 'INFO' ("{0} cierres y {1} cuelgues de programas en 90 días (ver detalle)." -f $crash.Count, $hang.Count) }
else { Hallazgo 'Programas inestables' 'OK' 'Sin cierres ni cuelgues registrados.' }

Sub 'Servicios que fallaron'
$svcErr = Eventos @{ LogName = 'System'; ProviderName = 'Service Control Manager'; Id = @(7000, 7001, 7009, 7011, 7022, 7023, 7024, 7031, 7034, 7038, 7043); StartTime = $Desde90 } 1000
if ($svcErr.Count) {
    Tabla (Agrupar $svcErr { $_.Properties[0].Value })
    $nivelSvc = if ($svcErr.Count -ge 50) { 'REVISAR' } else { 'INFO' }
    $nSvc = @($svcErr | Group-Object { $_.Properties[0].Value }).Count
    Hallazgo 'Servicios que fallaron' $nivelSvc ("{0} no arrancaron o se cortaron en los últimos 3 meses ({1} en total). Muchas veces no es grave; el informe dice cuáles." -f $(if ($nSvc -eq 1) { '1 servicio de Windows o de un programa' } else { "$nSvc servicios de Windows o de programas" }), (Plural $svcErr.Count 'vez' 'veces'))
} else { Out-R 'Ninguno.' }

Sub 'Actualizaciones que fallaron al instalarse'
$wuErr = Eventos @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WindowsUpdateClient'; Id = 20; StartTime = $Desde90 } 200
if ($wuErr.Count) { Tabla (Agrupar $wuErr { Corto $_.Message 140 }); Hallazgo 'Actualizaciones fallidas' 'INFO' "$(Plural $wuErr.Count 'actualización no se pudo instalar' 'actualizaciones no se pudieron instalar') en los últimos 3 meses (muchas veces Windows las reintenta solo y salen bien)." }
else { Out-R 'Ninguna.' }

Sub 'Tiempos de arranque recientes'
$boot = Eventos @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } 10
if ($boot.Count) {
    $filas = @(foreach ($e in $boot) {
        $dd = DatosEvento $e
        [pscustomobject]@{ Fecha = $e.TimeCreated.ToString('yyyy-MM-dd HH:mm')
            'Arranque total (s)' = [math]::Round([double]$dd['BootTime'] / 1000, 1)
            'Hasta el escritorio (s)' = [math]::Round([double]$dd['MainPathBootTime'] / 1000, 1)
            'Carga posterior (s)' = [math]::Round([double]$dd['BootPostBootTime'] / 1000, 1) }
    })
    Tabla $filas
    $ultBoot = ($boot | Sort-Object TimeCreated -Descending | Select-Object -First 1).TimeCreated
    $prom = [math]::Round(($filas | Measure-Object 'Arranque total (s)' -Average).Average)
    if ($ultBoot -lt (Get-Date).AddDays(-30)) { Out-R ("Nota: la última medición completa es del {0}. Con el inicio rápido activado Windows casi no mide arranques, así que estos datos son viejos." -f $ultBoot.ToString('yyyy-MM-dd')) }
    elseif ($prom -gt 120) { Hallazgo 'Arranque' 'REVISAR' "Tarda en promedio $prom segundos en arrancar (lento)." -Accion 'Desactivar programas de inicio que no uses (módulo Optimizar).' -Modulo 'Optimizar' -Cat 'Rendimiento' }
    else { Hallazgo 'Arranque' 'OK' "Arranca en unos $prom segundos en promedio." -Cat 'Rendimiento' }
    $deg = Eventos @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = @(101, 102, 103, 106, 109); StartTime = $Desde180 } 300
    if ($deg.Count) {
        Sub 'Lo que más demora el arranque'
        Tabla (Agrupar $deg { $dd = DatosEvento $_; if ($dd['FriendlyName']) { $dd['FriendlyName'] } elseif ($dd['Name']) { $dd['Name'] } else { "ID $($_.Id)" } } 10)
    }
} elseif (-not $EsAdmin) { Out-R 'Requiere permisos de administrador.' }
else { Out-R 'Sin datos (es normal si está activado el "inicio rápido").' }

Sub 'Índice de estabilidad de Windows'
$rel = @(CIM Win32_ReliabilityStabilityMetrics) | Sort-Object TimeGenerated -Descending | Select-Object -First 1
if ($rel) {
    Out-R ("Índice actual: {0:N1} / 10 (al {1})" -f $rel.SystemStabilityIndex, (Fecha $rel.TimeGenerated))
    if ($rel.SystemStabilityIndex -lt 5) { Hallazgo 'Estabilidad' 'REVISAR' ("Índice de estabilidad bajo: {0:N1} / 10." -f $rel.SystemStabilityIndex) -Accion 'Ver cierres, cuelgues y servicios con fallas en el detalle.' }
    elseif ($rel.SystemStabilityIndex -lt 7) { Hallazgo 'Estabilidad' 'INFO' ("Índice de estabilidad {0:N1} / 10: hubo algunos errores recientes." -f $rel.SystemStabilityIndex) }
    else { Hallazgo 'Estabilidad' 'OK' ("Índice de estabilidad {0:N1} / 10." -f $rel.SystemStabilityIndex) }
} else { Out-R 'No disponible.' }

# =====================================================================
#  11. INTEGRIDAD Y ACTUALIZACIONES DE WINDOWS
# =====================================================================
Seccion '11. INTEGRIDAD Y ACTUALIZACIONES DE WINDOWS' 'Windows'

Sub 'Estado de los componentes de Windows (DISM /CheckHealth)'
if ($EsAdmin) {
    $dism = ((dism.exe /Online /Cleanup-Image /CheckHealth /English) 2>&1 | Out-String)
    $lineas = ($dism -split "`r?`n" | Where-Object { $_.Trim() }) | Select-Object -Last 3
    $lineas | ForEach-Object { Out-R $_ }
    if ($dism -match 'No component store corruption detected') { Hallazgo 'Componentes de Windows' 'OK' 'Sin daños.' }
    elseif ($dism -match 'repairable') { Hallazgo 'Componentes de Windows' 'REVISAR' 'Hay daños reparables en los componentes de Windows.' -Accion 'Ejecutar DISM /RestoreHealth y después sfc /scannow (módulo Reparar).' -Modulo 'Reparar' }
    elseif ($dism -match 'cannot be repaired') { Hallazgo 'Componentes de Windows' 'FALLA' 'Daños que DISM no puede reparar.' -Accion 'Reparar Windows con una reinstalación en el lugar (no borra archivos).' -Modulo 'Reparar' }
} else { Out-R 'Requiere permisos de administrador.' }

Sub 'Verificación de archivos de sistema (sfc /verifyonly)'
if ($Completo -and $EsAdmin) {
    Log '   Verificando archivos de Windows (puede tardar 10-20 minutos, no cierres la ventana)...' 'Yellow'
    $sfc = ((& sfc.exe /verifyonly) -join "`n") -replace "`0", ''
    ($sfc -split "`n" | Where-Object { $_.Trim() } | Select-Object -Last 3) | ForEach-Object { Out-R $_.Trim() }
    if ($sfc -match '(?i)did not find any integrity violations|no encontr. ninguna') { Hallazgo 'Archivos de Windows' 'OK' 'Sin archivos dañados.' }
    elseif ($sfc -match '(?i)found integrity violations|encontr. (infracciones|archivos)|infracciones de integridad') { Hallazgo 'Archivos de Windows' 'REVISAR' 'Hay archivos de sistema dañados.' -Accion 'Ejecutar sfc /scannow (módulo Reparar).' -Modulo 'Reparar' }
    else { Hallazgo 'Archivos de Windows' 'INFO' 'No se pudo interpretar el resultado (ver detalle).' }
} elseif (-not $Completo) { Out-R 'Omitido (solo en modo Completo).' }
else { Out-R 'Requiere permisos de administrador.' }

Sub 'Última actualización instalada'
$hf = Get-HotFix | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending | Select-Object -First 1
if ($hf) {
    $dias = [math]::Round(((Get-Date) - $hf.InstalledOn).TotalDays)
    Out-R ("{0} instalada el {1} (hace {2} días)" -f $hf.HotFixID, (Fecha $hf.InstalledOn), $dias)
    if ($dias -gt 60) { Hallazgo 'Actualizaciones' 'REVISAR' "Hace $dias días que no se instala ninguna actualización de Windows." -Accion 'Buscar e instalar actualizaciones.' -Modulo 'Actualizar' }
}
$pausa = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings').PauseUpdatesExpiryTime
if ($pausa) { try { $fp2 = [datetime]$pausa; if ($fp2 -gt (Get-Date)) { Out-R "Actualizaciones en pausa hasta: $(Fecha $fp2)"; Hallazgo 'Actualizaciones' 'REVISAR' "Las actualizaciones están en pausa hasta el $(Fecha $fp2)." -Accion 'Reanudar las actualizaciones.' -Modulo 'Actualizar' } } catch {} }

Sub 'Pendientes en Windows Update (incluye drivers)'
Log '   Esperando la búsqueda en Windows Update (hasta 4 minutos)...'
$wuTermino = [bool](Wait-Job $jobWU -Timeout 240)
$wu = @()
if ($wuTermino) { $wu = @(Receive-Job $jobWU) }
Remove-Job $jobWU -Force
if (-not $wuTermino) { Out-R 'La búsqueda tardó demasiado y se canceló.'; Hallazgo 'Windows Update' 'INFO' 'No se pudo completar la búsqueda de actualizaciones.' }
elseif (@($wu | Where-Object { $_.Tipo -eq 'ERROR' }).Count) { Out-R ("No se pudo consultar Windows Update: {0}" -f ($wu | Where-Object { $_.Tipo -eq 'ERROR' } | Select-Object -First 1).Titulo); Hallazgo 'Windows Update' 'INFO' 'No se pudo consultar (¿sin internet?).' }
else {
    $rxFirmas = '(?i)Security Intelligence|inteligencia de seguridad|KB2267602'
    $firmasDef = @($wu | Where-Object { $_.Titulo -match $rxFirmas })
    $wd = @($wu | Where-Object { $_.Tipo -eq 'Driver' }); $ws = @($wu | Where-Object { $_.Tipo -eq 'Software' -and $_.Titulo -notmatch $rxFirmas })
    Out-R ("Actualizaciones de Windows pendientes: {0}" -f $ws.Count)
    if ($ws.Count) { Tabla ($ws | ForEach-Object { [pscustomobject]@{ Actualización = (Corto $_.Titulo 120) } }) }
    if ($firmasDef.Count) { Out-R 'Firmas de Microsoft Defender pendientes: se instalan solas varias veces por día (no es un problema).' }
    Out-R ("Drivers más nuevos disponibles en Windows Update: {0}" -f $wd.Count)
    if ($wd.Count) { Tabla ($wd | ForEach-Object { [pscustomobject]@{ Driver = (Corto $_.Titulo 90); Clase = $_.Clase; Fecha = (Fecha $_.Fecha) } }) }
    if ($ws | Where-Object { $_.Titulo -match '(?i)security|seguridad|cumulative|acumulativa' }) { Hallazgo 'Windows Update' 'REVISAR' 'Hay actualizaciones de seguridad pendientes de instalar.' -Accion 'Instalarlas desde Configuración > Windows Update.' }
    elseif ($ws.Count) { Hallazgo 'Windows Update' 'INFO' "$(Plural $ws.Count 'actualización pendiente' 'actualizaciones pendientes')." }
    else { Hallazgo 'Windows Update' 'OK' 'Windows está al día.' }
    if ($wd.Count) { Hallazgo 'Drivers en Windows Update' 'INFO' "$(Plural $wd.Count 'driver más nuevo disponible' 'drivers más nuevos disponibles') como actualización opcional." -Modulo 'Drivers' }
}

# =====================================================================
#  12. PROGRAMAS INSTALADOS
# =====================================================================
Seccion '12. PROGRAMAS INSTALADOS' 'Rendimiento'
$rutasU = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*')
$progs = @(Get-ItemProperty $rutasU | Where-Object { $_.DisplayName -and $_.SystemComponent -ne 1 -and -not $_.ParentKeyName -and "$($_.ReleaseType)" -notmatch 'Update|Hotfix|Security' } | Sort-Object DisplayName -Unique)
$progsInfo = @($progs | ForEach-Object {
    $fi = $null
    if ("$($_.InstallDate)" -match '^\d{8}$') { try { $fi = [datetime]::ParseExact($_.InstallDate, 'yyyyMMdd', $null) } catch {} }
    [pscustomobject]@{ Programa = (Corto $_.DisplayName 60); Versión = (Corto $_.DisplayVersion 20); Editor = (Corto $_.Publisher 30)
        Instalado = $(if ($fi) { $fi.ToString('yyyy-MM-dd') } else { '' }); MB = $(if ($_.EstimatedSize) { [math]::Round($_.EstimatedSize / 1024) } else { $null })
        _Fecha = $fi; _Nombre = "$($_.DisplayName)"; _Uninst = "$($_.UninstallString)" }
})
Out-R ("Total de programas: {0}" -f $progsInfo.Count)
Tabla ($progsInfo | Select-Object Programa, Versión, Editor, Instalado, MB)

$pup = 'Driver ?Booster|Driver ?Easy|DriverMax|Driver ?Support|Driver ?Updater|Advanced ?SystemCare|IObit|Reimage|Restoro|Fortect|PC ?Optimizer|PC ?Cleaner|Segurazo|SAntivirus|ByteFence|Web ?Companion|Shield ?Antivirus|Ask ?Toolbar|Conduit|Wajam|Yandex|Baidu|Hola ?VPN|PC ?App ?Store|OneSafe|Mobogenie|WebDiscover|SlimCleaner|MyPC ?Backup|Search ?Protect|Wave ?Browser|WebNavigator|OneLaunch|Shift ?Browser|Auslogics|Glary|Smart ?PC ?Fixer|Total ?System ?Care|Registry ?(Cleaner|Mechanic|Booster|Fix)|Reg ?Clean|Speed ?Up ?My ?PC|WinZip ?(System|Driver|Registry)'
$fabrica = 'McAfee|WildTangent|SmartByte|Dell (Digital Delivery|Customer Connect|Product Registration|Mobile Connect)|My Dell|HP (JumpStart|Wolf|Documentation|Connection Optimizer)|Lenovo (Now|Welcome)|ASUS ?GiftBox|Acer (Jumpstart|Portal)|Booking\.com|ExpressVPN|Candy ?Crush|Bubble ?Witch|Farm ?Heroes|Amazon ?Assistant'
$avsRx = 'Avast|AVG|Avira|Kaspersky|ESET|Bitdefender|Panda|Norton|McAfee|Trend ?Micro|Sophos|Total ?AV|TotalAV|Webroot|F-Secure|Comodo|360 ?Total'

Sub 'Programas no deseados o sospechosos'
$listaPup = @($progsInfo | Where-Object { $_._Nombre -match $pup })
if ($listaPup.Count) { Tabla ($listaPup | Select-Object Programa, Editor, Instalado); Hallazgo 'Programas no deseados' 'REVISAR' ("Programas que suelen hacer más mal que bien: {0}." -f (($listaPup | ForEach-Object { $_._Nombre }) -join '; ')) -Accion 'Desinstalarlos desde Configuración > Aplicaciones.' -Modulo 'Limpiar' -Cat 'Seguridad' }
else { Out-R 'Ninguno conocido.' }

Sub 'Preinstalados de fábrica que se pueden quitar'
$listaFab = @($progsInfo | Where-Object { $_._Nombre -match $fabrica })
if ($listaFab.Count) { Tabla ($listaFab | Select-Object Programa, Editor, Instalado); Hallazgo 'Programas de fábrica' 'MEJORA' ("Prescindibles: {0}." -f (($listaFab | ForEach-Object { $_._Nombre }) -join '; ')) -Accion 'Desinstalar los que no uses.' -Modulo 'Limpiar' }
else { Out-R 'Ninguno conocido.' }

Sub 'Antivirus de terceros instalados'
$listaAv = @($progsInfo | Where-Object { $_._Nombre -match $avsRx -and $_._Nombre -notmatch 'VPN|Browser|Navegador|Password|Cleanup|Driver' })
if ($listaAv.Count) { Tabla ($listaAv | Select-Object Programa, Editor, Instalado) } else { Out-R 'Ninguno (usa Microsoft Defender).' }

Sub 'Programas instalados hace más de 5 años (verificar si se siguen usando)'
$noTocar = 'Visual C\+\+|\.NET|Microsoft Edge|Windows SDK|Update for|Intel|Realtek|NVIDIA|AMD|Driver|Controlador|Chipset|Synaptics|ELAN|Bluetooth|Dell (Power|QuickSet|SupportAssist)'
$viejosP = @($progsInfo | Where-Object { $_._Fecha -and $_._Fecha -lt (Get-Date).AddYears(-5) -and $_._Nombre -notmatch $noTocar } | Sort-Object _Fecha)
if ($viejosP.Count) { Tabla ($viejosP | Select-Object -First 30 Programa, Versión, Editor, Instalado); Hallazgo 'Programas antiguos' 'MEJORA' "$(Plural $viejosP.Count 'programa instalado' 'programas instalados') hace más de 5 años." -Accion 'Revisar si se siguen usando.' -Modulo 'Desinstalar' }
else { Out-R 'Ninguno.' }

Sub 'Los 10 programas que más espacio ocupan'
Tabla ($progsInfo | Where-Object { $_.MB } | Sort-Object MB -Descending | Select-Object -First 10 Programa, MB)

Sub 'Restos: programas que figuran instalados pero su desinstalador ya no existe'
$huerf = @($progsInfo | Where-Object { $_._Uninst -and $_._Uninst -notmatch '(?i)msiexec' } | Where-Object { $p = RutaExe $_._Uninst; (EsRutaCompleta $p) -and -not (Test-Path -LiteralPath $p) })
if ($huerf.Count) { Tabla ($huerf | Select-Object Programa, Editor); Hallazgo 'Restos de programas' 'MEJORA' "$(Plural $huerf.Count 'programa ya borrado sigue' 'programas ya borrados siguen') en la lista de instalados." -Accion 'Quitar las entradas huérfanas (módulo Limpiar).' -Modulo 'Limpiar' }
else { Out-R 'Ninguno.' }

Sub 'Apps de la Tienda preinstaladas prescindibles'
$appx = @(Get-AppxPackage | Where-Object { $_.Name -match 'king\.com|CandyCrush|BubbleWitch|FarmHeroes|MarchofEmpires|Disney|Booking|McAfee|ExpressVPN|WildTangent|TikTok|Hulu|DolbyAccess' })
if ($appx.Count) { Tabla ($appx | Select-Object @{ n = 'App'; e = { $_.Name } }, Version); Hallazgo 'Apps preinstaladas' 'MEJORA' (($appx | ForEach-Object { $_.Name }) -join '; ') -Accion 'Desinstalar las que no uses.' -Modulo 'Limpiar' }
else { Out-R 'Ninguna conocida.' }

# =====================================================================
#  13. INICIO AUTOMÁTICO, SERVICIOS Y RESTOS
# =====================================================================
Seccion '13. INICIO AUTOMÁTICO, SERVICIOS Y RESTOS DE PROGRAMAS' 'Rendimiento'

Sub 'Programas que arrancan con Windows'
$aprob = @{}
foreach ($k in @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run',
                 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder',
                 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder')) {
    $it = Get-Item $k
    if ($it) { foreach ($n in $it.GetValueNames()) { $val = $it.GetValue($n); if ($val -is [byte[]] -and $val.Length) { $aprob[($n -replace '\.lnk$', '')] = (($val[0] % 2) -eq 0) } } }
}
$sospechososIni = @()
$filasIni = @(foreach ($s in @(CIM Win32_StartupCommand)) {
    $exe = RutaExe $s.Command
    $existe = if (EsRutaCompleta $exe) { Test-Path -LiteralPath $exe } else { $true }
    $nomClave = $s.Name -replace '\.lnk$', ''
    $hab = if ($aprob.ContainsKey($nomClave)) { if ($aprob[$nomClave]) { 'Sí' } else { 'No' } } else { 'Sí' }
    $firma = ''
    if ($existe -and (EsRutaCompleta $exe)) {
        $sig = Get-AuthenticodeSignature -LiteralPath $exe
        $firma = if ($sig.Status -eq 'Valid') { 'Firmado' } else { 'SIN FIRMA' }
        if ($firma -eq 'SIN FIRMA' -and $exe -match '(?i)\\AppData\\|\\Temp\\|\\ProgramData\\|\\Users\\Public\\') { $sospechososIni += $s.Name }
    }
    [pscustomobject]@{ Nombre = (Corto $s.Name 35); Habilitado = $hab; Archivo = $(if ($existe) { 'OK' } else { 'NO EXISTE' }); Firma = $firma; Comando = (Corto $s.Command 90) }
})
Tabla $filasIni
$habilit = @($filasIni | Where-Object { $_.Habilitado -eq 'Sí' }).Count
$rotosIni = @($filasIni | Where-Object { $_.Archivo -eq 'NO EXISTE' })
if ($habilit -gt 10) { Hallazgo 'Inicio de Windows' 'MEJORA' "$habilit programas arrancan solos con Windows." -Accion 'Desactivar los que no hagan falta (módulo Optimizar).' -Modulo 'Optimizar' }
else { Hallazgo 'Inicio de Windows' 'OK' "$(Plural $habilit 'programa arranca' 'programas arrancan') con Windows." }
if ($rotosIni.Count) { Hallazgo 'Inicio de Windows (restos)' 'MEJORA' ("Entradas de inicio que apuntan a archivos que ya no existen: {0}." -f (($rotosIni | ForEach-Object { $_.Nombre }) -join '; ')) -Accion 'Quitar las entradas rotas (módulo Limpiar).' -Modulo 'Limpiar' }
if ($sospechososIni.Count) { Hallazgo 'Inicio de Windows (sin firma)' 'REVISAR' ("Programas sin firma que arrancan desde carpetas de usuario: {0}." -f ($sospechososIni -join '; ')) -Accion 'Verificar que sean programas conocidos.' -Modulo 'Seguridad' -Cat 'Seguridad' }

Log '   Revisando servicios y tareas programadas...'
$svcs = @(CIM Win32_Service)
Sub 'Servicios de terceros (no Microsoft) que arrancan solos'
$svcTerceros = @(foreach ($s in ($svcs | Where-Object { $_.StartMode -eq 'Auto' })) {
    $exe = RutaExe $s.PathName
    if ((EsRutaCompleta $exe) -and (Test-Path -LiteralPath $exe)) {
        $co = (Get-Item -LiteralPath $exe).VersionInfo.CompanyName
        if ("$co" -notmatch 'Microsoft') { [pscustomobject]@{ Servicio = (Corto $s.DisplayName 50); Empresa = (Corto $co 30); Estado = $s.State } }
    }
})
Tabla $svcTerceros

Sub 'Servicios rotos (su archivo ya no existe)'
$svcRotos = @(foreach ($s in $svcs) {
    $exe = RutaExe $s.PathName
    if ((EsRutaCompleta $exe) -and -not (Test-Path -LiteralPath $exe)) { [pscustomobject]@{ Servicio = $s.Name; Nombre = (Corto $s.DisplayName 45); Inicio = $s.StartMode; Archivo = (Corto $exe 80) } }
})
if ($svcRotos.Count) { Tabla $svcRotos; Hallazgo 'Servicios rotos' 'MEJORA' ("{0} de programas desinstalados: {1}." -f $(if ($svcRotos.Count -eq 1) { 'Quedó registrado 1 servicio' } else { "Quedaron registrados $($svcRotos.Count) servicios" }), (($svcRotos | ForEach-Object { $_.Nombre }) -join '; ')) -Accion 'Quitar los servicios huérfanos (módulo Limpiar).' -Modulo 'Limpiar' }
else { Out-R 'Ninguno.' }

Sub 'Tareas programadas rotas (su archivo ya no existe)'
$tareas = @(Get-ScheduledTask)
$tareasRotas = @(foreach ($t in ($tareas | Where-Object { $_.TaskPath -notlike '\Microsoft\*' })) {
    foreach ($a in @($t.Actions)) {
        if ($a.Execute) {
            $exe = RutaExe ('"' + "$($a.Execute)".Trim('"') + '"')
            if ((EsRutaCompleta $exe) -and -not (Test-Path -LiteralPath $exe)) { [pscustomobject]@{ Tarea = (Corto ($t.TaskPath + $t.TaskName) 70); Estado = $t.State; Archivo = (Corto $exe 70) } }
        }
    }
})
if ($tareasRotas.Count) { Tabla $tareasRotas; Hallazgo 'Tareas programadas rotas' 'MEJORA' "$(Plural $tareasRotas.Count 'tarea programada apunta' 'tareas programadas apuntan') a programas que ya no existen." -Accion 'Quitar las tareas huérfanas (módulo Limpiar).' -Modulo 'Limpiar' }
else { Out-R 'Ninguna.' }

Sub 'Tareas programadas de terceros'
$tTerceros = @($tareas | Where-Object { $_.TaskPath -notlike '\Microsoft\*' -and $_.State -ne 'Disabled' })
Tabla ($tTerceros | Select-Object -First 40 @{ n = 'Tarea'; e = { Corto ($_.TaskPath + $_.TaskName) 70 } }, State)

# =====================================================================
#  14. SEGURIDAD
# =====================================================================
Seccion '14. SEGURIDAD' 'Seguridad'
Sub 'Antivirus'
$avList = @(CIM AntiVirusProduct -NS 'root/SecurityCenter2')
$activos = @()
foreach ($a in $avList) {
    $hex = '{0:X6}' -f [int]$a.productState
    $act = $hex.Substring(2, 2) -in '10', '11'
    $aldia = $hex.Substring(4, 2) -eq '00'
    if ($act) { $activos += $a.displayName }
    Out-R ("{0}: {1}, firmas {2}" -f $a.displayName, $(if ($act) { 'ACTIVO' } else { 'inactivo' }), $(if ($aldia) { 'al día' } else { 'DESACTUALIZADAS' }))
}
$mp = $null
try { $mp = Get-MpComputerStatus -ErrorAction Stop } catch {}
if ($mp) {
    $qs = if ($mp.QuickScanAge -lt 10000) { "hace $($mp.QuickScanAge) días" } else { 'nunca' }
    $fs2 = if ($mp.FullScanAge -lt 10000) { "hace $($mp.FullScanAge) días" } else { 'nunca' }
    Out-R ("Microsoft Defender: tiempo real {0}; firmas del {1}; análisis rápido {2}; análisis completo {3}; protección contra alteraciones {4}" -f `
        $(if ($mp.RealTimeProtectionEnabled) { 'ACTIVA' } else { 'apagada' }), (Fecha $mp.AntivirusSignatureLastUpdated), $qs, $fs2, $(if ($mp.IsTamperProtected) { 'activa' } else { 'apagada' }))
}
if (-not $activos.Count -and -not ($mp -and $mp.RealTimeProtectionEnabled)) { Hallazgo 'Antivirus' 'FALLA' 'No hay ningún antivirus activo.' -Accion 'Activar Microsoft Defender.' -Modulo 'Seguridad' }
elseif ($activos.Count -ge 2) { Hallazgo 'Antivirus' 'REVISAR' ("Hay más de un antivirus activo ({0}): se pisan entre sí y ponen lenta la PC." -f ($activos -join ', ')) -Accion 'Dejar uno solo.' -Modulo 'Seguridad' }
elseif ($mp -and $mp.RealTimeProtectionEnabled -and $mp.AntivirusSignatureLastUpdated -lt (Get-Date).AddDays(-7)) { Hallazgo 'Antivirus' 'REVISAR' 'Las firmas de Defender tienen más de una semana.' -Accion 'Actualizar las firmas de Defender.' -Modulo 'Actualizar' }
else { Hallazgo 'Antivirus' 'OK' ("Activo: {0}" -f $(if ($activos.Count) { $activos -join ', ' } else { 'Microsoft Defender' })) }

$amenazas = @()
try { $amenazas = @(Get-MpThreat -ErrorAction Stop) } catch {}
if ($amenazas.Count) {
    Sub 'Amenazas detectadas por Defender'
    Tabla ($amenazas | Select-Object -First 20 @{ n = 'Amenaza'; e = { $_.ThreatName } }, @{ n = 'Activa'; e = { $_.IsActive } }, @{ n = 'Llegó a ejecutarse'; e = { $_.DidThreatExecute } })
    if ($amenazas | Where-Object { $_.IsActive }) { Hallazgo 'Amenazas' 'FALLA' 'Defender tiene amenazas activas sin resolver.' -Accion 'Hacer un análisis completo con Defender.' -Modulo 'Seguridad' }
    else { Hallazgo 'Amenazas' 'INFO' "$(Plural $amenazas.Count 'amenaza detectada' 'amenazas detectadas') en el pasado, ya resueltas." }
}
try {
    $pref = Get-MpPreference -ErrorAction Stop
    $exc = @($pref.ExclusionPath) + @($pref.ExclusionProcess) + @($pref.ExclusionExtension) | Where-Object { $_ -and "$_" -notmatch 'N/A' }
    if ($exc.Count) { Sub 'Exclusiones del antivirus'; $exc | ForEach-Object { Out-R "  $_" }; Hallazgo 'Exclusiones del antivirus' 'REVISAR' "Defender tiene $(Plural $exc.Count 'excepción' 'excepciones'): carpetas o programas que no revisa." -Accion 'Confirmar que los agregaste vos; si no, quitarlos (el malware a veces los agrega).' -Modulo 'Seguridad' }
} catch {}

Sub 'Firewall'
$fw = @(Get-NetFirewallProfile)
foreach ($p in $fw) { Out-R ("Perfil {0,-8}: {1}" -f $p.Name, $(if ($p.Enabled) { 'activado' } else { 'DESACTIVADO' })) }
$fwOtro = @(CIM FirewallProduct -NS 'root/SecurityCenter2')
if ($fw | Where-Object { -not $_.Enabled }) {
    if ($fwOtro.Count) { Hallazgo 'Firewall' 'INFO' ("Firewall de Windows apagado en algún perfil, pero hay otro firewall: {0}." -f (($fwOtro | ForEach-Object { $_.displayName }) -join ', ')) }
    else { Hallazgo 'Firewall' 'REVISAR' 'El firewall de Windows está desactivado en algún perfil.' -Accion 'Activar el firewall.' -Modulo 'Seguridad' }
} else { Hallazgo 'Firewall' 'OK' 'Activado.' }

Sub 'Protecciones del sistema'
$uac = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System').EnableLUA
Out-R ("Control de cuentas (UAC): {0}" -f $(if ($uac -eq 1) { 'activado' } else { 'DESACTIVADO' }))
if ($uac -ne 1) { Hallazgo 'Control de cuentas (UAC)' 'REVISAR' 'Está desactivado: cualquier programa puede hacer cambios sin pedir permiso.' -Accion 'Volver a activar el Control de cuentas de usuario.' -Modulo 'Seguridad' }

$sb = $null; try { $sb = Confirm-SecureBootUEFI -ErrorAction Stop } catch {}
Out-R ("Arranque seguro (Secure Boot): {0}" -f $(if ($sb -eq $true) { 'activado' } elseif ($sb -eq $false) { 'DESACTIVADO' } else { 'no disponible o sin permisos' }))
if ($sb -eq $false) { Hallazgo 'Secure Boot' 'INFO' 'El arranque seguro está desactivado en el BIOS.' }

$tpm = $null; try { $tpm = Get-Tpm -ErrorAction Stop } catch {}
$tpmVer = (CIM Win32_Tpm -NS 'root/cimv2/security/microsofttpm').SpecVersion
if ($tpm) { Out-R ("Chip de seguridad TPM: presente {0}, listo {1}, versión {2}" -f $tpm.TpmPresent, $tpm.TpmReady, (ND (("$tpmVer" -split ',')[0]))) }
elseif (-not $EsAdmin) { Out-R 'Chip de seguridad TPM: requiere permisos de administrador.' }
if ($tpm -and -not $tpm.TpmPresent) { Hallazgo 'TPM' 'INFO' 'No tiene chip TPM (o está desactivado en el BIOS): necesario para Windows 11.' }

Sub 'Cifrado del disco (BitLocker)'
$bl = $null; try { $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop } catch {}
if ($bl) {
    $prot = @($bl.KeyProtector | ForEach-Object { "$($_.KeyProtectorType)" }) -join ', '
    Out-R ("Estado: {0}; protección: {1}; método: {2}; llaves: {3}" -f $bl.VolumeStatus, $bl.ProtectionStatus, $bl.EncryptionMethod, $prot)
    if ("$($bl.VolumeStatus)" -ne 'FullyDecrypted') { Hallazgo 'BitLocker' 'INFO' 'El disco está cifrado. Guardá la clave de recuperación (aka.ms/myrecoverykey): sin ella podés perder acceso a tus archivos.' }
} else {
    try {
        $blp = (New-Object -ComObject Shell.Application).NameSpace("$env:SystemDrive\").Self.ExtendedProperty('System.Volume.BitLockerProtection')
        $txtBl = switch ([int]$blp) { 1 { 'cifrado y protegido' } 2 { 'no cifrado' } 3 { 'cifrando...' } 5 { 'cifrado, protección suspendida' } 6 { 'cifrado y protegido' } default { 'desconocido' } }
        Out-R "Estado: $txtBl"
        if ([int]$blp -in 1, 3, 5, 6) { Hallazgo 'BitLocker' 'INFO' 'El disco está cifrado. Guardá la clave de recuperación (aka.ms/myrecoverykey): sin ella podés perder acceso a tus archivos.' }
    } catch { Out-R 'No se pudo consultar.' }
}

Sub 'Puntos de restauración'
if ($EsAdmin) {
    $rp = @(Get-ComputerRestorePoint)
    if ($rp.Count) {
        $ultRp = $rp | Select-Object -Last 1
        $fechaRp = try { $ultRp.ConvertToDateTime($ultRp.CreationTime) } catch { $ultRp.CreationTime }
        Out-R ("Hay {0}; el último del {1}." -f (Plural $rp.Count 'punto' 'puntos'), (Fecha $fechaRp))
    }
    else { Out-R 'No hay puntos de restauración.'; Hallazgo 'Puntos de restauración' 'MEJORA' 'No hay puntos de restauración para volver atrás ante un problema.' -Accion 'Activar la Protección del sistema en C: y crear un punto (el módulo Reparar lo hace).' -Modulo 'Reparar' }
} else { Out-R 'Requiere permisos de administrador.' }

Sub 'Archivo hosts y proxy (cambios que a veces deja un malware)'
$hosts = @(Get-Content "$env:windir\System32\drivers\etc\hosts" | Where-Object { $_ -match '^\s*[^#\s]' -and $_ -notmatch '^\s*(127\.0\.0\.1|::1)\s+localhost\s*$' })
if ($hosts.Count) { Out-R "Entradas en hosts: $($hosts.Count)"; $hosts | Select-Object -First 15 | ForEach-Object { Out-R "  $_" }; Hallazgo 'Archivo hosts' 'REVISAR' "Tiene $(Plural $hosts.Count 'entrada agregada' 'entradas agregadas')." -Accion 'Puede ser un programa legítimo o un malware: revisar.' -Modulo 'Seguridad' }
else { Out-R 'Archivo hosts: sin modificaciones.' }
$ie = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
if ($ie.ProxyEnable -eq 1 -or $ie.AutoConfigURL) {
    Out-R ("Proxy configurado: {0} {1}" -f $ie.ProxyServer, $ie.AutoConfigURL)
    Hallazgo 'Proxy' 'REVISAR' 'Hay un proxy configurado.' -Accion 'Si no lo pusiste vos (o tu trabajo), puede ser un malware que intercepta la navegación.' -Modulo 'Seguridad'
} else { Out-R 'Proxy: no configurado.' }

# =====================================================================
#  15. ESPACIO Y ENERGÍA
# =====================================================================
Seccion '15. ARCHIVOS TEMPORALES Y ENERGÍA' 'Rendimiento'
function TamCarpeta { param($p) if (Test-Path -LiteralPath $p) { [math]::Round(((Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum) / 1GB, 2) } else { 0 } }
$tmpU = TamCarpeta $env:TEMP
$tmpW = TamCarpeta "$env:windir\Temp"
$tmpD = TamCarpeta "$env:windir\SoftwareDistribution\Download"
Out-R ("Temporales del usuario         : {0} GB" -f $tmpU)
Out-R ("Temporales de Windows          : {0} GB" -f $tmpW)
Out-R ("Descargas de Windows Update    : {0} GB" -f $tmpD)
$winOld = Test-Path "$env:SystemDrive\Windows.old"
Out-R ("Carpeta Windows.old            : {0}" -f $(if ($winOld) { 'SÍ (instalación anterior de Windows)' } else { 'no' }))
$totTmp = $tmpU + $tmpW + $tmpD
if ($totTmp -gt 2 -or $winOld) { Hallazgo 'Archivos temporales' 'MEJORA' ("Se pueden liberar unos {0} GB{1}." -f [math]::Round($totTmp, 1), $(if ($winOld) { ' (más Windows.old)' } else { '' })) -Accion 'Liberar con el módulo Limpiar.' -Modulo 'Limpiar' }

Sub 'Plan de energía'
Out-R ((powercfg /getactivescheme 2>&1) -join ' ')
$hib = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power').HiberbootEnabled
Out-R ("Inicio rápido: {0}" -f $(if ($hib -eq 1) { 'activado (al "apagar", Windows no se reinicia del todo; reiniciar de vez en cuando)' } else { 'desactivado' }))

# =====================================================================
#  PUNTAJE, INFORME E HISTORIAL
# =====================================================================
Paso $PasosTotales 'Armando el informe'
Log ''
Log '>> Armando el informe...' 'Cyan'
$Duracion = (Get-Date) - $Inicio
try { $Puntaje = Get-Puntaje $Hallazgos } catch { throw "Al calcular el puntaje: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)" }
$cpu0     = CIM Win32_Processor | Select-Object -First 1
$Equipo = [pscustomobject]@{
    Nombre     = $env:COMPUTERNAME
    Modelo     = ("{0} {1}" -f $cs.Manufacturer, $cs.Model).Trim()
    Placa      = ("{0} {1}" -f $bb.Manufacturer, $bb.Product).Trim()
    Procesador = "$($cpu0.Name)".Trim()
    RAM_GB     = (GB $instalada)
    Windows    = ("{0} {1}" -f $os.Caption, $cv.DisplayVersion).Trim()
    Tipo       = $(if ($EsLaptop) { 'Portátil' } else { 'Escritorio' })
}
$Resultado = [pscustomobject]@{
    Version     = $TallerVersion
    Fecha       = $Inicio
    DuracionMin = [math]::Round($Duracion.TotalMinutes, 1)
    Completo    = [bool]$Completo
    Admin       = $EsAdmin
    Anonimizado = [bool]$Anonimizar
    Manual      = [bool]$Manual
    Equipo      = $Equipo
    Puntaje     = $Puntaje
    Hallazgos   = $Hallazgos.ToArray()
    Secciones   = $Secciones.ToArray()
}
try { $Archivos = Save-Diagnostico -Resultado $Resultado -Sensibles $Sensibles.ToArray() -Salida $Salida }
catch { throw "Al guardar el informe: $($_.Exception.Message) $($_.InvocationInfo.PositionMessage)" }
Write-TallerLog 'Diagnóstico' ("Puntaje {0} ({1}). Informe: {2}" -f $Puntaje.Total, $Puntaje.Estado, $Archivos.Html)

Log ''
Log '=================================================================' 'Cyan'
Log (" PUNTAJE DE SALUD: {0}/100 ({1})" -f $Puntaje.Total, $Puntaje.Estado) 'Green'
Log (" {0}" -f $Puntaje.Veredicto)
Log (" Fallas: {0} | Para revisar: {1} | Mejoras: {2}" -f $Puntaje.Cuenta.FALLA, $Puntaje.Cuenta.REVISAR, $Puntaje.Cuenta.MEJORA)
Log '=================================================================' 'Cyan'
Log (" Informe: {0}" -f $Archivos.Html)

if ($Sync) { $Sync.Resultado = $Resultado; $Sync.Archivos = $Archivos }
else { try { Start-Process $Archivos.Html } catch {} }
