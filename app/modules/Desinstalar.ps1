#requires -version 5.1
<#
    TALLER PC - Módulo Desinstalar a fondo
    --------------------------------------
    Basado en cómo lo hace Bulk Crap Uninstaller (BCU, github.com/Klocman/Bulk-Crap-Uninstaller,
    licencia Apache 2.0), adaptado a Taller PC: nada se borra directo, todo va a un respaldo.

    Paso 1 (Analizar sin Ids): programas instalados y apps de la Microsoft Store para elegir.
            Marca los que están abiertos y los que ya no están (entrada rota).
    Paso 2 (Analizar con Ids): para cada uno muestra qué se va a hacer:
            - cerrarlo si está abierto
            - desinstalarlo (en silencio si se puede; si no, con su ventana)
            - sus restos, con el puntaje de confianza de BCU (core\BuscaRestos.cs):
              "restos seguros" vienen marcados, "revisalos vos" no
            - lo que arranca con Windows, tareas programadas, servicios y accesos directos
              del menú Inicio que apuntan a su carpeta (solo se quitan si quedan después)
    Ejecutar: punto de restauración; primero los que abren ventana (mientras estás), después
            los silenciosos. Solo si quedó desinstalado se tocan sus restos, y todo va a
            TallerPC\respaldos\desinstalados_<fecha> (carpetas, .reg y .xml de tareas).
    Los drivers, Visual C++, .NET y otros componentes que usan muchos programas no aparecen.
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
foreach ($cs in 'Escaner', 'BuscaRestos') {
    if (-not ("TallerPC.$cs" -as [type])) { Add-Type -Path (Join-Path $AppDir "core\$cs.cs") -ErrorAction Stop }
}
$EsAdmin = Test-Admin

# Programas que no se ofrecen desinstalar desde acá (los necesita Windows u otros programas)
$NoTocar = '(?i)driver|controlador|chipset|redistributable|visual c\+\+|\.net (runtime|framework|desktop)|microsoft \.net|asp\.net|webview2|directx|microsoft edge|windows (sdk|software development|app runtime|desktop runtime)|vcredist|msxml|update for|security update|hotfix|realtek|synaptics|\belan\b|intel\(r\) (management|serial io|rapid)|amd (chipset|ryzen master)|nvidia (graphics|physx|hd audio|frameview|usbc)|taller pc'
# Apps de la Store que no se ofrecen: la Store, el instalador de apps (lo usa Actualizar), Seguridad de
# Windows, códecs y extensiones, partes de Windows y paneles de control del hardware
$StoreNoTocar = '(?i)^(Microsoft\.(WindowsStore|StorePurchaseApp|DesktopAppInstaller|SecHealthUI|VCLibs|UI\.Xaml|NET\.|WindowsAppRuntime|Services\.Store|\w*ImageExtension|\w*VideoExtension\w*|WebMediaExtensions|Winget|LanguageExperiencePack|ApplicationCompatibilityEnhancements|OneDriveSync|WindowsTerminal|Windows\.)|MicrosoftWindows\.|windows\.|NVIDIACorp\.|RealtekSemiconductor|AppUp\.Intel|DolbyLaboratories|WavesAudio|SynapticsIncorporated|ELANMicroelectronics|AdvancedMicroDevices)'

# Nombres de carpeta que no identifican a un programa: se sube un nivel
$Genericos = '^(?i)(application|app|apps|bin|bin64|x64|x86|program|programs|current|common files|data|user data|microsoft|windows|temp|packages|update|updater|install|setup|uninstall|default)$'

$LocalLow = Join-Path (Split-Path $env:LOCALAPPDATA -Parent) 'LocalLow'
$InicioUsuario = [Environment]::GetFolderPath('Programs')
$InicioTodos = [Environment]::GetFolderPath('CommonPrograms')
# Dónde se buscan restos (las mismas carpetas que BCU, más %LOCALAPPDATA%\Programs)
$BasesRestos = @($InicioUsuario, $InicioTodos, $env:APPDATA, $env:ProgramData, $env:LOCALAPPDATA, $LocalLow, $env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path $env:LOCALAPPDATA 'Programs')) |
    Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique
$Bases = $BasesRestos
[TallerPC.BuscaRestos]::Conocidas = [string[]](@(
    'Desktop', 'MyDocuments', 'MyPictures', 'MyVideos', 'MyMusic', 'ApplicationData', 'LocalApplicationData', 'CommonApplicationData',
    'ProgramFiles', 'ProgramFilesX86', 'Programs', 'CommonPrograms', 'StartMenu', 'CommonStartMenu', 'Startup', 'CommonStartup', 'UserProfile', 'Templates', 'Favorites'
) | ForEach-Object { try { [Environment]::GetFolderPath($_) } catch {} } | Where-Object { $_ }) + @($LocalLow, (Join-Path $env:USERPROFILE 'Downloads'))
[TallerPC.BuscaRestos]::CarpetaWindows = $env:windir
[TallerPC.BuscaRestos]::CarpetaDescargas = (Join-Path $env:USERPROFILE 'Downloads')

function Test-RutaSegura { param([string]$Ruta)
    if (-not $Ruta -or (Test-RutaProtegida $Ruta)) { return $false }
    if ($Ruta -match '(?i)^[a-z]:\\windows(\\|$)') { return $false }
    if ($Ruta.TrimEnd('\') -match '(?i)\\TallerPC$|\\TallerPC\\') { return $false }
    foreach ($b in $Bases) {
        $bb = $b.TrimEnd('\') + '\'
        if ($Ruta.TrimEnd('\') -ieq $b.TrimEnd('\')) { return $false }          # nunca la carpeta base entera
        if (($Ruta.TrimEnd('\') + '\').StartsWith($bb, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}
# Carpeta que puede identificar a un programa (para reconocer procesos, arranque, tareas y servicios).
# No sirve para mover: eso lo decide Test-RutaSegura.
function Test-RutaPrograma { param([string]$Ruta)
    if (-not $Ruta -or $Ruta -notmatch '^[A-Za-z]:\\[^\\]+\\?') { return $false }
    if (Test-RutaSegura $Ruta) { return $true }
    if ($Ruta -match '(?i)^[a-z]:\\windows(\\|$)' -or (Test-RutaProtegida $Ruta)) { return $false }
    foreach ($b in $Bases + @($env:USERPROFILE, $env:SystemDrive)) { if ($b -and $Ruta.TrimEnd('\') -ieq $b.TrimEnd('\')) { return $false } }
    return ($Ruta.TrimEnd('\') -split '\\').Count -ge 3      # al menos D:\Carpeta\Programa
}
function Test-Adentro { param([string]$Carpeta, [string]$Ruta)
    if (-not $Carpeta -or -not $Ruta) { return $false }
    ($Ruta.Trim('"').TrimEnd('\') + '\').StartsWith($Carpeta.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)
}

# Carpeta donde está instalado el programa (o la del desinstalador si no la declara)
function Get-CarpetaPrograma { param($P)
    if ($P.EsStore) { return $P.Ubicacion }
    $dir = $P.Ubicacion
    if (-not $dir -or -not (Test-Path -LiteralPath $dir)) {
        $exe = (Split-Comando $(if ($P.Icono) { ($P.Icono -split ',')[0] } else { $P.Desinstalar }))[0]
        if ($exe -match '(?i)\\(msiexec|rundll32|explorer)\.exe$' -or -not (Test-Path -LiteralPath $exe)) { $exe = (Split-Comando $P.Desinstalar)[0] }
        if ($exe -match '(?i)\\(msiexec|rundll32)\.exe$' -or -not (Test-Path -LiteralPath $exe)) { return $null }
        $dir = Split-Path $exe -Parent
    }
    while ($dir -and (Split-Path $dir -Leaf) -match $Genericos) { $dir = Split-Path $dir -Parent }
    if (-not (Test-RutaPrograma $dir)) { return $null }
    return $dir
}
function Get-CarpetaDesinstalador { param($P)
    if ($P.EsStore -or -not $P.Desinstalar) { return $null }
    $exe = (Split-Comando $P.Desinstalar)[0]
    if ($exe -match '(?i)\\(msiexec|rundll32)\.exe$' -or $exe -notmatch '^[A-Za-z]:\\') { return $null }
    $d = Split-Path $exe -Parent
    if (Test-RutaPrograma $d) { return $d } else { return $null }
}
function New-ProgInfo { param($P)
    $i = New-Object TallerPC.ProgInfo
    $i.Nombre = "$($P.Nombre)"; $i.Editor = "$($P.Editor)"
    $i.Ubicacion = "$(Get-CarpetaPrograma $P)"; $i.Desinstalador = "$(Get-CarpetaDesinstalador $P)"
    $i
}

# Apps de la Microsoft Store que se pueden quitar (solo las que tienen ícono en el menú Inicio)
function Get-AppsStore {
    $nombres = @{}
    try { foreach ($sa in @(Get-StartApps)) { if ($sa.AppID -match '^([^!]+)!') { if (-not $nombres.ContainsKey($matches[1])) { $nombres[$matches[1]] = $sa.Name } } } } catch {}
    $res = New-Object System.Collections.Generic.List[object]
    $vistas = @{}
    foreach ($a in @(Get-AppxPackage -ErrorAction SilentlyContinue)) {
        if ($a.IsFramework -or $a.IsResourcePackage -or $a.NonRemovable -or "$($a.SignatureKind)" -eq 'System') { continue }
        if (-not $a.InstallLocation -or $a.InstallLocation -like "$env:windir*" -or $a.Name -match $StoreNoTocar) { continue }
        $pfn = $a.PackageFamilyName
        if (-not $nombres.ContainsKey($pfn) -or $vistas.ContainsKey($pfn)) { continue }
        $vistas[$pfn] = $true
        $editor = ''; $logo = ''
        try {
            [xml]$man = [IO.File]::ReadAllText((Join-Path $a.InstallLocation 'AppxManifest.xml'))
            $pr = $man.Package.Properties
            if ("$($pr.PublisherDisplayName)" -notlike 'ms-resource:*') { $editor = "$($pr.PublisherDisplayName)" }
            $l = "$($pr.Logo)"
            if ($l) {
                $f = Join-Path $a.InstallLocation $l
                if (Test-Path -LiteralPath $f) { $logo = $f }
                else {
                    $base = [IO.Path]::GetFileNameWithoutExtension($f)
                    $cand = @(Get-ChildItem -LiteralPath (Split-Path $f -Parent) -Filter "$base*.png" -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch 'contrast' } | Sort-Object { if ($_.Name -match 'scale-100') { 0 } elseif ($_.Name -match 'scale-200') { 1 } else { 2 } })
                    if ($cand.Count) { $logo = $cand[0].FullName }
                }
            }
        } catch {}
        if (-not $editor -and "$($a.Publisher)" -match 'CN=([^,]+)') { $cn = $matches[1].Trim('"', ' '); if ($cn -notmatch '^[0-9A-Fa-f\-]{20,}$') { $editor = $cn } }
        $fecha = $null; try { $fecha = [IO.Directory]::GetCreationTime($a.InstallLocation) } catch {}
        $res.Add([pscustomobject]@{
            Nombre = $nombres[$pfn]; Editor = $editor; Version = "$($a.Version)"; Completo = $a.PackageFullName; Familia = $pfn; Paquete = $a.Name
            Ubicacion = "$($a.InstallLocation)".TrimEnd('\'); Logo = $logo; Fecha = $fecha; Clave = "app:$($a.PackageFullName)"; EsStore = $true; Icono = ''; Desinstalar = ''
        })
    }
    $res.ToArray()
}

function Get-Lista { @(Get-ProgramasInstalados | Where-Object { $_.Nombre -notmatch $NoTocar -and $_.Editor -notmatch '(?i)^(intel|realtek|nvidia corporation)$' }) }

# Procesos abiertos que salen de la carpeta del programa (GetRelatedProcessIds de BCU)
function Get-Procesos { @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $PID -and $_.Path -and $_.Path -notlike "$env:windir\*" }) }
function Get-AbiertosDe { param($P, $Procesos)
    $dirs = @((Get-CarpetaPrograma $P), (Get-CarpetaDesinstalador $P)) | Where-Object { $_ }
    if (-not $dirs.Count) { return @() }
    @($Procesos | Where-Object { $pr = $_; @($dirs | Where-Object { Test-Adentro $_ $pr.Path }).Count })
}

# ---------- Otras cosas que deja un programa (StartupJunk, ShortcutJunk de BCU) ----------
$ClavesArranque = @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run')
$CarpetasArranque = @([Environment]::GetFolderPath('Startup'), [Environment]::GetFolderPath('CommonStartup')) | Where-Object { $_ }
$Shell = New-Object -ComObject WScript.Shell
function Get-DestinoLnk { param([string]$Ruta) try { [Environment]::ExpandEnvironmentVariables($Shell.CreateShortcut($Ruta).TargetPath) } catch { '' } }
function Test-EsDelPrograma { param([string]$Ruta, [string[]]$Dirs) foreach ($d in $Dirs) { if (Test-Adentro $d $Ruta) { return $true } }; return $false }

$script:CacheTareas = $null; $script:CacheServicios = $null
function Get-OtrosRestos { param($P)
    if ($null -eq $script:CacheTareas) { $script:CacheTareas = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskPath -notlike '\Microsoft\*' }) }
    if ($null -eq $script:CacheServicios) { $script:CacheServicios = @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue) }
    $out = New-Object System.Collections.Generic.List[object]
    if ($P.EsStore) { return $out.ToArray() }
    $dirs = @((Get-CarpetaPrograma $P), (Get-CarpetaDesinstalador $P)) | Where-Object { $_ } | Select-Object -Unique
    $nombre = [TallerPC.BuscaRestos]::NombreLimpio($P.Nombre)
    # Lo que arranca con Windows
    foreach ($k in $ClavesArranque) {
        $props = Get-ItemProperty $k -ErrorAction SilentlyContinue
        if (-not $props) { continue }
        foreach ($v in $props.PSObject.Properties) {
            if ($v.Name -like 'PS*') { continue }
            $exe = (Split-Comando "$($v.Value)")[0]
            if ((Test-EsDelPrograma $exe $dirs) -or ($nombre.Length -gt 4 -and $v.Name -ieq $nombre)) {
                $out.Add([pscustomobject]@{ Tipo = 'arr'; Dato = "$k|$($v.Name)"; Titulo = "Arranca con Windows: $($v.Name)"; Admin = ($k -like 'HKLM:*') })
            }
        }
    }
    foreach ($c in $CarpetasArranque) {
        foreach ($l in @(Get-ChildItem -LiteralPath $c -Filter *.lnk -ErrorAction SilentlyContinue)) {
            if (Test-EsDelPrograma (Get-DestinoLnk $l.FullName) $dirs) { $out.Add([pscustomobject]@{ Tipo = 'arr'; Dato = "lnk|$($l.FullName)"; Titulo = "Arranca con Windows: $($l.BaseName)"; Admin = ($c -eq [Environment]::GetFolderPath('CommonStartup')) }) }
        }
    }
    if (-not $dirs.Count) { return $out.ToArray() }
    # Tareas programadas que ejecutan algo de su carpeta
    foreach ($t in $script:CacheTareas) {
        foreach ($a in @($t.Actions)) {
            $exe = [Environment]::ExpandEnvironmentVariables("$($a.Execute)").Trim('"')
            if (Test-EsDelPrograma $exe $dirs) {
                $esMia = "$($t.Principal.UserId)" -match [regex]::Escape($env:USERNAME)
                $out.Add([pscustomobject]@{ Tipo = 'tareap'; Dato = "$($t.TaskPath)|$($t.TaskName)"; Titulo = "Tarea programada: $($t.TaskName -replace '\{[0-9A-Fa-f-]{36}\}', '')"; Admin = (-not $esMia) })
                break
            }
        }
    }
    # Servicios
    foreach ($s in $script:CacheServicios) {
        $exe = (Split-Comando "$($s.PathName)")[0]
        if (Test-EsDelPrograma $exe $dirs) { $out.Add([pscustomobject]@{ Tipo = 'serv'; Dato = $s.Name; Titulo = "Servicio: $($s.DisplayName)"; Admin = $true }) }
    }
    # Accesos directos del menú Inicio (el Escritorio tiene candado: no se toca)
    foreach ($m in @($InicioUsuario, $InicioTodos)) {
        if (-not $m) { continue }
        foreach ($l in @(Get-ChildItem -LiteralPath $m -Recurse -Filter *.lnk -ErrorAction SilentlyContinue)) {
            if (Test-EsDelPrograma (Get-DestinoLnk $l.FullName) $dirs) { $out.Add([pscustomobject]@{ Tipo = 'lnk'; Dato = $l.FullName; Titulo = "Acceso directo en el menú Inicio: $($l.BaseName)"; Admin = ($m -eq $InicioTodos) }) }
        }
    }
    $out.ToArray()
}

function Format-Clave { param([string]$K) $K -replace '^HKEY_LOCAL_MACHINE\\', 'HKLM\' -replace '^HKEY_CURRENT_USER\\', 'HKCU\' -replace '^HKLM:\\', 'HKLM\' -replace '^HKCU:\\', 'HKCU\' }
function Format-Forma { param([string]$F)
    switch ($F) {
        'msi'         { 'Se desinstala solo, sin ventanas.' }
        'silencioso'  { 'Se desinstala solo, sin ventanas.' }
        'inno'        { 'Se desinstala solo, sin ventanas.' }
        'store'       { 'Se quita sola, sin ventanas.' }
        'msi-ventana' { 'Se abre el instalador de Windows y pide permiso (Taller PC está sin permisos de administrador). Va primero, mientras estás.' }
        default       { 'Se abre su propio desinstalador: seguí sus pasos. Va primero, mientras estás.' }
    }
}

# ===================== PASO 1: elegir programas =====================
if ($Modo -eq 'Analizar' -and -not $Ids.Count) {
    Paso 'Leyendo los programas instalados' 3
    $lista = @(Get-Lista)
    Paso 'Leyendo las apps de la Microsoft Store' 3
    $apps = @(Get-AppsStore)
    Paso 'Viendo cuáles están abiertos' 3
    $procs = Get-Procesos
    $todos = @($lista) + @($apps) | Sort-Object Nombre
    foreach ($p in $todos) {
        $partes = @()
        $abiertos = @(Get-AbiertosDe $p $procs)
        if ($abiertos.Count) { $partes += 'Abierto ahora' }
        if (-not $p.EsStore -and (Test-EntradaRota $p)) { $partes += 'Ya no está instalado (su desinstalador no existe)' }
        if ($p.EsStore) { $partes += 'App de la Microsoft Store' }
        if ($p.Editor) { $partes += $p.Editor }
        if ($p.Version) { $partes += "versión $($p.Version)" }
        if ($p.Fecha) { $partes += ('instalado el {0:dd/MM/yyyy}' -f $p.Fecha) }
        $tam = if ($p.TamanoKB -gt 0) { Format-Tamano ($p.TamanoKB * 1KB) } else { '' }
        $letra = $p.Nombre.Substring(0, 1).ToUpper()
        if ($letra -notmatch '[A-ZÁÉÍÓÚÑ]') { $letra = '#' }
        $num = 0L; if ($p.Fecha -is [datetime]) { $num = [long]$p.Fecha.ToString('yyyyMMdd') }
        $id = if ($p.EsStore) { $p.Clave } else { "prog:$($p.Clave)" }
        $img = if ($p.EsStore) { $p.Logo } else { "$($p.Icono)" }
        Add-Item -Id $id -Grupo $letra -Titulo $p.Nombre -Detalle ($partes -join ' · ') -Tamano $tam -Marcado $false -Imagen $img -Fecha $num
    }
    Log ("   {0} programa(s) y {1} app(s) de la Store." -f $lista.Count, $apps.Count)
    if ($Sync) { $Sync.Fase = 'Elegir' }
    Publish-Items
    return
}

# ===================== PASO 2: revisar qué se va a hacer =====================
if ($Modo -eq 'Analizar') {
    $todos = @(Get-ProgramasInstalados)
    # Los demás programas instalados (para no proponer carpetas que usa otro)
    function Get-InfoOtros { param([string]$Excepto)
        [TallerPC.ProgInfo[]]@($todos | Where-Object { $_.Clave -ne $Excepto } | ForEach-Object { $i = New-Object TallerPC.ProgInfo; $i.Nombre = "$($_.Nombre)"; $i.Editor = "$($_.Editor)"; $i.Ubicacion = "$($_.Ubicacion)"; $i })
    }
    $apps = @()
    if (@($Ids | Where-Object { $_ -like 'app:*' }).Count) { $apps = @(Get-AppsStore) }
    $procs = Get-Procesos
    $elegidos = @($Ids | Where-Object { $_ -like 'prog:*' -or $_ -like 'app:*' })
    Add-Item -Id 'info:como' -Grupo 'Cómo funciona' -Titulo 'Nada se borra directo' -Detalle 'Primero se desinstala con su propio desinstalador. Solo si quedó desinstalado, lo marcado se lleva a una carpeta de respaldo de Taller PC: si algo hacía falta, se puede devolver a su lugar.'
    $n = 0
    foreach ($e in $elegidos) {
        if ($e -like 'app:*') { $p = $apps | Where-Object { $_.Clave -eq $e } | Select-Object -First 1; $clave = $e }
        else { $clave = $e.Substring(5); $p = $todos | Where-Object { $_.Clave -eq $clave } | Select-Object -First 1 }
        if (-not $p) { continue }
        $n++
        Paso "Revisando $($p.Nombre)" $elegidos.Count
        $g = $p.Nombre; $gSeg = "$($p.Nombre) · restos seguros"; $gRev = "$($p.Nombre) · revisalos vos"
        # 5) Si está abierto, cerrarlo antes
        $abiertos = @(Get-AbiertosDe $p $procs)
        if ($abiertos.Count) {
            $q = @($abiertos | Select-Object -ExpandProperty Name -Unique) -join ', '
            Add-Item -Id "cerrar:$clave" -Grupo $g -Titulo "Cerrar $($p.Nombre) antes de desinstalar" -Detalle "Está abierto ($q). Guardá lo que tengas en él: se cierra cuando empiece la desinstalación." -Marcado $true
        }
        # 1) 4) 6) Desinstalar (o quitar la entrada si ya no está)
        $rota = (-not $p.EsStore) -and (Test-EntradaRota $p)
        if ($rota) {
            $necesita = ($p.Clave -like 'HKEY_LOCAL_MACHINE*') -and -not $EsAdmin
            Add-Item -Id "quitar:$clave" -Grupo $g -Titulo "Quitar $($p.Nombre) de la lista de programas" -Detalle ("Ya no está instalado: su desinstalador no existe. Se quita de la lista (queda copia .reg) y se limpian sus restos.{0}" -f $(if ($necesita) { ' Necesita abrir Taller PC con permisos de administrador.' } else { '' })) -Marcado (-not $necesita)
        } else {
            Add-Item -Id "desinst:$clave" -Grupo $g -Titulo "Desinstalar $($p.Nombre)" -Detalle (Format-Forma (Get-FormaDesinstalar $p)) -Marcado $true
        }
        # 2) 3) Restos con puntaje de confianza
        if ($p.EsStore) {
            $datos = Join-Path $env:LOCALAPPDATA "Packages\$($p.Familia)"
            if (Test-Path -LiteralPath $datos) {
                Add-Item -Id "resto:$clave|$datos" -Grupo $gSeg -Titulo "Datos de la app: $datos" -Detalle 'Windows los borra al quitar la app. Si quedan, se llevan al respaldo.' -Tamano (Format-Tamano (Get-TamanoCarpeta $datos)) -Marcado $true
            }
        } else {
            $info = New-ProgInfo $p
            $otrosInfo = Get-InfoOtros $p.Clave
            $hallados = @([TallerPC.BuscaRestos]::Carpetas($info, $otrosInfo, [string[]]$BasesRestos)) + @([TallerPC.BuscaRestos]::Registro($info, $otrosInfo))
            $hallados = @($hallados | Where-Object { $_.Confianza -in 'Dudosa', 'Buena', 'MuyBuena' } | Sort-Object { $_.Ruta.Length })
            $seguros = New-Object System.Collections.Generic.List[string]
            foreach ($r in $hallados) {
                $ruta = $r.Ruta
                $esSeguro = $r.Confianza -in 'Buena', 'MuyBuena'
                # Si ya está incluida su carpeta (o clave) madre segura, no se repite
                if (@($seguros | Where-Object { ($ruta.TrimEnd('\') + '\').StartsWith($_ + '\', [StringComparison]::OrdinalIgnoreCase) }).Count) { continue }
                if ($r.Registro) {
                    $nec = ($ruta -like 'HKEY_LOCAL_MACHINE*') -and -not $EsAdmin
                    $motivo = if ($esSeguro) { $r.MejorMotivo } else { $r.PeorMotivo }
                    $det = "$motivo. Se guarda una copia (.reg) antes de quitarla.$(if ($nec) { ' Necesita permisos de administrador: sin ellos se saltea.' })"
                    Add-Item -Id "reg:$clave|$ruta" -Grupo $(if ($esSeguro) { $gSeg } else { $gRev }) -Titulo "Configuración en el registro: $(Format-Clave $ruta)" -Detalle $det -Marcado ($esSeguro -and -not $nec)
                } else {
                    if (-not (Test-RutaSegura $ruta)) { continue }
                    $m = [TallerPC.Escaner]::Medir($ruta, 200000)
                    $personal = $m.DatosPersonales
                    $esDatos = ($ruta.StartsWith($env:APPDATA, [StringComparison]::OrdinalIgnoreCase) -or $ruta.StartsWith($LocalLow, [StringComparison]::OrdinalIgnoreCase) -or $ruta.StartsWith($env:LOCALAPPDATA, [StringComparison]::OrdinalIgnoreCase)) -and -not $ruta.StartsWith((Join-Path $env:LOCALAPPDATA 'Programs'), [StringComparison]::OrdinalIgnoreCase)
                    $esInicio = $ruta.StartsWith($InicioUsuario, [StringComparison]::OrdinalIgnoreCase) -or $ruta.StartsWith($InicioTodos, [StringComparison]::OrdinalIgnoreCase)
                    $nec = (-not $EsAdmin) -and -not ($ruta.StartsWith($env:USERPROFILE, [StringComparison]::OrdinalIgnoreCase))
                    $tit = if ($esInicio) { "Carpeta del menú Inicio: $ruta" } elseif ($esDatos) { "Configuración y datos: $ruta" } else { "Carpeta del programa: $ruta" }
                    $motivo = if ($esSeguro) { $r.MejorMotivo } else { $r.PeorMotivo }
                    $det = "$motivo."
                    if ($personal) { $det += ' Parece tener partidas guardadas, perfiles o copias tuyas: marcalo solo si no las querés.' }
                    elseif (-not $esSeguro) { $det += ' Marcalo solo si estás seguro de que es de este programa.' }
                    if ($nec) { $det += ' Necesita permisos de administrador: sin ellos puede quedar.' }
                    Add-Item -Id "resto:$clave|$ruta" -Grupo $(if ($esSeguro -and -not $personal) { $gSeg } else { $gRev }) -Titulo $tit -Detalle $det -Tamano (Format-Tamano $m.Tam) -Marcado ($esSeguro -and -not $personal)
                }
                if ($esSeguro) { $seguros.Add($ruta.TrimEnd('\')) }
            }
            # Arranque, tareas, servicios y accesos directos (solo si quedan después)
            foreach ($o in @(Get-OtrosRestos $p)) {
                $nec = $o.Admin -and -not $EsAdmin
                $det = 'Normalmente lo quita el desinstalador. Si queda, se quita con copia.' + $(if ($nec) { ' Necesita permisos de administrador: sin ellos se saltea.' } else { '' })
                Add-Item -Id "$($o.Tipo):$clave|$($o.Dato)" -Grupo $gSeg -Titulo $o.Titulo -Detalle $det -Marcado (-not $nec)
            }
        }
    }
    Publish-Items
    Write-TallerLog 'Desinstalar' "Revisión de $n programa(s)"
    return
}

# ===================== EJECUTAR =====================
$todos = @(Get-ProgramasInstalados)
$apps = @()
if (@($Ids | Where-Object { $_ -like 'desinst:app:*' }).Count) { $apps = @(Get-AppsStore) }
$respaldo = Join-Path $TallerDatos ('respaldos\desinstalados_{0:yyyy-MM-dd_HHmm}' -f (Get-Date))
$script:PideReinicio = $false
$res = New-Object System.Collections.Generic.List[string]
$movido = 0.0

# Qué hacer con cada uno: primero los que abren ventana (mientras estás), después los silenciosos
$objetivos = New-Object System.Collections.Generic.List[object]
foreach ($id in $Ids) {
    if ($id -like 'desinst:*') { $clave = $id.Substring(8); $accion = 'desinstalar' }
    elseif ($id -like 'quitar:*') { $clave = $id.Substring(7); $accion = 'quitar' }
    else { continue }
    $p = if ($clave -like 'app:*') { $apps | Where-Object { $_.Clave -eq $clave } | Select-Object -First 1 } else { $todos | Where-Object { $_.Clave -eq $clave } | Select-Object -First 1 }
    if (-not $p) { continue }
    $forma = if ($accion -eq 'quitar') { 'quitar' } else { Get-FormaDesinstalar $p }
    $orden = if ($forma -in 'ventana', 'msi-ventana') { 0 } else { 1 }
    $objetivos.Add([pscustomobject]@{ Clave = $clave; P = $p; Accion = $accion; Forma = $forma; Orden = $orden })
}
$objetivos = @($objetivos | Sort-Object Orden)
$total = $objetivos.Count + 1

function Close-Programa { param($P)
    $abiertos = @(Get-AbiertosDe $P (Get-Procesos))
    if (-not $abiertos.Count) { return }
    Log "   Cerrando $($P.Nombre)..."
    foreach ($pr in $abiertos) { try { [void]$pr.CloseMainWindow() } catch {} }
    $hasta = (Get-Date).AddSeconds(8)
    while ((Get-Date) -lt $hasta -and @($abiertos | Where-Object { -not $_.HasExited }).Count) { Start-Sleep -Milliseconds 500; foreach ($pr in $abiertos) { try { $pr.Refresh() } catch {} } }
    foreach ($pr in $abiertos) { try { if (-not $pr.HasExited) { Stop-Process -Id $pr.Id -Force -ErrorAction Stop } } catch {} }
}
function Save-Reg { param([string]$Nativa, [string]$Nombre)
    if (-not (Test-Path $respaldo)) { New-Item -ItemType Directory -Path $respaldo -Force | Out-Null }
    $f = Join-Path $respaldo ((($Nombre -replace '[^\w\.-]', '_')) + '.reg')
    [void](Invoke-Externo 'reg.exe' "export `"$Nativa`" `"$f`" /y" -Silencioso)
    return (Test-Path $f)
}
function Get-Sub { param([string]$Prefijo, [string]$Clave)
    $ini = "$Prefijo`:$Clave|"
    @($Ids | Where-Object { $_.StartsWith($ini, [StringComparison]::OrdinalIgnoreCase) } | ForEach-Object { $_.Substring($ini.Length) })
}

Paso 'Creando punto de restauración' $total
[void](New-PuntoRestauracion 'Taller PC - antes de desinstalar')

foreach ($o in $objetivos) {
    if ($Sync -and $Sync.Cancelado) { break }
    $p = $o.P; $clave = $o.Clave
    Paso $(if ($o.Accion -eq 'quitar') { "Quitando $($p.Nombre) de la lista" } else { "Desinstalando $($p.Nombre)" }) $total
    if ($Ids -contains "cerrar:$clave") { Close-Programa $p }
    $ok = $false
    try {
        if ($o.Accion -eq 'quitar') {
            $nat = Format-Clave $p.Clave
            if (Save-Reg $nat "lista_$($p.Nombre)") { Remove-Item -Path "Registry::$($p.Clave)" -Recurse -Force -ErrorAction Stop }
            $ok = -not (Test-Path "Registry::$($p.Clave)")
        } elseif ($o.Forma -eq 'store') {
            Log '   Quitando la app de la Store...'
            Remove-AppxPackage -Package $p.Completo -ErrorAction Stop
            $ok = -not @(Get-AppxPackage -Name $p.Paquete -ErrorAction SilentlyContinue | Where-Object { $_.PackageFullName -eq $p.Completo }).Count
        } else {
            $ok = Uninstall-Programa $p
        }
    } catch { Log "   No se pudo: $($_.Exception.Message)" 'Red'; Add-Aviso $_.Exception.Message $p.Nombre }
    if (-not $ok) {
        $res.Add("$($p.Nombre): no se desinstaló (¿se canceló en su ventana?). No se tocó nada más.")
        Add-Aviso 'sigue instalado (¿se canceló en su ventana?). No se tocaron sus restos.' $p.Nombre
        Log '   Sigue instalado: no se tocan sus restos.' 'Yellow'
        Write-TallerLog 'Desinstalar' "No se desinstaló: $($p.Nombre)"
        continue
    }
    Log $(if ($o.Accion -eq 'quitar') { '   Quitado de la lista (con copia).' } else { '   Desinstalado.' }) 'Green'
    $nRestos = 0
    # Carpetas
    foreach ($ruta in (Get-Sub 'resto' $clave)) {
        if (-not (Test-Path -LiteralPath $ruta)) { continue }
        $b = Move-AlRespaldo $ruta $respaldo
        if (-not (Test-Path -LiteralPath $ruta)) { $movido += $b; $nRestos++; Log "   Resto guardado en respaldo: $ruta" 'Green' }
        else { Add-Aviso "no se pudo mover $ruta (¿en uso o sin permisos?)." $p.Nombre }
    }
    # Registro
    foreach ($k in (Get-Sub 'reg' $clave)) {
        if (-not (Test-Path "Registry::$k")) { continue }
        $nat = Format-Clave $k
        if (Save-Reg $nat $nat) {
            try { Remove-Item -Path "Registry::$k" -Recurse -Force -ErrorAction Stop; $nRestos++; Log "   Configuración quitada (copia en .reg): $nat" 'Green' }
            catch { Add-Aviso "no se pudo quitar $nat ($($_.Exception.Message))." $p.Nombre }
        }
    }
    # Lo que arranca con Windows
    foreach ($d in (Get-Sub 'arr' $clave)) {
        try {
            if ($d -like 'lnk|*') {
                $f = $d.Substring(4)
                if (Test-Path -LiteralPath $f) { [void](Move-AlRespaldo $f $respaldo); $nRestos++; Log "   Ya no arranca con Windows: $f" 'Green' }
            } else {
                $k, $v = $d -split '\|', 2
                if ($null -ne (Get-ItemProperty $k -Name $v -ErrorAction SilentlyContinue)) {
                    [void](Save-Reg (Format-Clave $k) "arranque_$v")
                    Remove-ItemProperty -Path $k -Name $v -ErrorAction Stop; $nRestos++; Log "   Ya no arranca con Windows: $v" 'Green'
                }
            }
        } catch { Add-Aviso "no se pudo quitar del arranque: $d ($($_.Exception.Message))." $p.Nombre }
    }
    # Tareas programadas
    foreach ($d in (Get-Sub 'tareap' $clave)) {
        $tp, $tn = $d -split '\|', 2
        $t = Get-ScheduledTask -TaskPath $tp -TaskName $tn -ErrorAction SilentlyContinue
        if (-not $t) { continue }
        try {
            if (-not (Test-Path $respaldo)) { New-Item -ItemType Directory -Path $respaldo -Force | Out-Null }
            Export-ScheduledTask -TaskPath $tp -TaskName $tn | Out-File (Join-Path $respaldo ("tarea_" + ($tn -replace '[^\w\.-]', '_') + '.xml')) -Encoding Unicode
            Unregister-ScheduledTask -TaskPath $tp -TaskName $tn -Confirm:$false -ErrorAction Stop
            $nRestos++; Log "   Tarea programada quitada (copia .xml): $tn" 'Green'
        } catch { Add-Aviso "no se pudo quitar la tarea $tn ($($_.Exception.Message))." $p.Nombre }
    }
    # Servicios
    foreach ($sn in (Get-Sub 'serv' $clave)) {
        if (-not (Get-Service -Name $sn -ErrorAction SilentlyContinue)) { continue }
        try {
            [void](Save-Reg "HKLM\SYSTEM\CurrentControlSet\Services\$sn" "servicio_$sn")
            Stop-Service -Name $sn -Force -ErrorAction SilentlyContinue
            $code = Invoke-Externo 'sc.exe' "delete `"$sn`"" -Silencioso
            if ($code -ne 0) { throw "sc.exe devolvió $code" }
            $nRestos++; Log "   Servicio quitado (copia .reg): $sn" 'Green'
        } catch { Add-Aviso "no se pudo quitar el servicio $sn ($($_.Exception.Message))." $p.Nombre }
    }
    # Accesos directos del menú Inicio
    foreach ($f in (Get-Sub 'lnk' $clave)) {
        if (-not (Test-Path -LiteralPath $f)) { continue }
        $dest = Get-DestinoLnk $f
        if ($dest -and (Test-Path -LiteralPath $dest)) { continue }      # sigue apuntando a algo que existe: no se toca
        [void](Move-AlRespaldo $f $respaldo)
        if (-not (Test-Path -LiteralPath $f)) { $nRestos++ } else { Add-Aviso "no se pudo quitar el acceso directo $f." $p.Nombre }
    }
    $res.Add(("{0}: {1}{2}." -f $p.Nombre, $(if ($o.Accion -eq 'quitar') { 'quitado de la lista' } else { 'desinstalado' }), $(if ($nRestos) { " y $nRestos resto(s) quitado(s)" } else { '' })))
    Write-TallerLog 'Desinstalar' ("{0}: {1} ({2} restos)" -f $(if ($o.Accion -eq 'quitar') { 'Quitado de la lista' } else { 'Desinstalado' }), $p.Nombre, $nRestos)
}

$txt = ($res.ToArray()) -join "`n"
if ($movido -gt 0 -or (Test-Path $respaldo)) {
    $txt += "`n`nLo quitado ({0}) quedó en {1}. Si todo anda bien, Limpiar lo borra después de 30 días; si algo hacía falta, copialo de vuelta a su lugar (los .reg se vuelven a cargar con doble clic)." -f (Format-Tamano $movido), $respaldo
}
Set-Resumen -Titulo 'Desinstalación terminada' -Texto $txt -Reinicio $script:PideReinicio
