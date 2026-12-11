#requires -version 5.1
<#
    MCKAY SYSTEM - Módulo Limpiar
    --------------------------
    Solo limpia cosas de Windows, de drivers y de programas: temporales, cachés,
    registros viejos, volcados de errores, drivers viejos que ya no se usan y
    restos de programas desinstalados.
    NUNCA toca tus archivos: Escritorio, Documentos, Descargas, Imágenes, Videos,
    Música y OneDrive tienen un candado en el código (core\Tareas.ps1) que impide
    borrar ahí aunque algo falle.
    Analizar: mide cada cosa y no borra nada.
    Ejecutar: borra solo lo marcado; lo que está en uso se saltea. Antes de quitar
              drivers o restos del registro guarda una copia en TallerPC\respaldos.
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
. (Join-Path $AppDir 'core\Restos.ps1')

# --- Qué se puede limpiar ----------------------------------------------------
$la = $env:LOCALAPPDATA
$Categorias = [ordered]@{
    temp_windows = @{ G = 'Windows'; T = 'Archivos temporales de Windows'; D = 'Carpeta Temp de Windows, archivos con más de un día.'; R = @("$env:windir\Temp"); Dias = 1; M = $true }
    wu_cache     = @{ G = 'Windows'; T = 'Descargas viejas de Windows Update'; D = 'Instaladores de actualizaciones ya aplicadas. Windows los vuelve a bajar si hicieran falta.'; R = @("$env:windir\SoftwareDistribution\Download"); Dias = 0; M = $true }
    do_cache     = @{ G = 'Windows'; T = 'Caché de Optimización de distribución'; D = 'Copias de actualizaciones que Windows comparte con otras PC.'; R = @("$env:windir\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache"); Dias = 0; M = $true }
    logs         = @{ G = 'Windows'; T = 'Registros viejos de Windows'; D = 'Archivos de registro de instalaciones y reparaciones con más de 30 días.'; R = @("$env:windir\Logs\CBS", "$env:windir\Logs\DISM", "$env:windir\Logs\MoSetup", "$env:windir\Logs\WindowsUpdate"); Dias = 30; M = $true }
    wer          = @{ G = 'Windows'; T = 'Informes de errores de Windows'; D = 'Reportes de fallas ya enviados o en cola.'; R = @("$env:ProgramData\Microsoft\Windows\WER\ReportArchive", "$env:ProgramData\Microsoft\Windows\WER\ReportQueue", "$la\Microsoft\Windows\WER"); Dias = 0; M = $true }
    dumps        = @{ G = 'Windows'; T = 'Volcados de errores'; D = 'Archivos que deja Windows después de un pantallazo azul, un cuelgue del driver de video o un cierre de programa.'; R = @("$env:windir\Minidump", "$env:windir\LiveKernelReports", "$la\CrashDumps"); Dias = 0; M = $true }
    temp_usuario = @{ G = 'Programas'; T = 'Archivos temporales de programas'; D = 'Carpeta Temp de tu usuario (no son tus documentos): archivos con más de un día.'; R = @($env:TEMP); Dias = 1; M = $true }
    miniaturas   = @{ G = 'Programas'; T = 'Caché de miniaturas'; D = 'Vistas previas de fotos y videos. Se vuelven a generar solas (las carpetas tardan un poco la primera vez).'; R = @("$la\Microsoft\Windows\Explorer"); Dias = 0; M = $false; Filtro = 'thumbcache_*.db' }
    instaladores = @{ G = 'Drivers y placa de video'; T = 'Instaladores de drivers ya usados'; D = 'Carpetas que dejan los instaladores de NVIDIA y AMD (C:\NVIDIA, C:\AMD) y drivers descargados viejos. El driver instalado no se toca.'; R = @("$env:SystemDrive\NVIDIA", "$env:SystemDrive\AMD", "$env:ProgramData\NVIDIA Corporation\Downloader"); Dias = 0; M = $true }
    shaders      = @{ G = 'Drivers y placa de video'; T = 'Caché de shaders de la placa de video'; D = 'Se vuelve a generar sola: los juegos pueden tardar un poco más la primera vez. Sirve si un juego anda raro después de actualizar el driver.'; R = @("$la\D3DSCache", "$la\NVIDIA\DXCache", "$la\NVIDIA\GLCache", "$la\NVIDIA\OptixCache", "$la\AMD\DxCache", "$la\AMD\DxcCache", "$la\AMD\GLCache", "$la\AMD\VkCache", "$la\Intel\ShaderCache"); Dias = 0; M = $false }
}

# Navegadores: caché de cada perfil (solo con el navegador cerrado)
$Navegadores = @(
    @{ N = 'Google Chrome';  P = 'chrome';  B = "$la\Google\Chrome\User Data" }
    @{ N = 'Microsoft Edge'; P = 'msedge';  B = "$la\Microsoft\Edge\User Data" }
    @{ N = 'Brave';          P = 'brave';   B = "$la\BraveSoftware\Brave-Browser\User Data" }
    @{ N = 'Opera';          P = 'opera';   B = "$env:APPDATA\Opera Software\Opera Stable" }
)
function Get-CacheNavegador { param($Nav)
    if ($Nav.N -eq 'Firefox') { return @(Get-ChildItem "$la\Mozilla\Firefox\Profiles\*\cache2" -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }) }
    if (-not (Test-Path $Nav.B)) { return @() }
    $perfiles = @(Get-ChildItem $Nav.B -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' }) + @(Get-Item $Nav.B)
    @(foreach ($p in $perfiles) { foreach ($s in 'Cache', 'Code Cache', 'GPUCache', 'Service Worker\CacheStorage') { $r = Join-Path $p.FullName $s; if (Test-Path $r) { $r } } })
}
$Navegadores += @{ N = 'Firefox'; P = 'firefox'; B = '' }

# Apps comunes: caché que se vuelve a generar sola. Cada una aparece solo si está instalada.
$pf86 = ${env:ProgramFiles(x86)}
$AppsCache = @(
    @{ N = 'Discord';            P = @('Discord');            B = @("$env:APPDATA\discord"); R = @(); M = $true }
    @{ N = 'Slack';              P = @('slack');              B = @("$env:APPDATA\Slack"); R = @(); M = $true }
    @{ N = 'Microsoft Teams';    P = @('ms-teams', 'Teams');  B = @("$env:APPDATA\Microsoft\Teams", "$la\Packages\MSTeams_8wekyb3d8bbwe\LocalCache"); R = @(); M = $true }
    @{ N = 'WhatsApp';           P = @('WhatsApp');           B = @("$la\Packages\5319275A.WhatsAppDesktop_cv1g1gvanyjgm\LocalCache"); R = @(); M = $true }
    @{ N = 'Visual Studio Code'; P = @('Code');               B = @("$env:APPDATA\Code"); R = @("$env:APPDATA\Code\CachedData", "$env:APPDATA\Code\CachedExtensionVSIXs"); M = $true }
    @{ N = 'Steam';              P = @('steam', 'steamwebhelper'); B = @("$la\Steam"); R = @("$pf86\Steam\appcache\httpcache", "$pf86\Steam\depotcache"); M = $true }
    @{ N = 'Epic Games';         P = @('EpicGamesLauncher');  B = @("$la\EpicGamesLauncher\Saved"); R = @(); M = $true }
    @{ N = 'Spotify';            P = @('Spotify');            B = @("$la\Spotify"); R = @("$la\Spotify\Storage"); M = $false; D = 'Incluye las canciones guardadas para escuchar sin conexión: se vuelven a bajar solas.' }
    @{ N = 'Battle.net';         P = @('Battle.net', 'BlizzardBrowser'); B = @("$env:ProgramData\Battle.net", "$env:ProgramData\Blizzard Entertainment", "$la\Battle.net", "$la\Blizzard Entertainment"); R = @(); M = $true; D = 'Caché del launcher de Blizzard. No toca los juegos instalados ni tus partidas.' }
    @{ N = 'EA app';             P = @('EADesktop', 'EALauncher', 'EABackgroundService'); B = @("$la\EADesktop", "$la\EALaunchHelper", "$la\Electronic Arts\EA Desktop"); R = @(); M = $true; D = 'Caché del launcher de EA. No toca los juegos instalados ni tus partidas.' }
    @{ N = 'Ubisoft Connect';    P = @('upc', 'UbisoftConnect', 'UplayWebCore'); B = @(); R = @(); M = $true; Ubisoft = $true; D = 'Caché del launcher de Ubisoft (la misma carpeta que indica su soporte). La primera vez puede pedirte iniciar sesión de nuevo. No toca juegos ni partidas.' }
    @{ N = 'Riot Client';        P = @('RiotClientServices', 'RiotClientUx', 'RiotClientUxRender', 'LeagueClient', 'VALORANT'); B = @("$la\Riot Games"); R = @(); M = $true; D = 'Caché del launcher de Riot (League of Legends, Valorant). No toca los juegos ni tu cuenta.' }
    @{ N = 'App de Xbox';        P = @('XboxPcApp', 'XboxApp'); B = @("$la\Packages\Microsoft.GamingApp_8wekyb3d8bbwe"); R = @(); M = $true; D = 'Caché de la app de Xbox para PC. No toca los juegos ni tus partidas.' }
    @{ N = 'Adobe (Premiere, After Effects, Media Encoder)'; P = @('Adobe Premiere Pro', 'AfterFX', 'Adobe Media Encoder', 'Adobe Audition', 'Adobe Premiere Rush'); B = @(); R = @("$env:APPDATA\Adobe\Common\Media Cache Files", "$env:APPDATA\Adobe\Common\Media Cache", "$env:APPDATA\Adobe\Common\Peak Files"); M = $true; D = 'Caché de medios: ondas de audio y copias de trabajo de tus videos. Tus proyectos y videos no se tocan; Premiere la vuelve a crear al abrir cada proyecto (la primera vez tarda un poco más).' }
    @{ N = 'Telegram';           P = @('Telegram');           B = @(); R = @("$env:APPDATA\Telegram Desktop\tdata\user_data\cache", "$env:APPDATA\Telegram Desktop\tdata\user_data\media_cache"); M = $true; D = 'Fotos y videos de los chats que ya viste: siguen en Telegram y se vuelven a bajar si los abrís.' }
)
$NombresCache = '^(?i)(Cache|Cache_Data|BrowserCache|Code Cache|GPUCache|DawnCache|DawnGraphiteCache|DawnWebGPUCache|GrShaderCache|ShaderCache|CacheStorage|htmlcache|webcache.*|httpcache)$'
function Get-CacheApp { param($App)
    $rutas = New-Object System.Collections.Generic.List[string]
    if ($App.Ubisoft) {
        # Carpeta "cache" del launcher: se busca dónde está instalado (no siempre en C:)
        $dirs = @("$pf86\Ubisoft\Ubisoft Game Launcher")
        foreach ($k in 'HKLM:\SOFTWARE\WOW6432Node\Ubisoft\Launcher', 'HKLM:\SOFTWARE\Ubisoft\Launcher') { $d = (Get-ItemProperty $k -ErrorAction SilentlyContinue).InstallDir; if ($d) { $dirs += $d } }
        foreach ($d in ($dirs | Select-Object -Unique)) { $c = Join-Path $d 'cache'; if (Test-Path -LiteralPath $c) { $rutas.Add($c) } }
    }
    foreach ($r in $App.R) { if (Test-Path -LiteralPath $r) { $rutas.Add($r) } }
    foreach ($b in $App.B) {
        if (-not (Test-Path -LiteralPath $b)) { continue }
        # carpetas de caché hasta 5 niveles adentro (las apps hechas con Chromium las repiten por perfil)
        $pend = New-Object System.Collections.Generic.Queue[object]
        $pend.Enqueue(@($b, 0))
        while ($pend.Count) {
            $x = $pend.Dequeue()
            foreach ($d in @(Get-ChildItem -LiteralPath $x[0] -Directory -Force -ErrorAction SilentlyContinue)) {
                if ($d.Name -match $NombresCache) { $rutas.Add($d.FullName) }
                elseif ($x[1] -lt 5 -and $d.Name -notmatch '^(?i)(User Data|Local Storage|IndexedDB|databases|tdata|Storage|extensions)$') { $pend.Enqueue(@($d.FullName, $x[1] + 1)) }
            }
        }
    }
    @($rutas | Select-Object -Unique)
}

# Espacio que ocupan los puntos de restauración en C:
function Get-EspacioRestauracion {
    $vol = Get-CimInstance Win32_Volume -Filter "DriveLetter='$env:SystemDrive'" -ErrorAction SilentlyContinue
    if (-not $vol) { return $null }
    $ss = @(Get-CimInstance Win32_ShadowStorage -ErrorAction SilentlyContinue | Where-Object { "$($_.Volume.DeviceID)" -eq $vol.DeviceID }) | Select-Object -First 1
    if (-not $ss) { return $null }
    [pscustomobject]@{ Usado = [double]$ss.UsedSpace; Maximo = [double]$ss.MaxSpace; Disco = [double]$vol.Capacity }
}
$LimiteRestauracion = 5   # por ciento del disco

# Carpetas de respaldo que dejan Limpiar y Desinstalar (se pueden borrar pasados 30 días)
function Get-RespaldosViejos {
    $base = Join-Path $TallerDatos 'respaldos'
    @(Get-ChildItem $base -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(limpieza|desinstalados|seguridad)_' -and $_.CreationTime -lt (Get-Date).AddDays(-30) } | ForEach-Object { $_.FullName })
}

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

$ClavesRun = @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run')
$ClavesUninst = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall')

# Accesos directos del menú Inicio que apuntan a un programa que ya no existe
$CarpetasInicio = @([Environment]::GetFolderPath('Programs'), [Environment]::GetFolderPath('CommonPrograms')) | Where-Object { $_ }
function Get-AccesosRotos {
    $sh = New-Object -ComObject WScript.Shell
    $res = New-Object System.Collections.Generic.List[object]
    foreach ($base in $CarpetasInicio) {
        foreach ($f in @(Get-ChildItem -LiteralPath $base -Filter '*.lnk' -File -Recurse -Force -ErrorAction SilentlyContinue)) {
            try { $t = "$($sh.CreateShortcut($f.FullName).TargetPath)".Trim() } catch { continue }
            # Sin destino = acceso de instalador MSI o de app de la Store: no se puede saber, se deja
            if (-not (EsRutaCompleta $t)) { continue }
            # Disco que no está conectado (pendrive, disco externo): no es un resto
            if (-not (Test-Path -LiteralPath ($t.Substring(0, 3)))) { continue }
            if (Test-Path -LiteralPath $t) { continue }
            # Accesos de Windows mismo (Defender, Edge, herramientas del sistema): Windows los maneja
            if ($t -match '^(?i)[a-z]:\\(windows\\|program files( \(x86\))?\\(windows [^\\]+|microsoft\\edge[^\\]*|internet explorer|common files\\microsoft shared)\\)') { continue }
            $todos = $base -eq [Environment]::GetFolderPath('CommonPrograms')
            $res.Add([pscustomobject]@{ Ruta = $f.FullName; Nombre = $f.BaseName; Destino = $t; Todos = $todos })
        }
    }
    $res.ToArray()
}

# Accesos directos del menú Inicio que apuntan adentro de una carpeta (para llevárselos junto con un resto)
function Get-AccesosHacia { param([string]$Carpeta)
    $sh = New-Object -ComObject WScript.Shell
    $c = $Carpeta.TrimEnd('\') + '\'
    $res = New-Object System.Collections.Generic.List[string]
    foreach ($base in $CarpetasInicio) {
        foreach ($f in @(Get-ChildItem -LiteralPath $base -Filter '*.lnk' -File -Recurse -Force -ErrorAction SilentlyContinue)) {
            try { $t = "$($sh.CreateShortcut($f.FullName).TargetPath)".Trim() } catch { continue }
            if ($t -and ($t.TrimEnd('\') + '\').StartsWith($c, [StringComparison]::OrdinalIgnoreCase)) { $res.Add($f.FullName) }
        }
    }
    $res.ToArray()
}

# Drivers que Windows no dejó quitar: no se vuelven a ofrecer
$ArchivoDriversEnUso = Join-Path $TallerDatos 'drivers_en_uso.txt'

function RegNativo { param([string]$Ruta) $Ruta -replace '^HKLM:\\', 'HKLM\' -replace '^HKCU:\\', 'HKCU\' }

if ($Modo -eq 'Analizar') {
    $pasos = 7
    Paso 'Midiendo temporales, registros y cachés' $pasos
    foreach ($k in $Categorias.Keys) {
        $c = $Categorias[$k]
        $filtro = if ($c.Filtro) { $c.Filtro } else { '*' }
        $b = Get-TamanoCarpeta -Rutas $c.R -DiasMin $c.Dias -Filtro $filtro
        if ($b -ge 1MB) { Add-Item -Id "cat:$k" -Grupo $c.G -Titulo $c.T -Detalle $c.D -Tamano (Format-Tamano $b) -Marcado $c.M; Log ("   {0}: {1}" -f $c.T, (Format-Tamano $b)) }
    }
    $md = Get-Item "$env:windir\MEMORY.DMP" -Force -ErrorAction SilentlyContinue
    if ($md) { Add-Item -Id 'memorydump' -Grupo 'Windows' -Titulo 'Volcado completo de memoria (MEMORY.DMP)' -Detalle ("Lo dejó un pantallazo azul del {0:dd/MM/yyyy}. Solo sirve para analizar ese error." -f $md.LastWriteTime) -Tamano (Format-Tamano $md.Length) -Marcado $true }
    # Papelera
    try {
        $rb = (New-Object -ComObject Shell.Application).NameSpace(10)
        $tam = 0.0; foreach ($i in $rb.Items()) { $tam += [double]$i.ExtendedProperty('Size') }
        if ($rb.Items().Count) { Add-Item -Id 'papelera' -Grupo 'Programas' -Titulo 'Papelera de reciclaje' -Detalle ("{0}. Son archivos que borraste vos: revisala antes, porque una vez vaciada no se recuperan." -f (Plural $rb.Items().Count 'elemento' 'elementos')) -Tamano (Format-Tamano $tam) -Marcado $false }
    } catch {}

    Paso 'Midiendo la caché de los navegadores' $pasos
    foreach ($n in $Navegadores) {
        $rutas = @(Get-CacheNavegador $n)
        if (-not $rutas.Count) { continue }
        $b = Get-TamanoCarpeta -Rutas $rutas
        Log ("   {0}: {1} de caché" -f $n.N, (Format-Tamano $b))
        if ($b -lt 20MB) { continue }
        $abierto = [bool](Get-Process $n.P -ErrorAction SilentlyContinue)
        $det = if ($abierto) { 'Está abierto: cerralo antes de limpiar, si no se saltea.' } else { 'No borra contraseñas, historial ni pestañas: solo la caché.' }
        Add-Item -Id "nav:$($n.N)" -Grupo 'Navegadores' -Titulo "Caché de $($n.N)" -Detalle $det -Tamano (Format-Tamano $b) -Marcado (-not $abierto)
    }

    Paso 'Midiendo la caché de las apps instaladas' $pasos
    foreach ($a in $AppsCache) {
        $rutas = @(Get-CacheApp $a)
        if (-not $rutas.Count) { continue }
        $b = Get-TamanoCarpeta -Rutas $rutas
        Log ("   {0}: {1} de caché" -f $a.N, (Format-Tamano $b))
        if ($b -lt 50MB) { continue }
        $abierta = [bool](Get-Process -Name $a.P -ErrorAction SilentlyContinue)
        $det = if ($abierta) { 'Está abierta: cerrala antes de limpiar, si no se saltea.' } elseif ($a.D) { $a.D } else { 'Se vuelve a generar sola. No toca tus chats, cuentas ni archivos.' }
        Add-Item -Id "appc:$($a.N)" -Grupo 'Apps' -Titulo "Caché de $($a.N)" -Detalle $det -Tamano (Format-Tamano $b) -Marcado ($a.M -and -not $abierta)
    }
    $viejos = @(Get-RespaldosViejos)
    if ($viejos.Count) {
        Add-Item -Id 'respaldos' -Grupo 'Apps' -Titulo 'Respaldos viejos de McKay System' -Detalle ("{0} con más de 30 días: drivers quitados y restos de programas desinstalados. Si en este tiempo no hizo falta nada, se pueden borrar." -f (Plural $viejos.Count 'carpeta' 'carpetas')) -Tamano (Format-Tamano (Get-TamanoCarpeta -Rutas $viejos)) -Marcado $true
    }

    Paso 'Buscando drivers viejos que ya no se usan' $pasos
    $clases = @{ Display = 'Placa de video'; MEDIA = 'Sonido'; Net = 'Red'; Bluetooth = 'Bluetooth'; System = 'Chipset'; USB = 'USB'; HIDClass = 'Teclado y touchpad'; Camera = 'Cámara'; Image = 'Cámara'; Extension = 'Extensión de driver'; SoftwareComponent = 'Componente'; Mouse = 'Mouse'; Keyboard = 'Teclado'; Monitor = 'Monitor'; Biometric = 'Lector de huellas'; SCSIAdapter = 'Disco'; HDC = 'Disco'; Printer = 'Impresora' }
    $enUso = @{}
    foreach ($d in @(Get-CimInstance Win32_PnPSignedDriver)) { if ($d.InfName) { $enUso["$($d.InfName)".ToLower()] = $true } }
    # Consultar los drivers instalados necesita permisos de administrador: sin ellos se saltea
    $paquetes = @()
    if (Test-Admin) { try { $paquetes = @(Get-WindowsDriver -Online -ErrorAction SilentlyContinue | Where-Object { -not $_.Inbox -and "$($_.Driver)" -like 'oem*.inf' -and $_.OriginalFileName }) } catch {} }
    else { Log '   Sin permisos de administrador no se pueden revisar los drivers viejos: se saltea.' 'Yellow' }
    $nViejos = 0
    $rechazados = @(Get-Content $ArchivoDriversEnUso -ErrorAction SilentlyContinue)
    foreach ($grp in ($paquetes | Group-Object { '{0}|{1}' -f (Split-Path $_.OriginalFileName -Leaf).ToLower(), $_.ProviderName })) {
        if ($grp.Count -lt 2) { continue }
        $orden = @($grp.Group | Sort-Object @{ e = { $v = $null; if ([version]::TryParse("$($_.Version)", [ref]$v)) { $v } else { [version]'0.0' } }; Descending = $true }, @{ e = { $_.Date }; Descending = $true })
        $actual = $orden[0]
        foreach ($viejo in ($orden | Select-Object -Skip 1)) {
            if ($enUso.ContainsKey("$($viejo.Driver)".ToLower())) { continue }
            # Impresoras: los usa la cola de impresión (no figuran como dispositivo) y Windows no deja quitarlos
            # Microsoft: vienen con Windows y vuelven solos. Y los que Windows ya rechazó antes, tampoco.
            if ("$($viejo.ClassName)" -eq 'Printer' -or "$($viejo.ProviderName)" -match '^(?i)Microsoft' -or $rechazados -contains "$($viejo.Driver)") { continue }
            $clase = if ($clases.ContainsKey("$($viejo.ClassName)")) { $clases["$($viejo.ClassName)"] } else { "$($viejo.ClassName)" }
            $tamD = Get-TamanoCarpeta (Split-Path $viejo.OriginalFileName -Parent)
            Add-Item -Id "driver:$($viejo.Driver)" -Grupo 'Drivers y placa de video' -Titulo ("Driver viejo de {0} ({1}): versión {2}" -f $viejo.ProviderName, $clase, $viejo.Version) -Detalle ("Del {0:dd/MM/yyyy}. Ya tenés la versión {1} y esta no la usa ningún dispositivo. Se guarda una copia antes de quitarla." -f $viejo.Date, $actual.Version) -Tamano (Format-Tamano $tamD) -Marcado $true
            $nViejos++
        }
    }
    Log ("   {0} que ya no se usan." -f (Plural $nViejos 'driver viejo' 'drivers viejos'))

    Paso 'Revisando Windows' $pasos
    # El análisis de DISM puede tardar más de 5 minutos en algunas PC: acá no se corre.
    # Se ofrece la limpieza sin marcar; si la elegís, DISM decide qué borrar.
    Add-Item -Id 'componentes' -Grupo 'Windows' -Titulo 'Versiones viejas de componentes de Windows' -Detalle 'Limpieza oficial con DISM: borra versiones reemplazadas por actualizaciones. Tarda de 5 a 20 minutos y después no se pueden desinstalar las actualizaciones ya instaladas.' -Tamano 'variable' -Marcado $false
    # Archivo de hibernación: en modo reducido ocupa más o menos la mitad y el inicio rápido sigue andando
    $hib = Get-Item "$env:SystemDrive\hiberfil.sys" -Force -ErrorAction SilentlyContinue
    if ($hib -and $hib.Length -ge 2GB) {
        $tipoHib = "$((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -ErrorAction SilentlyContinue).HiberFileType)"
        if ($tipoHib -ne '1') {
            Add-Item -Id 'hiber' -Grupo 'Windows' -Titulo 'Achicar el archivo de hibernación' -Detalle ("Hoy ocupa {0}. En modo reducido el inicio rápido de Windows sigue andando, pero desaparece la opción Hibernar del menú de apagado. Se vuelve atrás con: powercfg /h /type full" -f (Format-Tamano $hib.Length)) -Tamano (Format-Tamano ($hib.Length / 2)) -Marcado $false
        }
    }
    # Comprimir los archivos de Windows (función oficial de Microsoft): solo si el disco está justo
    $libre = Get-EspacioLibre
    $tamC = (Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'" -ErrorAction SilentlyContinue).Size
    if ($tamC -and ($libre -lt 20GB -or $libre -lt $tamC * 0.15)) {
        [void](Invoke-Externo 'compact.exe' '/CompactOS:query' -Silencioso)
        $estado = ($script:SalidaExterna.ToArray()) -join ' '
        $yaComprimido = $estado -and $estado -notmatch '(?i)\b(not|no)\b'
        if (-not $yaComprimido) {
            Add-Item -Id 'compactos' -Grupo 'Windows' -Titulo 'Comprimir los archivos de Windows' -Detalle 'Función oficial de Windows (CompactOS) pensada para discos chicos: comprime Windows y sus programas sin borrar nada. Tarda de 10 a 20 minutos; la PC puede andar apenas más lenta al abrir algunos programas. Se vuelve atrás con: compact /CompactOS:never' -Tamano '2-4 GB' -Marcado $false
        }
    }
    $vss = Get-EspacioRestauracion
    if ($vss -and $vss.Disco -gt 0) {
        $limite = $vss.Disco * $LimiteRestauracion / 100
        $sinTope = $vss.Maximo -ge $vss.Disco
        if ($sinTope -or $vss.Maximo -gt $vss.Disco * 0.08) {
            $libera = [math]::Max([double]0, [double]($vss.Usado - $limite))
            $tope = if ($sinTope) { 'sin límite' } else { '{0:N0} % del disco' -f (100 * $vss.Maximo / $vss.Disco) }
            Add-Item -Id 'restauracion' -Grupo 'Windows' -Titulo "Limitar los puntos de restauración al $LimiteRestauracion % del disco" -Detalle ("Hoy ocupan {0} y pueden crecer hasta {1}. Con el límite, Windows borra solo los más viejos cuando no entran; el más nuevo siempre queda." -f (Format-Tamano $vss.Usado), $tope) -Tamano $(if ($libera -gt 0) { Format-Tamano $libera } else { '' }) -Marcado ($libera -gt 0)
        }
    }
    if (Test-Path "$env:SystemDrive\Windows.old") {
        $b = Get-TamanoCarpeta "$env:SystemDrive\Windows.old"
        Add-Item -Id 'link:windowsold' -Grupo 'Windows' -Titulo 'Instalación anterior de Windows (Windows.old)' -Detalle 'Se borra desde Configuración > Almacenamiento > Archivos temporales. Después no se puede volver a la versión anterior.' -Tamano (Format-Tamano $b) -Url 'ms-settings:storagesense' -Marcado $false
    }

    Paso 'Buscando restos de programas desinstalados' $pasos
    foreach ($k in $ClavesRun) {
        $it = Get-Item $k -ErrorAction SilentlyContinue
        if (-not $it) { continue }
        foreach ($n in $it.GetValueNames()) {
            $exe = RutaExe ([string]$it.GetValue($n))
            if ((EsRutaCompleta $exe) -and -not (Test-Path -LiteralPath $exe)) {
                Add-Item -Id "run:$k|$n" -Grupo 'Restos de programas' -Titulo "Inicio automático roto: $n" -Detalle "Apunta a un archivo que ya no existe: $exe" -Marcado $true
            }
        }
    }
    foreach ($s in @(Get-CimInstance Win32_Service)) {
        $exe = RutaExe $s.PathName
        if ((EsRutaCompleta $exe) -and -not (Test-Path -LiteralPath $exe) -and $exe -notmatch '(?i)\\windows\\') {
            Add-Item -Id "svc:$($s.Name)" -Grupo 'Restos de programas' -Titulo "Servicio huérfano: $($s.DisplayName)" -Detalle "Su programa ya no existe: $exe" -Marcado $true
        }
    }
    foreach ($t in @(Get-ScheduledTask | Where-Object { $_.TaskPath -notlike '\Microsoft\*' })) {
        foreach ($a in @($t.Actions)) {
            if (-not $a.Execute) { continue }
            $exe = RutaExe ('"' + "$($a.Execute)".Trim('"') + '"')
            if ((EsRutaCompleta $exe) -and -not (Test-Path -LiteralPath $exe)) {
                Add-Item -Id "tarea:$($t.TaskPath)|$($t.TaskName)" -Grupo 'Restos de programas' -Titulo "Tarea programada huérfana: $($t.TaskName)" -Detalle "Su programa ya no existe: $exe" -Marcado $true
                break
            }
        }
    }
    foreach ($a in @(Get-AccesosRotos)) {
        Add-Item -Id "lnk:$($a.Ruta)" -Grupo 'Restos de programas' -Titulo "Acceso directo roto en el menú Inicio: $($a.Nombre)" -Detalle ("{0}Apunta a un programa que ya no existe: {1}" -f $(if ($a.Todos) { 'En el menú Inicio de todos los usuarios. ' } else { '' }), $a.Destino) -Marcado $true
    }
    # Programas que figuran como instalados pero ya no están (mismo criterio que Bulk Crap Uninstaller:
    # desinstalador inexistente, o producto MSI que Windows Installer ya no conoce)
    $esAdmin = Test-Admin
    foreach ($k in $ClavesUninst) {
        foreach ($e in @(Get-ChildItem $k -ErrorAction SilentlyContinue)) {
            $p = Get-ItemProperty $e.PSPath -ErrorAction SilentlyContinue
            if (-not $p.DisplayName -or -not $p.UninstallString -or $p.SystemComponent -eq 1) { continue }
            if (-not (Test-EntradaRota ([pscustomobject]@{ Desinstalar = "$($p.UninstallString)" }))) { continue }
            $nec = ($k -like 'HKLM:*') -and -not $esAdmin
            Add-Item -Id "uninst:$($e.PSPath -replace '^Microsoft\.PowerShell\.Core\\Registry::', '')" -Grupo 'Restos de programas' -Titulo "En la lista de instalados pero ya borrado: $($p.DisplayName)" -Detalle ("Su desinstalador ya no existe. Solo se quita de la lista (queda copia .reg).{0}" -f $(if ($nec) { ' Necesita abrir McKay System con permisos de administrador.' } else { '' })) -Marcado (-not $nec)
        }
    }

    Paso 'Buscando carpetas de programas que ya desinstalaste' $pasos
    try {
        foreach ($r in @(Get-RestosProgramas)) {
            if ($r.Tipo -eq 'personal') { continue }   # parece tener datos tuyos: se muestra en Qué ocupa el disco, no se borra desde acá
            $uso = if ($r.Ultima -gt [datetime]'2000-01-01') { " · Último uso: {0:dd/MM/yyyy}" -f $r.Ultima } else { '' }
            $tit = if ($r.Tipo -eq 'instalador') { "$(Format-NombreResto $r.Nombre): instaladores que quedaron" } else { "Resto de «$(Format-NombreResto $r.Nombre)»" }
            $nLnk = @(Get-AccesosHacia $r.Ruta).Count
            if ($nLnk) { $uso += " · también se $(if ($nLnk -eq 1) { 'va su acceso directo' } else { "van sus $nLnk accesos directos" }) del menú Inicio" }
            Add-Item -Id "resto:$($r.Ruta)" -Grupo 'Restos de programas que ya no tenés' -Titulo $tit -Detalle ("{0}{1} · {2} · Va a la papelera: si algo deja de andar, lo recuperás desde ahí." -f $r.Motivo, $uso, $r.Ruta) -Tamano (Format-Tamano $r.Bytes) -Marcado ($r.Tipo -eq 'instalador')
            Log ("   {0}: {1}" -f $r.Ruta, (Format-Tamano $r.Bytes))
        }
    } catch { Log "   No se pudieron revisar los restos de programas: $($_.Exception.Message)" 'Yellow' }

    Publish-Items
    Write-TallerLog 'Limpiar' ("Análisis: {0}" -f (Plural $Items.Count 'ítem' 'ítems'))
    return
}

# ===================== EJECUTAR =====================
$total = $Ids.Count + 1
$libreAntes = Get-EspacioLibre
$respaldo = Join-Path $TallerDatos ('respaldos\limpieza_{0:yyyy-MM-dd_HHmm}' -f (Get-Date))
$hechos = 0; $mal = 0

function Respaldo-Reg { param([string]$Clave, [string]$Nombre)
    if (-not (Test-Path $respaldo)) { New-Item -ItemType Directory -Path $respaldo -Force | Out-Null }
    $f = Join-Path $respaldo (($Nombre -replace '[^\w\.-]', '_') + '.reg')
    [void](Invoke-Externo 'reg.exe' "export `"$Clave`" `"$f`" /y" -Silencioso)
}

foreach ($id in $Ids) {
    $tipo, $dato = $id -split ':', 2
    $saltado = $false
    try {
        switch ($tipo) {
            'cat' {
                $c = $Categorias[$dato]; Paso $c.T $total
                if ($dato -eq 'wu_cache') { Stop-Service wuauserv, bits -Force -ErrorAction SilentlyContinue }
                if ($dato -eq 'do_cache') { try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop } catch {} }
                $filtro = if ($c.Filtro) { $c.Filtro } else { '*' }
                $b = Clear-Carpeta -Rutas $c.R -DiasMin $c.Dias -Filtro $filtro
                if ($dato -eq 'wu_cache') { Start-Service bits, wuauserv -ErrorAction SilentlyContinue }
                Log ("   Liberado: {0}" -f (Format-Tamano $b)) 'Green'
            }
            'papelera' { Paso 'Vaciando la papelera' $total; Clear-RecycleBin -Force -ErrorAction Stop; Log '   Papelera vacía.' 'Green' }
            'memorydump' {
                Paso 'Borrando el volcado completo de memoria' $total
                Remove-Item "$env:windir\MEMORY.DMP" -Force -ErrorAction Stop
                Log '   Borrado.' 'Green'
            }
            'driver' {
                Paso "Quitando driver viejo ($dato)" $total
                $pkg = Get-WindowsDriver -Online -Driver $dato -ErrorAction SilentlyContinue | Select-Object -First 1
                $carpetaPkg = if ($pkg -and $pkg.OriginalFileName) { Split-Path $pkg.OriginalFileName -Parent } else { $null }
                if (-not $carpetaPkg -or -not (Test-Path $carpetaPkg)) {
                    $f = Get-ChildItem "$env:windir\System32\DriverStore\FileRepository" -Directory | Where-Object { Test-Path (Join-Path $_.FullName $dato) } | Select-Object -First 1
                    if ($f) { $carpetaPkg = $f.FullName }
                }
                # copia de respaldo del paquete antes de quitarlo
                $destDrv = Join-Path $respaldo ('drivers\' + $dato)
                if ($carpetaPkg -and (Test-Path $carpetaPkg)) { New-Item -ItemType Directory -Path $destDrv -Force | Out-Null; Copy-Item -Path (Join-Path $carpetaPkg '*') -Destination $destDrv -Recurse -Force -ErrorAction Stop }
                $code = Invoke-Externo 'pnputil.exe' "/delete-driver $dato"
                if ($code -ne 0) {
                    Log '   Windows no lo dejó quitar (lo usa algún dispositivo): queda como está y no se vuelve a ofrecer.' 'Yellow'
                    Remove-Item $destDrv -Recurse -Force -ErrorAction SilentlyContinue; $saltado = $true
                    Add-Aviso 'Windows no lo deja quitar porque lo está usando. No se va a volver a ofrecer.'
                    Add-Content -Path $ArchivoDriversEnUso -Value $dato -ErrorAction SilentlyContinue
                }
                else { Log '   Quitado (con copia de respaldo).' 'Green' }
            }
            'nav' {
                Paso "Caché de $dato" $total
                $n = $Navegadores | Where-Object { $_.N -eq $dato } | Select-Object -First 1
                if (Get-Process $n.P -ErrorAction SilentlyContinue) { Log "   $dato está abierto: se saltea. Cerralo y volvé a limpiar." 'Yellow'; $saltado = $true; Add-Aviso 'estaba abierto. Cerralo y volvé a limpiar.' }
                else {
                    $b = Clear-Carpeta -Rutas @(Get-CacheNavegador $n)
                    Log ("   Liberado: {0}" -f (Format-Tamano $b)) 'Green'
                }
            }
            'appc' {
                $a = $AppsCache | Where-Object { $_.N -eq $dato } | Select-Object -First 1
                Paso "Caché de $dato" $total
                if (Get-Process -Name $a.P -ErrorAction SilentlyContinue) { Log "   $dato está abierta: se saltea. Cerrala y volvé a limpiar." 'Yellow'; $saltado = $true; Add-Aviso 'estaba abierta. Cerrala y volvé a limpiar.' }
                else { $b = Clear-Carpeta -Rutas @(Get-CacheApp $a); Log ("   Liberado: {0}" -f (Format-Tamano $b)) 'Green' }
            }
            'respaldos' {
                Paso 'Borrando respaldos viejos de McKay System' $total
                foreach ($r in (Get-RespaldosViejos)) { Remove-Item -LiteralPath $r -Recurse -Force -ErrorAction SilentlyContinue }
                Log '   Listo.' 'Green'
            }
            'restauracion' {
                Paso "Limitando los puntos de restauración al $LimiteRestauracion %" $total
                $code = Invoke-Externo 'vssadmin.exe' "resize shadowstorage /for=$env:SystemDrive /on=$env:SystemDrive /maxsize=$LimiteRestauracion%"
                if ($code -ne 0) { throw "vssadmin terminó con código $code" }
            }
            'hiber' {
                Paso 'Achicando el archivo de hibernación' $total
                $code = Invoke-Externo 'powercfg.exe' '/h /type reduced'
                if ($code -ne 0) { throw "powercfg terminó con código $code" }
            }
            'compactos' {
                Paso 'Comprimiendo los archivos de Windows (10 a 20 minutos)' $total
                $code = Invoke-Externo 'compact.exe' '/CompactOS:always'
                if ($code -ne 0) { throw "compact terminó con código $code" }
            }
            'componentes' {
                Paso 'Limpiando componentes viejos de Windows (DISM, unos minutos)' $total
                $code = Invoke-Externo 'dism.exe' '/Online /Cleanup-Image /StartComponentCleanup /English'
                if ($code -ne 0) { throw "DISM terminó con código $code" }
            }
            'run' {
                $clave, $nombre = $dato -split '\|', 2
                Paso "Quitando inicio roto: $nombre" $total
                Respaldo-Reg (RegNativo $clave) "inicio_$nombre"
                Remove-ItemProperty -Path $clave -Name $nombre -ErrorAction Stop
                Log '   Quitado (con copia de respaldo).' 'Green'
            }
            'svc' {
                Paso "Quitando servicio huérfano: $dato" $total
                Respaldo-Reg "HKLM\SYSTEM\CurrentControlSet\Services\$dato" "servicio_$dato"
                $code = Invoke-Externo 'sc.exe' "delete `"$dato`""
                if ($code -ne 0) { throw "sc.exe terminó con código $code" }
            }
            'tarea' {
                $ruta, $nombre = $dato -split '\|', 2
                Paso "Quitando tarea huérfana: $nombre" $total
                if (-not (Test-Path $respaldo)) { New-Item -ItemType Directory -Path $respaldo -Force | Out-Null }
                $xml = Join-Path $respaldo ((('tarea_' + $nombre) -replace '[^\w\.-]', '_') + '.xml')
                Export-ScheduledTask -TaskPath $ruta -TaskName $nombre | Set-Content -Path $xml -Encoding Unicode
                Unregister-ScheduledTask -TaskPath $ruta -TaskName $nombre -Confirm:$false -ErrorAction Stop
                Log '   Quitada (con copia de respaldo).' 'Green'
            }
            'lnk' {
                Paso ("Quitando acceso directo roto: {0}" -f [IO.Path]::GetFileNameWithoutExtension($dato)) $total
                $dentro = $false
                foreach ($b in $CarpetasInicio) { if ($dato.StartsWith($b.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { $dentro = $true } }
                if (-not $dentro -or $dato -notmatch '(?i)\.lnk$') { throw 'No está en el menú Inicio.' }
                if (-not (Test-Path $respaldo)) { New-Item -ItemType Directory -Path $respaldo -Force | Out-Null }
                $dest = Join-Path $respaldo 'accesos'
                New-Item -ItemType Directory -Path $dest -Force | Out-Null
                Copy-Item -LiteralPath $dato -Destination $dest -Force -ErrorAction SilentlyContinue
                $carpeta = Split-Path $dato -Parent
                Remove-Item -LiteralPath $dato -Force -ErrorAction Stop
                # Si la carpeta del programa quedó vacía, también se quita (nunca la carpeta Programas en sí)
                if ($CarpetasInicio -notcontains $carpeta -and -not @(Get-ChildItem -LiteralPath $carpeta -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' }).Count) {
                    Remove-Item -LiteralPath $carpeta -Recurse -Force -ErrorAction SilentlyContinue
                }
                Log '   Quitado (con copia de respaldo).' 'Green'
            }
            'resto' {
                Paso ("Mandando a la papelera: {0}" -f (Split-Path $dato -Leaf)) $total
                # Solo carpetas de los lugares donde se buscan restos (nunca tus carpetas personales)
                $raices = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, $env:APPDATA, $env:LOCALAPPDATA, (Join-Path $env:USERPROFILE 'AppData\LocalLow')) | Where-Object { $_ }
                $permitida = [bool]($raices | Where-Object { $dato.StartsWith($_.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) })
                if (-not $permitida -and $dato -match ('^' + [regex]::Escape($env:USERPROFILE.TrimEnd('\')) + '\\\.[^\\]+$')) { $permitida = $true }
                if (-not $permitida -and $dato -match ('^(?i)' + [regex]::Escape($env:SystemDrive) + '\\(autodesk|msocache|swsetup|drivers|intel|onedrivetemp|pertemp|(dell|hp|lenovo|asus|acer)\\.*retaildemo.*)$')) { $permitida = $true }
                if (-not $permitida -or (Test-RutaProtegida $dato)) { throw 'No es un lugar donde McKay System borre carpetas.' }
                if (-not (Test-Path -LiteralPath $dato)) { Log '   Ya no estaba.'; break }
                Add-Type -AssemblyName Microsoft.VisualBasic
                [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($dato, [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs, [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin)
                if (Test-Path -LiteralPath $dato) { throw 'Algún archivo está en uso: cerrá el programa (o reiniciá) y volvé a probar.' }
                $script:aPapelera++
                Log '   Enviada a la papelera.' 'Green'
                # Sus accesos directos del menú Inicio quedaron apuntando a nada: también a la papelera
                foreach ($l in @(Get-AccesosHacia $dato)) {
                    try {
                        $carpetaLnk = Split-Path $l -Parent
                        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($l, [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs, [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin)
                        Log "   Acceso directo a la papelera: $([IO.Path]::GetFileNameWithoutExtension($l))" 'Green'
                        # Si su carpeta del menú Inicio quedó vacía, también se va
                        $esBase = [bool]@($CarpetasInicio | Where-Object { $_.TrimEnd('\') -ieq $carpetaLnk.TrimEnd('\') }).Count
                        if (-not $esBase -and -not @(Get-ChildItem -LiteralPath $carpetaLnk -Force -ErrorAction SilentlyContinue).Count) { Remove-Item -LiteralPath $carpetaLnk -Force -ErrorAction SilentlyContinue }
                    } catch { Add-Aviso "no se pudo quitar el acceso directo $l ($($_.Exception.Message))." }
                }
            }
            'uninst' {
                Paso 'Quitando de la lista de instalados un programa ya borrado' $total
                Respaldo-Reg $dato ('instalado_' + ($dato -split '\\')[-1])
                Remove-Item -Path "Registry::$dato" -Recurse -Force -ErrorAction Stop
                Log '   Quitado (con copia de respaldo).' 'Green'
            }
            default { $saltado = $true }
        }
        if ($saltado) { $mal++ } else { $hechos++; Write-TallerLog 'Limpiar' "OK: $id" }
    } catch {
        $mal++
        Log "   No se pudo: $($_.Exception.Message)" 'Red'
        Add-Aviso $_.Exception.Message
        Write-TallerLog 'Limpiar' "ERROR en ${id}: $($_.Exception.Message)"
    }
}

$libreDespues = Get-EspacioLibre
$ganado = [math]::Max([double]0, [double]$libreDespues - [double]$libreAntes)
$txt = "Liberaste {0} en {1}. Ahora hay {2} libres." -f (Format-Tamano $ganado), $env:SystemDrive, (Format-Tamano $libreDespues)
if (Test-Path $respaldo) { $txt += " Copia de respaldo de lo quitado: $respaldo" }
if ($script:aPapelera) { $txt += $(if ($script:aPapelera -eq 1) { ' 1 carpeta de un programa desinstalado fue a la papelera: ese espacio se libera cuando la vacíes (si algo deja de andar, la recuperás desde ahí).' } else { " $($script:aPapelera) carpetas de programas desinstalados fueron a la papelera: ese espacio se libera cuando la vacíes (si algo deja de andar, las recuperás desde ahí)." }) }
Write-TallerLog 'Limpiar' $txt
Set-Resumen -Titulo 'Limpieza terminada' -Texto $txt
