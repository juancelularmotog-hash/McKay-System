#requires -version 5.1
<#
    MCKAY SYSTEM - Módulo Desinstalar a fondo
    --------------------------------------
    Basado en cómo lo hace Bulk Crap Uninstaller (BCU, github.com/Klocman/Bulk-Crap-Uninstaller,
    licencia Apache 2.0), adaptado a McKay System: nada se borra directo, todo va a un respaldo.

    Paso 1 (Analizar sin Ids): programas instalados, apps de la Microsoft Store, juegos de Steam y
            programas sin desinstalador (carpetas en Program Files que no figuran en la lista).
            Marca los que están abiertos y los que ya no están (entrada rota). Los ocultos
            (componentes, drivers, Visual C++...) solo se ven con "Mostrar también los ocultos".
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

# Ocultos: los necesita Windows u otros programas. Solo se ven con "Mostrar también los ocultos".
$Ocultar = '(?i)driver|controlador|chipset|redistributable|visual c\+\+|\.net (runtime|framework|desktop)|microsoft \.net|asp\.net|webview2|directx|microsoft edge|windows (sdk|software development|app runtime|desktop runtime)|vcredist|msxml|realtek|synaptics|\belan\b|intel\(r\) (management|serial io|rapid)|amd (chipset|ryzen master)|nvidia (graphics|physx|hd audio|frameview|usbc)|wireless lan|bluetooth|wi-?fi|\bwlan\b|qualcomm|killer (performance|network|wireless)|quickset|touchpad|precision touch|vulkan run ?time|compatibility fix database|audio driver|smart sound|management engine|thunderbolt|firmware'
$OcultarEditor = '(?i)^(intel|intel corporation|realtek|realtek semiconductor corp\.?|nvidia corporation|advanced micro devices, inc\.|synaptics|elan microelectronics|qualcomm.*|rivet networks|killer networking|conexant.*|waves audio.*|dolby laboratories.*|lunarg, inc\.)$'
# Fabricantes de hardware: un ejecutable suyo en una carpeta "sin desinstalador" suele ser parte de un driver
$EmpresaHardware = '(?i)\b(intel|realtek|nvidia|advanced micro devices|amd|qualcomm|synaptics|elan|dell|hewlett|hp inc|lenovo|asus|asustek|acer|micro-star|msi|conexant|waves|dolby|rivet|killer|broadcom|mediatek|alps|cirrus|tobii)\b'
# Nunca se ofrece: McKay System mismo
$Nunca = '(?i)^(mckay system|taller pc)'
# Apps de la Store que nunca se ofrecen: la Store, el instalador de apps (lo usa Actualizar), Seguridad de
# Windows y las bases que usan todas las demás apps
$StoreNunca = '(?i)^(Microsoft\.(WindowsStore|StorePurchaseApp|DesktopAppInstaller|SecHealthUI|VCLibs|UI\.Xaml|NET\.|WindowsAppRuntime|Services\.Store|Winget|LanguageExperiencePack|OneDriveSync)|MicrosoftWindows\.|windows\.)'
# Apps de la Store ocultas: códecs y extensiones, partes de Windows y paneles de control del hardware
$StoreOcultar = '(?i)^(Microsoft\.(\w*ImageExtension|\w*VideoExtension\w*|WebMediaExtensions|ApplicationCompatibilityEnhancements|WindowsTerminal|Windows\.)|NVIDIACorp\.|RealtekSemiconductor|AppUp\.Intel|DolbyLaboratories|WavesAudio|SynapticsIncorporated|ELANMicroelectronics|AdvancedMicroDevices)'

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
    if ($P.EsStore -or $P.EsCarpeta -or $P.EsSteam) { return $P.Ubicacion }
    if ("$($P.Desinstalar)" -match '(?i)steam://') {
        # Juego de Steam: solo su carpeta (nunca la de Steam, que es donde está el "desinstalador")
        if ($P.Ubicacion -and (Test-Path -LiteralPath $P.Ubicacion)) { return $P.Ubicacion } else { return $null }
    }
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
    if ($P.EsStore -or $P.EsCarpeta -or $P.EsSteam -or -not $P.Desinstalar -or "$($P.Desinstalar)" -match '(?i)steam://') { return $null }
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
function Get-AppsStore { param([switch]$IncluirOcultos)
    $nombres = @{}
    try { foreach ($sa in @(Get-StartApps)) { if ($sa.AppID -match '^([^!]+)!') { if (-not $nombres.ContainsKey($matches[1])) { $nombres[$matches[1]] = $sa.Name } } } } catch {}
    $res = New-Object System.Collections.Generic.List[object]
    $vistas = @{}
    foreach ($a in @(Get-AppxPackage -ErrorAction SilentlyContinue)) {
        if ($a.IsFramework -or $a.IsResourcePackage -or $a.NonRemovable -or "$($a.SignatureKind)" -eq 'System') { continue }
        if (-not $a.InstallLocation -or $a.InstallLocation -like "$env:windir*" -or $a.Name -match $StoreNunca) { continue }
        $ocultaApp = $a.Name -match $StoreOcultar
        if ($ocultaApp -and -not $IncluirOcultos) { continue }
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
            Ubicacion = "$($a.InstallLocation)".TrimEnd('\'); Logo = $logo; Fecha = $fecha; Clave = "app:$($a.PackageFullName)"; EsStore = $true; Icono = ''; Desinstalar = ''; Oculto = $ocultaApp
        })
    }
    $res.ToArray()
}

function Get-Lista {
    @(Get-ProgramasInstalados -IncluirOcultos | Where-Object { $_.Nombre -notmatch $Nunca } | ForEach-Object {
        if ($_.Nombre -match $Ocultar -or $_.Editor -match $OcultarEditor) { $_.Oculto = $true }
        $_
    })
}

# ---------- Juegos de Steam (SteamFactory de BCU) ----------
function Get-JuegosSteam { param($Registrados)
    $sp = "$((Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath)" -replace '/', '\'
    if (-not $sp -or -not (Test-Path -LiteralPath $sp)) { return @() }
    $libs = New-Object System.Collections.Generic.List[string]
    $libs.Add($sp)
    $vdf = Join-Path $sp 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        foreach ($l in [IO.File]::ReadAllLines($vdf)) { if ($l -match '^\s*"path"\s+"([^"]+)"') { $libs.Add(($matches[1] -replace '\\\\', '\')) } }
    }
    $ya = @($Registrados | ForEach-Object { if ("$($_.Desinstalar)" -match '(?i)steam://uninstall/(\d+)') { $matches[1] } })
    $res = New-Object System.Collections.Generic.List[object]
    $vistos = @{}
    foreach ($lib in ($libs | Select-Object -Unique)) {
        foreach ($m in @(Get-ChildItem -LiteralPath (Join-Path $lib 'steamapps') -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue)) {
            $t = ''; try { $t = [IO.File]::ReadAllText($m.FullName) } catch { continue }
            $id = if ($t -match '"appid"\s+"(\d+)"') { $matches[1] } else { continue }
            if ($id -eq '228980' -or $vistos.ContainsKey($id) -or $ya -contains $id) { continue }   # 228980: componentes comunes de Steam
            $vistos[$id] = $true
            $nom = if ($t -match '"name"\s+"([^"]+)"') { $matches[1] } else { "Juego $id" }
            $dir = if ($t -match '"installdir"\s+"([^"]+)"') { Join-Path $lib "steamapps\common\$($matches[1])" } else { '' }
            $tam = if ($t -match '"SizeOnDisk"\s+"(\d+)"') { [double]$matches[1] } else { 0 }
            $res.Add([pscustomobject]@{ Nombre = $nom; Editor = 'Steam'; Version = ''; Ubicacion = $dir; Manifiesto = $m.FullName; AppId = $id
                TamanoKB = $tam / 1KB; Fecha = $m.CreationTime; Clave = "steam:$id"; EsSteam = $true; Icono = (Join-Path $sp 'steam.exe'); Desinstalar = "steam://uninstall/$id"; Oculto = $false })
        }
    }
    $res.ToArray()
}

# ---------- Programas sin desinstalador (DirectoryFactory de BCU) ----------
# Carpetas que nunca se proponen: Windows, Microsoft, componentes compartidos, fabricantes de hardware
# (sus drivers suelen no figurar en la lista) y Steam (sus juegos van aparte)
$CarpetaNunca = '(?i)^(windows.*|microsoft.*|common files|common|internet explorer|uninstall information|reference assemblies|windowsapps|modifiablewindowsapps|windowspowershell|powershell|dotnet|msbuild|iis.*|windows kits|package cache|installshield installation information|installer|temp|tallerpc|programs|.*\.net.*|nvidia.*|intel.*|realtek.*|amd|ati.*|advanced micro devices.*|synaptics|elan.*|dell.*|hp|hewlett.*|lenovo.*|asus.*|acer.*|msi|qualcomm.*|killer.*|rivet.*|dolby.*|waves.*|conexant.*|idt|bonjour|vmware.*|virtualbox|oracle|java|steam|steamlibrary|epic games|ubisoft.*|ea games|electronic arts|origin|gog galaxy|riot games|battle\.net|rockstar games|windowsupdate|modifiable.*|defender.*)$'
$BinarioNombres = & {
    $post = New-Object System.Collections.Generic.List[string]
    foreach ($x in 'arm64', 'aarch64', '32', '64', 'x32', 'x64', 'x86', 'x86-64', 'ia32', 'ia64', 'ia-32', 'ia-64') { $post.Add($x) }
    $base = @($post)
    foreach ($c in '-', '_', ' ', '.') { foreach ($x in $base) { $post.Add("$c$x") } }
    $pre = 'bin', 'binaries', 'program', 'client', 'app', 'application', 'win', 'win7', 'win8', 'win81', 'win10'
    $n = New-Object System.Collections.Generic.List[string]
    foreach ($x in $pre) { $n.Add($x) }
    foreach ($x in $post) { $n.Add($x) }
    foreach ($a in $pre) { foreach ($b in $post) { $n.Add("$a$b") } }
    $n.ToArray()
}
function Get-Padre { param([string]$Ruta) if (-not $Ruta -or $Ruta -notmatch '^[A-Za-z]:\\.+\\') { return $null }; try { [IO.Path]::GetDirectoryName($Ruta) } catch { $null } }
function Test-NombreBinario { param([string]$N) foreach ($b in $BinarioNombres) { if ($N.StartsWith($b, [StringComparison]::OrdinalIgnoreCase)) { return $true } }; return $false }

# Qué se sabe de un ejecutable: empresa y descripción (propiedades del archivo) y quién lo firmó
function Get-QueEs { param([string]$Exe)
    $r = [pscustomobject]@{ Empresa = ''; Descripcion = ''; Firma = ''; Hardware = $false; Desconocido = $true }
    if (-not $Exe -or -not (Test-Path -LiteralPath $Exe)) { return $r }
    try { $vi = [Diagnostics.FileVersionInfo]::GetVersionInfo($Exe); $r.Empresa = "$($vi.CompanyName)".Trim(); $r.Descripcion = "$($vi.FileDescription)".Trim() }
    catch { Write-TallerLog 'Desinstalar' "Propiedades de $Exe`: $($_.Exception.Message)" }
    try {
        $sig = Get-AuthenticodeSignature -FilePath $Exe -ErrorAction Stop
        if ("$($sig.Status)" -eq 'Valid' -and "$($sig.SignerCertificate.Subject)" -match 'CN="?([^,"]+)') { $r.Firma = $matches[1].Trim() }
    } catch { Write-TallerLog 'Desinstalar' "Firma de $Exe`: $($_.Exception.Message)" }
    # "Microsoft Windows Hardware Compatibility Publisher" firma lo que viene dentro de un paquete de drivers
    $r.Hardware = ("$($r.Empresa) $($r.Firma)" -match $EmpresaHardware) -or ($r.Firma -match '(?i)Hardware Compatibility')
    $r.Desconocido = -not $r.Empresa -and -not $r.Firma
    $r
}
# Ejecutable principal de una carpeta: el de nombre más parecido, castigando desinstaladores y reportes (SortListExecutables de BCU)
function Get-ExePrincipal { param($Exes, [string]$Nombre)
    $Exes | Sort-Object { [TallerPC.BuscaRestos]::Distancia($_.Name.ToLowerInvariant(), $Nombre.ToLowerInvariant(), 3) + $(if ($_.Name -match '(?i)^uninstall(er)?\.exe$|unins00') { 20 } elseif ($_.Name -match '(?i)report|crash') { 10 } elseif ($_.Name -match '(?i)uninsta') { 4 } elseif ($_.Name -match '(?i)unins') { 2 } else { 0 }) } | Select-Object -First 1
}

function Get-SinDesinstalador { param($Registrados)
    $basesPF = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path $env:LOCALAPPDATA 'Programs'), (Join-Path $env:APPDATA 'Programs')) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique
    # Carpetas que ya son de un programa de la lista (ubicación, desinstalador e ícono, como BCU)
    $saltear = New-Object System.Collections.Generic.List[string]
    foreach ($p in $Registrados) {
        $cands = @($p.Ubicacion, (Get-Padre (Split-Comando "$($p.Desinstalar)")[0]), $(if ($p.Icono) { Get-Padre (Split-Comando (($p.Icono -split ',')[0]))[0] }))
        foreach ($c in $cands) {
            if (-not $c -or $c -notmatch '^[A-Za-z]:\\' -or $c -match '(?i)\\(system32|syswow64)') { continue }
            $c = $c.TrimEnd('\')
            if (@($basesPF | Where-Object { ($_.TrimEnd('\') + '\').StartsWith($c + '\', [StringComparison]::OrdinalIgnoreCase) }).Count) { continue }   # no saltear Program Files entero
            $saltear.Add($c)
        }
    }
    # Por seguridad: carpetas que usa Windows (servicios, tareas y lo que arranca solo)
    $usados = New-Object System.Collections.Generic.List[string]
    if ($null -eq $script:CacheServicios) { $script:CacheServicios = @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue) }
    if ($null -eq $script:CacheTareas) { $script:CacheTareas = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskPath -notlike '\Microsoft\*' }) }
    foreach ($sv in $script:CacheServicios) { $e = (Split-Comando "$($sv.PathName)")[0]; if ($e -match '^[A-Za-z]:\\') { $usados.Add($e) } }
    foreach ($t in $script:CacheTareas) { foreach ($a in @($t.Actions)) { $e = [Environment]::ExpandEnvironmentVariables("$($a.Execute)").Trim('"'); if ($e -match '^[A-Za-z]:\\') { $usados.Add($e) } } }
    foreach ($k in $ClavesArranque) {
        $props = Get-ItemProperty $k -ErrorAction SilentlyContinue
        if ($props) { foreach ($v in $props.PSObject.Properties) { if ($v.Name -notlike 'PS*') { $e = (Split-Comando "$($v.Value)")[0]; if ($e -match '^[A-Za-z]:\\') { $usados.Add($e) } } } }
    }
    foreach ($c in $CarpetasArranque) { foreach ($l in @(Get-ChildItem -LiteralPath $c -Filter *.lnk -ErrorAction SilentlyContinue)) { $e = Get-DestinoLnk $l.FullName; if ($e -match '^[A-Za-z]:\\') { $usados.Add($e) } } }
    $infos = @($Registrados | ForEach-Object { $i = New-Object TallerPC.ProgInfo; $i.Nombre = "$($_.Nombre)"; $i.Editor = "$($_.Editor)"; $i })
    $res = New-Object System.Collections.Generic.List[object]

    function Visitar { param([IO.DirectoryInfo]$D, [int]$Nivel)
        if ($Nivel -gt 2 -or $D.Name -match $CarpetaNunca) { return }
        try { if ([int]($D.Attributes -band ([IO.FileAttributes]::System -bor [IO.FileAttributes]::ReparsePoint)) -ne 0) { return } } catch { return }
        $ruta = $D.FullName.TrimEnd('\')
        foreach ($s in $saltear) { if (($ruta + '\').StartsWith($s + '\', [StringComparison]::OrdinalIgnoreCase)) { return } }
        $exes = New-Object System.Collections.Generic.List[IO.FileInfo]
        $bins = New-Object System.Collections.Generic.List[IO.DirectoryInfo]
        $otras = New-Object System.Collections.Generic.List[IO.DirectoryInfo]
        $cortas = New-Object System.Collections.Generic.List[IO.DirectoryInfo]
        try {
            foreach ($f in $D.GetFiles('*.exe')) { if ($f.Name -ne '7z.exe') { $exes.Add($f) } }
            foreach ($sd in $D.GetDirectories()) {
                if (Test-NombreBinario $sd.Name) { $bins.Add($sd); try { foreach ($f in $sd.GetFiles('*.exe')) { $exes.Add($f) } } catch {} }
                elseif ($sd.Name.Length -eq 5 -and $sd.Name[2] -eq '-') { continue }      # carpetas de idioma (es-AR)
                elseif ($sd.Name.Length -gt 3) { $otras.Add($sd) } else { $cortas.Add($sd) }
            }
        } catch { return }
        if (-not $exes.Count -and -not $bins.Count) { foreach ($x in $cortas) { $otras.Add($x) } }
        if ($exes.Count -gt 40) { return }
        $tieneRegistrado = [bool]@($saltear | Where-Object { $_.StartsWith($ruta + '\', [StringComparison]::OrdinalIgnoreCase) }).Count
        if ((-not $exes.Count -and -not $bins.Count) -or $tieneRegistrado) {
            foreach ($o in $otras) { Visitar $o ($Nivel + 1) }
            return
        }
        if (-not $exes.Count) { return }
        $lugar = if ($Nivel -gt 0 -and (Test-NombreBinario $D.Name)) { $D.Parent } else { $D }
        $nombre = $lugar.Name
        $editor = if ($Nivel -gt 0 -and $lugar.Parent) { $lugar.Parent.Name } else { '' }
        $lugarRuta = $lugar.FullName.TrimEnd('\')
        if (-not (Test-RutaSegura $lugarRuta)) { return }
        # ¿Es de un programa que ya está en la lista, con otro nombre de carpeta?
        foreach ($i in $infos) { $c = [TallerPC.BuscaRestos]::Coincidencia($i, $nombre); if ($c -ge 0 -and $c -le 2) { return } }
        # Seguridad: nada que use Windows ni drivers
        foreach ($u in $usados) { if (Test-Adentro $lugarRuta $u) { return } }
        if (@(Get-ChildItem -LiteralPath $lugarRuta -Recurse -Filter *.sys -File -ErrorAction SilentlyContinue | Select-Object -First 1).Count) { return }
        if (@($res | Where-Object { $_.Ubicacion -ieq $lugarRuta }).Count) { return }
        $principal = Get-ExePrincipal $exes $nombre
        # Qué es: si es del fabricante del equipo va a ocultos; si no dice de quién es, se avisa
        $que = $null
        try { $que = Get-QueEs $principal.FullName } catch { Write-TallerLog 'Desinstalar' "No se pudo leer qué es $($principal.FullName): $($_.Exception.Message)" }
        if (-not $que -or $null -eq $que.Desconocido) {
            # Si no se pudo averiguar, se trata como desconocido (nunca queda sin aviso)
            $que = [pscustomobject]@{ Empresa = ''; Descripcion = ''; Firma = ''; Hardware = $false; Desconocido = $true }
        }
        Write-TallerLog 'Desinstalar' ("Sin desinstalador: {0} · empresa: '{1}' · firma: '{2}'" -f $lugarRuta, $que.Empresa, $que.Firma)
        $m = [TallerPC.Escaner]::Medir($lugarRuta, 200000)
        $res.Add([pscustomobject]@{ Nombre = $nombre; Editor = $(if ($que.Empresa) { $que.Empresa } elseif ($que.Firma) { $que.Firma } else { $editor }); Version = ''; Ubicacion = $lugarRuta; Icono = $principal.FullName; TamanoKB = $m.Tam / 1KB
            Fecha = $lugar.CreationTime; Clave = "dir:$lugarRuta"; EsCarpeta = $true; Desinstalar = ''; Oculto = $que.Hardware; Hardware = $que.Hardware; Desconocido = $que.Desconocido; Descripcion = $que.Descripcion })
    }
    foreach ($b in $basesPF) {
        try { foreach ($d in ([IO.DirectoryInfo]$b).GetDirectories()) { Visitar $d 0 } } catch {}
    }
    $res.ToArray()
}
function New-Carpeta { param([string]$Ruta)
    $d = [IO.DirectoryInfo]$Ruta
    $exes = @(); try { $exes = @($d.GetFiles('*.exe')) } catch {}
    $que = $null
    try { $que = if ($exes.Count) { Get-QueEs (Get-ExePrincipal $exes $d.Name).FullName } else { Get-QueEs '' } } catch {}
    if (-not $que -or $null -eq $que.Desconocido) { $que = [pscustomobject]@{ Empresa = ''; Descripcion = ''; Firma = ''; Hardware = $false; Desconocido = $true } }
    [pscustomobject]@{ Nombre = $d.Name; Editor = $(if ($que.Empresa) { $que.Empresa } else { $que.Firma }); Version = ''; Ubicacion = $Ruta.TrimEnd('\')
        Icono = ''; TamanoKB = 0; Fecha = $null; Clave = "dir:$Ruta"; EsCarpeta = $true; Desinstalar = ''; Oculto = $que.Hardware; Hardware = $que.Hardware; Desconocido = $que.Desconocido; Descripcion = $que.Descripcion }
}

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
        'steam'       { 'Steam te pide confirmar en su ventana y borra el juego. Va primero, mientras estás.' }
        'manual'      { 'No tiene desinstalador: su carpeta se lleva al respaldo.' }
        'msi-ventana' { 'Se abre el instalador de Windows y pide permiso (McKay System está sin permisos de administrador). Va primero, mientras estás.' }
        default       { 'Se abre su propio desinstalador: seguí sus pasos. Va primero, mientras estás.' }
    }
}

# ===================== PASO 1: elegir programas =====================
if ($Modo -eq 'Analizar' -and -not $Ids.Count) {
    Paso 'Leyendo los programas instalados' 5
    $lista = @(Get-Lista)
    Paso 'Leyendo las apps de la Microsoft Store' 5
    $apps = @(Get-AppsStore -IncluirOcultos)
    Paso 'Buscando juegos de Steam' 5
    $steam = @(Get-JuegosSteam $lista)
    Paso 'Buscando programas sin desinstalador' 5
    $sueltos = @()
    try { $sueltos = @(Get-SinDesinstalador $lista) } catch { Log "   No se pudieron buscar programas sin desinstalador: $($_.Exception.Message)" 'Yellow' }
    Paso 'Viendo cuáles están abiertos' 5
    $procs = Get-Procesos
    $todos = @($lista) + @($apps) + @($steam) + @($sueltos) | Sort-Object Nombre
    foreach ($p in $todos) {
        $partes = @()
        if ($p.Hardware) { $partes += 'OCULTO: parece del fabricante de tu equipo o de un driver. Mejor no tocarlo' }
        elseif ($p.Oculto) { $partes += 'OCULTO: lo usan Windows u otros programas. Quitalo solo si sabés para qué es' }
        if ($p.EsCarpeta -and $p.Desconocido) { $partes += 'No se sabe bien qué es (no dice de qué empresa es). Si no lo reconocés, mejor no lo quites' }
        elseif ($p.EsCarpeta -and $p.Descripcion -and $p.Descripcion -ne $p.Nombre) { $partes += $p.Descripcion }
        $abiertos = @(Get-AbiertosDe $p $procs)
        if ($abiertos.Count) { $partes += 'Abierto ahora' }
        if (-not $p.EsStore -and -not $p.EsCarpeta -and -not $p.EsSteam -and (Test-EntradaRota $p)) { $partes += 'Ya no está instalado (su desinstalador no existe)' }
        if ($p.EsStore) { $partes += 'App de la Microsoft Store' }
        if ($p.EsSteam -or "$($p.Desinstalar)" -match '(?i)steam://') { $partes += 'Juego de Steam' }
        if ($p.EsCarpeta) { $partes += "Sin desinstalador: no figura en la lista de Windows · $($p.Ubicacion)" }
        if ($p.Editor) { $partes += $p.Editor }
        if ($p.Version) { $partes += "versión $($p.Version)" }
        if ($p.Fecha) { $partes += ('instalado el {0:dd/MM/yyyy}' -f $p.Fecha) }
        $tam = if ($p.TamanoKB -gt 0) { Format-Tamano ($p.TamanoKB * 1KB) } else { '' }
        $letra = $p.Nombre.Substring(0, 1).ToUpper()
        if ($letra -notmatch '[A-ZÁÉÍÓÚÑ]') { $letra = '#' }
        $num = 0L; if ($p.Fecha -is [datetime]) { $num = [long]$p.Fecha.ToString('yyyyMMdd') }
        $id = if ($p.EsStore -or $p.EsCarpeta -or $p.EsSteam) { $p.Clave } else { "prog:$($p.Clave)" }
        $img = if ($p.EsStore) { $p.Logo } else { "$($p.Icono)" }
        Add-Item -Id $id -Grupo $letra -Titulo $p.Nombre -Detalle ($partes -join ' · ') -Tamano $tam -Marcado $false -Imagen $img -Fecha $num -Oculto ([bool]$p.Oculto)
    }
    Log ("   {0}, {1} de la Store, {2} de Steam y {3} sin desinstalador. Ocultos: {4}." -f (Plural @($lista | Where-Object { -not $_.Oculto }).Count 'programa' 'programas'), (Plural @($apps | Where-Object { -not $_.Oculto }).Count 'app' 'apps'), (Plural $steam.Count 'juego' 'juegos'), (Plural $sueltos.Count 'programa' 'programas'), @($todos | Where-Object { $_.Oculto }).Count)
    if ($Sync) { $Sync.Fase = 'Elegir' }
    Publish-Items
    return
}

# ===================== PASO 2: revisar qué se va a hacer =====================
if ($Modo -eq 'Analizar') {
    $todos = @(Get-Lista)
    # Los demás programas instalados (para no proponer carpetas que usa otro)
    function Get-InfoOtros { param([string]$Excepto)
        [TallerPC.ProgInfo[]]@($todos | Where-Object { $_.Clave -ne $Excepto } | ForEach-Object { $i = New-Object TallerPC.ProgInfo; $i.Nombre = "$($_.Nombre)"; $i.Editor = "$($_.Editor)"; $i.Ubicacion = "$($_.Ubicacion)"; $i })
    }
    $apps = @(); $steam = @()
    if (@($Ids | Where-Object { $_ -like 'app:*' }).Count) { $apps = @(Get-AppsStore -IncluirOcultos) }
    if (@($Ids | Where-Object { $_ -like 'steam:*' }).Count) { $steam = @(Get-JuegosSteam $todos) }
    $procs = Get-Procesos
    $elegidos = @($Ids | Where-Object { $_ -like 'prog:*' -or $_ -like 'app:*' -or $_ -like 'steam:*' -or $_ -like 'dir:*' })
    Add-Item -Id 'info:como' -Grupo 'Cómo funciona' -Titulo 'Nada se borra directo' -Detalle 'Primero se desinstala con su propio desinstalador. Solo si quedó desinstalado, lo marcado se lleva a una carpeta de respaldo de McKay System: si algo hacía falta, se puede devolver a su lugar.'
    $n = 0
    foreach ($e in $elegidos) {
        if ($e -like 'app:*') { $p = $apps | Where-Object { $_.Clave -eq $e } | Select-Object -First 1; $clave = $e }
        elseif ($e -like 'steam:*') { $p = $steam | Where-Object { $_.Clave -eq $e } | Select-Object -First 1; $clave = $e }
        elseif ($e -like 'dir:*') { $clave = $e; $p = if (Test-Path -LiteralPath $e.Substring(4)) { New-Carpeta $e.Substring(4) } else { $null } }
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
        $rota = (-not $p.EsStore -and -not $p.EsCarpeta -and -not $p.EsSteam) -and (Test-EntradaRota $p)
        if ($p.EsCarpeta) {
            $aviso = if ($p.Hardware) { "Parece del fabricante de tu equipo o de un driver ($($p.Editor)): mejor no tocarlo. " }
                     elseif ($p.Desconocido) { 'No se sabe bien qué es: no dice de qué empresa es. Si no lo reconocés, mejor no lo quites. ' }
                     else { "De $($p.Editor). " }
            Add-Item -Id "manual:$clave" -Grupo $g -Titulo "Quitar $($p.Nombre) a mano" -Detalle ("{0}No tiene desinstalador (programa portable o instalación perdida): su carpeta se lleva al respaldo, con todo lo que tiene, y se puede devolver. {1}" -f $aviso, $p.Ubicacion) -Tamano (Format-Tamano (Get-TamanoCarpeta $p.Ubicacion)) -Marcado (-not $p.Desconocido -and -not $p.Hardware)
        } elseif ($rota) {
            $necesita = ($p.Clave -like 'HKEY_LOCAL_MACHINE*') -and -not $EsAdmin
            Add-Item -Id "quitar:$clave" -Grupo $g -Titulo "Quitar $($p.Nombre) de la lista de programas" -Detalle ("Ya no está instalado: su desinstalador no existe. Se quita de la lista (queda copia .reg) y se limpian sus restos.{0}" -f $(if ($necesita) { ' Necesita abrir McKay System con permisos de administrador.' } else { '' })) -Marcado (-not $necesita)
        } else {
            $det = Format-Forma (Get-FormaDesinstalar $p)
            if ($p.Oculto) { $det = "Es un componente oculto: lo puede necesitar Windows u otro programa. $det" }
            Add-Item -Id "desinst:$clave" -Grupo $g -Titulo "Desinstalar $($p.Nombre)" -Detalle $det -Marcado $true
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
            if ($p.EsCarpeta) { $hallados = @($hallados | Where-Object { $_.Registro -or -not (Test-Adentro $p.Ubicacion $_.Ruta) }) }
            $seguros = New-Object System.Collections.Generic.List[string]
            $filas = New-Object System.Collections.Generic.List[object]      # se agregan al final: primero los seguros
            foreach ($r in $hallados) {
                $ruta = $r.Ruta
                $esSeguro = ($r.Confianza -in 'Buena', 'MuyBuena') -and -not $p.Oculto      # de un oculto, todo se revisa a mano
                # Si ya está incluida su carpeta (o clave) madre segura, no se repite
                if (@($seguros | Where-Object { ($ruta.TrimEnd('\') + '\').StartsWith($_ + '\', [StringComparison]::OrdinalIgnoreCase) }).Count) { continue }
                if ($r.Registro) {
                    $nec = ($ruta -like 'HKEY_LOCAL_MACHINE*') -and -not $EsAdmin
                    $motivo = if ($esSeguro) { $r.MejorMotivo } else { $r.PeorMotivo }
                    $det = "$motivo. Se guarda una copia (.reg) antes de quitarla.$(if ($nec) { ' Necesita permisos de administrador: sin ellos se saltea.' })"
                    $filas.Add([pscustomobject]@{ Id = "reg:$clave|$ruta"; Grupo = $(if ($esSeguro) { $gSeg } else { $gRev }); Titulo = "Configuración en el registro: $(Format-Clave $ruta)"; Detalle = $det; Tamano = ''; Marcado = ($esSeguro -and -not $nec) })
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
                    $filas.Add([pscustomobject]@{ Id = "resto:$clave|$ruta"; Grupo = $(if ($esSeguro -and -not $personal) { $gSeg } else { $gRev }); Titulo = $tit; Detalle = $det; Tamano = (Format-Tamano $m.Tam); Marcado = ($esSeguro -and -not $personal -and -not $nec) })
                }
                if ($esSeguro) { $seguros.Add($ruta.TrimEnd('\')) }
            }
            # Arranque, tareas, servicios y accesos directos (solo si quedan después)
            foreach ($o in @(Get-OtrosRestos $p)) {
                # Un acceso directo dentro de una carpeta que ya se propone mover no se repite
                if ($o.Tipo -eq 'lnk' -and @($seguros | Where-Object { Test-Adentro $_ $o.Dato }).Count) { continue }
                $nec = $o.Admin -and -not $EsAdmin
                $det = 'Normalmente lo quita el desinstalador. Si queda, se quita con copia.' + $(if ($nec) { ' Necesita permisos de administrador: sin ellos se saltea.' } else { '' })
                $filas.Add([pscustomobject]@{ Id = "$($o.Tipo):$clave|$($o.Dato)"; Grupo = $(if ($p.Oculto) { $gRev } else { $gSeg }); Titulo = $o.Titulo; Detalle = $det; Tamano = ''; Marcado = (-not $nec -and -not $p.Oculto) })
            }
            foreach ($f in @($filas | Where-Object { $_.Grupo -eq $gSeg }) + @($filas | Where-Object { $_.Grupo -ne $gSeg })) {
                Add-Item -Id $f.Id -Grupo $f.Grupo -Titulo $f.Titulo -Detalle $f.Detalle -Tamano $f.Tamano -Marcado $f.Marcado
            }
        }
    }
    Publish-Items
    Write-TallerLog 'Desinstalar' "Revisión de $(Plural $n 'programa' 'programas')"
    return
}

# ===================== EJECUTAR =====================
$todos = @(Get-Lista)
$apps = @(); $steam = @()
if (@($Ids | Where-Object { $_ -like 'desinst:app:*' }).Count) { $apps = @(Get-AppsStore -IncluirOcultos) }
if (@($Ids | Where-Object { $_ -like 'desinst:steam:*' }).Count) { $steam = @(Get-JuegosSteam $todos) }
$respaldo = Join-Path $TallerDatos ('respaldos\desinstalados_{0:yyyy-MM-dd_HHmm}' -f (Get-Date))
$script:PideReinicio = $false
$res = New-Object System.Collections.Generic.List[string]
$movido = 0.0

# Qué hacer con cada uno: primero los que abren ventana (mientras estás), después los silenciosos
$objetivos = New-Object System.Collections.Generic.List[object]
foreach ($id in $Ids) {
    if ($id -like 'desinst:*') { $clave = $id.Substring(8); $accion = 'desinstalar' }
    elseif ($id -like 'quitar:*') { $clave = $id.Substring(7); $accion = 'quitar' }
    elseif ($id -like 'manual:*') { $clave = $id.Substring(7); $accion = 'manual' }
    else { continue }
    $p = if ($clave -like 'app:*') { $apps | Where-Object { $_.Clave -eq $clave } | Select-Object -First 1 }
         elseif ($clave -like 'steam:*') { $steam | Where-Object { $_.Clave -eq $clave } | Select-Object -First 1 }
         elseif ($clave -like 'dir:*') { if (Test-Path -LiteralPath $clave.Substring(4)) { New-Carpeta $clave.Substring(4) } }
         else { $todos | Where-Object { $_.Clave -eq $clave } | Select-Object -First 1 }
    if (-not $p) { continue }
    $forma = if ($accion -in 'quitar', 'manual') { $accion } else { Get-FormaDesinstalar $p }
    $orden = if ($forma -in 'ventana', 'msi-ventana', 'steam') { 0 } else { 1 }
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
[void](New-PuntoRestauracion 'McKay System - antes de desinstalar')

foreach ($o in $objetivos) {
    if ($Sync -and $Sync.Cancelado) { break }
    $p = $o.P; $clave = $o.Clave
    Paso $(if ($o.Accion -eq 'quitar') { "Quitando $($p.Nombre) de la lista" } elseif ($o.Accion -eq 'manual') { "Quitando $($p.Nombre) a mano" } else { "Desinstalando $($p.Nombre)" }) $total
    if ($Ids -contains "cerrar:$clave") { Close-Programa $p }
    $ok = $false
    try {
        if ($o.Accion -eq 'quitar') {
            $nat = Format-Clave $p.Clave
            if (Save-Reg $nat "lista_$($p.Nombre)") { Remove-Item -Path "Registry::$($p.Clave)" -Recurse -Force -ErrorAction Stop }
            $ok = -not (Test-Path "Registry::$($p.Clave)")
        } elseif ($o.Accion -eq 'manual') {
            if (-not (Test-RutaSegura $p.Ubicacion)) { throw "la carpeta $($p.Ubicacion) no se puede mover desde McKay System." }
            Log "   Llevando la carpeta al respaldo: $($p.Ubicacion)"
            $movido += Move-AlRespaldo $p.Ubicacion $respaldo
            $ok = -not (Test-Path -LiteralPath $p.Ubicacion)
            if (-not $ok) { Add-Aviso 'su carpeta no se pudo mover entera (¿algún archivo en uso?).' $p.Nombre }
        } elseif ($p.EsSteam) {
            Log '   Steam te pide confirmar en su ventana: aceptá para desinstalar el juego.' 'Yellow'
            Start-Process "steam://uninstall/$($p.AppId)"
            $limite = (Get-Date).AddMinutes(10)
            while ((Test-Path -LiteralPath $p.Manifiesto) -and (Get-Date) -lt $limite -and -not ($Sync -and $Sync.Cancelado)) { Start-Sleep -Seconds 2 }
            $ok = -not (Test-Path -LiteralPath $p.Manifiesto)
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
    $res.Add(("{0}: {1}{2}." -f $p.Nombre, $(if ($o.Accion -eq 'quitar') { 'quitado de la lista' } else { 'desinstalado' }), $(if ($nRestos) { " y $(Plural $nRestos 'resto quitado' 'restos quitados')" } else { '' })))
    Write-TallerLog 'Desinstalar' ("{0}: {1} ({2} restos)" -f $(if ($o.Accion -eq 'quitar') { 'Quitado de la lista' } else { 'Desinstalado' }), $p.Nombre, $nRestos)
}

$txt = ($res.ToArray()) -join "`n"
if ($movido -gt 0 -or (Test-Path $respaldo)) {
    $txt += "`n`nLo quitado ({0}) quedó en {1}. Si todo anda bien, Limpiar lo borra después de 30 días; si algo hacía falta, copialo de vuelta a su lugar (los .reg se vuelven a cargar con doble clic)." -f (Format-Tamano $movido), $respaldo
}
Set-Resumen -Titulo 'Desinstalación terminada' -Texto $txt -Reinicio $script:PideReinicio
