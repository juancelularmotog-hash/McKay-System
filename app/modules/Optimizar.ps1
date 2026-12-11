#requires -version 5.1
<#
    MCKAY SYSTEM - Módulo Optimizar
    ----------------------------
    Analizar: programas y tareas programadas que arrancan solos, actualizadores
              que quedan corriendo de fondo, apps que siguen activas cerradas,
              apps preinstaladas, publicidad y sugerencias de Windows, funciones
              de IA, Edge de fondo, privacidad básica y efectos visuales. Si ya optimizaste y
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
    edge_fondo        = @{ G = 'Microsoft Edge'; T = 'Que Edge no quede abierto de fondo'; D = 'Windows deja Edge corriendo escondido aunque lo cierres (o aunque nunca lo abras) para que abra más rápido, y eso ocupa memoria todo el tiempo. Apagado, Edge tarda un segundo más en abrir. Edge va a mostrar "Administrado por tu organización": es normal, es la forma en que Windows guarda este ajuste.'; K = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; N = 'StartupBoostEnabled'; V = 0; M = $true; Si = 'edge'; Extra = @(@{ K = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; N = 'BackgroundModeEnabled'; V = 0 }) }
    copilot           = @{ G = 'Funciones de IA de Windows'; T = 'Apagar Copilot de Windows'; D = 'Saca el botón de Copilot de la barra de tareas y lo desactiva en Windows. Si lo usás, dejalo sin marcar. La app de Copilot, si está instalada, se quita en "Apps que vienen con Windows".'; K = 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot'; N = 'TurnOffWindowsCopilot'; V = 1; M = $false; Si = 'win11'; Extra = @(@{ K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; N = 'ShowCopilotButton'; V = 0 }) }
    recall            = @{ G = 'Funciones de IA de Windows'; T = 'Apagar Recall (capturas de lo que hacés)'; D = 'Recall saca capturas de la pantalla cada pocos segundos para que después puedas buscar lo que viste. Apagado, deja de guardarlas.'; K = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; N = 'DisableAIDataAnalysis'; V = 1; M = $false; Si = 'recall' }
    ia_apps           = @{ G = 'Funciones de IA de Windows'; T = 'Sin IA en Paint y el Bloc de notas'; D = 'Quita los botones para crear imágenes con IA en Paint (Cocreator, Image Creator, relleno generativo) y para reescribir texto con IA en el Bloc de notas. Todo lo demás de las dos apps sigue igual.'; K = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'; N = 'DisableCocreator'; V = 1; M = $false; Si = 'win11'; Extra = @(@{ K = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'; N = 'DisableGenerativeFill'; V = 1 }, @{ K = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'; N = 'DisableImageCreator'; V = 1 }, @{ K = 'HKLM:\SOFTWARE\Policies\WindowsNotepad'; N = 'DisableAIFeatures'; V = 1 }) }
    ia_edge           = @{ G = 'Funciones de IA de Windows'; T = 'Sin Copilot en Microsoft Edge'; D = 'Quita el botón y la barra lateral de Copilot en Edge. Edge va a mostrar "Administrado por tu organización": es normal, es la forma en que Windows guarda este ajuste.'; K = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; N = 'HubsSidebarEnabled'; V = 0; M = $false; Si = 'edge' }
}

# Tareas programadas de otros programas: las de seguridad, drivers y fabricantes no se muestran
$TareasNoTocar = '(?i)\b(defender|antivirus|avast|avg|kaspersky|eset|norton|mcafee|bitdefender|malwarebytes|sophos|webroot|trend ?micro|panda|nvidia|amd|radeon|intel|igfx|realtek|synaptics|elan|dolby|waves|nahimic|dell|lenovo|hp|hewlett|asus|armoury|acer|msi|gigabyte|samsung|onedrive|tallerpc)\b'
$TareasUpd = '(?i)updat|upgrad'
# Tareas de Windows que solo mandan datos de uso a Microsoft
$TareasTelemetria = @(
    '\Microsoft\Windows\Customer Experience Improvement Program\|Consolidator'
    '\Microsoft\Windows\Customer Experience Improvement Program\|UsbCeip'
    '\Microsoft\Windows\Customer Experience Improvement Program\|KernelCeipTask'
    '\Microsoft\Windows\Application Experience\|ProgramDataUpdater'
    '\Microsoft\Windows\Autochk\|Proxy'
    '\Microsoft\Windows\Feedback\Siuf\|DmClient'
    '\Microsoft\Windows\Feedback\Siuf\|DmClientOnScenarioDownload'
    '\Microsoft\Windows\DiskDiagnostic\|Microsoft-Windows-DiskDiagnosticDataCollector'
)
$TareasAppraiser = @(
    '\Microsoft\Windows\Application Experience\|Microsoft Compatibility Appraiser'
    '\Microsoft\Windows\Application Experience\|Microsoft Compatibility Appraiser Exp'
)
# Ruta del ejecutable dentro de un comando ("C:\...\app.exe" --algo  ->  C:\...\app.exe)
function Get-ExeDeComando { param([string]$Comando)
    $c = [Environment]::ExpandEnvironmentVariables("$Comando").Trim()
    if ($c -match '^"([^"]+)"') { return $matches[1] }
    if ($c -match '^(.+?\.exe)\b') { return $matches[1] }
    return ($c -split '\s+')[0]
}
# Nombre que se entiende ("Seguridad de Windows" en vez de "SecurityHealth"), sacado del propio ejecutable
function Get-NombreAmigable { param([string]$Exe, [string]$Respaldo)
    try {
        if ($Exe -and (Test-Path -LiteralPath $Exe -PathType Leaf)) {
            $vi = [Diagnostics.FileVersionInfo]::GetVersionInfo($Exe)
            foreach ($n in "$($vi.FileDescription)".Trim(), "$($vi.ProductName)".Trim()) {
                if ($n -and $n.Length -ge 3 -and $n -notmatch '(?i)^(setup|launcher|application|app|helper|update|updater|host|stub)$' -and $n -notmatch '\.(exe|dll)$') { return $n }
            }
        }
    } catch {}
    return $Respaldo
}

function Get-TareasActivas { param([string[]]$Lista)
    @(foreach ($x in $Lista) {
        $ruta, $nombre = $x -split '\|', 2
        $t = Get-ScheduledTask -TaskPath $ruta -TaskName $nombre -ErrorAction SilentlyContinue
        if ($t -and $t.State -ne 'Disabled') { $x }
    })
}
# Cuándo se ejecuta una tarea, en palabras. Devuelve '' si no arranca sola seguido (una vez, semanal, por evento).
function Get-CuandoTarea { param($Tarea)
    $partes = New-Object System.Collections.Generic.List[string]
    foreach ($tr in @($Tarea.Triggers)) {
        if (-not $tr -or $tr.Enabled -eq $false) { continue }
        $clase = "$($tr.CimClass.CimClassName)"
        $cada = ''
        try { if ($tr.Repetition -and $tr.Repetition.Interval) { $ts = [Xml.XmlConvert]::ToTimeSpan($tr.Repetition.Interval); if ($ts.TotalHours -ge 1) { $cada = 'cada {0:N0} h' -f $ts.TotalHours } else { $cada = 'cada {0:N0} min' -f $ts.TotalMinutes } } } catch {}
        switch -Regex ($clase) {
            'Boot'         { $partes.Add('al prender la PC') }
            'Logon'        { $partes.Add('al iniciar sesión') }
            'SessionState' { $partes.Add('al desbloquear o iniciar sesión') }
            'Idle'         { $partes.Add('cuando la PC no se está usando') }
            'Daily'        { $partes.Add('todos los días') }
        }
        if ($cada) { $partes.Add($cada) }
    }
    (@($partes | Select-Object -Unique)) -join ', '
}

# Apps de la Store que pueden seguir activas con la app cerrada
$AppsMensajes = '(?i)whatsapp|teams|telegram|skype|messenger|signal|discord|YourPhone|PhoneLink|windowscommunicationsapps|OutlookForWindows|WindowsAlarms|zoom|slack'
$AppsNoTocarFondo = '(?i)^(Microsoft\.(Windows\.|AAD|AccountsControl|LockApp|Win32WebViewHost|WindowsStore|StorePurchaseApp|SecHealthUI|DesktopAppInstaller|XboxIdentityProvider|XboxGameOverlay|XboxGamingOverlay|GamingServices|Services\.Store|ECApp|CredDialogHost|AsyncTextService|BioEnrollment)|MicrosoftWindows\.|windows\.|NVIDIACorp|AppUp\.Intel|RealtekSemiconductor|DolbyLaboratories|AdvancedMicroDevices|WavesAudio|ELANMicroelectronics|SynapticsIncorporated|DellInc|E046963F|AD2F1837|B9ECED6F)'
$ClaveFondo = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications'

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
    Paso 'Revisando cambios anteriores' 8
    $prev = @(Get-Cambios)
    if ($prev.Count) {
        Add-Item -Id 'deshacer' -Grupo 'Deshacer' -Titulo $(if ($prev.Count -eq 1) { 'Volver atrás el cambio que hizo McKay System' } else { "Volver atrás los $($prev.Count) cambios que hizo McKay System" }) -Detalle ("Hechos {0}. Si marcás esto, se restaura todo como estaba antes." -f (Format-Fecha "$(($prev | Select-Object -Last 1).Fecha)")) -Marcado $false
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

    Paso 'Midiendo qué demora el arranque (datos de Windows)' 8
    $imp = Get-ImpactoArranque
    if ($imp.Arranques) {
        Add-Item -Id 'info:arranque' -Grupo 'Lo que demora el arranque' -Titulo ("Windows tarda {0:N0} s en promedio en arrancar" -f ($imp.Promedio / 1000)) -Detalle ("Lo mide Windows en cada reinicio. Últimos {0} arranques: el más rápido tardó {1:N0} s y el más lento {2:N0} s." -f $imp.Arranques, ($imp.Minimo / 1000), ($imp.Maximo / 1000)) -Marcado $false
    }

    Paso 'Revisando los programas que arrancan con Windows' 8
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
        $rutaExe = Get-ExeDeComando $p.Comando
        $amigable = Get-NombreAmigable $rutaExe $p.Nombre
        $nota = if ($p.Nombre -match '(?i)OneDrive') { 'Conviene dejarlo: mantiene tus archivos sincronizados con la nube.' } elseif ($esSeg) { 'Conviene dejarlo: es de un driver o de la seguridad de Windows.' } elseif ($marcar) { 'Se puede sacar: lo abrís a mano cuando lo uses.' } else { 'Si lo usás seguido, dejalo.' }
        $impacto = if ($ms -ge 500) { ' Suma {0:N1} s al arranque (medido por Windows).' -f ($ms / 1000) } else { '' }
        $tec = @($p.Ambito)
        if ($amigable -ne $p.Nombre) { $tec += "nombre en Windows: $($p.Nombre)" }
        $tec += $(if ($rutaExe -and $rutaExe.Length -le 110) { $rutaExe } elseif ($rutaExe) { '...' + $rutaExe.Substring($rutaExe.Length - 107) } else { $p.Comando })
        $filas.Add([pscustomobject]@{ Ms = $ms; Id = "inicio:$($p.Apr)|$($p.Nombre)"; Titulo = $(if ($ms -ge 500) { '{0} · +{1:N1} s' -f $amigable, ($ms / 1000) } else { $amigable }); Detalle = ("{0}{1} · {2}" -f $nota, $impacto, ($tec -join ' · ')); Marcado = $marcar })
    }
    foreach ($f in @($filas | Sort-Object Ms -Descending)) { Add-Item -Id $f.Id -Grupo 'Programas que arrancan con Windows' -Titulo $f.Titulo -Detalle $f.Detalle -Marcado $f.Marcado }

    # Lo demás que Windows marcó como lento al arrancar (servicios, drivers, apps)
    $otros = @($imp.Elementos.GetEnumerator() | Where-Object { -not $usados.ContainsKey($_.Key) -and $_.Value.Promedio -ge 500 } | Sort-Object { $_.Value.Promedio } -Descending | Select-Object -First 8)
    foreach ($o in $otros) {
        $el = $o.Value
        $pista = if ($el.Tipo -eq 'Servicio' -and $el.Nombre -match $Actualizadores) { ' Es un actualizador: se puede pasar a manual más abajo.' }
                 elseif ($el.Tipo -eq 'Driver') { ' Es un driver: si molesta, buscá uno más nuevo en Drivers.' } else { '' }
        Add-Item -Id "info:lento:$($o.Key)" -Grupo 'Lo que demora el arranque' -Titulo ('{0} · +{1:N1} s' -f $el.Nombre, ($el.Promedio / 1000)) -Detalle ("{0}. Windows lo marcó {1} en los últimos 2 meses como algo que demoró el inicio.{2}" -f $el.Tipo, (Plural $el.Veces 'vez' 'veces'), $pista) -Marcado $false
    }
    if ($imp.Arranques -and -not $imp.Elementos.Count) {
        Add-Item -Id 'info:sinlentos' -Grupo 'Lo que demora el arranque' -Titulo 'Nada demoró el arranque' -Detalle 'Windows no registró programas, servicios ni drivers que hayan hecho más lento el inicio en los últimos 60 días.' -Marcado $false
    }

    Paso 'Revisando actualizadores que quedan corriendo de fondo' 8
    foreach ($s in @(Get-CimInstance Win32_Service | Where-Object { $_.Name -match $Actualizadores -and $_.StartMode -eq 'Auto' })) {
        Add-Item -Id "svcupd:$($s.Name)" -Grupo 'Actualizadores en segundo plano' -Titulo $s.DisplayName -Detalle 'Pasa a "manual": el programa se sigue actualizando cuando lo abrís o con su tarea programada, pero el servicio no queda corriendo todo el tiempo.' -Marcado $true
    }

    Paso 'Revisando tareas programadas que arrancan solas' 8
    $filasT = New-Object System.Collections.Generic.List[object]
    foreach ($t in @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskPath -notlike '\Microsoft\*' -and $_.State -ne 'Disabled' })) {
        $cuando = Get-CuandoTarea $t
        if (-not $cuando) { continue }
        $exe = ''
        foreach ($ac in @($t.Actions)) { if ($ac.Execute) { $exe = [Environment]::ExpandEnvironmentVariables("$($ac.Execute)".Trim('"')); break } }
        if (-not $exe) { continue }
        if ($exe -match '^[A-Za-z]:\\' -and -not (Test-Path -LiteralPath $exe)) { continue }   # huérfana: la quita Limpiar
        if ("$($t.TaskName) $($t.TaskPath) $exe $($t.Author)" -match $TareasNoTocar) { continue }
        $esUpd = "$($t.TaskName) $exe" -match $TareasUpd
        $nombre = ($t.TaskName -replace '\{[0-9A-Fa-f-]{36}\}', '' -replace '[_-]+$', '').Trim()
        if (-not $nombre) { $nombre = $t.TaskName }
        $nota = if ($esUpd) { 'Es un actualizador: el programa se sigue actualizando cuando lo abrís.' } else { 'Si no sabés qué hace, dejala como está.' }
        $amigable = Get-NombreAmigable $exe ''
        $titulo = if ($amigable -and $amigable -ne $nombre) { "$amigable ($(if ($esUpd) { 'actualizador' } else { 'tarea' }))" } else { $nombre }
        $filasT.Add([pscustomobject]@{ Upd = $esUpd; Nombre = $titulo; Id = "tarea:$($t.TaskPath)|$($t.TaskName)"; Det = ("{0} Se ejecuta {1} · tarea: {2} · {3}" -f $nota, $cuando, $t.TaskName, (Split-Path $exe -Leaf)) })
    }
    foreach ($f in @($filasT | Sort-Object @{ e = { $_.Upd }; Descending = $true }, Nombre)) {
        Add-Item -Id $f.Id -Grupo 'Tareas programadas que arrancan solas' -Titulo $f.Nombre -Detalle $f.Det -Marcado $f.Upd
    }
    $tel = @(Get-TareasActivas $TareasTelemetria)
    if ($tel.Count) {
        Add-Item -Id 'wintareas' -Grupo 'Tareas programadas que arrancan solas' -Titulo "Tareas de Windows que mandan datos de uso a Microsoft ($($tel.Count))" -Detalle 'Programa de mejora de la experiencia, opiniones y diagnóstico de disco: juntan datos de cómo usás la PC y los mandan a Microsoft. No hacen nada útil para vos.' -Marcado $true
    }
    if (@(Get-TareasActivas $TareasAppraiser).Count) {
        Add-Item -Id 'wintareas_compat' -Grupo 'Tareas programadas que arrancan solas' -Titulo 'Revisión de compatibilidad de Windows (CompatTelRunner)' -Detalle 'A veces usa mucho procesador y disco durante un rato. Junta datos de tus programas para mandar a Microsoft y para revisar si la PC es compatible con las actualizaciones grandes. Apagada, Windows se sigue actualizando igual.' -Marcado $false
    }

    Paso 'Revisando apps que siguen activas con la app cerrada' 8
    $nombresApps = @{}
    try { foreach ($sa in @(Get-StartApps)) { if ($sa.AppID -match '^([^!]+)!') { if (-not $nombresApps.ContainsKey($matches[1])) { $nombresApps[$matches[1]] = $sa.Name } } } } catch {}
    $filasB = New-Object System.Collections.Generic.List[object]
    foreach ($a in @(Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { -not $_.IsFramework -and $_.SignatureKind -ne 'System' -and $_.Name -notmatch $AppsNoTocarFondo })) {
        $pfn = $a.PackageFamilyName
        if (-not $pfn -or $filasB.Id -contains "bgapp:$pfn") { continue }
        $man = Join-Path "$($a.InstallLocation)" 'AppxManifest.xml'
        if (-not (Test-Path -LiteralPath $man)) { continue }
        $txt = ''; try { $txt = [IO.File]::ReadAllText($man) } catch {}
        if ($txt -notmatch '(?i)windows\.backgroundTasks') { continue }
        $ya = Get-ItemProperty (Join-Path $ClaveFondo $pfn) -ErrorAction SilentlyContinue
        if ($ya.DisabledByUser -eq 1) { continue }
        $nom = if ($nombresApps.ContainsKey($pfn)) { $nombresApps[$pfn] } elseif ($AppsPre.Contains($a.Name)) { $AppsPre[$a.Name] } else { ($a.Name -split '\.')[-1] }
        $msj = "$($a.Name) $nom" -match $AppsMensajes
        $det = if ($msj) { 'Es de mensajes, llamadas o alarmas: sin este permiso no te avisa cuando te escriben si la app está cerrada.' } else { 'Deja de funcionar con la app cerrada. Cuando la abrís, anda igual que siempre.' }
        $filasB.Add([pscustomobject]@{ Id = "bgapp:$pfn"; Nombre = $nom; Det = $det; M = (-not $msj) })
    }
    foreach ($f in @($filasB | Sort-Object Nombre)) { Add-Item -Id $f.Id -Grupo 'Apps que siguen activas con la app cerrada' -Titulo $f.Nombre -Detalle $f.Det -Marcado $f.M }

    Paso 'Revisando apps que vienen con Windows' 8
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

    Paso 'Revisando ajustes de Windows' 8
    $build = 0; try { $build = [int](Get-CimInstance Win32_OperatingSystem).BuildNumber } catch {}
    $esWin11 = $build -ge 22000
    $hayEdge = (Test-Path "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe") -or (Test-Path "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe")
    $edgePrincipal = "$((Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice' -ErrorAction SilentlyContinue).ProgId)" -match '(?i)MSEdge'
    $hayRecall = $false
    if ($esWin11) {
        # La consulta a DISM puede quedarse colgada (por ejemplo si Windows Update está instalando algo):
        # se hace aparte y, si no contesta en 15 s, se sigue sin ella
        try {
            $psR = [PowerShell]::Create()
            [void]$psR.AddScript({ try { "$((Get-WindowsOptionalFeature -Online -FeatureName Recall -ErrorAction Stop).State)" } catch { '' } })
            $hR = $psR.BeginInvoke()
            if ($hR.AsyncWaitHandle.WaitOne(15000)) { $hayRecall = "$(@($psR.EndInvoke($hR)) | Select-Object -Last 1)" -eq 'Enabled'; $psR.Dispose() }
            else { Log '   Windows tardó demasiado en decir si la PC tiene Recall: se saltea.' 'Yellow'; try { [void]$psR.BeginStop($null, $null) } catch {} }
        } catch {}
    }
    $cumple = @{ win11 = $esWin11; edge = $hayEdge; recall = $hayRecall }
    foreach ($k in $Ajustes.Keys) {
        $a = $Ajustes[$k]
        if ($a.Si -and -not $cumple[$a.Si]) { continue }
        $actual = (Get-ItemProperty $a.K -Name $a.N -ErrorAction SilentlyContinue).($a.N)
        if ($null -ne $actual -and "$actual" -eq "$($a.V)") { continue }   # ya está así
        if ($k -eq 'edge_fondo' -and $edgePrincipal) {
            Add-Item -Id "reg:$k" -Grupo $a.G -Titulo $a.T -Detalle ($a.D + ' Queda sin marcar porque Edge es tu navegador principal.') -Marcado $false
            continue
        }
        Add-Item -Id "reg:$k" -Grupo $a.G -Titulo $a.T -Detalle $a.D -Marcado $a.M
    }
    # Servicio de IA de Windows (Windows 11 24H2 en adelante): pasa a manual, igual que los actualizadores
    $svcIa = Get-CimInstance Win32_Service -Filter "Name='WSAIFabricSvc'" -ErrorAction SilentlyContinue
    if ($svcIa -and $svcIa.StartMode -eq 'Auto') {
        Add-Item -Id 'svcupd:WSAIFabricSvc' -Grupo 'Funciones de IA de Windows' -Titulo 'Que el servicio de IA de Windows no arranque solo' -Detalle 'Hace funcionar las funciones de IA de Windows y queda corriendo aunque no las uses. Pasa a "manual": arranca solo cuando algo lo necesita.' -Marcado $false
    }
    Publish-Items
    Write-TallerLog 'Optimizar' ("Análisis: {0}" -f (Plural $Items.Count 'ítem' 'ítems'))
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
            if ($c.Tipo -eq 'tarea') {
                Enable-ScheduledTask -TaskPath $c.Clave -TaskName $c.Nombre -ErrorAction Stop | Out-Null
            } elseif ($c.Tipo -eq 'inicio') {
                if ($c.Antes) { Set-ItemProperty -Path $c.Clave -Name $c.Nombre -Value ([byte[]]@($c.Antes)) -Type Binary -ErrorAction Stop }
                else { Remove-ItemProperty -Path $c.Clave -Name $c.Nombre -ErrorAction Stop }
            } else {
                if ($null -eq $c.Antes) { Remove-ItemProperty -Path $c.Clave -Name $c.Nombre -ErrorAction SilentlyContinue }
                else { Set-ItemProperty -Path $c.Clave -Name $c.Nombre -Value $c.Antes -ErrorAction Stop }
            }
            $ok++
        } catch { Log "   No se pudo deshacer $($c.Nombre): $($_.Exception.Message)" 'Yellow'; Add-Aviso $_.Exception.Message "Deshacer $($c.Nombre)" }
    }
    Remove-Item $ArchivoCambios -Force -ErrorAction SilentlyContinue
    $res.Add($(if ($prev.Count -eq 1) { "Deshecho: el cambio $(if ($ok) { 'volvió' } else { 'no pudo volver' }) a como estaba." } else { "Deshecho: $ok de $($prev.Count) cambios volvieron como estaban." }))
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
        } elseif ($tipo -eq 'tarea' -or $tipo -eq 'wintareas' -or $tipo -eq 'wintareas_compat') {
            $lista = if ($tipo -eq 'wintareas') { @(Get-TareasActivas $TareasTelemetria) } elseif ($tipo -eq 'wintareas_compat') { @(Get-TareasActivas $TareasAppraiser) } else { @($dato) }
            $txtPaso = if ($tipo -eq 'tarea') { "Desactivando la tarea: $((($dato -split '\|', 2)[1]) -replace '\{[0-9A-Fa-f-]{36}\}', '')" } elseif ($tipo -eq 'wintareas') { 'Desactivando tareas de datos de uso de Windows' } else { 'Desactivando la revisión de compatibilidad' }
            Paso $txtPaso $total
            $okT = 0
            foreach ($x in $lista) {
                $ruta, $nombre = $x -split '\|', 2
                try {
                    Disable-ScheduledTask -TaskPath $ruta -TaskName $nombre -ErrorAction Stop | Out-Null
                    $cambios.Add([pscustomobject]@{ Fecha = $ahora; Tipo = 'tarea'; Clave = $ruta; Nombre = $nombre; Antes = 'Ready' })
                    $okT++
                } catch { Log "   $nombre`: $($_.Exception.Message)" 'Yellow'; Add-Aviso 'Windows no dejó desactivarla.' "Tarea $($nombre -replace '\{[0-9A-Fa-f-]{36}\}', '')" }
            }
            if ($okT) { $res.Add($(if ($tipo -eq 'tarea') { "Tarea desactivada: $((($dato -split '\|', 2)[1]) -replace '\{[0-9A-Fa-f-]{36}\}', '')" } else { "Tareas de Windows desactivadas: $okT" })) }
        } elseif ($tipo -eq 'bgapp') {
            Paso "Sin permiso de segundo plano: $(($dato -split '_')[0])" $total
            $k = Join-Path $ClaveFondo $dato
            if (-not (Test-Path $k)) { New-Item -Path $k -Force | Out-Null }
            foreach ($n in 'Disabled', 'DisabledByUser') {
                $antes = (Get-ItemProperty $k -Name $n -ErrorAction SilentlyContinue).$n
                Set-ItemProperty -Path $k -Name $n -Value 1 -Type DWord -ErrorAction Stop
                $cambios.Add([pscustomobject]@{ Fecha = $ahora; Tipo = 'reg'; Clave = $k; Nombre = $n; Antes = $antes })
            }
            $res.Add("Ya no queda activa con la app cerrada: $(($dato -split '_')[0])")
        } elseif ($tipo -eq 'appx') {
            Paso "Quitando la app $dato" $total
            $pk = @(Get-AppxPackage -Name $dato -ErrorAction SilentlyContinue)
            foreach ($x in $pk) { Remove-AppxPackage -Package $x.PackageFullName -ErrorAction Stop }
            $quitadas.Add($dato)
        }
        Write-TallerLog 'Optimizar' "OK: $id"
    } catch {
        Add-Aviso $_.Exception.Message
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
