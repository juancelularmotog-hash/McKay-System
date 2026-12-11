#requires -version 5.1
<#
    MCKAY SYSTEM - Módulo Seguridad
    ----------------------------
    No hace análisis de virus (para eso está Windows Defender). Revisa lo que
    Defender no muestra y lo que dejan los virus y los "técnicos" truchos:
      - Amenazas que encontró Defender y los rastros que quedaron (archivos,
        carpetas, cosas que arrancan solas desde ahí).
      - Acceso remoto: programas como AnyDesk o TeamViewer, Asistencia remota,
        escritorio remoto y cuentas de administrador que no son la tuya.
      - Red: carpetas compartidas, SMBv1, Wi-Fi marcado como privado, DNS cambiado
        a mano y programas raros con permiso de entrada en el firewall.
      - Escondites de virus: tareas, servicios y entradas de inicio que corren desde
        carpetas temporales o con comandos típicos de virus, y cambios en el registro
        (inicio de sesión, programas reemplazados, DLL inyectadas).
      - Protecciones de Windows: antivirus, bloqueo de programas no deseados,
        protección contra ransomware, firewall, Control de cuentas, SmartScreen,
        integridad de memoria, protección LSA, parches de seguridad.
      - Navegador "administrado" sin serlo, macros de Office, proxy, archivo hosts,
        exclusiones del antivirus y extensiones de los navegadores.
    Ejecutar: arregla lo marcado. Antes de tocar el registro, tareas o reglas
    guarda una copia en TallerPC\respaldos\seguridad_<fecha>.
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

# --- Patrones -----------------------------------------------------------------
# Carpetas desde donde un programa legítimo casi nunca arranca solo
$RutasRaras = '(?i)\\(temp|tmp|downloads|descargas)\\|\\users\\public\\|\\appdata\\local\\temp\\|\\\$recycle\.bin\\'
# Comandos típicos de virus: scripts ocultos, código en base64, descargas desde internet
$ComandosRaros = '(?i)(mshta(\.exe)?["\s]+.*(https?:|vbscript:|javascript:)|regsvr32(\.exe)?["\s]+.*/i:\s*https?:|powershell(\.exe)?["\s]+.*(\s-e(nc|ncodedcommand)?\s+[A-Za-z0-9+/=]{24,}|downloadstring|downloadfile|invoke-webrequest|\biwr\b|iex\s*\(|invoke-expression|frombase64string)|(wscript|cscript)(\.exe)?["\s]+.*\\(appdata|temp|users\\public)\\|rundll32(\.exe)?["\s]+.*\\(appdata|temp|users\\public)\\|cmd(\.exe)?\s+/c\s+.*(curl|bitsadmin|certutil).*https?:)'
# Programas para controlar la PC desde otra
$RemotoNombres = '(?i)\b(AnyDesk|TeamViewer|RustDesk|UltraViewer|Supremo|ScreenConnect|ConnectWise Control|Splashtop Streamer|LogMeIn|GoTo ?(Assist|Resolve)|RemotePC|Chrome Remote Desktop|AeroAdmin|Ammyy|DWAgent|DWService|NoMachine|Radmin Server|RealVNC|VNC Server|TightVNC|UltraVNC|Zoho Assist|Atera|NinjaRMM|Action1|Remote Utilities|MeshAgent|HopToDesk|Getscreen)\b'
$RemotoProcesos = '(?i)^(AnyDesk|TeamViewer|TeamViewer_Service|rustdesk|UltraViewer_Desktop|UltraViewer_Service|Supremo|SupremoService|ScreenConnect\.ClientService|ScreenConnect\.WindowsClient|AA_v3|AeroAdmin|Ammyy|dwagent|HopToDesk|RemotePCService|winvnc|tvnserver|vncserver|g2ax_comm_expert)$'
# DNS conocidos (públicos y confiables)
$DnsConocidos = @{
    '1.1.1.1' = 'Cloudflare'; '1.0.0.1' = 'Cloudflare'; '8.8.8.8' = 'Google'; '8.8.4.4' = 'Google'; '9.9.9.9' = 'Quad9'; '149.112.112.112' = 'Quad9'
    '208.67.222.222' = 'OpenDNS'; '208.67.220.220' = 'OpenDNS'; '94.140.14.14' = 'AdGuard'; '94.140.15.15' = 'AdGuard'; '1.1.1.2' = 'Cloudflare'; '1.0.0.2' = 'Cloudflare'
    '1.1.1.3' = 'Cloudflare'; '1.0.0.3' = 'Cloudflare'; '185.228.168.9' = 'CleanBrowsing'; '185.228.169.9' = 'CleanBrowsing'
}
# Estados de una amenaza según Defender
$EstadosAmenaza = @{ 0 = 'estado desconocido'; 1 = 'detectada'; 2 = 'limpiada'; 3 = 'en cuarentena'; 4 = 'eliminada'; 5 = 'permitida'; 6 = 'bloqueada'; 102 = 'no se pudo poner en cuarentena'; 103 = 'no se pudo eliminar'; 104 = 'no se pudo permitir'; 105 = 'abandonada'; 107 = 'no se pudo bloquear' }
# Ajustes de Edge que pone Optimizar (no son un navegador "secuestrado")
$PoliticasPropias = '^(StartupBoostEnabled|BackgroundModeEnabled|HubsSidebarEnabled)$'

$respaldo = Join-Path $TallerDatos ('respaldos\seguridad_{0:yyyy-MM-dd_HHmm}' -f (Get-Date))
function Save-Respaldo { param([string]$Nombre, [string]$Texto)
    if (-not (Test-Path $respaldo)) { New-Item -ItemType Directory -Path $respaldo -Force | Out-Null }
    Add-Content -Path (Join-Path $respaldo (($Nombre -replace '[^\w\.-]', '_') + '.txt')) -Value $Texto -Encoding UTF8
}
function Save-RespaldoReg { param([string]$Clave, [string]$Nombre)
    if (-not (Test-Path $respaldo)) { New-Item -ItemType Directory -Path $respaldo -Force | Out-Null }
    $nativa = $Clave -replace '^HKLM:\\', 'HKLM\' -replace '^HKCU:\\', 'HKCU\' -replace '^Registry::', ''
    $f = Join-Path $respaldo (($Nombre -replace '[^\w\.-]', '_') + '.reg')
    [void](Invoke-Externo 'reg.exe' "export `"$nativa`" `"$f`" /y" -Silencioso)
}

# Programa que ejecuta un comando (sin comillas ni argumentos, con variables expandidas)
function Get-ExeDe { param([string]$Cmd)
    if (-not $Cmd) { return '' }
    $c = [Environment]::ExpandEnvironmentVariables($Cmd.Trim())
    if ($c -match '^"([^"]+)"') { return $matches[1] }
    if ($c -match '^(.+?\.(exe|dll|com|bat|cmd|ps1|vbs|js|hta|scr))(\s|,|$)') { return $matches[1] }
    return ($c -split '\s+')[0]
}
# Rutas que dejó una amenaza (se llena al revisar Defender y se usa en "escondites")
$RastrosRutas = New-Object System.Collections.Generic.List[object]
function Find-Rastro { param([string]$Texto)
    if (-not $Texto) { return $null }
    $t = [Environment]::ExpandEnvironmentVariables($Texto).ToLower()
    foreach ($r in $RastrosRutas) { if ($t.Contains($r.Ruta)) { return $r.Amenaza } }
    return $null
}
# ¿Es sospechoso? Devuelve el motivo o '' si está bien
function Get-Sospecha { param([string]$Comando, [switch]$SinRutas)
    $exe = Get-ExeDe $Comando
    $am = Find-Rastro $Comando
    if ($am) { return "Es un rastro de la amenaza $am" }
    if ($Comando -match $ComandosRaros) { return 'Usa un comando típico de virus (script oculto, código cifrado o descarga desde internet)' }
    if (-not $SinRutas -and $exe -match $RutasRaras -and (Test-Path -LiteralPath $exe)) { return 'Corre desde una carpeta temporal o de descargas, algo que un programa normal casi nunca hace' }
    return ''
}

function Get-Extensiones {
    $la = $env:LOCALAPPDATA
    $navs = @(
        @{ N = 'Chrome'; B = "$la\Google\Chrome\User Data" }
        @{ N = 'Edge';   B = "$la\Microsoft\Edge\User Data" }
        @{ N = 'Brave';  B = "$la\BraveSoftware\Brave-Browser\User Data" }
    )
    $res = New-Object System.Collections.Generic.List[object]
    foreach ($n in $navs) {
        if (-not (Test-Path $n.B)) { continue }
        foreach ($perfil in @(Get-ChildItem $n.B -Directory | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' })) {
            foreach ($ext in @(Get-ChildItem (Join-Path $perfil.FullName 'Extensions') -Directory -ErrorAction SilentlyContinue)) {
                $man = Get-ChildItem $ext.FullName -Recurse -Filter manifest.json -ErrorAction SilentlyContinue | Select-Object -First 1
                if (-not $man) { continue }
                try { $j = Get-Content $man.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { continue }
                $nombre = "$($j.name)"
                if ($nombre -match '^__MSG_(.+)__$') {
                    $clave = $matches[1]
                    $loc = Get-ChildItem (Join-Path $man.DirectoryName '_locales') -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -in 'es', 'es_419', 'en', 'en_US' } | Select-Object -First 1
                    if ($loc) { try { $m = Get-Content (Join-Path $loc.FullName 'messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json; $p = $m.PSObject.Properties | Where-Object { $_.Name -ieq $clave } | Select-Object -First 1; if ($p) { $nombre = "$($p.Value.message)" } } catch {} }
                }
                if ($nombre -and $nombre -notmatch '^__MSG_' -and $ext.Name -notin 'nmmhkkegccagdldgiimedpiccmgmieda', 'ghbmnnjooekpmoecnnnilnnbdlolhkhi') {   # pagos y Docs sin conexión de Google
                    $res.Add([pscustomobject]@{ Navegador = $n.N; Nombre = $nombre; Permisos = @($j.permissions) + @($j.host_permissions) })
                }
            }
        }
    }
    $res.ToArray()
}

# Reglas de entrada del firewall que dejan pasar a un programa (leídas del registro: es mucho más rápido)
function Get-ReglasEntrada {
    $k = 'HKLM:\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\FirewallRules'
    $it = Get-Item $k -ErrorAction SilentlyContinue
    if (-not $it) { return @() }
    @(foreach ($n in $it.GetValueNames()) {
        $d = @{}
        foreach ($par in ("$($it.GetValue($n))" -split '\|')) { $kv = $par -split '=', 2; if ($kv.Count -eq 2) { $d[$kv[0]] = $kv[1] } }
        if ($d['Action'] -eq 'Allow' -and $d['Dir'] -eq 'In' -and $d['Active'] -eq 'TRUE' -and $d['App']) {
            [pscustomobject]@{ Id = $n; App = [Environment]::ExpandEnvironmentVariables($d['App']); Nombre = "$($d['Name'])" }
        }
    })
}

# Políticas de navegador (lo que hace que diga "Administrado por tu organización")
$PoliticasNav = @(
    @{ N = 'Chrome'; K = @('HKLM:\SOFTWARE\Policies\Google\Chrome', 'HKCU:\SOFTWARE\Policies\Google\Chrome') }
    @{ N = 'Edge';   K = @('HKLM:\SOFTWARE\Policies\Microsoft\Edge', 'HKCU:\SOFTWARE\Policies\Microsoft\Edge') }
    @{ N = 'Brave';  K = @('HKLM:\SOFTWARE\Policies\BraveSoftware\Brave', 'HKCU:\SOFTWARE\Policies\BraveSoftware\Brave') }
)
$TiendasExt = '(?i)clients2\.google\.com/service/update2/crx|edge\.microsoft\.com/extensionwebstorebase'

if ($Modo -eq 'Analizar') {
    $pasos = 6
    # ===================== 1. Antivirus y amenazas =====================
    Paso 'Revisando Defender y las amenazas que encontró' $pasos
    $mp = $null; try { $mp = Get-MpComputerStatus -ErrorAction Stop } catch {}
    $pref = $null; try { $pref = Get-MpPreference -ErrorAction Stop } catch {}
    $otroAv = @(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue | Where-Object { $_.displayName -notmatch 'Defender' })
    $defenderActivo = $mp -and -not $otroAv.Count
    if ($otroAv.Count) {
        Add-Item -Id 'info:av' -Grupo 'Antivirus' -Titulo "Antivirus instalado: $(($otroAv | ForEach-Object { $_.displayName }) -join ', ')" -Detalle 'Con otro antivirus activo, Defender queda en pausa: es normal. Tené uno solo.' -Marcado $false
    } elseif ($mp) {
        if (-not $mp.RealTimeProtectionEnabled) { Add-Item -Id 'rt_on' -Grupo 'Antivirus' -Titulo 'Activar la protección en tiempo real' -Detalle 'Está apagada: los archivos no se revisan al abrirlos o descargarlos.' -Marcado $true }
        $horas = [math]::Round(((Get-Date) - $mp.AntivirusSignatureLastUpdated).TotalHours)
        if ($horas -ge 24) { Add-Item -Id 'firmas' -Grupo 'Antivirus' -Titulo 'Actualizar la lista de virus de Defender' -Detalle "La última actualización fue hace $horas horas. Con la lista vieja, Defender no reconoce los virus nuevos." -Marcado $true }
        if ($pref -and $pref.PUAProtection -ne 1) { Add-Item -Id 'pua_on' -Grupo 'Antivirus' -Titulo 'Bloquear programas no deseados' -Detalle 'Defender frena los instaladores que meten publicidad, barras de búsqueda o "optimizadores" truchos. En muchas PCs viene apagado.' -Marcado $true }
        if ($pref -and $pref.EnableControlledFolderAccess -ne 1) { Add-Item -Id 'cfa_on' -Grupo 'Antivirus' -Titulo 'Protección contra ransomware (acceso controlado a carpetas)' -Detalle 'Solo los programas confiables pueden cambiar Documentos, Imágenes, Escritorio y otras carpetas tuyas, así un virus no puede cifrarlas. A veces frena a un programa normal: Windows te avisa y lo podés permitir.' -Marcado $false }
        if (-not $mp.IsTamperProtected) { Add-Item -Id 'link:tamper' -Grupo 'Antivirus' -Titulo 'Protección contra alteraciones apagada' -Detalle 'Evita que un virus apague Defender. Windows solo deja activarla a mano: Seguridad de Windows > Protección antivirus > Administrar la configuración.' -Url 'windowsdefender://threatsettings' -Marcado $false }
    }

    # Amenazas de los últimos 90 días y sus rastros
    $detecciones = @()
    try { $detecciones = @(Get-MpThreatDetection -ErrorAction Stop | Where-Object { $_.InitialDetectionTime -gt (Get-Date).AddDays(-90) }) } catch {}
    $catalogo = @{}
    try { foreach ($t in @(Get-MpThreat -ErrorAction Stop)) { $catalogo["$($t.ThreatID)"] = $t } } catch {}
    $permitidas = @{}
    if ($pref -and $pref.ThreatIDDefaultAction_Ids) {
        for ($i = 0; $i -lt @($pref.ThreatIDDefaultAction_Ids).Count; $i++) { if (@($pref.ThreatIDDefaultAction_Actions)[$i] -eq 6) { $permitidas["$(@($pref.ThreatIDDefaultAction_Ids)[$i])"] = $true } }
    }
    $hayActivas = $false
    foreach ($g in @($detecciones | Group-Object ThreatID)) {
        $ultima = @($g.Group | Sort-Object InitialDetectionTime -Descending)[0]
        $info = $catalogo["$($g.Name)"]
        $nombre = if ($info -and $info.ThreatName) { "$($info.ThreatName)" } else { "Amenaza $($g.Name)" }
        $estadoId = [int]$ultima.ThreatStatusID
        $estado = if ($EstadosAmenaza.ContainsKey($estadoId)) { $EstadosAmenaza[$estadoId] } else { 'estado desconocido' }
        $activa = ($info -and $info.IsActive) -or $estadoId -in 1, 102, 103, 105, 107
        $permitida = $estadoId -eq 5 -or $permitidas.ContainsKey("$($g.Name)")
        if ($activa) { $hayActivas = $true }
        $veces = if ($g.Count -gt 1) { " · la detectó $($g.Count) veces" } else { '' }
        $txtEstado = if ($activa) { 'Defender no la terminó de sacar.' } elseif ($permitida) { 'Está permitida: Defender la deja funcionar.' } else { "Defender la dejó $estado." }
        Add-Item -Id "info:amenaza:$($g.Name)" -Grupo 'Amenazas que encontró Defender (últimos 90 días)' -Titulo ("{0} · {1:dd/MM/yyyy}" -f $nombre, $ultima.InitialDetectionTime) -Detalle "$txtEstado$veces" -Marcado $false
        if ($permitida) { Add-Item -Id "amen_permitida:$($g.Name)" -Grupo 'Amenazas que encontró Defender (últimos 90 días)' -Titulo "Dejar de permitir $nombre" -Detalle 'Alguien le dijo a Defender que la deje pasar. Si fuiste vos a propósito (por ejemplo, con un programa "crackeado"), dejala; si no, marcala y Defender la vuelve a bloquear.' -Marcado $false }
        # Rastros: archivos y carpetas que nombra la detección
        $rutas = @(foreach ($d in $g.Group) { foreach ($r in @($d.Resources)) { if ("$r" -match '^(?:file|containerfile|startup):_(.+?)(?:->.*)?$') { $matches[1] } } }) | Select-Object -Unique
        foreach ($ruta in $rutas) {
            $RastrosRutas.Add([pscustomobject]@{ Ruta = $ruta.ToLower(); Amenaza = $nombre })
            $carpeta = Split-Path $ruta -Parent
            if (Test-Path -LiteralPath $ruta) {
                Add-Item -Id "info:rastro:$ruta" -Grupo 'Rastros de esas amenazas' -Titulo "El archivo sigue en el disco: $(Split-Path $ruta -Leaf)" -Detalle "$ruta · Revisalo: si no lo necesitás, borralo. Si es tuyo y Defender se equivocó, no pasa nada." -Url $ruta -Marcado $false
            }
            $raiz = $carpeta -match '(?i)^[a-z]:\\(users\\[^\\]+\\(appdata\\(local|roaming|locallow)|downloads|descargas|desktop|documents)|programdata|windows\\temp|users\\public)$' -or $carpeta -match '(?i)\\temp$'
            if ($carpeta -and -not $raiz -and $carpeta -match '(?i)\\(appdata|programdata)\\' -and (Test-Path -LiteralPath $carpeta)) {
                $RastrosRutas.Add([pscustomobject]@{ Ruta = $carpeta.ToLower() + '\'; Amenaza = $nombre })
                $n = @(Get-ChildItem -LiteralPath $carpeta -File -Recurse -Force -ErrorAction SilentlyContinue).Count
                Add-Item -Id "info:rastrodir:$carpeta" -Grupo 'Rastros de esas amenazas' -Titulo "La carpeta de la amenaza sigue ahí ($(Plural $n 'archivo' 'archivos'))" -Detalle "$carpeta · Suele ser lo que deja un programa infectado o un virus. Revisala y borrala si no la reconocés." -Url $carpeta -Marcado $false
            }
        }
    }
    if ($hayActivas) { Add-Item -Id 'amen_quitar' -Grupo 'Amenazas que encontró Defender (últimos 90 días)' -Titulo 'Terminar de quitar las amenazas que siguen activas' -Detalle 'Le pide a Defender que saque lo que quedó a medias.' -Marcado $true }
    # Exclusiones
    if ($pref) {
        foreach ($e in @($pref.ExclusionPath | Where-Object { $_ -and $_ -notmatch 'N/A' })) { Add-Item -Id "excl_ruta:$e" -Grupo 'Exclusiones del antivirus (Defender no revisa esto)' -Titulo $e -Detalle 'Marcalo para que Defender vuelva a revisarlo. Dejalo si lo agregaste vos a propósito (por ejemplo, un juego).' -Marcado ($e -match $RutasRaras -or $e -match '^(?i)[a-z]:\\?$') }
        foreach ($e in @($pref.ExclusionProcess | Where-Object { $_ -and $_ -notmatch 'N/A' })) { Add-Item -Id "excl_proc:$e" -Grupo 'Exclusiones del antivirus (Defender no revisa esto)' -Titulo "Programa: $e" -Detalle 'Marcalo para quitar la exclusión.' -Marcado $false }
        foreach ($e in @($pref.ExclusionExtension | Where-Object { $_ -and $_ -notmatch 'N/A' })) { Add-Item -Id "excl_ext:$e" -Grupo 'Exclusiones del antivirus (Defender no revisa esto)' -Titulo "Tipo de archivo: $e" -Detalle 'Excluir un tipo de archivo entero es riesgoso. Marcalo para quitarla.' -Marcado $true }
    }

    # ===================== 2. Quién puede entrar a la PC =====================
    Paso 'Revisando quién puede entrar a la PC' $pasos
    $programas = @(Get-ProgramasInstalados)
    $remotos = @($programas | Where-Object { $_.Nombre -match $RemotoNombres })
    $procs = @(Get-Process -ErrorAction SilentlyContinue)
    $servicios = @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue)
    foreach ($p in $remotos) {
        $clave = if ($p.Nombre -match $RemotoNombres) { $matches[1] } else { ($p.Nombre -split '\s+')[0] }
        $abierto = [bool]($procs | Where-Object { $_.Name -match [regex]::Escape($clave) -or ($p.Ubicacion -and "$($_.Path)" -like "$($p.Ubicacion)\*") })
        $solo = [bool]($servicios | Where-Object { $_.StartMode -eq 'Auto' -and ($_.DisplayName -match [regex]::Escape($clave) -or ($p.Ubicacion -and "$($_.PathName)" -like "*$($p.Ubicacion)*")) })
        $estado = @(); if ($abierto) { $estado += 'está abierto ahora' }; if ($solo) { $estado += 'arranca solo con Windows' }
        $txtEstado = if ($estado.Count) { ' Hoy ' + ($estado -join ' y ') + '.' } else { '' }
        Add-Item -Id "remoto:$($p.Clave)" -Grupo 'Acceso remoto a tu PC' -Titulo "Desinstalar $($p.Nombre)" -Detalle "Sirve para que otra persona controle tu PC desde lejos.$txtEstado Si no lo instalaste vos o ya no lo usás, desinstalalo: es lo que usan los que llaman haciéndose pasar por soporte técnico o por el banco." -Marcado $false
    }
    foreach ($pr in @($procs | Where-Object { $_.Name -match $RemotoProcesos -and $_.Path })) {
        $instalado = [bool]($remotos | Where-Object { $_.Ubicacion -and $pr.Path -like "$($_.Ubicacion)\*" })
        if ($instalado -or "$($pr.Path)" -match '(?i)\\Program Files') { continue }
        Add-Item -Id "info:remotoport:$($pr.Path)" -Grupo 'Acceso remoto a tu PC' -Titulo "$($pr.Name) está abierto sin instalar" -Detalle "Lo abrieron directo desde $($pr.Path). Si no lo abriste vos, cerralo ya y borrá el archivo." -Url $pr.Path -Marcado $false
    }
    $ra = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance' -ErrorAction SilentlyContinue
    if ($ra -and $ra.fAllowToGetHelp -eq 1) { Add-Item -Id 'asist_off' -Grupo 'Acceso remoto a tu PC' -Titulo 'Desactivar la Asistencia remota de Windows' -Detalle 'Deja que alguien controle la PC si le mandás una invitación. Casi nadie la usa y es una de las formas en que entran los estafadores.' -Marcado $true }
    $rdp = (Get-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -ErrorAction SilentlyContinue).fDenyTSConnections
    if ($rdp -eq 0) { Add-Item -Id 'rdp_off' -Grupo 'Acceso remoto a tu PC' -Titulo 'Desactivar el escritorio remoto' -Detalle 'Está activado: permite conectarse a esta PC desde otra. Desactivalo si no lo usás.' -Marcado $false }
    # Cuentas
    $yo = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $usuarios = @(); try { $usuarios = @(Get-LocalUser -ErrorAction Stop) } catch {}
    foreach ($u in $usuarios) {
        if (-not $u.Enabled -or "$($u.SID)" -eq $yo) { continue }
        if ("$($u.SID)" -like '*-501') { Add-Item -Id 'invitado_off' -Grupo 'Cuentas de Windows' -Titulo 'Desactivar la cuenta Invitado' -Detalle 'Está activada: cualquiera puede usar la PC sin contraseña.' -Marcado $true }
        elseif ("$($u.SID)" -like '*-500') { Add-Item -Id 'admin_off' -Grupo 'Cuentas de Windows' -Titulo 'Desactivar la cuenta "Administrador" oculta' -Detalle 'Windows la trae apagada. Si está activada y no la usás, alguien la pudo haber prendido para entrar con todos los permisos.' -Marcado $true }
    }
    try {
        foreach ($m in @(Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction Stop)) {
            if ($m.ObjectClass -ne 'User' -or "$($m.SID)" -eq $yo -or "$($m.SID)" -like '*-500') { continue }
            $u = $usuarios | Where-Object { "$($_.SID)" -eq "$($m.SID)" } | Select-Object -First 1
            if ($u -and -not $u.Enabled) { continue }
            $nom = ("$($m.Name)" -split '\\')[-1]
            $creada = if ($u -and $u.LastLogon) { " Último inicio de sesión: $($u.LastLogon.ToString('dd/MM/yyyy'))." } else { '' }
            Add-Item -Id "info:admin:$($m.SID)" -Grupo 'Cuentas de Windows' -Titulo "Otra cuenta de administrador: $nom" -Detalle "Puede instalar programas y cambiar todo en la PC.$creada Si es de alguien de tu casa, está bien. Si no la reconocés, puede haberla creado un virus o alguien que entró a la PC: borrala desde Configuración." -Url 'ms-settings:otherusers' -Marcado $false
        }
    } catch {}

    # ===================== 3. Red =====================
    Paso 'Revisando la red' $pasos
    $compartidas = @(); try { $compartidas = @(Get-SmbShare -ErrorAction Stop | Where-Object { $_.Name -notmatch '\$$' }) } catch {}
    foreach ($s in $compartidas) {
        Add-Item -Id "share_off:$($s.Name)" -Grupo 'Red' -Titulo "Dejar de compartir la carpeta «$($s.Name)»" -Detalle "Carpeta: $($s.Path). La puede ver cualquiera en tu misma red (la facu, un bar, otro Wi-Fi). Dejar de compartirla no borra nada. Si la compartís a propósito, dejala." -Marcado $false
    }
    try { if ((Get-SmbServerConfiguration -ErrorAction Stop).EnableSMB1Protocol) { Add-Item -Id 'smb1_off' -Grupo 'Red' -Titulo 'Desactivar SMBv1' -Detalle 'Es una forma vieja de compartir archivos, sin seguridad, que usaron virus como WannaCry para pasar de una PC a otra. Windows ya no la necesita.' -Marcado $true } } catch {}
    $wifi = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and ("$($_.PhysicalMediaType)" -match '802\.11' -or "$($_.InterfaceDescription)" -match '(?i)wi-?fi|wireless|wlan') })
    foreach ($perfil in @(Get-NetConnectionProfile -ErrorAction SilentlyContinue | Where-Object { $_.NetworkCategory -eq 'Private' -and $_.InterfaceIndex -in @($wifi.ifIndex) })) {
        Add-Item -Id "red_publica:$($perfil.InterfaceIndex)" -Grupo 'Red' -Titulo "Poner el Wi-Fi «$($perfil.Name)» como red pública" -Detalle 'Hoy está como "privada": tu PC se deja ver por los demás conectados. Si es tu casa, dejala así. Si es la facu, un bar o un lugar público, marcalo.' -Marcado $false
    }
    foreach ($ad in @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })) {
        $ns = "$((Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($ad.InterfaceGuid)" -ErrorAction SilentlyContinue).NameServer)".Trim()
        if (-not $ns) { continue }
        $raros = @($ns -split '[,\s]+' | Where-Object { $_ -and -not $DnsConocidos.ContainsKey($_) })
        if ($raros.Count) {
            Add-Item -Id "dns_auto:$($ad.ifIndex)" -Grupo 'Red' -Titulo "Volver al DNS automático en «$($ad.Name)»" -Detalle ("Alguien puso a mano el DNS {0}. El DNS traduce los nombres de las páginas: si no lo cambiaste vos ni tu trabajo, puede ser un virus que te manda a páginas falsas (por ejemplo, un banco trucho)." -f ($raros -join ', ')) -Marcado $false
        }
    }
    $porApp = @{}
    foreach ($r in (Get-ReglasEntrada)) {
        $app = $r.App
        if ($porApp.ContainsKey($app.ToLower())) { continue }
        if (-not (Test-Path -LiteralPath $app)) { continue }
        $motivo = ''
        $am = Find-Rastro $app
        if ($am) { $motivo = "Es un rastro de la amenaza $am." }
        elseif ($app -match $RutasRaras) { $motivo = 'El programa está en una carpeta temporal o de descargas.' }
        elseif ($app -match '(?i)\\appdata\\' -and (Get-AuthenticodeSignature -LiteralPath $app).Status -ne 'Valid') { $motivo = 'El programa está en AppData y no tiene firma digital.' }
        if (-not $motivo) { continue }
        $porApp[$app.ToLower()] = $true
        Add-Item -Id "fw_app:$app" -Grupo 'Red' -Titulo "Quitar el permiso de entrada a $(Split-Path $app -Leaf)" -Detalle "$motivo Tiene permiso en el firewall para recibir conexiones desde afuera: $app" -Marcado ([bool]$am)
    }

    # ===================== 4. Escondites de virus =====================
    Paso 'Buscando dónde se esconden los virus' $pasos
    $claves = @(
        @{ K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; Once = $false }, @{ K = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'; Once = $false }
        @{ K = 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Once = $false }, @{ K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce'; Once = $true }
        @{ K = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\RunOnce'; Once = $true }
    )
    foreach ($c in $claves) {
        $it = Get-Item $c.K -ErrorAction SilentlyContinue
        if (-not $it) { continue }
        foreach ($n in $it.GetValueNames()) {
            if (-not $n) { continue }
            $cmd = "$($it.GetValue($n))"
            $motivo = if ($c.Once) { Get-Sospecha $cmd -SinRutas } else { Get-Sospecha $cmd }
            if (-not $motivo) { continue }
            $grave = $motivo -notmatch 'carpeta temporal'
            Add-Item -Id "run_sosp:$($c.K)|$n" -Grupo 'Escondites de virus' -Titulo "Algo que arranca solo: $n" -Detalle "$motivo. Comando: $cmd" -Marcado $grave
        }
    }
    foreach ($t in @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.State -ne 'Disabled' })) {
        foreach ($ac in @($t.Actions)) {
            if (-not $ac.Execute) { continue }
            $cmd = ('"{0}" {1}' -f "$($ac.Execute)".Trim('"'), "$($ac.Arguments)").Trim()
            $motivo = Get-Sospecha $cmd
            if (-not $motivo) { continue }
            $grave = $motivo -notmatch 'carpeta temporal'
            Add-Item -Id "tarea_sosp:$($t.TaskPath)|$($t.TaskName)" -Grupo 'Escondites de virus' -Titulo "Tarea programada sospechosa: $($t.TaskName)" -Detalle "$motivo. Se desactiva (no se borra) y queda una copia. Comando: $cmd" -Marcado $grave
            break
        }
    }
    foreach ($s in $servicios) {
        if ($s.StartMode -eq 'Disabled' -or -not $s.PathName) { continue }
        $motivo = Get-Sospecha "$($s.PathName)"
        if (-not $motivo) { continue }
        Add-Item -Id "svc_sosp:$($s.Name)" -Grupo 'Escondites de virus' -Titulo "Servicio sospechoso: $($s.DisplayName)" -Detalle "$motivo. Se desactiva (no se borra) y queda una copia. Programa: $($s.PathName)" -Marcado ($motivo -match 'amenaza')
    }
    foreach ($s in @(Get-CimInstance Win32_StartupCommand -ErrorAction SilentlyContinue)) {
        $exe = Get-ExeDe "$($s.Command)"
        if ($exe -match '(?i)\\AppData\\|\\Temp\\|\\ProgramData\\|\\Users\\Public\\' -and (Test-Path -LiteralPath $exe)) {
            if ((Get-AuthenticodeSignature -LiteralPath $exe).Status -ne 'Valid') { Add-Item -Id "info:sinfirma:$exe" -Grupo 'Escondites de virus' -Titulo "Programa sin firma que arranca solo: $($s.Name)" -Detalle "$exe · No tiene firma digital, así que no se sabe quién lo hizo. Si no lo reconocés, desactivalo desde Optimizar." -Url $exe -Marcado $false }
        }
    }
    # Registro: inicio de sesión de Windows
    $wl = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon' -ErrorAction SilentlyContinue
    if ($wl -and "$($wl.Shell)".Trim() -and "$($wl.Shell)".Trim() -notmatch '^(?i)explorer(\.exe)?$') { Add-Item -Id 'winlogon_shell' -Grupo 'Escondites de virus' -Titulo 'Windows abre otro programa en lugar del escritorio' -Detalle "Al iniciar sesión, Windows tiene que abrir explorer.exe y hoy abre: $($wl.Shell). Lo hacen algunos virus. Se vuelve a poner explorer.exe." -Marcado $true }
    $ui = "$($wl.Userinit)".Trim().TrimEnd(',').Trim()
    if ($ui -and $ui -notmatch '^(?i)([a-z]:\\windows\\system32\\)?userinit(\.exe)?$') { Add-Item -Id 'winlogon_userinit' -Grupo 'Escondites de virus' -Titulo 'Algo se agregó al inicio de sesión de Windows' -Detalle "Al iniciar sesión tiene que correr solo userinit.exe y hoy corre: $($wl.Userinit). Es un escondite típico de virus. Se vuelve a dejar como viene." -Marcado $true }
    $wlu = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Winlogon' -ErrorAction SilentlyContinue
    if ($wlu -and "$($wlu.Shell)".Trim()) { Add-Item -Id 'winlogon_shell_hkcu' -Grupo 'Escondites de virus' -Titulo 'Tu usuario abre otro programa en lugar del escritorio' -Detalle "Hay un reemplazo del escritorio solo para tu usuario: $($wlu.Shell). Windows no lo usa normalmente. Se quita." -Marcado $true }
    # Programas "reemplazados" al abrirlos (en Windows de 64 bits las dos claves son la misma: no repetir)
    $vistosIfeo = @{}
    foreach ($base in 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Image File Execution Options') {
        foreach ($k in @(Get-ChildItem $base -ErrorAction SilentlyContinue)) {
            $dbg = "$((Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue).Debugger)".Trim()
            if (-not $dbg) { continue }
            $llaveIfeo = "$($k.PSChildName)|$dbg".ToLower()
            if ($vistosIfeo.ContainsKey($llaveIfeo)) { continue }
            $vistosIfeo[$llaveIfeo] = $true
            $legit = $dbg -match '(?i)procexp|vsjitdebugger|windbg|devenv'
            $nota = if ($legit) { ' Parece una herramienta conocida (Process Explorer o un depurador): si la pusiste vos, dejala.' } else { ' Los virus lo usan para que no puedas abrir el Administrador de tareas o el antivirus.' }
            Add-Item -Id "ifeo:$($k.PSPath -replace '^Microsoft\.PowerShell\.Core\\Registry::', '')" -Grupo 'Escondites de virus' -Titulo "Al abrir $($k.PSChildName), Windows abre otra cosa" -Detalle "Se reemplaza por: $dbg.$nota" -Marcado (-not $legit)
        }
    }
    foreach ($w in @(@{ K = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Windows'; N = '64' }, @{ K = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Windows'; N = '32' })) {
        $v = Get-ItemProperty $w.K -ErrorAction SilentlyContinue
        if ($v -and $v.LoadAppInit_DLLs -eq 1 -and "$($v.AppInit_DLLs)".Trim()) { Add-Item -Id "appinit:$($w.N)" -Grupo 'Escondites de virus' -Titulo "Una DLL se mete en todos los programas ($($w.N) bits)" -Detalle "AppInit_DLLs: $($v.AppInit_DLLs). Windows lo tiene desactivado por defecto; lo usan virus y programas espía. Se apaga (la DLL no se borra)." -Marcado $true }
    }

    # ===================== 5. Protecciones de Windows =====================
    Paso 'Revisando las protecciones de Windows' $pasos
    $fwOff = @(Get-NetFirewallProfile -ErrorAction SilentlyContinue | Where-Object { -not $_.Enabled })
    if ($fwOff.Count) { Add-Item -Id 'firewall_on' -Grupo 'Protecciones de Windows' -Titulo 'Activar el firewall' -Detalle ("Apagado en: {0}." -f (($fwOff | ForEach-Object { $_.Name }) -join ', ')) -Marcado $true }
    $sys = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -ErrorAction SilentlyContinue
    if ($sys.EnableLUA -ne 1) { Add-Item -Id 'uac_on' -Grupo 'Protecciones de Windows' -Titulo 'Activar el Control de cuentas de usuario' -Detalle 'Está apagado: cualquier programa puede cambiar el sistema sin pedir permiso. Requiere reiniciar.' -Marcado $true }
    elseif ($sys.ConsentPromptBehaviorAdmin -eq 0) { Add-Item -Id 'uac_avisar' -Grupo 'Protecciones de Windows' -Titulo 'Volver a pedir confirmación en el Control de cuentas' -Detalle 'Está configurado para no avisar nunca: un programa puede tomar permisos de administrador sin que te enteres.' -Marcado $true }
    $ss = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' -ErrorAction SilentlyContinue).SmartScreenEnabled
    if ($ss -eq 'Off') { Add-Item -Id 'smartscreen_on' -Grupo 'Protecciones de Windows' -Titulo 'Activar SmartScreen' -Detalle 'Avisa antes de abrir programas descargados desconocidos.' -Marcado $true }
    $ocultas = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -ErrorAction SilentlyContinue).HideFileExt
    if ($ocultas -ne 0) { Add-Item -Id 'extensiones' -Grupo 'Protecciones de Windows' -Titulo 'Mostrar la extensión de los archivos' -Detalle 'Windows esconde el final del nombre (.pdf, .exe). Así, un virus llamado "factura.pdf.exe" aparece como "factura.pdf". Con esto ves el nombre completo. Se nota al abrir una carpeta nueva.' -Marcado $true }
    $build = 0; try { $build = [int](Get-CimInstance Win32_OperatingSystem).BuildNumber } catch {}
    $lsa = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' -ErrorAction SilentlyContinue).RunAsPPL
    if ($build -ge 22621 -and $lsa -notin 1, 2) { Add-Item -Id 'lsa_on' -Grupo 'Protecciones de Windows' -Titulo 'Activar la protección LSA' -Detalle 'Protege las contraseñas guardadas en memoria para que un virus no las pueda robar. Hace falta reiniciar. En casos raros algún programa viejo de lector de huellas o de tarjetas deja de andar; se vuelve atrás desde Seguridad de Windows > Seguridad del dispositivo.' -Marcado $false }
    try {
        $dg = Get-CimInstance -Namespace 'root\Microsoft\Windows\DeviceGuard' -ClassName Win32_DeviceGuard -ErrorAction Stop
        if ($dg -and 2 -notin @($dg.SecurityServicesRunning) -and 1 -in @($dg.AvailableSecurityProperties)) {
            Add-Item -Id 'link:hvci' -Grupo 'Protecciones de Windows' -Titulo 'Integridad de memoria apagada' -Detalle 'Impide que un virus se meta en el corazón de Windows haciéndose pasar por un driver. Se activa en Seguridad de Windows > Seguridad del dispositivo > Aislamiento del núcleo (y pide reiniciar). Si Windows no te deja, es porque algún driver no es compatible: no pasa nada.' -Url 'windowsdefender://coreisolation' -Marcado $false
        }
    } catch {}
    $sb = $null; try { $sb = Confirm-SecureBootUEFI -ErrorAction Stop } catch {}
    if ($sb -eq $false) { Add-Item -Id 'info:secureboot' -Grupo 'Protecciones de Windows' -Titulo 'Arranque seguro (Secure Boot) apagado' -Detalle 'Protege contra virus que arrancan antes que Windows. Se activa en el BIOS; McKay System no toca el BIOS.' -Marcado $false }
    try {
        $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop
        if ("$($bl.VolumeStatus)" -ne 'FullyDecrypted') { Add-Item -Id 'link:bitlocker' -Grupo 'Protecciones de Windows' -Titulo 'El disco está cifrado con BitLocker' -Detalle 'Asegurate de tener guardada la clave de recuperación: sin ella podés perder tus archivos si algo falla.' -Url 'https://aka.ms/myrecoverykey' -Marcado $false }
    } catch {}
    $ultimoParche = @(Get-HotFix -ErrorAction SilentlyContinue | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending)[0]
    if ($ultimoParche) {
        $dias = [math]::Floor(((Get-Date) - [datetime]$ultimoParche.InstalledOn).TotalDays)
        if ($dias -ge 60) { Add-Item -Id 'link:parches' -Grupo 'Protecciones de Windows' -Titulo "Hace $dias días que Windows no instala parches" -Detalle 'Microsoft saca arreglos de seguridad todos los meses. Abrí Windows Update y fijate qué lo frena.' -Url 'ms-settings:windowsupdate' -Marcado $false }
    }

    # ===================== 6. Navegador, Office y cambios sospechosos =====================
    Paso 'Revisando el navegador, Office y cambios sospechosos' $pasos
    foreach ($nav in $PoliticasNav) {
        foreach ($k in $nav.K) {
            if (-not (Test-Path $k)) { continue }
            $fl = Get-Item (Join-Path $k 'ExtensionInstallForcelist') -ErrorAction SilentlyContinue
            if ($fl) {
                foreach ($n in $fl.GetValueNames()) {
                    $v = "$($fl.GetValue($n))"
                    $deTienda = $v -match $TiendasExt
                    $idExt = ($v -split ';')[0]
                    Add-Item -Id "pol:$k\ExtensionInstallForcelist|$n" -Grupo 'Navegador y Office' -Titulo "$($nav.N) instala a la fuerza una extensión ($idExt)" -Detalle $(if ($deTienda) { 'Viene de la tienda oficial. Si no es de tu trabajo o tu escuela, la puso un programa: es lo que hace que diga "Administrado por tu organización".' } else { "Viene de afuera de la tienda oficial ($(($v -split ';', 2)[1])). Es típico de los programas que secuestran el navegador." }) -Marcado (-not $deTienda)
                }
            }
            $vals = Get-ItemProperty $k -ErrorAction SilentlyContinue
            foreach ($n in 'HomepageLocation', 'NewTabPageLocation', 'DefaultSearchProviderSearchURL', 'DefaultSearchProviderName') {
                $v = "$($vals.$n)".Trim()
                if (-not $v -or $n -match $PoliticasPropias) { continue }
                $que = switch ($n) { 'HomepageLocation' { 'la página de inicio' } 'NewTabPageLocation' { 'la página de pestaña nueva' } default { 'el buscador' } }
                Add-Item -Id "pol:$k|$n" -Grupo 'Navegador y Office' -Titulo "$($nav.N) tiene $que puesta a la fuerza" -Detalle "Valor: $v. No se puede cambiar desde el navegador. Si no es de tu trabajo o tu escuela, lo puso un programa que secuestra el navegador." -Marcado $false
            }
            $rs = Get-Item (Join-Path $k 'RestoreOnStartupURLs') -ErrorAction SilentlyContinue
            if ($rs -and $rs.GetValueNames().Count) {
                Add-Item -Id "pol:$k\RestoreOnStartupURLs|*" -Grupo 'Navegador y Office' -Titulo "$($nav.N) abre páginas a la fuerza al iniciar" -Detalle ("Abre: {0}. Si no lo configuró tu trabajo o tu escuela, lo puso un programa." -f ((@($rs.GetValueNames()) | ForEach-Object { $rs.GetValue($_) }) -join ', ')) -Marcado $false
            }
        }
    }
    foreach ($base in 'HKCU:\Software\Microsoft\Office', 'HKCU:\Software\Policies\Microsoft\Office') {
        foreach ($ver in @(Get-ChildItem $base -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d+\.\d+$' })) {
            foreach ($app in 'Word', 'Excel', 'PowerPoint') {
                $k = Join-Path $ver.PSPath "$app\Security"
                if ((Get-ItemProperty $k -ErrorAction SilentlyContinue).VBAWarnings -eq 1) {
                    Add-Item -Id "macros:$($k -replace '^Microsoft\.PowerShell\.Core\\Registry::', 'Registry::')" -Grupo 'Navegador y Office' -Titulo "$app ejecuta todas las macros sin preguntar" -Detalle 'Un Word o Excel que te mandan por mail puede infectar la PC apenas lo abrís. Se vuelve a la opción normal: Office las bloquea y te avisa.' -Marcado $true
                }
            }
        }
    }
    $hosts = @(Get-Content "$env:windir\System32\drivers\etc\hosts" -ErrorAction SilentlyContinue | Where-Object { $_ -match '^\s*[^#\s]' -and $_ -notmatch '^\s*(127\.0\.0\.1|::1)\s+localhost\s*$' })
    if ($hosts.Count) { Add-Item -Id 'link:hosts' -Grupo 'Navegador y Office' -Titulo "El archivo hosts tiene $(Plural $hosts.Count 'entrada agregada' 'entradas agregadas')" -Detalle ((($hosts | Select-Object -First 3) -join ' · ') + '. Sirve para mandar una página a otra dirección: lo usan algunos virus y también programas para bloquear publicidad.') -Url "$env:windir\System32\drivers\etc\hosts" -Marcado $false }
    $ie = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    if ($ie.ProxyEnable -eq 1 -or $ie.AutoConfigURL) { Add-Item -Id 'proxy_off' -Grupo 'Navegador y Office' -Titulo 'Quitar el proxy configurado' -Detalle ("Proxy: {0} {1}. Si no lo pusiste vos ni tu trabajo, puede ser un virus que espía la navegación." -f $ie.ProxyServer, $ie.AutoConfigURL) -Marcado $false }
    foreach ($x in (Get-Extensiones)) {
        $todo = [bool](@($x.Permisos) | Where-Object { "$_" -match '<all_urls>|^\*://\*/\*|^https?://\*/\*' })
        $det = if ($todo) { 'Puede leer y cambiar todas las páginas que visitás. Dejala solo si la reconocés y la usás.' } else { 'Permisos limitados.' }
        Add-Item -Id 'info:ext' -Grupo 'Extensiones de los navegadores (se quitan desde el navegador)' -Titulo "$($x.Nombre) ($($x.Navegador))" -Detalle $det -Marcado $false
    }

    Publish-Items
    Write-TallerLog 'Seguridad' ("Análisis: {0}" -f (Plural $Items.Count 'ítem' 'ítems'))
    return
}

# ===================== EJECUTAR =====================
# Primero lo rápido; los desinstaladores (que abren su ventana) al final
$Orden = @('rt_on', 'pua_on', 'firmas', 'amen_quitar', 'amen_permitida', 'excl_ruta', 'excl_proc', 'excl_ext', 'firewall_on', 'uac_on', 'uac_avisar', 'smartscreen_on', 'extensiones',
    'asist_off', 'rdp_off', 'invitado_off', 'admin_off', 'smb1_off', 'share_off', 'red_publica', 'dns_auto', 'fw_app', 'run_sosp', 'tarea_sosp', 'svc_sosp',
    'winlogon_shell', 'winlogon_userinit', 'winlogon_shell_hkcu', 'ifeo', 'appinit', 'pol', 'macros', 'proxy_off', 'cfa_on', 'lsa_on', 'remoto')
$lista = @(foreach ($o in $Orden) { foreach ($id in $Ids) { if ((($id -split ':', 2)[0]) -eq $o) { $id } } })
$total = $lista.Count
$res = New-Object System.Collections.Generic.List[string]
$reinicio = $false
$script:PideReinicio = $false
# Cómo estaba cada ajuste antes de tocarlo (para el Historial de cambios)
function Get-AntesSeguridad { param([string]$Tipo, [string]$Dato)
    $kPol = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    switch ($Tipo) {
        'rt_on'   { $mp = Get-MpComputerStatus -ErrorAction Stop; return @(@{ Tipo = 'mp'; Param = 'DisableRealtimeMonitoring'; Valor = (-not $mp.RealTimeProtectionEnabled) }, 'Protección en tiempo real activada') }
        'pua_on'  { $pr = Get-MpPreference -ErrorAction Stop; return @(@{ Tipo = 'mp'; Param = 'PUAProtection'; Valor = [int]$pr.PUAProtection }, 'Bloqueo de programas no deseados activado') }
        'cfa_on'  { $pr = Get-MpPreference -ErrorAction Stop; return @(@{ Tipo = 'mp'; Param = 'EnableControlledFolderAccess'; Valor = [int]$pr.EnableControlledFolderAccess }, 'Protección contra ransomware activada') }
        'firewall_on' { return @(@{ Tipo = 'firewall'; Perfiles = @(Get-NetFirewallProfile -ErrorAction Stop | Where-Object { "$($_.Enabled)" -ne 'True' } | ForEach-Object { "$($_.Name)" }) }, 'Firewall activado') }
        'uac_on'  { return @((Get-RegAntes $kPol 'EnableLUA'), 'Control de cuentas activado') }
        'uac_avisar' { return @((Get-RegAntes $kPol 'ConsentPromptBehaviorAdmin'), 'Control de cuentas: avisa antes de cambios') }
        'smartscreen_on' { return @((Get-RegAntes 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' 'SmartScreenEnabled'), 'SmartScreen activado') }
        'extensiones' { return @((Get-RegAntes 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'HideFileExt'), 'Se muestran las extensiones de los archivos') }
        'asist_off' { return @((Get-RegAntes 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance' 'fAllowToGetHelp'), 'Asistencia remota desactivada') }
        'rdp_off' { return @((Get-RegAntes 'HKLM:\System\CurrentControlSet\Control\Terminal Server' 'fDenyTSConnections'), 'Escritorio remoto desactivado') }
        'invitado_off' { return @(@{ Tipo = 'usuario'; Sufijo = '-501' }, 'Cuenta Invitado desactivada') }
        'admin_off' { return @(@{ Tipo = 'usuario'; Sufijo = '-500' }, 'Cuenta Administrador oculta desactivada') }
        'smb1_off' { return @(@{ Tipo = 'smb1' }, 'SMBv1 desactivado') }
        'red_publica' { $np = Get-NetConnectionProfile -InterfaceIndex ([int]$Dato) -ErrorAction Stop | Select-Object -First 1; return @(@{ Tipo = 'redperfil'; Indice = [int]$Dato; Categoria = "$($np.NetworkCategory)" }, "Red $($np.Name) pasó a pública") }
        'macros' { return @((Get-RegAntes $Dato 'VBAWarnings'), 'Macros de Office bloqueadas otra vez') }
        'lsa_on' { return @((Get-RegAntes 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' 'RunAsPPL'), 'Protección LSA activada') }
    }
    return $null
}

foreach ($id in $lista) {
    $tipo, $dato = $id -split ':', 2
    $antes = $null; try { $antes = Get-AntesSeguridad $tipo $dato } catch {}
    try {
        switch ($tipo) {
            'rt_on' { Paso 'Activando la protección en tiempo real' $total; Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction Stop; $res.Add('Protección en tiempo real: activada.') }
            'pua_on' { Paso 'Activando el bloqueo de programas no deseados' $total; Set-MpPreference -PUAProtection Enabled -ErrorAction Stop; $res.Add('Bloqueo de programas no deseados: activado.') }
            'firmas' { Paso 'Actualizando la lista de virus de Defender' $total; Update-MpSignature -ErrorAction Stop; $res.Add('Lista de virus de Defender: actualizada.') }
            'amen_quitar' { Paso 'Pidiéndole a Defender que termine de quitar las amenazas' $total; Remove-MpThreat -ErrorAction Stop; $res.Add('Amenazas activas: Defender las quitó.') }
            'amen_permitida' { Paso "Dejando de permitir la amenaza $dato" $total; Remove-MpPreference -ThreatIDDefaultAction_Ids ([long]$dato) -ErrorAction Stop; $res.Add('Amenaza permitida: Defender la vuelve a bloquear.') }
            'excl_ruta' { Paso "Quitando exclusión: $dato" $total; Remove-MpPreference -ExclusionPath $dato -ErrorAction Stop; $res.Add("Exclusión quitada: $dato") }
            'excl_proc' { Paso "Quitando exclusión: $dato" $total; Remove-MpPreference -ExclusionProcess $dato -ErrorAction Stop; $res.Add("Exclusión quitada: $dato") }
            'excl_ext' { Paso "Quitando exclusión: $dato" $total; Remove-MpPreference -ExclusionExtension $dato -ErrorAction Stop; $res.Add("Exclusión quitada: $dato") }
            'firewall_on' { Paso 'Activando el firewall' $total; Set-NetFirewallProfile -Profile Domain, Public, Private -Enabled True -ErrorAction Stop; $res.Add('Firewall: activado.') }
            'uac_on' { Paso 'Activando el Control de cuentas' $total; Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name EnableLUA -Value 1 -ErrorAction Stop; $reinicio = $true; $res.Add('Control de cuentas: activado (falta reiniciar).') }
            'uac_avisar' { Paso 'Configurando el Control de cuentas' $total; Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name ConsentPromptBehaviorAdmin -Value 5 -ErrorAction Stop; $res.Add('Control de cuentas: vuelve a pedir confirmación.') }
            'smartscreen_on' { Paso 'Activando SmartScreen' $total; Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' -Name SmartScreenEnabled -Value 'Warn' -ErrorAction Stop; $res.Add('SmartScreen: activado.') }
            'extensiones' {
                Paso 'Mostrando la extensión de los archivos' $total
                Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name HideFileExt -Value 0 -Type DWord -ErrorAction Stop
                $res.Add('Extensiones de archivo: ahora se ven (se vuelve atrás en el Explorador: Ver > Mostrar > Extensiones de nombre de archivo).')
            }
            'asist_off' { Paso 'Desactivando la Asistencia remota' $total; Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance' -Name fAllowToGetHelp -Value 0 -Type DWord -ErrorAction Stop; $res.Add('Asistencia remota: desactivada.') }
            'rdp_off' { Paso 'Desactivando el escritorio remoto' $total; Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 1 -ErrorAction Stop; $res.Add('Escritorio remoto: desactivado.') }
            'invitado_off' { Paso 'Desactivando la cuenta Invitado' $total; Get-LocalUser | Where-Object { "$($_.SID)" -like '*-501' } | Disable-LocalUser -ErrorAction Stop; $res.Add('Cuenta Invitado: desactivada.') }
            'admin_off' { Paso 'Desactivando la cuenta Administrador oculta' $total; Get-LocalUser | Where-Object { "$($_.SID)" -like '*-500' } | Disable-LocalUser -ErrorAction Stop; $res.Add('Cuenta Administrador oculta: desactivada.') }
            'smb1_off' { Paso 'Desactivando SMBv1' $total; Set-SmbServerConfiguration -EnableSMB1Protocol $false -Force -ErrorAction Stop; $res.Add('SMBv1: desactivado.') }
            'share_off' {
                Paso "Dejando de compartir «$dato»" $total
                $s = Get-SmbShare -Name $dato -ErrorAction Stop
                Save-Respaldo 'carpetas_compartidas' ("{0} = {1}" -f $s.Name, $s.Path)
                Remove-SmbShare -Name $dato -Force -ErrorAction Stop
                $res.Add("Ya no se comparte: $dato (la carpeta sigue igual).")
            }
            'red_publica' { Paso 'Poniendo el Wi-Fi como red pública' $total; Set-NetConnectionProfile -InterfaceIndex ([int]$dato) -NetworkCategory Public -ErrorAction Stop; $res.Add('Wi-Fi: ahora es red pública.') }
            'dns_auto' {
                Paso 'Volviendo al DNS automático' $total
                $actual = @((Get-DnsClientServerAddress -InterfaceIndex ([int]$dato) -AddressFamily IPv4 -ErrorAction SilentlyContinue).ServerAddresses) -join ', '
                Save-Respaldo 'dns' "Adaptador $dato tenía: $actual"
                Set-DnsClientServerAddress -InterfaceIndex ([int]$dato) -ResetServerAddresses -ErrorAction Stop
                Clear-DnsClientCache -ErrorAction SilentlyContinue
                $res.Add("DNS: vuelve a ser automático (antes: $actual).")
            }
            'fw_app' {
                Paso "Quitando el permiso de entrada a $(Split-Path $dato -Leaf)" $total
                $reglas = @(Get-ReglasEntrada | Where-Object { $_.App -ieq $dato })
                $k = 'HKLM:\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\FirewallRules'
                foreach ($r in $reglas) { Save-Respaldo 'reglas_firewall' ("{0} = {1}" -f $r.Id, (Get-Item $k).GetValue($r.Id)); Remove-NetFirewallRule -Name $r.Id -ErrorAction Stop }
                $res.Add("Firewall: $(Split-Path $dato -Leaf) ya no puede recibir conexiones ($(Plural $reglas.Count 'regla' 'reglas')).")
            }
            'run_sosp' {
                $clave, $nombre = $dato -split '\|', 2
                Paso "Quitando del inicio: $nombre" $total
                Save-RespaldoReg $clave "inicio_$nombre"
                Remove-ItemProperty -Path $clave -Name $nombre -ErrorAction Stop
                $res.Add("Ya no arranca solo: $nombre (con copia de respaldo).")
            }
            'tarea_sosp' {
                $ruta, $nombre = $dato -split '\|', 2
                Paso "Desactivando la tarea: $nombre" $total
                if (-not (Test-Path $respaldo)) { New-Item -ItemType Directory -Path $respaldo -Force | Out-Null }
                Export-ScheduledTask -TaskPath $ruta -TaskName $nombre | Set-Content -Path (Join-Path $respaldo ((('tarea_' + $nombre) -replace '[^\w\.-]', '_') + '.xml')) -Encoding Unicode
                Disable-ScheduledTask -TaskPath $ruta -TaskName $nombre -ErrorAction Stop | Out-Null
                $res.Add("Tarea desactivada: $nombre (con copia de respaldo).")
            }
            'svc_sosp' {
                Paso "Desactivando el servicio: $dato" $total
                Save-RespaldoReg "HKLM:\SYSTEM\CurrentControlSet\Services\$dato" "servicio_$dato"
                Stop-Service -Name $dato -Force -ErrorAction SilentlyContinue
                Set-Service -Name $dato -StartupType Disabled -ErrorAction Stop
                $res.Add("Servicio desactivado: $dato (con copia de respaldo).")
            }
            'winlogon_shell' {
                Paso 'Volviendo a poner el escritorio de Windows' $total
                $k = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'; Save-RespaldoReg $k 'winlogon'
                Set-ItemProperty $k -Name Shell -Value 'explorer.exe' -ErrorAction Stop; $reinicio = $true
                $res.Add('Inicio de sesión: vuelve a abrir el escritorio de Windows.')
            }
            'winlogon_userinit' {
                Paso 'Arreglando el inicio de sesión de Windows' $total
                $k = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'; Save-RespaldoReg $k 'winlogon'
                Set-ItemProperty $k -Name Userinit -Value "$env:windir\system32\userinit.exe," -ErrorAction Stop; $reinicio = $true
                $res.Add('Inicio de sesión: quedó como viene con Windows.')
            }
            'winlogon_shell_hkcu' {
                Paso 'Quitando el reemplazo del escritorio de tu usuario' $total
                $k = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Winlogon'; Save-RespaldoReg $k 'winlogon_usuario'
                Remove-ItemProperty $k -Name Shell -ErrorAction Stop; $reinicio = $true
                $res.Add('Tu usuario vuelve a abrir el escritorio de Windows.')
            }
            'ifeo' {
                $prog = ($dato -split '\\')[-1]
                Paso "Quitando el reemplazo de $prog" $total
                Save-RespaldoReg "Registry::$dato" "reemplazo_$prog"
                Remove-ItemProperty -Path "Registry::$dato" -Name Debugger -ErrorAction Stop
                $res.Add("$prog vuelve a abrirse normal (con copia de respaldo).")
            }
            'appinit' {
                Paso 'Apagando las DLL que se meten en todos los programas' $total
                $k = if ($dato -eq '32') { 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Windows' } else { 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Windows' }
                Save-RespaldoReg $k "appinit_$dato"
                Set-ItemProperty $k -Name LoadAppInit_DLLs -Value 0 -Type DWord -ErrorAction Stop; $reinicio = $true
                $res.Add("AppInit_DLLs ($dato bits): apagado.")
            }
            'pol' {
                $clave, $nombre = $dato -split '\|', 2
                Paso 'Quitando una política forzada del navegador' $total
                Save-RespaldoReg $clave ('politica_' + ($clave -split '\\')[-1])
                if ($nombre -eq '*') { Remove-Item -Path $clave -Recurse -Force -ErrorAction Stop }
                else { Remove-ItemProperty -Path $clave -Name $nombre -ErrorAction Stop }
                $res.Add('Navegador: se quitó una política forzada (cerralo y abrilo de nuevo).')
            }
            'macros' { Paso 'Volviendo a bloquear las macros de Office' $total; Set-ItemProperty -Path $dato -Name VBAWarnings -Value 2 -Type DWord -ErrorAction Stop; $res.Add('Office: las macros vuelven a estar bloqueadas (te avisa cuando un archivo las trae).') }
            'proxy_off' {
                Paso 'Quitando el proxy' $total
                $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
                $ie = Get-ItemProperty $k
                Save-Respaldo 'proxy' ("Proxy anterior: {0} {1}" -f $ie.ProxyServer, $ie.AutoConfigURL)
                Set-ItemProperty $k -Name ProxyEnable -Value 0; Remove-ItemProperty $k -Name AutoConfigURL -ErrorAction SilentlyContinue
                $res.Add('Proxy: quitado (el valor anterior quedó en la copia de respaldo).')
            }
            'cfa_on' { Paso 'Activando la protección contra ransomware' $total; Set-MpPreference -EnableControlledFolderAccess Enabled -ErrorAction Stop; $res.Add('Protección contra ransomware: activada. Si frena a un programa tuyo, Windows te avisa y lo podés permitir.') }
            'lsa_on' { Paso 'Activando la protección LSA' $total; Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa' -Name RunAsPPL -Value 2 -Type DWord -ErrorAction Stop; $reinicio = $true; $res.Add('Protección LSA: activada (falta reiniciar).') }
            'remoto' {
                $p = Get-ProgramasInstalados | Where-Object { $_.Clave -eq $dato } | Select-Object -First 1
                if (-not $p) { $res.Add('Un programa de acceso remoto ya no estaba instalado.'); break }
                Paso "Desinstalando $($p.Nombre)" $total
                if (Uninstall-Programa $p) { $res.Add("Desinstalado: $($p.Nombre).") }
                else { Add-Aviso 'sigue instalado (¿se canceló en su ventana?).' }
            }
        }
        if ($antes) { Add-CambioApp 'Seguridad' $antes[1] $antes[0] }
        Write-TallerLog 'Seguridad' "OK: $id"
    } catch {
        Add-Aviso $_.Exception.Message
        Log "   Error: $($_.Exception.Message)" 'Red'
        Write-TallerLog 'Seguridad' "ERROR en ${id}: $($_.Exception.Message)"
    }
}
if ($script:PideReinicio) { $reinicio = $true }
if (Test-Path $respaldo) { $res.Add("Copia de respaldo de lo que se cambió: $respaldo") }
Set-Resumen -Titulo 'Seguridad: terminado' -Texto (($res.ToArray()) -join "`n") -Reinicio $reinicio
