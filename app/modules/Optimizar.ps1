#requires -version 5.1
<#
    TALLER PC - Módulo Optimizar
    ----------------------------
    Analizar: programas que arrancan con Windows, actualizadores que quedan
              corriendo de fondo, apps preinstaladas, publicidad y sugerencias de
              Windows, privacidad básica y efectos visuales. Si ya optimizaste y
              reiniciaste, muestra el antes y después (arranque, RAM, procesos).
    Ejecutar: aplica lo marcado y anota cada valor anterior en
              %LOCALAPPDATA%\TallerPC\optimizar.json. La próxima vez que analices,
              aparece la opción "Deshacer" para volver todo como estaba.
    Los programas de inicio se desactivan igual que desde el Administrador de
    tareas: no se borran y se pueden volver a activar ahí mismo.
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

$ArchivoCambios = Join-Path $TallerDatos 'optimizar.json'

# Ajustes de registro: Id => clave, nombre, valor nuevo, descripción
$Ajustes = [ordered]@{
    sugerencias_inicio = @{ G = 'Publicidad y sugerencias de Windows'; T = 'Sin apps sugeridas en el menú Inicio'; D = 'Windows deja de instalar y mostrar apps promocionadas.'; K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; N = 'SubscribedContent-338388Enabled'; V = 0; M = $true }
    sugerencias_config = @{ G = 'Publicidad y sugerencias de Windows'; T = 'Sin sugerencias en Configuración'; D = 'Quita los "consejos" y ofertas dentro de Configuración.'; K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; N = 'SubscribedContent-338393Enabled'; V = 0; M = $true }
    consejos          = @{ G = 'Publicidad y sugerencias de Windows'; T = 'Sin notificaciones de consejos y trucos'; D = 'Menos interrupciones de Windows.'; K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; N = 'SubscribedContent-338389Enabled'; V = 0; M = $true }
    apps_silenciosas  = @{ G = 'Publicidad y sugerencias de Windows'; T = 'Que Windows no instale apps solo'; D = 'Evita juegos y apps que aparecen instaladas sin pedirlas.'; K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; N = 'SilentInstalledAppsEnabled'; V = 0; M = $true }
    id_publicidad     = @{ G = 'Publicidad y sugerencias de Windows'; T = 'Desactivar el identificador de publicidad'; D = 'Las apps dejan de usarlo para mostrarte anuncios personalizados.'; K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo'; N = 'Enabled'; V = 0; M = $true }
    experiencias      = @{ G = 'Publicidad y sugerencias de Windows'; T = 'Sin "experiencias personalizadas"'; D = 'Microsoft deja de usar tus datos de diagnóstico para sugerencias y anuncios.'; K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy'; N = 'TailoredExperiencesWithDiagnosticDataEnabled'; V = 0; M = $true }
    telemetria        = @{ G = 'Privacidad básica'; T = 'Datos de diagnóstico al mínimo'; D = 'Windows manda a Microsoft solo lo obligatorio, no el uso detallado de la PC.'; K = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection'; N = 'AllowTelemetry'; V = 1; M = $true }
    historial         = @{ G = 'Privacidad básica'; T = 'Sin historial de actividad'; D = 'Windows deja de guardar qué programas y archivos abrís para mostrarlos después.'; K = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; N = 'PublishUserActivities'; V = 0; M = $true; Extra = @(@{ K = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; N = 'UploadUserActivities'; V = 0 }) }
    opiniones         = @{ G = 'Privacidad básica'; T = 'Que Windows no te pida opiniones'; D = 'Se terminan los carteles de "¿Qué tan probable es que recomiendes Windows?".'; K = 'HKCU:\Software\Microsoft\Siuf\Rules'; N = 'NumberOfSIUFInPeriod'; V = 0; M = $true }
    escritura         = @{ G = 'Privacidad básica'; T = 'No mandar lo que escribís para "mejorar" el teclado'; D = 'Windows deja de juntar ejemplos de lo que tipeás y escribís a mano.'; K = 'HKCU:\Software\Microsoft\InputPersonalization'; N = 'RestrictImplicitTextCollection'; V = 1; M = $true; Extra = @(@{ K = 'HKCU:\Software\Microsoft\InputPersonalization'; N = 'RestrictImplicitInkCollection'; V = 1 }) }
    bing              = @{ G = 'Privacidad básica'; T = 'Que el buscador del menú Inicio no busque en internet'; D = 'Busca solo en tu PC: es más rápido y no manda lo que buscás a Bing. Queda sin marcar porque a algunos les sirve.'; K = 'HKCU:\Software\Policies\Microsoft\Windows\Explorer'; N = 'DisableSearchBoxSuggestions'; V = 1; M = $false }
    transparencia     = @{ G = 'Efectos visuales'; T = 'Quitar la transparencia de ventanas y barra de tareas'; D = 'Ayuda en equipos con video integrado o poca RAM. Se ve igual pero opaco.'; K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; N = 'EnableTransparency'; V = 0; M = $false }
    animaciones       = @{ G = 'Efectos visuales'; T = 'Ventanas sin animación al minimizar y maximizar'; D = 'Se siente más ágil en equipos lentos. Se aplica al cerrar sesión.'; K = 'HKCU:\Control Panel\Desktop\WindowMetrics'; N = 'MinAnimate'; V = '0'; M = $false }
}

# Programas de inicio que casi nunca hace falta que arranquen solos
$NoEsencial = '(?i)spotify|steam|epic|discord|skype|teams|zoom|utorrent|bittorrent|ccleaner|adobe.*(updat|arm|gc)|acrobat|itunes|ituneshelper|ipod|cortana|edge.*autolaunch|msedge|origin|eadm|ea desktop|battle\.net|ubisoft|riot|ganalytics|opera|brave|googleupdate|dropbox|whatsapp|telegram|lghub|razer|nahimic|wallpaper'

# Apps que vienen con Windows y casi nadie usa. Solo se muestran las que están instaladas.
$AppsPre = [ordered]@{
    'Microsoft.BingNews' = 'Noticias'; 'Microsoft.BingWeather' = 'El Tiempo'; 'Microsoft.BingSearch' = 'Búsqueda de Bing'
    'Microsoft.Getstarted' = 'Recomendaciones (Consejos)'; 'Microsoft.GetHelp' = 'Obtener ayuda'; 'Microsoft.WindowsFeedbackHub' = 'Centro de opiniones'
    'Microsoft.MicrosoftSolitaireCollection' = 'Microsoft Solitaire Collection (con publicidad)'; 'Microsoft.MicrosoftOfficeHub' = 'Microsoft 365 (acceso a Office)'
    'Clipchamp.Clipchamp' = 'Clipchamp (editor de video)'; 'Microsoft.People' = 'Contactos'; 'Microsoft.WindowsMaps' = 'Mapas'; 'Microsoft.Todos' = 'Microsoft To Do'
    'Microsoft.PowerAutomateDesktop' = 'Power Automate'; 'MicrosoftCorporationII.MicrosoftFamily' = 'Microsoft Family'; 'Microsoft.MixedReality.Portal' = 'Portal de realidad mixta'
    'Microsoft.Microsoft3DViewer' = 'Visor 3D'; 'Microsoft.MSPaint' = 'Paint 3D'; 'Microsoft.ZuneVideo' = 'Películas y TV'; 'Microsoft.SkypeApp' = 'Skype (cerró en 2025)'
    'Microsoft.549981C3F5F10' = 'Cortana'; 'MicrosoftTeams' = 'Teams (personal)'; 'Microsoft.Windows.DevHome' = 'Dev Home'; 'Microsoft.Copilot' = 'Copilot'
}
# Apps de terceros que Windows instala como promoción
$AppsPromo = '(?i)king\.com|CandyCrush|BubbleWitch|Disney|TikTok|Facebook|Instagram|LinkedIn|AmazonPrimeVideo|McAfee|Twitter|Hulu|Royal ?Revolt|MarchofEmpires|HiddenCity|Booking'

# Servicios que solo buscan actualizaciones: pasan a "manual" (siguen actualizando cuando el programa los llama)
$Actualizadores = '^(?i)(gupdate|gupdatem|GoogleUpdaterService.*|GoogleUpdaterInternalService.*|edgeupdate|edgeupdatem|MozillaMaintenance|AdobeARMservice|AGSService|AGMService|brave|bravem|BraveUpdate.*|dbupdate|dbupdatem|ZoomCptService|CCleanerPerformanceOptimizerService)$'

$ArchivoMedicion = Join-Path $TallerDatos 'optimizar_medicion.json'
function Get-Medicion {
    $os = Get-CimInstance Win32_OperatingSystem
    $boot = $null; $bootFecha = $null
    try {
        $ev = Get-WinEvent -LogName 'Microsoft-Windows-Diagnostics-Performance/Operational' -FilterXPath '*[System[EventID=100]]' -MaxEvents 1 -ErrorAction Stop
        $x = [xml]$ev.ToXml()
        $bt = ($x.Event.EventData.Data | Where-Object { $_.Name -eq 'BootTime' } | Select-Object -First 1).'#text'
        if ($bt) { $boot = [int]$bt; $bootFecha = $ev.TimeCreated.ToString('s') }
    } catch {}
    [pscustomobject]@{
        Fecha = (Get-Date).ToString('s'); Encendida = $os.LastBootUpTime.ToString('s')
        ArranqueMs = $boot; ArranqueFecha = $bootFecha
        RamMB = [math]::Round(($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1KB)
        Procesos = @(Get-Process).Count
        Inicio = @(Get-ProgramasInicio | Where-Object { $_.Habilitado }).Count
    }
}
function Get-MedicionGuardada {
    if (Test-Path $ArchivoMedicion) { try { return (Get-Content $ArchivoMedicion -Raw -Encoding UTF8 | ConvertFrom-Json) } catch {} }
    return $null
}

# Qué demora el arranque, según los registros de rendimiento de Windows
# (eventos 100 a 110 de Diagnostics-Performance; solo existen si Windows los registró)
function Get-ImpactoArranque {
    $res = [pscustomobject]@{ Arranques = 0; Promedio = 0; Minimo = 0; Maximo = 0; Elementos = @{} }
    $log = 'Microsoft-Windows-Diagnostics-Performance/Operational'
    $boots = @(Get-WinEvent -FilterHashtable @{ LogName = $log; Id = 100 } -MaxEvents 10 -ErrorAction SilentlyContinue)
    $tiempos = New-Object System.Collections.Generic.List[double]
    foreach ($b in $boots) {
        try { $x = [xml]$b.ToXml(); $v = ($x.Event.EventData.Data | Where-Object { $_.Name -eq 'BootTime' } | Select-Object -First 1).'#text'; if ($v) { $tiempos.Add([double]$v) } } catch {}
    }
    if ($tiempos.Count) {
        $res.Arranques = $tiempos.Count
        $res.Promedio = ($tiempos | Measure-Object -Average).Average
        $res.Minimo = ($tiempos | Measure-Object -Minimum).Minimum
        $res.Maximo = ($tiempos | Measure-Object -Maximum).Maximum
    }
    $tipos = @{ 101 = 'Programa'; 102 = 'Driver'; 103 = 'Servicio'; 106 = 'Tarea de fondo'; 109 = 'Dispositivo' }
    $ev = @(Get-WinEvent -FilterHashtable @{ LogName = $log; Id = 101, 102, 103, 106, 109; StartTime = (Get-Date).AddDays(-60) } -MaxEvents 400 -ErrorAction SilentlyContinue)
    $acum = @{}
    foreach ($e in $ev) {
        try {
            $x = [xml]$e.ToXml()
            $d = @{}
            foreach ($dato in @($x.Event.EventData.Data)) { if ($dato.Name) { $d[$dato.Name] = "$($dato.'#text')" } }
            $nombre = @($d['FriendlyName'], $d['Name'], $d['FileName']) | Where-Object { $_ } | Select-Object -First 1
            if (-not $nombre) { continue }
            $ms = 0.0
            if ($d['DegradationTime']) { $ms = [double]$d['DegradationTime'] } elseif ($d['TotalTime']) { $ms = [double]$d['TotalTime'] }
            $archivo = if ($d['FileName']) { (Split-Path $d['FileName'] -Leaf).ToLower() } else { '' }
            $clave = "$($tipos[[int]$e.Id])|$nombre".ToLower()
            if (-not $acum.ContainsKey($clave)) { $acum[$clave] = [pscustomobject]@{ Nombre = $nombre; Archivo = $archivo; Tipo = $tipos[[int]$e.Id]; Suma = 0.0; Veces = 0; Promedio = 0.0 } }
            $acum[$clave].Suma += $ms; $acum[$clave].Veces++
        } catch {}
    }
    foreach ($k in $acum.Keys) { $acum[$k].Promedio = $acum[$k].Suma / [math]::Max(1, $acum[$k].Veces) }
    $res.Elementos = $acum
    return $res
}

function Get-Cambios {
    if (Test-Path $ArchivoCambios) { try { $j = Get-Content $ArchivoCambios -Raw -Encoding UTF8 | ConvertFrom-Json; return @($j | ForEach-Object { $_ }) } catch {} }
    return @()
}

# Lista de programas de inicio con su estado (habilitado o no), igual que el Administrador de tareas
function Get-ProgramasInicio {
    $fuentes = @(
        @{ Run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; Apr = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; Ambito = 'Tu usuario' }
        @{ Run = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'; Apr = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; Ambito = 'Todos los usuarios' }
        @{ Run = 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Apr = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32'; Ambito = 'Todos los usuarios' }
    )
    $res = New-Object System.Collections.Generic.List[object]
    foreach ($f in $fuentes) {
        $run = Get-Item $f.Run -ErrorAction SilentlyContinue
        if (-not $run) { continue }
        $apr = Get-Item $f.Apr -ErrorAction SilentlyContinue
        foreach ($n in $run.GetValueNames()) {
            if (-not $n) { continue }
            $hab = $true
            if ($apr) { $v = $apr.GetValue($n); if ($v -is [byte[]] -and $v.Length -and ($v[0] % 2) -eq 1) { $hab = $false } }
            $res.Add([pscustomobject]@{ Nombre = $n; Comando = [string]$run.GetValue($n); Apr = $f.Apr; Ambito = $f.Ambito; Habilitado = $hab })
        }
    }
    # Carpetas de Inicio (accesos directos)
    foreach ($c in @(@{ P = [Environment]::GetFolderPath('Startup'); Apr = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'; Ambito = 'Tu usuario' }, @{ P = [Environment]::GetFolderPath('CommonStartup'); Apr = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'; Ambito = 'Todos los usuarios' })) {
        $apr = Get-Item $c.Apr -ErrorAction SilentlyContinue
        foreach ($a in @(Get-ChildItem $c.P -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' })) {
            $hab = $true
            if ($apr) { $v = $apr.GetValue($a.Name); if ($v -is [byte[]] -and $v.Length -and ($v[0] % 2) -eq 1) { $hab = $false } }
            $res.Add([pscustomobject]@{ Nombre = $a.Name; Comando = $a.FullName; Apr = $c.Apr; Ambito = $c.Ambito; Habilitado = $hab })
        }
    }
    $res.ToArray()
}

if ($Modo -eq 'Analizar') {
    Paso 'Revisando cambios anteriores' 6
    $prev = @(Get-Cambios)
    if ($prev.Count) {
        Add-Item -Id 'deshacer' -Grupo 'Deshacer' -Titulo "Volver atrás los $($prev.Count) cambio(s) que hizo Taller PC" -Detalle ("Hechos el {0}. Si marcás esto, se restaura todo como estaba antes." -f ($prev | Select-Object -Last 1).Fecha) -Marcado $false
    }

    $antes = Get-MedicionGuardada
    if ($antes) {
        $ahora = Get-Medicion
        if ([datetime]$ahora.Encendida -gt [datetime]$antes.Fecha) {
            if ($antes.ArranqueMs -and $ahora.ArranqueMs -and $ahora.ArranqueFecha -and [datetime]$ahora.ArranqueFecha -gt [datetime]$antes.Fecha) {
                Add-Item -Id 'info:ad_arranque' -Grupo 'Antes y después' -Titulo ("Arranque de Windows: {0} s antes, {1} s ahora" -f [math]::Round($antes.ArranqueMs / 1000), [math]::Round($ahora.ArranqueMs / 1000)) -Detalle 'Lo mide Windows en cada reinicio, desde que prende hasta que el escritorio responde.'
            } else {
                Add-Item -Id 'info:ad_arranque' -Grupo 'Antes y después' -Titulo 'Arranque: todavía sin medición nueva' -Detalle 'Windows lo mide al usar Reiniciar (con Apagar no siempre lo hace). Reiniciá y volvé a esta pantalla.'
            }
            Add-Item -Id 'info:ad_inicio' -Grupo 'Antes y después' -Titulo ("Programas que arrancan solos: {0} antes, {1} ahora" -f $antes.Inicio, $ahora.Inicio)
            Add-Item -Id 'info:ad_ram' -Grupo 'Antes y después' -Titulo ("RAM en uso: {0:N1} GB antes, {1:N1} GB ahora" -f ($antes.RamMB / 1024), ($ahora.RamMB / 1024)) -Detalle 'Aproximado: depende de lo que tengas abierto en cada momento.'
            Add-Item -Id 'info:ad_proc' -Grupo 'Antes y después' -Titulo ("Procesos corriendo: {0} antes, {1} ahora" -f $antes.Procesos, $ahora.Procesos) -Detalle 'Aproximado, igual que la RAM.'
        } else {
            Add-Item -Id 'info:ad_pend' -Grupo 'Antes y después' -Titulo 'Reiniciá la PC para ver el antes y después' -Detalle 'Usá Reiniciar (no Apagar): así Windows mide el arranque. Después volvé a Optimizar y vas a ver la diferencia en el arranque, la RAM y los procesos.'
        }
    }

    Paso 'Midiendo qué demora el arranque (datos de Windows)' 6
    $imp = Get-ImpactoArranque
    if ($imp.Arranques) {
        Add-Item -Id 'info:arranque' -Grupo 'Lo que demora el arranque' -Titulo ("Windows tarda {0:N0} s en promedio en arrancar" -f ($imp.Promedio / 1000)) -Detalle ("Lo mide Windows en cada reinicio. Últimos {0} arranques: el más rápido tardó {1:N0} s y el más lento {2:N0} s." -f $imp.Arranques, ($imp.Minimo / 1000), ($imp.Maximo / 1000)) -Marcado $false
    }

    Paso 'Revisando los programas que arrancan con Windows' 6
    $usados = @{}
    $filas = New-Object System.Collections.Generic.List[object]
    foreach ($p in (Get-ProgramasInicio)) {
        if (-not $p.Habilitado) { continue }
        $marcar = $p.Nombre -match $NoEsencial -or $p.Comando -match $NoEsencial
        $esSeg = $p.Nombre -match '(?i)SecurityHealth|Defender|Realtek|Synaptics|ELAN|igfx|Intel|NVIDIA|AMD|Dolby|Waves|OneDrive'
        # Cuánto suma al arranque según Windows (se busca por el nombre del ejecutable)
        $ms = 0
        $exe = ''
        if ($p.Comando -match '([^\\/"]+\.exe)') { $exe = $matches[1].ToLower() }
        foreach ($k in $imp.Elementos.Keys) {
            $el = $imp.Elementos[$k]
            if (($exe -and $el.Archivo -eq $exe) -or ($el.Nombre -and $p.Nombre -and $el.Nombre.ToLower() -eq $p.Nombre.ToLower())) { $ms = $el.Promedio; $usados[$k] = $true; break }
        }
        if ($ms -ge 3000 -and -not $esSeg) { $marcar = $true }
        if ($esSeg) { $marcar = $false }
        $cmdCorto = if ($p.Comando.Length -gt 90) { $p.Comando.Substring(0, 90) + '...' } else { $p.Comando }
        $impacto = if ($ms -ge 500) { ' · Suma {0:N1} s al arranque (medido por Windows).' -f ($ms / 1000) } else { '' }
        $nota = if ($esSeg) { ' · Conviene dejarlo (driver o seguridad).' } elseif ($marcar) { ' · Se puede abrir a mano cuando lo uses.' } else { '' }
        $filas.Add([pscustomobject]@{ Ms = $ms; Id = "inicio:$($p.Apr)|$($p.Nombre)"; Titulo = $(if ($ms -ge 500) { '{0} · +{1:N1} s' -f $p.Nombre, ($ms / 1000) } else { $p.Nombre }); Detalle = ("{0}{1} · {2}{3}" -f $p.Ambito, $impacto, $cmdCorto, $nota); Marcado = $marcar })
    }
    foreach ($f in @($filas | Sort-Object Ms -Descending)) { Add-Item -Id $f.Id -Grupo 'Programas que arrancan con Windows' -Titulo $f.Titulo -Detalle $f.Detalle -Marcado $f.Marcado }

    # Lo demás que Windows marcó como lento al arrancar (servicios, drivers, apps)
    $otros = @($imp.Elementos.GetEnumerator() | Where-Object { -not $usados.ContainsKey($_.Key) -and $_.Value.Promedio -ge 500 } | Sort-Object { $_.Value.Promedio } -Descending | Select-Object -First 8)
    foreach ($o in $otros) {
        $el = $o.Value
        $pista = if ($el.Tipo -eq 'Servicio' -and $el.Nombre -match $Actualizadores) { ' Es un actualizador: se puede pasar a manual más abajo.' }
                 elseif ($el.Tipo -eq 'Driver') { ' Es un driver: si molesta, buscá uno más nuevo en Drivers.' } else { '' }
        Add-Item -Id "info:lento:$($o.Key)" -Grupo 'Lo que demora el arranque' -Titulo ('{0} · +{1:N1} s' -f $el.Nombre, ($el.Promedio / 1000)) -Detalle ("{0}. Windows lo marcó {1} vez/veces en los últimos 60 días como algo que demoró el inicio.{2}" -f $el.Tipo, $el.Veces, $pista) -Marcado $false
    }
    if ($imp.Arranques -and -not $imp.Elementos.Count) {
        Add-Item -Id 'info:sinlentos' -Grupo 'Lo que demora el arranque' -Titulo 'Nada demoró el arranque' -Detalle 'Windows no registró programas, servicios ni drivers que hayan hecho más lento el inicio en los últimos 60 días.' -Marcado $false
    }

    Paso 'Revisando actualizadores que quedan corriendo de fondo' 6
    foreach ($s in @(Get-CimInstance Win32_Service | Where-Object { $_.Name -match $Actualizadores -and $_.StartMode -eq 'Auto' })) {
        Add-Item -Id "svcupd:$($s.Name)" -Grupo 'Actualizadores en segundo plano' -Titulo $s.DisplayName -Detalle 'Pasa a "manual": el programa se sigue actualizando cuando lo abrís o con su tarea programada, pero el servicio no queda corriendo todo el tiempo.' -Marcado $true
    }

    Paso 'Revisando apps que vienen con Windows' 6
    $instaladas = @(Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { -not $_.IsFramework -and -not $_.NonRemovable -and $_.SignatureKind -ne 'System' })
    $vistas = @{}
    foreach ($a in $instaladas) {
        if ($vistas.ContainsKey($a.Name)) { continue }
        $nom = $null; $promo = $false
        if ($AppsPre.Contains($a.Name)) { $nom = $AppsPre[$a.Name] }
        elseif ($a.Name -match $AppsPromo) { $nom = ($a.Name -split '\.')[-1]; $promo = $true }
        if (-not $nom) { continue }
        $vistas[$a.Name] = $true
        $det = if ($promo) { 'App de promoción que vino con Windows.' } else { 'Vino con Windows.' }
        Add-Item -Id "appx:$($a.Name)" -Grupo 'Apps que vienen con Windows' -Titulo "Quitar $nom" -Detalle "$det Si la necesitás, se vuelve a instalar gratis desde la Microsoft Store." -Marcado ($a.Name -match '(?i)king\.com|CandyCrush|BubbleWitch')
    }

    Paso 'Revisando ajustes de Windows' 6
    foreach ($k in $Ajustes.Keys) {
        $a = $Ajustes[$k]
        $actual = (Get-ItemProperty $a.K -Name $a.N -ErrorAction SilentlyContinue).($a.N)
        if ($null -ne $actual -and "$actual" -eq "$($a.V)") { continue }   # ya está así
        Add-Item -Id "reg:$k" -Grupo $a.G -Titulo $a.T -Detalle $a.D -Marcado $a.M
    }
    Publish-Items
    Write-TallerLog 'Optimizar' ("Análisis: {0} ítem(s)" -f $Items.Count)
    return
}

# ===================== EJECUTAR =====================
$total = $Ids.Count
$res = New-Object System.Collections.Generic.List[string]
$cambios = New-Object System.Collections.Generic.List[object]
$ahora = (Get-Date).ToString('yyyy-MM-dd HH:mm')

if ('deshacer' -in $Ids) {
    Paso 'Volviendo atrás los cambios anteriores' $total
    $ok = 0
    $prev = @(Get-Cambios)
    [array]::Reverse($prev)
    foreach ($c in $prev) {
        try {
            if ($c.Tipo -eq 'inicio') {
                if ($c.Antes) { Set-ItemProperty -Path $c.Clave -Name $c.Nombre -Value ([byte[]]@($c.Antes)) -Type Binary -ErrorAction Stop }
                else { Remove-ItemProperty -Path $c.Clave -Name $c.Nombre -ErrorAction Stop }
            } else {
                if ($null -eq $c.Antes) { Remove-ItemProperty -Path $c.Clave -Name $c.Nombre -ErrorAction SilentlyContinue }
                else { Set-ItemProperty -Path $c.Clave -Name $c.Nombre -Value $c.Antes -ErrorAction Stop }
            }
            $ok++
        } catch { Log "   No se pudo deshacer $($c.Nombre): $($_.Exception.Message)" 'Yellow' }
    }
    Remove-Item $ArchivoCambios -Force -ErrorAction SilentlyContinue
    $res.Add("Deshecho: $ok de $($prev.Count) cambio(s) volvieron como estaban.")
    Write-TallerLog 'Optimizar' "Deshacer: $ok de $($prev.Count)"
}

# Medición "antes" (si ya hay una sin reiniciar, se conserva la original)
if ('deshacer' -in $Ids) { Remove-Item $ArchivoMedicion -Force -ErrorAction SilentlyContinue }
elseif ($Ids.Count) {
    $previa = Get-MedicionGuardada
    $os = Get-CimInstance Win32_OperatingSystem
    if (-not $previa -or $os.LastBootUpTime -gt [datetime]$previa.Fecha) {
        [IO.File]::WriteAllText($ArchivoMedicion, (Get-Medicion | ConvertTo-Json), (New-Object System.Text.UTF8Encoding($true)))
    }
}
$quitadas = New-Object System.Collections.Generic.List[string]

foreach ($id in ($Ids | Where-Object { $_ -ne 'deshacer' })) {
    $tipo, $dato = $id -split ':', 2
    try {
        if ($tipo -eq 'inicio') {
            $clave, $nombre = $dato -split '\|', 2
            Paso "Desactivando del inicio: $nombre" $total
            if (-not (Test-Path $clave)) { New-Item -Path $clave -Force | Out-Null }
            $antes = (Get-ItemProperty $clave -Name $nombre -ErrorAction SilentlyContinue).$nombre
            # Mismo formato que usa el Administrador de tareas: 03 + fecha de desactivación
            $valor = New-Object byte[] 12
            $valor[0] = 3
            [BitConverter]::GetBytes([DateTime]::Now.ToFileTimeUtc()).CopyTo($valor, 4)
            Set-ItemProperty -Path $clave -Name $nombre -Value $valor -Type Binary -ErrorAction Stop
            $cambios.Add([pscustomobject]@{ Fecha = $ahora; Tipo = 'inicio'; Clave = $clave; Nombre = $nombre; Antes = $(if ($antes) { [int[]]$antes } else { $null }) })
            $res.Add("Ya no arranca solo: $nombre")
        } elseif ($tipo -eq 'reg') {
            $a = $Ajustes[$dato]
            Paso $a.T $total
            foreach ($v in @(@{ K = $a.K; N = $a.N; V = $a.V }) + @($a.Extra | Where-Object { $_ })) {
                if (-not (Test-Path $v.K)) { New-Item -Path $v.K -Force | Out-Null }
                $antes = (Get-ItemProperty $v.K -Name $v.N -ErrorAction SilentlyContinue).($v.N)
                if ($v.V -is [string]) { Set-ItemProperty -Path $v.K -Name $v.N -Value $v.V -Type String -ErrorAction Stop }
                else { Set-ItemProperty -Path $v.K -Name $v.N -Value $v.V -Type DWord -ErrorAction Stop }
                $cambios.Add([pscustomobject]@{ Fecha = $ahora; Tipo = 'reg'; Clave = $v.K; Nombre = $v.N; Antes = $antes })
            }
            $res.Add("Listo: $($a.T)")
        } elseif ($tipo -eq 'svcupd') {
            Paso "Actualizador a manual: $dato" $total
            $k = "HKLM:\SYSTEM\CurrentControlSet\Services\$dato"
            $antes = (Get-ItemProperty $k -Name Start -ErrorAction Stop).Start
            Set-ItemProperty -Path $k -Name Start -Value 3 -Type DWord -ErrorAction Stop
            $cambios.Add([pscustomobject]@{ Fecha = $ahora; Tipo = 'reg'; Clave = $k; Nombre = 'Start'; Antes = $antes })
            $res.Add("Ya no queda corriendo de fondo: $dato")
        } elseif ($tipo -eq 'appx') {
            Paso "Quitando la app $dato" $total
            $pk = @(Get-AppxPackage -Name $dato -ErrorAction SilentlyContinue)
            foreach ($x in $pk) { Remove-AppxPackage -Package $x.PackageFullName -ErrorAction Stop }
            $quitadas.Add($dato)
        }
        Write-TallerLog 'Optimizar' "OK: $id"
    } catch {
        $res.Add("${id}: no se pudo ($($_.Exception.Message)).")
        Log "   Error: $($_.Exception.Message)" 'Red'
    }
}

if ($quitadas.Count) { $res.Add("Apps quitadas: $($quitadas.Count). Si alguna te hace falta, está gratis en la Microsoft Store.") }
if ($cambios.Count) {
    $todos = New-Object System.Collections.Generic.List[object]
    if ('deshacer' -notin $Ids) { foreach ($c in (Get-Cambios)) { $todos.Add($c) } }
    foreach ($c in $cambios) { $todos.Add($c) }
    [IO.File]::WriteAllText($ArchivoCambios, (ConvertTo-Json @($todos.ToArray()) -Depth 4), (New-Object System.Text.UTF8Encoding($true)))
    $res.Add('Todo quedó anotado: si querés volver atrás, analizá de nuevo y marcá "Deshacer".')
}
$txt = ($res.ToArray()) -join "`n"
if ($Ids | Where-Object { $_ -ne 'deshacer' }) { $txt += "`nReiniciá la PC (Reiniciar, no Apagar) y volvé a Optimizar para ver el antes y después: arranque, RAM y procesos." }
Set-Resumen -Titulo 'Optimización terminada' -Texto $txt
