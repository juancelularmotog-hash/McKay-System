#requires -version 5.1
<#
    TALLER PC - Ficha técnica del equipo
    ------------------------------------
    Arma una página para imprimir o mandar, ideal para vender o comprar una PC
    usada: modelo, procesador, RAM, discos con su salud y horas de uso, video,
    pantalla, batería (con la evolución de su capacidad), licencia de Windows
    y el último puntaje de salud.
    Analizar: muestra qué incluir. Ejecutar: genera la ficha y la abre.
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

$Inv = [Globalization.CultureInfo]::InvariantCulture
function HE { param($t) [System.Net.WebUtility]::HtmlEncode("$t") }

if ($Modo -eq 'Analizar') {
    Paso 'Preparando la ficha' 1
    $bat = @(Get-CimInstance Win32_Battery)
    Add-Item -Id 'equipo' -Grupo 'Qué incluir' -Titulo 'Equipo, procesador, RAM, video y pantalla' -Detalle 'Siempre va.' -Marcado $true
    Add-Item -Id 'discos' -Grupo 'Qué incluir' -Titulo 'Discos con su salud, desgaste y horas de uso' -Detalle 'Lo primero que mira alguien que compra una PC usada.' -Marcado $true
    if ($bat.Count) { Add-Item -Id 'bateria' -Grupo 'Qué incluir' -Titulo 'Batería: capacidad real, ciclos y evolución' -Detalle 'Con un gráfico de cómo fue perdiendo capacidad (según el registro de Windows).' -Marcado $true }
    Add-Item -Id 'puntaje' -Grupo 'Qué incluir' -Titulo 'Último puntaje de salud de Taller PC' -Detalle $(if (@(Get-Historial -Max 1).Count) { 'Del último diagnóstico.' } else { 'Todavía no hay diagnósticos: corré uno antes para incluirlo.' }) -Marcado ([bool]@(Get-Historial -Max 1).Count)
    Add-Item -Id 'licencia' -Grupo 'Qué incluir' -Titulo 'Estado de la licencia de Windows' -Detalle 'Si Windows está activado y qué tipo de licencia es (no muestra la clave).' -Marcado $true
    Add-Item -Id 'serie' -Grupo 'Datos privados' -Titulo 'Incluir el número de serie' -Detalle 'Sirve para que el comprador verifique la garantía. No lo marques si vas a publicar la ficha.' -Marcado $false
    Publish-Items
    return
}

# ===================== EJECUTAR =====================
Paso 'Leyendo el hardware' 3
$cs = Get-CimInstance Win32_ComputerSystem; $bios = Get-CimInstance Win32_BIOS; $bb = Get-CimInstance Win32_BaseBoard
$os = Get-CimInstance Win32_OperatingSystem; $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$mods = @(Get-CimInstance Win32_PhysicalMemory)
$arr = Get-CimInstance Win32_PhysicalMemoryArray | Select-Object -First 1
$tipos = @{ 20 = 'DDR'; 21 = 'DDR2'; 24 = 'DDR3'; 26 = 'DDR4'; 29 = 'LPDDR3'; 30 = 'LPDDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }
$gb = { param($b) [math]::Round([double]$b / 1GB) }

$filas = New-Object System.Collections.Generic.List[string]
function Fila { param($Clave, $Valor) if ("$Valor".Trim()) { $filas.Add("<tr><th>$(HE $Clave)</th><td>$(HE $Valor)</td></tr>") } }

$modelo = ("{0} {1}" -f $cs.Manufacturer, $cs.Model).Trim()
if ($modelo -match 'System Product Name|To be filled|Default string') { $modelo = ("PC armada · placa {0} {1}" -f $bb.Manufacturer, $bb.Product).Trim() }
Fila 'Equipo' $modelo
if ('serie' -in $Ids) { Fila 'Número de serie' $bios.SerialNumber }
Fila 'Procesador' ("{0} · {1} núcleos / {2} hilos" -f "$($cpu.Name)".Trim(), $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors)
$ramTxt = "{0} GB {1} a {2} MHz · {3} de {4} ranuras ocupadas" -f (& $gb (($mods | Measure-Object Capacity -Sum).Sum)), $tipos[[int]$mods[0].SMBIOSMemoryType], $mods[0].ConfiguredClockSpeed, $mods.Count, $arr.MemoryDevices
Fila 'Memoria RAM' $ramTxt
foreach ($v in @(Get-CimInstance Win32_VideoController)) { Fila 'Video' ("{0} · {1}x{2} a {3} Hz" -f $v.Name, $v.CurrentHorizontalResolution, $v.CurrentVerticalResolution, $v.CurrentRefreshRate) }
foreach ($m in @(Get-CimInstance -Namespace root/wmi -ClassName WmiMonitorBasicDisplayParams)) {
    if ($m.MaxHorizontalImageSize) { Fila 'Pantalla' ("aprox. {0:N1} pulgadas" -f ([math]::Sqrt([math]::Pow($m.MaxHorizontalImageSize, 2) + [math]::Pow($m.MaxVerticalImageSize, 2)) / 2.54)) }
}
Fila 'Windows' ("{0} {1} (compilación {2})" -f $os.Caption, $cv.DisplayVersion, $os.BuildNumber)
Fila 'BIOS' ("{0} del {1:dd/MM/yyyy}" -f $bios.SMBIOSBIOSVersion, $bios.ReleaseDate)
if ('licencia' -in $Ids) {
    $lic = Get-CimInstance SoftwareLicensingProduct -Filter "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL" | Where-Object { $_.Name -match 'Windows' } | Select-Object -First 1
    if ($lic) {
        $canal = if ($lic.Description -match 'OEM') { 'OEM (viene con el equipo)' } elseif ($lic.Description -match 'RETAIL') { 'Retail (comprada aparte, se puede pasar a otra PC)' } elseif ($lic.Description -match 'VOLUME') { 'Por volumen (de empresa)' } else { "$($lic.Description)" }
        Fila 'Licencia de Windows' ("{0} · {1}" -f $(if ($lic.LicenseStatus -eq 1) { 'Activado' } else { 'NO activado' }), $canal)
    }
}

$discosHtml = ''
if ('discos' -in $Ids) {
    Paso 'Revisando los discos' 3
    $sb = New-Object System.Text.StringBuilder
    foreach ($d in @(Get-PhysicalDisk)) {
        $rc = $d | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
        $salud = switch ("$($d.HealthStatus)") { 'Healthy' { 'Sana' } 'Warning' { 'Con advertencias' } 'Unhealthy' { 'Con fallas' } default { "$($d.HealthStatus)" } }
        $horas = if ($rc.PowerOnHours) { "{0:N0} h (≈ {1:N1} años encendido)" -f $rc.PowerOnHours, ($rc.PowerOnHours / 8760) } else { 'no informa' }
        $desg = if ($null -ne $rc.Wear) { "$($rc.Wear) %" } else { 'no informa' }
        $serieD = if ('serie' -in $Ids) { " · serie $($d.SerialNumber)" } else { '' }
        [void]$sb.Append(("<tr><td><b>{0}</b><br><small>{1} {2} · {3} GB{4}</small></td><td>{5}</td><td>{6}</td><td>{7}</td></tr>" -f (HE $d.FriendlyName), $d.MediaType, $d.BusType, (& $gb $d.Size), (HE $serieD), $salud, $desg, $horas))
    }
    $discosHtml = "<h2>Discos</h2><table class=`"t`"><tr><th>Disco</th><th>Salud</th><th>Desgaste</th><th>Uso</th></tr>$($sb.ToString())</table>"
}

$bateriaHtml = ''
if ('bateria' -in $Ids) {
    Paso 'Leyendo el historial de la batería' 3
    $xmlPath = Join-Path $env:TEMP ("tallerpc_bat_{0}.xml" -f (Get-Random))
    [void](Invoke-Externo 'powercfg.exe' "/batteryreport /xml /output `"$xmlPath`"" -Silencioso)
    $br = $null
    if (Test-Path $xmlPath) { try { [xml]$br = Get-Content $xmlPath -Raw -Encoding UTF8 } catch {}; Remove-Item $xmlPath -Force }
    $b0 = if ($br) { @($br.BatteryReport.Batteries.Battery)[0] } else { $null }
    if ($b0) {
        $dis = [double]$b0.DesignCapacity; $full = [double]$b0.FullChargeCapacity
        $pct = if ($dis) { [math]::Round($full / $dis * 100) } else { 0 }
        $estado = if ($pct -ge 80) { 'Buena' } elseif ($pct -ge 60) { 'Desgaste moderado' } elseif ($pct -ge 30) { 'Muy gastada: conviene cambiarla' } else { 'Agotada' }
        $color = if ($pct -ge 80) { '#0f7b0f' } elseif ($pct -ge 60) { '#9d5d00' } else { '#c42b1c' }
        $ciclos = if ([int]$b0.CycleCount -gt 0) { $b0.CycleCount } else { 'no informa' }
        # Evolución de la capacidad (un punto por mes)
        $hist = @($br.BatteryReport.History.HistoryEntry | Where-Object { $_.FullChargeCapacity -and $_.DesignCapacity } | ForEach-Object {
            [pscustomobject]@{ Fecha = [datetime]$_.LocalStartDate; Pct = [double]$_.FullChargeCapacity / [double]$_.DesignCapacity * 100 } })
        $porMes = @($hist | Group-Object { $_.Fecha.ToString('yyyy-MM') } | Sort-Object Name | ForEach-Object { $_.Group | Select-Object -Last 1 })
        $svg = ''
        if ($porMes.Count -ge 2) {
            $W = 640; $H = 180; $ml = 34; $mb = 24; $mt = 10
            $dx = ($W - $ml - 10) / ($porMes.Count - 1)
            $pts = New-Object System.Collections.Generic.List[string]
            for ($i = 0; $i -lt $porMes.Count; $i++) {
                $y = $mt + ($H - $mt - $mb) * (1 - [math]::Min(100, $porMes[$i].Pct) / 100)
                $pts.Add([string]::Format($Inv, '{0:0.0},{1:0.0}', $ml + $i * $dx, $y))
            }
            $ejes = ''
            foreach ($g in 0, 50, 100) { $yg = $mt + ($H - $mt - $mb) * (1 - $g / 100); $ejes += [string]::Format($Inv, '<line x1="{0}" x2="{1}" y1="{2:0.0}" y2="{2:0.0}" class="g"/><text x="0" y="{3:0.0}">{4}%</text>', $ml, $W - 10, $yg, $yg + 4, $g) }
            $etiq = [string]::Format($Inv, '<text x="{0}" y="{1}">{2}</text><text x="{3}" y="{1}" text-anchor="end">{4}</text>', $ml, $H - 4, $porMes[0].Fecha.ToString('MM/yyyy'), $W - 10, $porMes[-1].Fecha.ToString('MM/yyyy'))
            $svg = "<svg viewBox=`"0 0 $W $H`" class=`"chart`" role=`"img`" aria-label=`"Capacidad de la batería por mes`">$ejes<polyline points=`"$($pts.ToArray() -join ' ')`" fill=`"none`" stroke=`"$color`" stroke-width=`"3`"/>$etiq</svg>"
        }
        $bateriaHtml = "<h2>Batería</h2><div class=`"bat`"><div class=`"big`" style=`"color:$color`">$pct %</div><div><b>$estado</b><br>Capacidad real {0:N0} mWh de {1:N0} mWh de fábrica · ciclos de carga: $ciclos<br><small>Química $(HE $b0.Chemistry) · fabricante $(HE $b0.Manufacturer)</small></div></div>$svg" -f $full, $dis
    } else { $bateriaHtml = '<h2>Batería</h2><p>No se pudo leer el informe de batería de Windows.</p>' }
}

$puntajeHtml = ''
if ('puntaje' -in $Ids) {
    $u = @(Get-Historial -Max 1) | Select-Object -First 1
    if ($u) { $puntajeHtml = "<h2>Salud general</h2><p class=`"score`"><b>$($u.Total)/100</b> ($(HE $u.Estado)) según el diagnóstico de Taller PC del $(HE $u.Fecha). $(HE $u.Veredicto)</p>" }
}

$css = @'
body{font:15px/1.5 "Segoe UI",system-ui,sans-serif;color:#1a1a1a;background:#fff;margin:0}
.w{max-width:860px;margin:0 auto;padding:32px 24px}
h1{font:600 30px "Segoe UI Variable Display","Segoe UI",sans-serif;margin:0}
.sub{color:#5c5c5c;margin:4px 0 22px}
h2{font-size:18px;margin:26px 0 8px;border-bottom:2px solid #005fb8;padding-bottom:4px}
table{width:100%;border-collapse:collapse}
th,td{text-align:left;padding:7px 8px;border-bottom:1px solid #e5e5e5;vertical-align:top}
.f th{width:26%;color:#5c5c5c;font-weight:600}
.t th{background:#f3f3f3}
small{color:#5c5c5c}
.bat{display:flex;gap:20px;align-items:center}
.big{font:600 44px "Segoe UI Variable Display","Segoe UI",sans-serif}
.chart{width:100%;height:auto;margin-top:10px}.chart text{font-size:12px;fill:#5c5c5c}.chart .g{stroke:#e5e5e5}
.score b{font-size:22px;color:#005fb8}
.pie{margin-top:30px;color:#5c5c5c;font-size:13px}
button{font:600 14px "Segoe UI",sans-serif;background:#005fb8;color:#fff;border:0;border-radius:4px;padding:9px 16px;cursor:pointer}
@media print{button{display:none}.w{padding:0}}
'@
$html = "<!DOCTYPE html><html lang=`"es`"><head><meta charset=`"utf-8`"><meta name=`"viewport`" content=`"width=device-width, initial-scale=1`"><title>Ficha técnica - $(HE $modelo)</title><style>$css</style></head><body><div class=`"w`">" +
    "<h1>Ficha técnica</h1><p class=`"sub`">$(HE $modelo) · generada el $(Get-Date -Format 'dd/MM/yyyy') con Taller PC <button onclick=`"window.print()`">Imprimir o guardar como PDF</button></p>" +
    "<h2>Equipo</h2><table class=`"f`">$($filas.ToArray() -join '')</table>$discosHtml$bateriaHtml$puntajeHtml" +
    "<p class=`"pie`">Datos leídos directamente del equipo. La salud de discos y batería es la que informan sus propios chips.</p></div></body></html>"

$dest = Join-Path $TallerDatos ('informes\Ficha_tecnica_{0:yyyy-MM-dd_HHmm}.html' -f (Get-Date))
[IO.File]::WriteAllText($dest, $html, (New-Object System.Text.UTF8Encoding($true)))
try { Start-Process $dest } catch {}
Write-TallerLog 'Ficha técnica' "Generada: $dest"
Set-Resumen -Titulo 'Ficha técnica lista' -Texto "Se abrió en el navegador. Desde ahí la podés imprimir o guardar como PDF con el botón de arriba.`nQuedó guardada en: $dest"
