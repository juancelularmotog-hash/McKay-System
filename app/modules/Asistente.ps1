#requires -version 5.1
<#
    MCKAY SYSTEM - Asistente "¿Qué le pasa a mi PC?"
    ---------------------------------------------
    1. Elegís el síntoma (sin Ids): la app muestra la lista de síntomas.
    2. Analizar con los síntomas elegidos: hace solo los chequeos de ese problema,
       explica lo que encontró y propone arreglos de lo más simple a lo más profundo.
    3. Ejecutar: aplica los arreglos marcados. Muchos son de otros módulos
       ("Modulo|id") y se aplican con ese mismo módulo.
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

$Sintomas = [ordered]@{
    lenta      = @('Anda lenta', 'Tarda en abrir programas, se traba o todo va con demora.')
    internet   = @('Internet no anda o anda lento', 'No conecta, se corta o las páginas tardan.')
    sonido     = @('No se escucha o el sonido anda mal', 'No sale sonido, se escucha cortado o no anda el micrófono.')
    calor      = @('Se calienta o el ventilador hace mucho ruido', 'Está caliente al tacto o el ventilador no para.')
    cuelga     = @('Se cuelga o se cierran los programas', 'Programas que dejan de responder o se cierran solos.')
    pantallazo = @('Pantallazo azul o se reinicia sola', 'Pantalla azul con un error, o se apaga y se prende sin aviso.')
    arranque   = @('Tarda mucho en prender', 'Desde que la prendés hasta que se puede usar pasa mucho tiempo.')
    espacio    = @('Me quedé sin espacio', 'Aviso de poco espacio o no te deja guardar ni actualizar.')
    bateria    = @('La batería dura poco', 'Se descarga rápido o no llega al 100 %.')
}

# Códigos de pantallazo azul más comunes y qué suelen significar
$CodigosBSOD = @{
    '0x0000000a' = 'Un driver accedió a memoria indebida (IRQL_NOT_LESS_OR_EQUAL): casi siempre un driver viejo o la RAM.'
    '0x0000001a' = 'Problema de memoria (MEMORY_MANAGEMENT): conviene probar la RAM.'
    '0x0000003b' = 'Error en un servicio del sistema (SYSTEM_SERVICE_EXCEPTION): suele ser un driver, a veces el antivirus.'
    '0x00000050' = 'Lectura de memoria inválida (PAGE_FAULT_IN_NONPAGED_AREA): RAM o driver.'
    '0x0000007e' = 'Un driver falló (SYSTEM_THREAD_EXCEPTION_NOT_HANDLED).'
    '0x0000009f' = 'Un driver no respondió al suspender o apagar (DRIVER_POWER_STATE_FAILURE).'
    '0x000000d1' = 'Un driver accedió a memoria indebida (DRIVER_IRQL_NOT_LESS_OR_EQUAL), muy común con Wi-Fi o red.'
    '0x000000ef' = 'Se cerró un proceso crítico de Windows (CRITICAL_PROCESS_DIED): archivos de sistema o disco.'
    '0x00000116' = 'La placa de video dejó de responder (VIDEO_TDR_FAILURE): driver de video o temperatura.'
    '0x00000124' = 'Error de hardware (WHEA_UNCORRECTABLE_ERROR): temperatura, overclock, fuente o RAM.'
    '0x00000133' = 'Algo tardó demasiado (DPC_WATCHDOG_VIOLATION): driver del disco o firmware del SSD.'
    '0x00000139' = 'Corrupción en el kernel (KERNEL_SECURITY_CHECK_FAILURE): driver o RAM.'
    '0x0000007a' = 'No se pudo leer del disco (KERNEL_DATA_INPAGE_ERROR): disco o cable.'
}

function Nota { param([string]$Grupo, [string]$Titulo, [string]$Detalle, [string]$Valor = '')
    $script:nNota++
    Add-Item -Id "info:n$($script:nNota)" -Grupo $Grupo -Titulo $Titulo -Detalle $Detalle -Tamano $Valor -Marcado $false
}
function Arreglo { param([string]$Id, [string]$Grupo, [string]$Titulo, [string]$Detalle, [bool]$Marcado = $true, [string]$Tamano = '')
    if (@($Items | Where-Object { $_.Id -eq $Id }).Count) { return }   # no repetir el mismo arreglo
    Add-Item -Id $Id -Grupo $Grupo -Titulo $Titulo -Detalle $Detalle -Tamano $Tamano -Marcado $Marcado
}
function Link { param([string]$Grupo, [string]$Titulo, [string]$Detalle, [string]$Url)
    $script:nNota++
    Add-Item -Id "link:n$($script:nNota)" -Grupo $Grupo -Titulo $Titulo -Detalle $Detalle -Url $Url -Marcado $false
}
# Trae ítems de otro módulo (por ejemplo, los programas de inicio de Optimizar)
function Traer { param([string]$Modulo, [string]$Patron, [string]$Grupo, [bool]$ForzarMarcado = $false, [bool]$ConLinks = $false)
    $r = Invoke-ModuloInterno $Modulo 'Analizar'
    foreach ($it in @($r.Items)) {
        if ("$($it.Id)" -notlike $Patron) { continue }
        if ($it.Url) { if ($ConLinks) { Add-Item -Id "link:$Modulo$($script:nNota++)" -Grupo $Grupo -Titulo $it.Titulo -Detalle $it.Detalle -Tamano $it.Tamano -Url $it.Url -Marcado $false }; continue }
        if ("$($it.Id)" -like 'info:*') { continue }
        Arreglo "$Modulo|$($it.Id)" $Grupo $it.Titulo $it.Detalle ($it.Marcado -or $ForzarMarcado) $it.Tamano
    }
}

# Nombres conocidos de procesos, para que se entienda qué son
$ProcesosConocidos = @{
    TiWorker = 'Windows instalando actualizaciones (TiWorker)'; TrustedInstaller = 'Windows instalando actualizaciones (TrustedInstaller)'
    MsMpEng = 'Antivirus de Windows analizando (MsMpEng)'; MpDefenderCoreService = 'Antivirus de Windows (Defender)'
    SearchIndexer = 'Windows indexando archivos para la búsqueda'; SearchHost = 'Búsqueda de Windows'
    svchost = 'Servicios de Windows (svchost)'; System = 'Sistema (drivers y núcleo de Windows)'; dwm = 'Dibujo de ventanas (dwm)'
    explorer = 'Explorador de Windows'; WmiPrvSE = 'Consultas del sistema (WMI)'; CompatTelRunner = 'Telemetría de compatibilidad de Windows'
    OneDrive = 'OneDrive sincronizando'; msedge = 'Microsoft Edge'; chrome = 'Google Chrome'; firefox = 'Firefox'
    'MoUsoCoreWorker' = 'Windows Update buscando actualizaciones'; 'WaaSMedicAgent' = 'Reparador de Windows Update'
    'Teams' = 'Microsoft Teams'; 'ms-teams' = 'Microsoft Teams'; 'Discord' = 'Discord'; 'Spotify' = 'Spotify'
}
$ProcesosTemporales = 'TiWorker|TrustedInstaller|MsMpEng|SearchIndexer|MoUsoCoreWorker|WaaSMedicAgent|CompatTelRunner|WmiPrvSE'
function Nombre-Proceso { param([string]$N) if ($ProcesosConocidos.ContainsKey($N)) { $ProcesosConocidos[$N] } else { $N } }
function Nota-Proceso { param([string]$Grupo, $P, [string]$Texto)
    if ($P.Nombre -match "^($ProcesosTemporales)$") { $Texto = 'Es una tarea de Windows: es normal que consuma un rato y después se calme. Si dura horas, reiniciá.' }
    Nota $Grupo "$(Nombre-Proceso $P.Nombre) está usando $($P.Cpu) % del procesador" $Texto "$($P.Cpu) %"
}

# Procesos que más consumen (dos lecturas de 2 segundos, sin depender del idioma de Windows)
function Get-TopProcesos { param([int]$N = 5)
    $null = Get-CimInstance Win32_PerfFormattedData_PerfProc_Process
    Start-Sleep -Seconds 2
    $nuc = [Environment]::ProcessorCount
    $todo = @(Get-CimInstance Win32_PerfFormattedData_PerfProc_Process | Where-Object { $_.Name -notin '_Total', 'Idle' -and $_.Name -notlike 'Memory Compression*' })
    $agr = @($todo | Group-Object { $_.Name -replace '#\d+$', '' } | ForEach-Object {
        [pscustomobject]@{ Nombre = $_.Name; Cpu = [math]::Round(($_.Group | Measure-Object PercentProcessorTime -Sum).Sum / $nuc); RamMB = [math]::Round(($_.Group | Measure-Object WorkingSetPrivate -Sum).Sum / 1MB) } })
    [pscustomobject]@{
        Cpu = @($agr | Sort-Object Cpu -Descending | Select-Object -First $N)
        Ram = @($agr | Sort-Object RamMB -Descending | Select-Object -First $N)
    }
}

function Test-Ping { param([string]$Destino, [int]$Veces = 4)
    $ok = @(Test-Connection -ComputerName $Destino -Count $Veces -ErrorAction SilentlyContinue)
    [pscustomobject]@{ Ok = $ok.Count; Total = $Veces; Ms = $(if ($ok.Count) { [math]::Round(($ok | Measure-Object ResponseTime -Average).Average) } else { $null }) }
}

$script:nNota = 0
$esNotebook = [bool](@((Get-CimInstance Win32_SystemEnclosure).ChassisTypes) | Where-Object { $_ -in 8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32 }) -or [bool](Get-CimInstance Win32_Battery)

# ===================== 1. ELEGIR EL SÍNTOMA =====================
if ($Modo -eq 'Analizar' -and -not @($Ids | Where-Object { $_ -like 'sintoma:*' }).Count) {
    foreach ($k in $Sintomas.Keys) {
        if ($k -eq 'bateria' -and -not $esNotebook) { continue }
        Add-Item -Id "sintoma:$k" -Grupo '¿Qué le pasa a tu PC? (podés marcar más de uno)' -Titulo $Sintomas[$k][0] -Detalle $Sintomas[$k][1] -Marcado $false
    }
    if ($Sync) { $Sync.Fase = 'Elegir' }
    Publish-Items
    return
}

# ===================== 2. REVISAR LOS SÍNTOMAS ELEGIDOS =====================
if ($Modo -eq 'Analizar') {
    $elegidos = @($Ids | Where-Object { $_ -like 'sintoma:*' } | ForEach-Object { $_.Substring(8) })
    $total = $elegidos.Count
    $top = $null
    foreach ($s in $elegidos) {
        $g = $Sintomas[$s][0]
        Paso "Revisando: $g" $total
        switch ($s) {
            'lenta' {
                if (-not $top) { $top = Get-TopProcesos }
                foreach ($p in ($top.Cpu | Where-Object { $_.Cpu -ge 15 })) { Nota-Proceso $g $p 'Si no lo estás usando, cerralo. Si se repite, buscá si se actualizó o tiene un problema.' }
                $os = Get-CimInstance Win32_OperatingSystem
                $usoRam = [math]::Round((1 - $os.FreePhysicalMemory / $os.TotalVisibleMemorySize) * 100)
                if ($usoRam -ge 85) {
                    $t3 = ($top.Ram | Select-Object -First 3 | ForEach-Object { "$(Nombre-Proceso $_.Nombre) ($($_.RamMB) MB)" }) -join ', '
                    Nota $g "La memoria RAM está al $usoRam %" "Lo que más ocupa: $t3. Con la RAM llena Windows usa el disco y todo se pone lento. Cerrá pestañas y programas, o sumá RAM." "$usoRam %"
                }
                $disco = Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk -Filter "Name='_Total'"
                if ($disco.PercentIdleTime -le 10) { Nota $g 'El disco está trabajando al 100 %' 'Algo lo está usando sin parar (actualizaciones, antivirus o un programa). Si es un disco rígido (HDD), pasar a un SSD es el cambio que más se nota.' '100 %' }
                $c = Get-PSDrive ($env:SystemDrive.TrimEnd(':'))
                if ($c.Free / ($c.Used + $c.Free) -lt 0.15) { Traer 'Limpiar' 'cat:*' 'Liberar espacio (el disco casi lleno frena todo)' }
                Traer 'Optimizar' 'inicio:*' 'Programas que arrancan con Windows y quedan abiertos'
                Traer 'Rendimiento' 'plan:*' 'Energía' $true
                $dias = [math]::Floor(((Get-Date) - $os.LastBootUpTime).TotalDays)
                if ($dias -ge 3) { Nota $g "Hace $dias días que no se reinicia" 'Reiniciá (no apagues): libera memoria y termina actualizaciones. Muchas veces alcanza con eso.' }
                Traer 'Seguridad' '*_sosp:*' 'Cosas sospechosas que arrancan solas (un virus minando o con publicidad también pone lenta la PC)'
            }
            'internet' {
                $ad = @(Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' })
                if (-not $ad.Count) { Nota $g 'No hay ninguna conexión activa' 'Ni Wi-Fi ni cable están conectados. Revisá el modo avión, la tecla de Wi-Fi o el cable.' }
                $gw = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1).NextHop
                $pr = if ($gw) { Test-Ping $gw 6 } else { $null }
                $pi = Test-Ping '1.1.1.1' 6
                $dnsOk = [bool](Resolve-DnsName 'www.google.com' -DnsOnly -ErrorAction SilentlyContinue)
                if ($pr -and $pr.Ok -lt $pr.Total) { Nota $g "La conexión con el router pierde paquetes ($($pr.Total - $pr.Ok) de $($pr.Total))" 'El problema está entre la PC y el router: señal de Wi-Fi débil, interferencia o el cable. Acercate al router o probá con cable.' "$($pr.Ms) ms" }
                elseif ($pr) { Nota $g 'Conexión con el router: bien' "Responde en $($pr.Ms) ms." "$($pr.Ms) ms" }
                if ($pr -and $pr.Ok -and -not $pi.Ok) { Nota $g 'El router no tiene salida a internet' 'La PC llega al router pero no a internet: reiniciá el módem/router (desenchufar 30 segundos) o llamá a tu proveedor.' }
                elseif ($pi.Ok -and -not $dnsOk) { Nota $g 'Hay internet pero no se resuelven los nombres (DNS)' 'Por eso las páginas no cargan aunque hay conexión. Limpiar la caché DNS o cambiar de DNS lo suele arreglar.' }
                elseif ($pi.Ok) { Nota $g 'Salida a internet: bien' "Ping a internet: $($pi.Ms) ms." "$($pi.Ms) ms" }
                Arreglo 'asis:dns_flush' $g 'Limpiar la caché DNS' 'Arreglo rápido y sin riesgo.' $true
                Arreglo 'asis:adaptador' $g 'Reiniciar la placa de red' 'Se corta la conexión unos segundos y vuelve.' (-not $dnsOk -or ($pr -and $pr.Ok -lt $pr.Total))
                Arreglo 'Reparar|red' $g 'Reparación profunda de la red (Winsock y TCP/IP)' 'Si nada de lo anterior funciona. Hay que reiniciar después.' $false
                Link $g 'Medir la velocidad y probar DNS más rápidos' 'El módulo Internet y red hace la prueba completa.' 'taller:Red'
            }
            'sonido' {
                foreach ($sv in 'Audiosrv', 'AudioEndpointBuilder') {
                    $x = Get-Service $sv -ErrorAction SilentlyContinue
                    if ($x.Status -ne 'Running') { Nota $g "El servicio de audio ($sv) no está funcionando" 'Sin ese servicio Windows no puede reproducir sonido.' }
                }
                $mal = @(Get-PnpDevice -PresentOnly | Where-Object { $_.Class -in 'MEDIA', 'AudioEndpoint' -and $_.Status -ne 'OK' })
                foreach ($d in $mal) { Nota $g "Dispositivo de audio con problema: $($d.FriendlyName)" "Estado: $($d.Status). Reinstalar su driver suele arreglarlo." }
                $gen = @(Get-PnpDevice -PresentOnly | Where-Object { $_.FriendlyName -match '^High Definition Audio Device$|^Dispositivo de High Definition Audio$' })
                if ($gen.Count) { Nota $g 'Usa el driver de audio genérico de Windows' 'El del fabricante (Realtek, Conexant...) suele funcionar mejor y trae el control de micrófono y parlantes.' }
                $salidas = @(Get-PnpDevice -PresentOnly -Class AudioEndpoint | Where-Object { $_.Status -eq 'OK' } | ForEach-Object { $_.FriendlyName })
                if ($salidas.Count) { Nota $g 'Salidas y entradas de audio detectadas' (($salidas | Select-Object -First 5) -join ' · ') }
                Arreglo 'asis:audio' $g 'Reiniciar los servicios de audio' 'Arregla la mayoría de los "no sale sonido" que aparecen de golpe.' $true
                if ($mal.Count -or $gen.Count) { Traer 'Drivers' 'rescan' $g $true; Traer 'Drivers' 'wu:*' "$g · drivers" }
                Link $g 'Elegir la salida de sonido y probar el volumen' 'Fijate que esté elegido el parlante correcto (a veces queda en el monitor o en auriculares desconectados).' 'ms-settings:sound'
            }
            'calor' {
                if (-not $top) { $top = Get-TopProcesos }
                foreach ($p in ($top.Cpu | Where-Object { $_.Cpu -ge 15 })) { Nota-Proceso $g $p 'El procesador trabajando sin parar es lo que más calienta. Cerralo si no lo usás.' }
                $thr = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Processor-Power'; Id = 37; StartTime = (Get-Date).AddDays(-14) } -MaxEvents 500 -ErrorAction SilentlyContinue).Count
                if ($thr) { Nota $g "El procesador tuvo que bajar la velocidad $thr veces en 2 semanas" 'Lo hace para no recalentarse: los disipadores o ventiladores no están enfriando bien. Una limpieza de polvo y cambio de pasta térmica lo arregla.' "$thr veces" }
                $temp = $null
                foreach ($z in @(Get-CimInstance -Namespace root/wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction SilentlyContinue)) { $t = [math]::Round(($z.CurrentTemperature / 10) - 273.15); if ($t -gt 10 -and $t -lt 120 -and ($null -eq $temp -or $t -gt $temp)) { $temp = $t } }
                if ($temp) { Nota $g 'Temperatura del sensor de la placa' $(if ($temp -ge 80) { 'Alta.' } else { 'Dentro de lo normal (dato referencial).' }) "$temp °C" }
                $plan = ((& powercfg.exe /getactivescheme) -join ' ')
                if ($esNotebook -and $plan -match '(?i)8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c|alto rendimiento|high performance|ultimate') { Arreglo 'asis:plan_equilibrado' $g 'Pasar el plan de energía a Equilibrado' 'En una notebook, Alto rendimiento la calienta sin necesidad.' $true }
                Nota $g 'Consejos que no hace el programa' 'Usala sobre una superficie dura (no sobre la cama), que no se tapen las rejillas, y limpiá el polvo una vez por año.'
            }
            'cuelga' {
                $desde = (Get-Date).AddDays(-30)
                $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Id = 1000, 1002; StartTime = $desde } -MaxEvents 500 -ErrorAction SilentlyContinue | Where-Object { $_.ProviderName -in 'Application Error', 'Application Hang' })
                foreach ($grp in ($ev | Group-Object { $_.Properties[0].Value } | Sort-Object Count -Descending | Select-Object -First 5)) { Nota $g "$($grp.Name) falló o se colgó $(Plural $grp.Count 'vez' 'veces') en el último mes" 'Actualizalo (módulo Actualizar) o reinstalalo. Si son muchos programas distintos, el problema es de Windows o de hardware.' "$($grp.Count)" }
                if (-not $ev.Count) { Nota $g 'Windows no registró programas que se cerraran o colgaran en 30 días' 'Si se te cuelga la PC entera (no un programa), revisá también la opción de pantallazo azul.' }
                $whea = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger'; StartTime = $desde } -MaxEvents 100 -ErrorAction SilentlyContinue).Count
                if ($whea) { Nota $g "$(Plural $whea 'error' 'errores') de hardware en el último mes" 'Pueden venir de la RAM, el procesador o la temperatura.' }
                Traer 'Reparar' 'dism' $g; Traer 'Reparar' 'sfc' $g
                Arreglo 'asis:memtest' $g 'Probar la memoria RAM' 'Abre el Diagnóstico de memoria de Windows: elegís reiniciar ahora o la próxima vez. Tarda unos 15 minutos.' ($whea -gt 0)
                Traer 'Drivers' 'wu:*' "$g · drivers nuevos"
            }
            'pantallazo' {
                $bs = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001; StartTime = (Get-Date).AddDays(-90) } -MaxEvents 50 -ErrorAction SilentlyContinue)
                foreach ($e in ($bs | Select-Object -First 5)) {
                    $cod = if ($e.Message -match '0x[0-9a-fA-F]{8}') { $matches[0].ToLower() } else { '' }
                    $exp = if ($CodigosBSOD.ContainsKey($cod)) { $CodigosBSOD[$cod] } else { 'Código poco común: buscalo junto con el modelo de tu PC.' }
                    Nota $g ("Pantallazo azul del {0:dd/MM HH:mm}, código {1}" -f $e.TimeCreated, $cod) $exp
                }
                $kp = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41; StartTime = (Get-Date).AddDays(-90) } -MaxEvents 100 -ErrorAction SilentlyContinue).Count
                if (-not $bs.Count -and $kp) { Nota $g "Se apagó de golpe $(Plural $kp 'vez' 'veces') en los últimos 3 meses sin pantallazo" 'Sin pantalla azul suele ser alimentación (fuente, cargador, batería) o temperatura, no software.' }
                if (-not $bs.Count -and -not $kp) { Nota $g 'No hay pantallazos ni apagones registrados en 90 días' 'Si te pasó hace poco y no aparece, puede que Windows no haya llegado a guardarlo.' }
                Traer 'Drivers' 'wu:*' "$g · drivers nuevos"
                Traer 'Reparar' 'dism' $g; Traer 'Reparar' 'sfc' $g $true
                Arreglo 'asis:memtest' $g 'Probar la memoria RAM' 'Muchos pantallazos son por la RAM. Abre el Diagnóstico de memoria de Windows.' ([bool]($bs | Where-Object { $_.Message -match '0x0000001a|0x00000050|0x00000139' }))
            }
            'arranque' {
                $b = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 1 -ErrorAction SilentlyContinue
                if ($b) {
                    $x = [xml]$b.ToXml(); $d = @{}; foreach ($n in @($x.Event.EventData.Data)) { $d[$n.Name] = $n.'#text' }
                    Nota $g ("Último arranque medido: {0:N0} segundos" -f ([double]$d['BootTime'] / 1000)) ("Del {0:dd/MM/yyyy}. Hasta el escritorio: {1:N0} s; carga de programas después: {2:N0} s." -f $b.TimeCreated, ([double]$d['MainPathBootTime'] / 1000), ([double]$d['BootPostBootTime'] / 1000)) ("{0:N0} s" -f ([double]$d['BootTime'] / 1000))
                }
                $sis = Get-PhysicalDisk | Where-Object { $_.DeviceId -eq "$((Get-Partition -DriveLetter $env:SystemDrive.TrimEnd(':')).DiskNumber)" } | Select-Object -First 1
                if ("$($sis.MediaType)" -eq 'HDD') { Nota $g 'Windows está en un disco rígido (HDD)' 'Es la causa número uno de arranques lentos. Con un SSD arranca en menos de 20 segundos.' }
                Traer 'Optimizar' 'inicio:*' 'Programas que arrancan con Windows'
            }
            'espacio' {
                Traer 'Limpiar' '*' $g $false $true
                $hib = Get-Item "$env:SystemDrive\hiberfil.sys" -Force -ErrorAction SilentlyContinue
                if ($hib -and $hib.Length -gt 2GB -and -not $esNotebook) { Arreglo 'asis:hibernacion_off' $g 'Desactivar la hibernación' 'En una PC de escritorio casi no se usa. También desactiva el inicio rápido.' $false (Format-Tamano $hib.Length) }
            }
            'bateria' {
                $xmlPath = Join-Path $env:TEMP ("tallerpc_bat_{0}.xml" -f (Get-Random))
                [void](Invoke-Externo 'powercfg.exe' "/batteryreport /xml /output `"$xmlPath`"" -Silencioso)
                if (Test-Path $xmlPath) {
                    try { [xml]$br = Get-Content $xmlPath -Raw -Encoding UTF8; $b0 = @($br.BatteryReport.Batteries.Battery)[0]
                        $pct = [math]::Round([double]$b0.FullChargeCapacity / [double]$b0.DesignCapacity * 100)
                        $txt = if ($pct -lt 60) { 'La batería está gastada: aunque todo lo demás esté perfecto, va a durar poco. La solución es reemplazarla (original o de buena marca).' } elseif ($pct -lt 80) { 'Tiene desgaste moderado: dura menos que nueva, pero todavía sirve.' } else { 'La batería está bien: si dura poco, es por consumo (ver abajo).' }
                        Nota $g "Salud de la batería: $pct % de su capacidad original" $txt "$pct %"
                    } catch {}
                    Remove-Item $xmlPath -Force
                }
                if (-not $top) { $top = Get-TopProcesos }
                foreach ($p in ($top.Cpu | Where-Object { $_.Cpu -ge 10 })) { Nota-Proceso $g $p 'Cada programa activo gasta batería: si no lo usás, cerralo.' }
                $plan = ((& powercfg.exe /getactivescheme) -join ' ')
                if ($plan -match '(?i)8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c|alto rendimiento|high performance|ultimate') { Arreglo 'asis:plan_equilibrado' $g 'Pasar el plan de energía a Equilibrado' 'Alto rendimiento gasta bastante más batería.' $true }
                Traer 'Optimizar' 'inicio:*' 'Programas que arrancan solos (también gastan batería)'
                Link $g 'Ver qué apps gastan más batería' 'Windows lo muestra en Configuración > Sistema > Energía y batería.' 'ms-settings:batterysaver-usagedetails'
            }
        }
    }
    if ($Sync) { $Sync.Fase = 'Arreglos' }
    Publish-Items
    Write-TallerLog 'Asistente' ("Síntomas: {0}; {1}" -f ($elegidos -join ', '), (Plural $Items.Count 'ítem' 'ítems'))
    return
}

# ===================== 3. APLICAR LOS ARREGLOS =====================
$res = New-Object System.Collections.Generic.List[string]
$reinicio = $false
$propios = @($Ids | Where-Object { $_ -like 'asis:*' })
$total = $propios.Count + @($Ids | Where-Object { $_ -like '*|*' } | ForEach-Object { ($_ -split '\|', 2)[0] } | Select-Object -Unique).Count
foreach ($id in $propios) {
    try {
        if ($id -eq 'asis:dns_flush') { Paso 'Limpiando la caché DNS' $total; [void](Invoke-Externo 'ipconfig.exe' '/flushdns'); $res.Add('Caché DNS limpia.') }
        elseif ($id -eq 'asis:adaptador') {
            Paso 'Reiniciando la placa de red' $total
            Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' } | Restart-NetAdapter -ErrorAction Stop
            Start-Sleep -Seconds 8
            $res.Add('Placa de red reiniciada.')
        }
        elseif ($id -eq 'asis:audio') {
            Paso 'Reiniciando los servicios de audio' $total
            Restart-Service AudioEndpointBuilder -Force -ErrorAction Stop
            Start-Service Audiosrv -ErrorAction SilentlyContinue
            $res.Add('Servicios de audio reiniciados: probá el sonido de nuevo.')
        }
        elseif ($id -eq 'asis:memtest') { Paso 'Abriendo el Diagnóstico de memoria' $total; Start-Process "$env:windir\System32\MdSched.exe"; $res.Add('Se abrió el Diagnóstico de memoria: elegí cuándo reiniciar. El resultado aparece al volver a Windows.') }
        elseif ($id -eq 'asis:plan_equilibrado') { Paso 'Pasando a Equilibrado' $total; [void](Invoke-Externo 'powercfg.exe' '/setactive 381b4222-f694-41f0-9685-ff5bb260df2e'); $res.Add('Plan de energía: Equilibrado.') }
        elseif ($id -eq 'asis:hibernacion_off') { Paso 'Desactivando la hibernación' $total; [void](Invoke-Externo 'powercfg.exe' '/h off'); $res.Add('Hibernación desactivada (se liberó el espacio de hiberfil.sys).') }
        Write-TallerLog 'Asistente' "OK: $id"
    } catch { Add-Aviso $_.Exception.Message }
}
foreach ($m in @('Seguridad', 'Limpiar', 'Optimizar', 'Rendimiento', 'Drivers', 'Reparar')) {
    $mios = @($Ids | Where-Object { $_ -like "$m|*" } | ForEach-Object { $_.Substring($m.Length + 1) })
    if (-not $mios.Count) { continue }
    Log ''
    Log "==== $m ====" 'Cyan'
    $r = Invoke-ModuloInterno $m 'Ejecutar' $mios
    if ($r.Resumen) { $res.Add("${m}: " + ("$($r.Resumen.Texto)" -replace "`r?`n", ' · ')); if ($r.Resumen.Reinicio) { $reinicio = $true } }
}
Set-Resumen -Titulo 'Arreglos aplicados' -Texto ((($res.ToArray()) -join "`n") + "`n`n¿Sigue pasando? Volvé a revisar el síntoma: si persiste, el informe del Diagnóstico tiene más detalle.") -Reinicio $reinicio
