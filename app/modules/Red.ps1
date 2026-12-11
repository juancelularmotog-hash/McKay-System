#requires -version 5.1
<#
    MCKAY SYSTEM - Módulo Internet y red
    ---------------------------------
    Analizar (1 a 2 minutos):
      * Conexión: placa activa, velocidad de enlace, señal, banda y canal del Wi-Fi.
      * Estabilidad: ping y pérdida de paquetes al router y a internet.
      * Velocidad: bajada, subida, latencia y variación (servidores de Cloudflare).
      * DNS: compara el DNS que usás con Cloudflare, Google y Quad9.
      * Wi-Fi vecinas: cuántas redes comparten tu canal.
      Guarda cada medición para comparar la próxima vez.
    Ejecutar: cambiar el DNS (con vuelta atrás), limpiar caché DNS, reiniciar la
              placa de red o reparar la red a fondo.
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

$ArchivoRed = Join-Path $TallerDatos 'red.json'
$ServidoresDns = [ordered]@{ '1.1.1.1' = 'Cloudflare'; '8.8.8.8' = 'Google'; '9.9.9.9' = 'Quad9' }
$Secundario = @{ '1.1.1.1' = '1.0.0.1'; '8.8.8.8' = '8.8.4.4'; '9.9.9.9' = '149.112.112.112' }

function Get-Mediciones {
    if (Test-Path $ArchivoRed) { try { $j = Get-Content $ArchivoRed -Raw -Encoding UTF8 | ConvertFrom-Json; return @($j | ForEach-Object { $_ }) } catch {} }
    return @()
}
function Get-AdaptadorActivo {
    $ruta = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1
    if (-not $ruta) { return $null }
    Get-NetAdapter -InterfaceIndex $ruta.InterfaceIndex -ErrorAction SilentlyContinue | Add-Member -NotePropertyName Gateway -NotePropertyValue $ruta.NextHop -PassThru
}
function Test-PingDetalle { param([string]$Destino, [int]$Veces = 20)
    $ms = New-Object System.Collections.Generic.List[double]
    $perdidos = 0
    $p = New-Object System.Net.NetworkInformation.Ping
    for ($i = 0; $i -lt $Veces; $i++) {
        try { $r = $p.Send($Destino, 1000); if ($r.Status -eq 'Success') { $ms.Add([double]$r.RoundtripTime) } else { $perdidos++ } } catch { $perdidos++ }
        Start-Sleep -Milliseconds 150
    }
    $arr = $ms.ToArray()
    $prom = if ($arr.Count) { [math]::Round(($arr | Measure-Object -Average).Average) } else { $null }
    $jit = 0.0
    for ($i = 1; $i -lt $arr.Count; $i++) { $jit += [math]::Abs($arr[$i] - $arr[$i - 1]) }
    if ($arr.Count -gt 1) { $jit = [math]::Round($jit / ($arr.Count - 1)) }
    [pscustomobject]@{ Ms = $prom; Perdida = [math]::Round($perdidos / $Veces * 100); Jitter = $jit }
}

# Prueba de velocidad con 4 conexiones en paralelo durante unos 8 segundos por sentido
function Test-Velocidad {
    Add-Type -AssemblyName System.Net.Http
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    # Espera sin tirar errores: si una conexión falla, solo no se cuenta.
    function Wait-Tareas($tareas) {
        $limite = [DateTime]::Now.AddSeconds(30)
        while (@($tareas | Where-Object { -not $_.IsCompleted }).Count -and [DateTime]::Now -lt $limite) { Start-Sleep -Milliseconds 100 }
    }
    $cli = New-Object System.Net.Http.HttpClient
    $cli.Timeout = [TimeSpan]::FromSeconds(30)
    $res = [pscustomobject]@{ Bajada = 0.0; Subida = 0.0 }
    try {
        $url = 'https://speed.cloudflare.com/__down?bytes=25000000'
        $sw = [Diagnostics.Stopwatch]::StartNew(); $bytes = 0.0
        while ($sw.Elapsed.TotalSeconds -lt 8) {
            $tareas = [System.Threading.Tasks.Task[]]@(foreach ($i in 1..4) { $cli.GetByteArrayAsync($url) })
            Wait-Tareas $tareas
            foreach ($t in $tareas) { if ($t.Status -eq 'RanToCompletion') { $bytes += $t.Result.Length } }
            if (-not $bytes) { break }
        }
        $res.Bajada = [math]::Round($bytes * 8 / $sw.Elapsed.TotalSeconds / 1e6, 1)
    } catch {}
    try {
        $dato = New-Object byte[] (8MB)
        $sw = [Diagnostics.Stopwatch]::StartNew(); $bytes = 0.0
        while ($sw.Elapsed.TotalSeconds -lt 8) {
            $tareas = [System.Threading.Tasks.Task[]]@(foreach ($i in 1..4) { $cli.PostAsync('https://speed.cloudflare.com/__up', (New-Object System.Net.Http.ByteArrayContent(, $dato))) })
            Wait-Tareas $tareas
            foreach ($t in $tareas) { if ($t.Status -eq 'RanToCompletion' -and $t.Result.IsSuccessStatusCode) { $bytes += $dato.Length } }
            if (-not $bytes) { break }
        }
        $res.Subida = [math]::Round($bytes * 8 / $sw.Elapsed.TotalSeconds / 1e6, 1)
    } catch {}
    $cli.Dispose()
    $res
}

# Tiempo típico (mediana) que tarda un DNS en responder nombres que no tiene guardados
function Test-Dns { param([string]$Servidor)
    $nombres = 'wikipedia.org', 'mercadolibre.com.ar', 'github.com', 'netflix.com', 'clarin.com', 'spotify.com', 'twitch.tv', 'reddit.com', 'microsoft.com', 'apple.com'
    $ms = New-Object System.Collections.Generic.List[double]
    foreach ($n in $nombres) {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $r = Resolve-DnsName -Name $n -Server $Servidor -DnsOnly -NoHostsFile -QuickTimeout -Type A -ErrorAction SilentlyContinue
        $sw.Stop()
        if ($r) { $ms.Add($sw.Elapsed.TotalMilliseconds) }
    }
    if ($ms.Count -lt 5) { return $null }
    $ord = $ms.ToArray() | Sort-Object
    [math]::Round($ord[[int][math]::Floor($ord.Count / 2)])
}

function Comparar { param($Actual, $Anterior, [switch]$MenosEsMejor)
    if (-not $Anterior -or -not $Actual) { return '' }
    $d = [math]::Round(($Actual - $Anterior) / $Anterior * 100)
    if ($MenosEsMejor) { $d = -$d }
    if ([math]::Abs($d) -lt 10) { ' Igual que la vez anterior.' } elseif ($d -gt 0) { " $d % mejor que la vez anterior." } else { " $(-$d) % peor que la vez anterior." }
}

if ($Modo -eq 'Analizar') {
    $pasos = 5
    $prev = @(Get-Mediciones) | Select-Object -Last 1

    Paso 'Revisando la conexión' $pasos
    $ad = Get-AdaptadorActivo
    if (-not $ad) {
        Add-Item -Id 'info:sinred' -Grupo 'Conexión' -Titulo 'No hay conexión de red' -Detalle 'Ni Wi-Fi ni cable tienen salida. Revisá el modo avión, la tecla de Wi-Fi o el cable, y reiniciá el router.' -Marcado $false
        Add-Item -Id 'adaptador' -Grupo 'Arreglos' -Titulo 'Reiniciar las placas de red' -Detalle 'Las apaga y prende.' -Marcado $true
        Add-Item -Id 'reparar' -Grupo 'Arreglos' -Titulo 'Reparación profunda (Winsock y TCP/IP)' -Detalle 'Hay que reiniciar después.' -Marcado $false
        Publish-Items; return
    }
    $esWifi = $ad.PhysicalMediaType -match '802\.11' -or $ad.InterfaceDescription -match '(?i)wi-?fi|wireless|wlan|802\.11'
    $wifi = $null
    if ($esWifi) {
        $txt = @(& netsh.exe wlan show interfaces)
        $val = { param($rx) $l = $txt | Where-Object { $_ -match $rx } | Select-Object -First 1; if ($l) { (($l -split ':', 2)[1]).Trim() } else { '' } }
        $wifi = [pscustomobject]@{
            Senal = [int]((& $val '^\s*(Signal|Se.{1,2}al)\s*:') -replace '\D', '')
            Banda = & $val '^\s*(Band|Banda)\s*:'
            Canal = & $val '^\s*(Channel|Canal)\s*:'
            Radio = & $val '^\s*(Radio type|Tipo de radio)\s*:'
            Rx    = & $val '^\s*(Receive rate|Velocidad de recepci)'
        }
        $sinPermiso = ($txt -join ' ') -match '(?i)location|ubicaci' -or (-not $wifi.Senal -and -not $wifi.Canal)
        if ($sinPermiso) {
            # Windows 11 (24H2 en adelante) no deja leer señal ni canal sin permiso de Ubicación
            $wifi = $null
            Add-Item -Id 'info:wifi' -Grupo 'Conexión' -Titulo 'Conectada por Wi-Fi' -Detalle "Velocidad de enlace con el router: $($ad.LinkSpeed). Para ver la señal, la banda y el canal, Windows pide tener activada la Ubicación." -Tamano "$($ad.LinkSpeed)" -Marcado $false
            Add-Item -Id 'link:ubicacion' -Grupo 'Conexión' -Titulo 'Activar la Ubicación para ver la señal y el canal' -Detalle 'En Configuración > Privacidad y seguridad > Ubicación: activá "Servicios de ubicación" y "Permitir que las aplicaciones de escritorio accedan a tu ubicación". Después analizá de nuevo.' -Url 'ms-settings:privacy-location' -Marcado $false
        } else {
            $calidad = if ($wifi.Senal -ge 75) { 'Muy buena' } elseif ($wifi.Senal -ge 50) { 'Aceptable' } else { 'Débil: acercate al router o usá un repetidor' }
            $banda = if ($wifi.Banda) { $wifi.Banda } elseif ([int]$wifi.Canal -gt 14) { '5 GHz' } else { '2,4 GHz' }
            Add-Item -Id 'info:wifi' -Grupo 'Conexión' -Titulo "Wi-Fi: señal $calidad" -Detalle ("Banda {0}, canal {1}, {2}. Velocidad de enlace con el router: {3} Mbps.{4}" -f $banda, $wifi.Canal, $wifi.Radio, $wifi.Rx, $(if ($banda -match '2[,\.]4') { ' Si tu router tiene 5 GHz, conectate a esa red: es mucho más rápida (aunque llega menos lejos).' } else { '' })) -Tamano "$($wifi.Senal) %" -Marcado $false
        }
    } else {
        Add-Item -Id 'info:cable' -Grupo 'Conexión' -Titulo 'Conectada por cable' -Detalle "Placa $($ad.InterfaceDescription). Velocidad de enlace: $($ad.LinkSpeed)$(if ("$($ad.LinkSpeed)" -match '^100 Mbps') { '. Está a 100 Mbps: si tu internet es más rápido, el cable o el puerto del router están limitando (probá otro cable categoría 5e o 6).' })" -Tamano "$($ad.LinkSpeed)" -Marcado $false
    }

    Paso 'Midiendo la estabilidad (ping)' $pasos
    $pr = Test-PingDetalle $ad.Gateway 20
    $pi = Test-PingDetalle '1.1.1.1' 20
    Log ("   Router: {0} ms, {1} % perdidos · Internet: {2} ms, {3} % perdidos, variación {4} ms" -f $pr.Ms, $pr.Perdida, $pi.Ms, $pi.Perdida, $pi.Jitter)
    $detR = if ($pr.Perdida -ge 5) { 'Se pierden paquetes entre la PC y el router: interferencia o señal débil. Es lo que causa cortes en videollamadas y juegos.' } elseif ($pr.Ms -ge 20) { 'El router tarda en responder: señal débil o router saturado.' } else { 'Bien.' }
    Add-Item -Id 'info:router' -Grupo 'Estabilidad' -Titulo "Hasta el router: $($pr.Ms) ms, $($pr.Perdida) % perdidos" -Detalle $detR -Tamano "$($pr.Ms) ms" -Marcado $false
    $detI = if ($pi.Perdida -ge 3 -and $pr.Perdida -lt 3) { 'Se pierden paquetes después del router: puede ser tu proveedor de internet o el módem.' } elseif ($pi.Jitter -ge 30) { "La demora varía mucho ($($pi.Jitter) ms): se nota en llamadas y juegos online." } else { "Variación $($pi.Jitter) ms. Bien." }
    Add-Item -Id 'info:internet' -Grupo 'Estabilidad' -Titulo "Hasta internet: $($pi.Ms) ms, $($pi.Perdida) % perdidos" -Detalle ($detI + (Comparar $pi.Ms $prev.Ping -MenosEsMejor)) -Tamano "$($pi.Ms) ms" -Marcado $false

    Paso 'Midiendo la velocidad (unos 20 segundos)' $pasos
    $vel = Test-Velocidad
    Log ("   Bajada {0} Mbps · Subida {1} Mbps" -f $vel.Bajada, $vel.Subida)
    if ($vel.Bajada) {
        $uso = if ($vel.Bajada -ge 100) { 'Sobra para todo: 4K, juegos y varias personas a la vez.' } elseif ($vel.Bajada -ge 25) { 'Alcanza para video en alta calidad y videollamadas.' } elseif ($vel.Bajada -ge 8) { 'Justo para video en HD; con varias personas a la vez se nota.' } else { 'Lento: cuesta ver video sin cortes.' }
        Add-Item -Id 'info:bajada' -Grupo 'Velocidad (servidor de Cloudflare)' -Titulo 'Bajada' -Detalle ($uso + (Comparar $vel.Bajada $prev.Bajada) + ' Compará con lo que pagás: por Wi-Fi es normal tener menos.') -Tamano "$($vel.Bajada) Mbps" -Marcado $false
        Add-Item -Id 'info:subida' -Grupo 'Velocidad (servidor de Cloudflare)' -Titulo 'Subida' -Detalle ('Importa para videollamadas, subir archivos y streaming.' + (Comparar $vel.Subida $prev.Subida)) -Tamano "$($vel.Subida) Mbps" -Marcado $false
    } else { Add-Item -Id 'info:sinvel' -Grupo 'Velocidad (servidor de Cloudflare)' -Titulo 'No se pudo medir la velocidad' -Detalle 'No respondió el servidor de prueba. Puede ser un firewall o un corte.' -Marcado $false }

    Paso 'Comparando servidores DNS' $pasos
    $dnsActual = @((Get-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -AddressFamily IPv4).ServerAddresses)
    $tiempos = [ordered]@{}
    if ($dnsActual.Count) { $tiempos[$dnsActual[0]] = Test-Dns $dnsActual[0] }
    foreach ($s in $ServidoresDns.Keys) { if ($s -notin $dnsActual) { $tiempos[$s] = Test-Dns $s } }
    $actualMs = if ($dnsActual.Count) { $tiempos[$dnsActual[0]] } else { $null }
    $nombreActual = if ($dnsActual.Count -and $ServidoresDns.Contains($dnsActual[0])) { $ServidoresDns[$dnsActual[0]] } elseif ($dnsActual.Count -and $dnsActual[0] -eq $ad.Gateway) { 'el de tu router' } else { 'el de tu proveedor' }
    if ($dnsActual.Count) { Add-Item -Id 'info:dnsactual' -Grupo 'DNS (traduce nombres de páginas a direcciones)' -Titulo "DNS actual: $($dnsActual[0]) ($nombreActual)" -Detalle 'Cuanto más rápido responde, más rápido empiezan a cargar las páginas.' -Tamano $(if ($actualMs) { "$actualMs ms" } else { 'no responde' }) -Marcado $false }
    $mejor = $null
    foreach ($s in $ServidoresDns.Keys) {
        if ($s -in $dnsActual -or -not $tiempos[$s]) { continue }
        $ms = $tiempos[$s]
        $gana = (-not $actualMs) -or ($ms -le $actualMs * 0.7 -and $actualMs - $ms -ge 10)
        if ($gana -and (-not $mejor -or $ms -lt $tiempos[$mejor])) { $mejor = $s }
        Add-Item -Id "dns:$s" -Grupo 'DNS (traduce nombres de páginas a direcciones)' -Titulo "Usar $($ServidoresDns[$s]) ($s)" -Detalle $(if ($gana) { 'Más rápido que el actual.' } else { 'No es más rápido que el actual.' }) -Tamano "$ms ms" -Marcado $false
    }
    if ($mejor) { foreach ($it in $Items) { if ($it.Id -eq "dns:$mejor") { $it.Marcado = $true; $it.Detalle = "El más rápido: responde en $($tiempos[$mejor]) ms contra $(if ($actualMs) { "$actualMs ms" } else { 'nada' }) del actual. Se puede volver al automático cuando quieras." } } }
    $manual = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($ad.InterfaceGuid)").NameServer
    if ($manual) { Add-Item -Id 'dns:auto' -Grupo 'DNS (traduce nombres de páginas a direcciones)' -Titulo 'Volver al DNS automático (el del router)' -Detalle "Ahora está puesto a mano: $manual." -Marcado $false }

    Paso 'Mirando las redes Wi-Fi vecinas' $pasos
    if ($esWifi -and $wifi.Canal) {
        $red = @(& netsh.exe wlan show networks mode=bssid)
        $canales = @($red | Where-Object { $_ -match '^\s*(Channel|Canal)\s*:\s*(\d+)' } | ForEach-Object { [int]($_ -replace '\D', '') })
        if ($canales.Count) {
            $mismo = @($canales | Where-Object { $_ -eq [int]$wifi.Canal }).Count - 1
            if ([int]$wifi.Canal -le 14) {
                $libre = @(1, 6, 11) | Sort-Object { $c = $_; @($canales | Where-Object { [math]::Abs($_ - $c) -lt 5 }).Count } | Select-Object -First 1
                $det = if ($mismo -ge 3) { "Hay $mismo redes más en tu mismo canal: se pisan entre sí. Desde la configuración del router, cambiá al canal $libre (el más libre ahora)." } else { 'Tu canal no está saturado.' }
            } else { $det = if ($mismo -ge 3) { "Hay $mismo redes más en tu canal de 5 GHz. Si notás cortes, probá otro canal desde el router." } else { 'Tu canal no está saturado.' } }
            Add-Item -Id 'info:canal' -Grupo 'Wi-Fi vecinas' -Titulo "$($canales.Count) redes Wi-Fi alrededor; $([math]::Max(0, $mismo)) en tu canal" -Detalle $det -Marcado $false
        } else { Add-Item -Id 'info:canal' -Grupo 'Wi-Fi vecinas' -Titulo 'No se pudieron listar las redes vecinas' -Detalle 'Windows lo permite solo con la Ubicación activada (Configuración > Privacidad > Ubicación).' -Marcado $false }
    }

    $hayProblema = (-not $vel.Bajada) -or $pr.Perdida -ge 5 -or $pi.Perdida -ge 5
    Add-Item -Id 'flush' -Grupo 'Arreglos' -Titulo 'Limpiar la caché DNS' -Detalle 'Rápido y sin riesgo. Ayuda cuando una página dejó de cargar.' -Marcado $false
    Add-Item -Id 'adaptador' -Grupo 'Arreglos' -Titulo 'Reiniciar la placa de red' -Detalle 'Se corta unos segundos y vuelve.' -Marcado $hayProblema
    Add-Item -Id 'reparar' -Grupo 'Arreglos' -Titulo 'Reparación profunda (Winsock y TCP/IP)' -Detalle 'Para cuando nada funciona. Hay que reiniciar después.' -Marcado $false

    $nueva = [pscustomobject]@{ Fecha = (Get-Date).ToString('yyyy-MM-dd HH:mm'); Bajada = $vel.Bajada; Subida = $vel.Subida; Ping = $pi.Ms; Jitter = $pi.Jitter; Perdida = $pi.Perdida; Wifi = [bool]$esWifi; Senal = $(if ($wifi) { $wifi.Senal } else { $null }) }
    $lista = New-Object System.Collections.Generic.List[object]
    foreach ($x in (Get-Mediciones)) { $lista.Add($x) }
    $lista.Add($nueva)
    [IO.File]::WriteAllText($ArchivoRed, (ConvertTo-Json @($lista.ToArray() | Select-Object -Last 30) -Depth 3), (New-Object System.Text.UTF8Encoding($true)))
    Publish-Items
    Write-TallerLog 'Red' ("Bajada {0} Mbps, subida {1} Mbps, ping {2} ms, pérdida {3} %" -f $vel.Bajada, $vel.Subida, $pi.Ms, $pi.Perdida)
    return
}

# ===================== EJECUTAR =====================
$ad = Get-AdaptadorActivo
$total = $Ids.Count
$res = New-Object System.Collections.Generic.List[string]
$reinicio = $false
$dnsElegido = $Ids | Where-Object { $_ -like 'dns:*' } | Select-Object -First 1
foreach ($id in (@($Ids | Where-Object { $_ -notlike 'dns:*' }) + @($dnsElegido | Where-Object { $_ }))) {
    try {
        if ($id -like 'dns:*') {
            $srv = $id.Substring(4)
            if (-not $ad) { throw 'no hay una placa de red activa' }
            Paso 'Cambiando el DNS' $total
            $antes = @((Get-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -AddressFamily IPv4).ServerAddresses) -join ', '
            if ($srv -eq 'auto') { Set-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -ResetServerAddresses -ErrorAction Stop; $res.Add('DNS: vuelve a ser automático (el del router).') }
            else { Set-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -ServerAddresses @($srv, $Secundario[$srv]) -ErrorAction Stop; $res.Add("DNS: ahora usa $($ServidoresDns[$srv]) ($srv). Para volver atrás, analizá de nuevo y elegí 'Volver al DNS automático'.") }
            [void](Invoke-Externo 'ipconfig.exe' '/flushdns' -Silencioso)
            Write-TallerLog 'Red' "DNS cambiado en $($ad.Name): antes [$antes], ahora $srv"
        }
        elseif ($id -eq 'flush') { Paso 'Limpiando la caché DNS' $total; [void](Invoke-Externo 'ipconfig.exe' '/flushdns'); $res.Add('Caché DNS limpia.') }
        elseif ($id -eq 'adaptador') {
            Paso 'Reiniciando la placa de red' $total
            if ($ad) { Restart-NetAdapter -Name $ad.Name -ErrorAction Stop } else { Get-NetAdapter -Physical | Restart-NetAdapter -ErrorAction Stop }
            Start-Sleep -Seconds 8
            $res.Add('Placa de red reiniciada.')
        }
        elseif ($id -eq 'reparar') {
            Paso 'Reparando la red a fondo' $total
            [void](Invoke-Externo 'netsh.exe' 'winsock reset'); [void](Invoke-Externo 'netsh.exe' 'int ip reset'); [void](Invoke-Externo 'ipconfig.exe' '/flushdns')
            $reinicio = $true
            $res.Add('Red reparada (Winsock, TCP/IP y DNS). Reiniciá para terminar.')
        }
        Write-TallerLog 'Red' "OK: $id"
    } catch { Add-Aviso $_.Exception.Message }
}
Set-Resumen -Titulo 'Red: listo' -Texto (($res.ToArray()) -join "`n") -Reinicio $reinicio
