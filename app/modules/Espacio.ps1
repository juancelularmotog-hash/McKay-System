#requires -version 5.1
<#
    TALLER PC - Módulo Qué ocupa el disco
    -------------------------------------
    Solo mira: no borra, no mueve y no cambia nada.
    Paso 1 (Analizar sin Ids): elegís qué discos revisar.
    Paso 2 (Analizar con Ids): recorre los discos elegidos y muestra qué tipo de
            archivos ocupan más, las carpetas más pesadas (también adentro de
            Documentos, Videos, Descargas y los datos de programas), los archivos
            más grandes, los que no cambian hace más de un año, los juegos
            instalados, las grabaciones de juegos, instaladores olvidados y copias
            o máquinas virtuales. Cada cosa tiene un botón para abrirla y decidir vos.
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

if ($Modo -eq 'Ejecutar') {
    Set-Resumen -Titulo 'Nada para aplicar' -Texto 'Esta sección solo muestra qué ocupa lugar: no borra nada.'
    return
}

# ===================== PASO 1: elegir qué revisar =====================
if (-not $Ids.Count) {
    Paso 'Buscando los discos' 1
    $sis = $env:SystemDrive
    foreach ($d in @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3 OR DriveType=2' | Sort-Object DeviceID)) {
        if (-not $d.Size) { continue }
        $usado = [double]$d.Size - [double]$d.FreeSpace
        $nombre = if ($d.DeviceID -eq $sis) { 'Windows' } elseif ($d.VolumeName) { $d.VolumeName } elseif ($d.DriveType -eq 2) { 'Pendrive o disco externo' } else { 'Disco' }
        Add-Item -Id "disco:$($d.DeviceID)\" -Grupo 'Elegí qué revisar' -Titulo "$($d.DeviceID) · $nombre" -Detalle ("{0} usados de {1} · {2} libres" -f (Format-Tamano $usado), (Format-Tamano $d.Size), (Format-Tamano $d.FreeSpace)) -Tamano (Format-Tamano $usado) -Marcado ($d.DeviceID -eq $sis)
    }
    Add-Item -Id "carpeta:$env:USERPROFILE" -Grupo 'Más rápido' -Titulo 'Solo tu carpeta de usuario' -Detalle "Documentos, Descargas, Videos, Imágenes y los datos de tus programas ($env:USERPROFILE). Tarda menos que un disco entero." -Marcado $false
    Log '   Elegí qué revisar. Un disco entero tarda de 1 a 5 minutos según cuántos archivos tenga.'
    if ($Sync) { $Sync.Fase = 'Elegir' }
    Publish-Items
    return
}

# ===================== PASO 2: revisar =====================
$cs = Join-Path $AppDir 'core\Escaner.cs'
if (-not ('TallerPC.Escaner' -as [type])) { Add-Type -Path $cs -ErrorAction Stop }

$objetivos = @($Ids | Where-Object { $_ -like 'disco:*' -or $_ -like 'carpeta:*' } | ForEach-Object { ($_ -split ':', 2)[1] })
# si se eligió un disco entero, la carpeta de usuario ya queda adentro
$discos = @($objetivos | Where-Object { $_ -match '^[A-Za-z]:\\$' })
$objetivos = @($objetivos | Where-Object { $o = $_; $o -match '^[A-Za-z]:\\$' -or -not @($discos | Where-Object { $o.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) }).Count })
$varios = $objetivos.Count -gt 1
$total = $objetivos.Count * 2 + 1
$n = 0
$mostradas = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)

function Add-Info { param([string]$Grupo, [string]$Titulo, [string]$Detalle, [double]$Bytes = -1, [string]$Url = '', [string]$Id = '')
    $script:n++
    $idf = if ($Id) { $Id } else { "info:$($script:n)" }
    $tam = if ($Bytes -ge 0) { Format-Tamano $Bytes } else { '' }
    Add-Item -Id $idf -Grupo $Grupo -Titulo $Titulo -Detalle $Detalle -Tamano $tam -Url $Url -Marcado $false
    if ($Url) { [void]$mostradas.Add($Url.TrimEnd('\')) }
}
function Pct { param([double]$Parte, [double]$Todo) if ($Todo -le 0) { return '0 %' }; $p = 100 * $Parte / $Todo; if ($p -lt 1) { 'menos del 1 %' } else { '{0:N0} %' -f $p } }

# Qué es cada carpeta conocida
$Pistas = @{
    'windows' = 'Windows. No se toca.'; 'program files' = 'Programas instalados. Se quitan desde Desinstalar a fondo.'; 'program files (x86)' = 'Programas instalados (32 bits). Se quitan desde Desinstalar a fondo.'
    'programdata' = 'Datos que los programas comparten entre todos los usuarios.'; 'users' = 'Las carpetas de cada usuario de esta PC.'; '$recycle.bin' = 'La papelera de reciclaje.'
    'appdata' = 'Configuración y caché de tus programas. Suele crecer sin que te des cuenta.'; 'local' = 'Datos y caché de los programas (AppData\Local).'; 'roaming' = 'Configuración de los programas (AppData\Roaming).'
    'documents' = 'Tus documentos, y lo que algunos juegos y programas guardan ahí.'; 'downloads' = 'Lo que bajaste de internet.'; 'videos' = 'Tus videos y grabaciones de pantalla o de juegos.'
    'pictures' = 'Fotos y capturas de pantalla.'; 'music' = 'Tu música.'; 'desktop' = 'El escritorio.'; 'onedrive' = 'Archivos de OneDrive guardados en esta PC.'
    'my games' = 'Partidas guardadas, configuración, capturas y videos de juegos.'; 'captures' = 'Grabaciones y capturas de la barra de juegos de Windows (Win + G).'
    'radeon relive' = 'Grabaciones de AMD.'; 'medal' = 'Clips grabados con Medal.'; 'overwolf' = 'Grabaciones de Overwolf / Outplayed.'; 'screenshots' = 'Capturas de pantalla.'
    'steamlibrary' = 'Biblioteca de juegos de Steam.'; 'xboxgames' = 'Juegos de Xbox / Game Pass.'; 'packages' = 'Datos de las apps de la Microsoft Store.'; 'temp' = 'Temporales: se limpian desde Limpiar.'
    'windows.old' = 'La instalación anterior de Windows: se borra desde Limpiar.'; 'system volume information' = 'Puntos de restauración de Windows.'; 'docker' = 'Imágenes y contenedores de Docker.'
    'node_modules' = 'Dependencias de proyectos de programación: se vuelven a bajar con npm install.'; 'google' = 'Datos de Chrome y otros programas de Google.'; 'microsoft' = 'Datos de programas de Microsoft.'
    'nvidia' = 'Datos y caché de NVIDIA.'; 'discord' = 'Datos y caché de Discord.'; 'spotify' = 'Caché de Spotify y canciones guardadas.'; 'steam' = 'Steam y, a veces, sus juegos.'
}
function Get-Pista { param([string]$Ruta)
    $hoja = (Split-Path $Ruta -Leaf).ToLower()
    if ($Pistas.ContainsKey($hoja)) { return $Pistas[$hoja] }
    return ''
}
function Add-Carpetas { param($Escaner, [string]$Carpeta, [string]$Grupo, [int]$Max, [double]$Minimo, [double]$Base)
    foreach ($h in @($Escaner.Hijos($Carpeta, $Max))) {
        if ($h.Tam -lt $Minimo) { continue }
        $p = Get-Pista $h.Ruta
        $det = (@($p, "$(Pct $h.Tam $Base) de lo revisado", $h.Ruta) | Where-Object { $_ }) -join ' · '
        Add-Info -Grupo $Grupo -Titulo (Split-Path $h.Ruta -Leaf) -Detalle $det -Bytes $h.Tam -Url $h.Ruta
    }
}

$Explica = @{
    'Windows' = 'Windows, su memoria virtual y el archivo de hibernación. No se toca.'
    'Programas' = 'Programas instalados y sus datos compartidos.'
    'Juegos' = 'Juegos de Steam, Epic, Xbox y otros lanzadores.'
    'Videos' = 'Incluye grabaciones de juegos y de pantalla.'
    'Imágenes' = 'Fotos y capturas.'
    'Música y audio' = 'Música, grabaciones y audios.'
    'Documentos' = 'PDF, Word, Excel, PowerPoint y similares.'
    'Instaladores y comprimidos' = 'Si ya instalaste el programa o descomprimiste el archivo, suelen sobrar.'
    'Datos y caché de programas' = 'Configuración y caché de tus programas (AppData).'
    'Discos virtuales e imágenes de sistema' = 'Máquinas virtuales, WSL, emuladores e imágenes de Windows.'
    'Otros' = 'Todo lo demás.'
}

$perfil = $env:USERPROFILE.TrimEnd('\')
$docs = [Environment]::GetFolderPath('MyDocuments')
$vids = [Environment]::GetFolderPath('MyVideos')
$fotos = [Environment]::GetFolderPath('MyPictures')
$desc = Join-Path $perfil 'Downloads'
try { $d = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction Stop).'{374DE290-123F-4565-9164-39C4925E467B}'; if ($d) { $desc = [Environment]::ExpandEnvironmentVariables($d) } } catch {}

$granTotal = 0.0
foreach ($obj in $objetivos) {
    if ($Sync -and $Sync.Cancelado) { break }
    $pre = if ($varios) { "$($obj.TrimEnd('\')) · " } else { '' }
    Paso "Recorriendo $obj (puede tardar unos minutos)" $total
    $e = New-Object TallerPC.Escaner
    if ($Sync) { $e.Sync = $Sync }
    $ini = Get-Date
    $e.Escanear($obj)
    if ($e.Cancelado) { Log '   Cancelado.' 'Yellow'; break }
    $seg = [int]((Get-Date) - $ini).TotalSeconds
    Log ("   {0}: {1} en {2:N0} archivos y {3:N0} carpetas ({4} s)." -f $obj, (Format-Tamano $e.Total), $e.Archivos, $e.Carpetas, $seg)
    $granTotal += $e.Total
    $base = [double][math]::Max([double]1, [double]$e.Total)

    Paso "Ordenando lo que encontró en $obj" $total
    $sinAcc = if ($e.SinAcceso) { " · {0:N0} carpetas de Windows no se pueden leer (es normal)" -f $e.SinAcceso } else { '' }
    Add-Info -Id "info:total:$obj" -Grupo "${pre}Resumen" -Titulo "Revisado: $obj" -Detalle ("{0:N0} archivos en {1:N0} carpetas{2}." -f $e.Archivos, $e.Carpetas, $sinAcc) -Bytes $e.Total

    # Por tipo
    foreach ($kv in @($e.TamCategoria.GetEnumerator() | Sort-Object Value -Descending)) {
        if ($kv.Value -lt 1MB) { continue }
        $cant = $e.CantCategoria[$kv.Key]
        Add-Info -Grupo "${pre}Qué tipo de archivos ocupan más" -Titulo $kv.Key -Detalle ("{0} · {1:N0} archivos · {2} de lo revisado" -f $Explica[$kv.Key], $cant, (Pct $kv.Value $base)) -Bytes $kv.Value
    }

    # Carpetas principales
    Add-Carpetas $e $obj "${pre}Carpetas principales" 10 (100MB) $base

    # Adentro de tu usuario y sus carpetas
    if ($perfil.StartsWith($obj.TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase)) {
        Add-Carpetas $e $perfil 'Tu carpeta de usuario' 10 (50MB) $base
        foreach ($c in @(@($docs, 'Adentro de Documentos'), @($vids, 'Adentro de Videos'), @($desc, 'Adentro de Descargas'), @($fotos, 'Adentro de Imágenes'), @((Join-Path $perfil 'AppData\Local'), 'Datos de programas (AppData\Local)'), @((Join-Path $perfil 'AppData\Roaming'), 'Configuración de programas (AppData\Roaming)'))) {
            if ($c[0] -and (Test-Path -LiteralPath $c[0])) { Add-Carpetas $e $c[0] $c[1] 8 (30MB) $base }
        }
        # Instaladores y comprimidos sueltos en Descargas
        if (Test-Path -LiteralPath $desc) {
            $inst = @(Get-ChildItem -LiteralPath $desc -File -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^(?i)\.(exe|msi|msix|iso|zip|rar|7z|img)$' })
            if ($inst.Count) {
                $suma = ($inst | Measure-Object Length -Sum).Sum
                Add-Info -Grupo 'Instaladores y comprimidos en Descargas' -Titulo ("{0} instaladores y archivos comprimidos" -f $inst.Count) -Detalle 'Si ya instalaste el programa o sacaste lo que tenía adentro, normalmente sobran.' -Bytes $suma -Url $desc
                foreach ($f in @($inst | Sort-Object Length -Descending | Select-Object -First 6)) {
                    if ($f.Length -lt 20MB) { continue }
                    Add-Info -Grupo 'Instaladores y comprimidos en Descargas' -Titulo $f.Name -Detalle ("Bajado el {0:dd/MM/yyyy}" -f $f.LastWriteTime) -Bytes $f.Length -Url $f.FullName
                }
            }
        }
    }

    # Grabaciones y capturas de juegos (lugares conocidos)
    $grab = @(
        @((Join-Path $vids 'Captures'), 'Barra de juegos de Windows (Win + G)'), @((Join-Path $vids 'Radeon ReLive'), 'AMD ReLive'),
        @((Join-Path $vids 'Medal'), 'Medal'), @((Join-Path $vids 'Overwolf'), 'Overwolf / Outplayed'), @((Join-Path $vids 'NVIDIA'), 'NVIDIA'),
        @((Join-Path $fotos 'Screenshots'), 'Capturas de pantalla de Windows'), @((Join-Path $docs 'My Games'), 'Juegos: partidas, capturas y videos')
    )
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if ($steam) {
        foreach ($s in @(Get-ChildItem (Join-Path ($steam -replace '/', '\') 'userdata\*\760\remote') -Directory -ErrorAction SilentlyContinue)) { $grab += , @($s.FullName, 'Capturas de pantalla de Steam') }
    }
    foreach ($g in $grab) {
        if (-not $g[0].StartsWith($obj.TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $g[0])) { continue }
        $t = $e.TamDe($g[0]); if ($t -lt 0) { $t = Get-TamanoCarpeta $g[0] }
        if ($t -ge 50MB) { Add-Info -Grupo 'Grabaciones y capturas de juegos' -Titulo $g[1] -Detalle "Se van juntando con el tiempo y casi nunca se miran todas · $($g[0])" -Bytes $t -Url $g[0] }
    }
    foreach ($a in @($e.Grandes | Where-Object { $_.Categoria -eq 'Videos' -and -not $_.Ruta.StartsWith($vids, [StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 8)) {
        Add-Info -Grupo 'Videos grandes fuera de la carpeta Videos' -Titulo (Split-Path $a.Ruta -Leaf) -Detalle ("Modificado el {0:dd/MM/yyyy} · {1}" -f $a.Fecha, (Split-Path $a.Ruta -Parent)) -Bytes $a.Tam -Url $a.Ruta
    }

    # Juegos instalados (por lanzador)
    $libs = @($e.TerminanEn([string[]]@('\steamapps\common', '\Epic Games', '\Riot Games', '\EA Games', '\Ubisoft Game Launcher\games', '\GOG Galaxy\Games', '\XboxGames', '\Rockstar Games', '\EA Games\Games')))
    $juegos = New-Object System.Collections.Generic.List[object]
    foreach ($l in $libs) {
        $lanz = if ($l.Ruta -match '(?i)steamapps') { 'Steam' } elseif ($l.Ruta -match '(?i)Epic') { 'Epic Games' } elseif ($l.Ruta -match '(?i)Riot') { 'Riot' } elseif ($l.Ruta -match '(?i)\\EA') { 'EA' } elseif ($l.Ruta -match '(?i)Ubisoft') { 'Ubisoft' } elseif ($l.Ruta -match '(?i)GOG') { 'GOG' } elseif ($l.Ruta -match '(?i)XboxGames') { 'Xbox' } else { 'Rockstar' }
        foreach ($j in @($e.Hijos($l.Ruta, 60))) {
            if ($j.Tam -lt 200MB -or (Split-Path $j.Ruta -Leaf) -match '^(?i)(Launcher|DirectXRedist|Steamworks Shared|Riot Client|GameSave|Content)$') { continue }
            $juegos.Add([pscustomobject]@{ R = $j.Ruta; T = $j.Tam; L = $lanz })
        }
    }
    foreach ($j in @($juegos | Sort-Object T -Descending | Select-Object -First 25)) {
        Add-Info -Grupo 'Juegos instalados' -Titulo (Split-Path $j.R -Leaf) -Detalle "$($j.L) · para quitarlo usá su lanzador, así no perdés partidas guardadas · $($j.R)" -Bytes $j.T -Url $j.R
    }

    # Copias y máquinas virtuales que suelen olvidarse
    $copias = @(
        @((Join-Path $env:APPDATA 'Apple Computer\MobileSync\Backup'), 'Copias de seguridad de iPhone o iPad'),
        @((Join-Path $perfil 'Apple\MobileSync\Backup'), 'Copias de seguridad de iPhone o iPad'),
        @((Join-Path $perfil 'VirtualBox VMs'), 'Máquinas virtuales de VirtualBox'),
        @((Join-Path $perfil '.android\avd'), 'Emuladores de Android'),
        @((Join-Path $env:LOCALAPPDATA 'Docker'), 'Docker'),
        @((Join-Path $perfil '.gradle'), 'Caché de Gradle (programación)'),
        @((Join-Path $perfil '.m2'), 'Caché de Maven (programación)'),
        @((Join-Path $perfil '.nuget\packages'), 'Caché de NuGet (programación)'),
        @((Join-Path $env:LOCALAPPDATA 'pip\Cache'), 'Caché de pip (Python)'),
        @((Join-Path $obj 'Windows.old'), 'Instalación anterior de Windows (se borra desde Limpiar)')
    )
    foreach ($c in $copias) {
        if (-not $c[0].StartsWith($obj.TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $c[0]) -or $mostradas.Contains($c[0].TrimEnd('\'))) { continue }
        $t = $e.TamDe($c[0]); if ($t -lt 0) { $t = Get-TamanoCarpeta $c[0] }
        if ($t -ge 100MB) { Add-Info -Grupo 'Copias y máquinas virtuales que suelen olvidarse' -Titulo $c[1] -Detalle $c[0] -Bytes $t -Url $c[0] }
    }
    foreach ($a in @($e.Grandes | Where-Object { $_.Categoria -like 'Discos virtuales*' } | Select-Object -First 6)) {
        Add-Info -Grupo 'Copias y máquinas virtuales que suelen olvidarse' -Titulo (Split-Path $a.Ruta -Leaf) -Detalle ("Disco virtual o imagen de sistema · {0}" -f (Split-Path $a.Ruta -Parent)) -Bytes $a.Tam -Url $a.Ruta
    }
    foreach ($nm in @($e.TerminanEn([string[]]@('\node_modules')) | Select-Object -First 5)) {
        if ($nm.Tam -ge 200MB) { Add-Info -Grupo 'Copias y máquinas virtuales que suelen olvidarse' -Titulo 'node_modules' -Detalle "Dependencias de un proyecto: se vuelven a bajar con npm install · $($nm.Ruta)" -Bytes $nm.Tam -Url $nm.Ruta }
    }

    # Donde se junta el espacio (lo que no apareció arriba)
    $min = [math]::Max([double]500MB, [double]($base * 0.01))
    foreach ($c in @($e.Destacadas([long]$min, 20, 2))) {
        if ($mostradas.Contains($c.Ruta.TrimEnd('\'))) { continue }
        $p = Get-Pista $c.Ruta
        Add-Info -Grupo "${pre}Otras carpetas donde se junta espacio" -Titulo (Split-Path $c.Ruta -Leaf) -Detalle ((@($p, $c.Ruta) | Where-Object { $_ }) -join ' · ') -Bytes $c.Tam -Url $c.Ruta
    }

    # Archivos más grandes
    foreach ($a in @($e.Grandes | Select-Object -First 20)) {
        $hoja = (Split-Path $a.Ruta -Leaf).ToLower()
        $det = switch ($hoja) {
            'pagefile.sys'  { 'Memoria virtual de Windows. No se borra: Windows la necesita.' }
            'hiberfil.sys'  { 'Archivo de hibernación e inicio rápido. Se puede achicar desde Limpiar.' }
            'swapfile.sys'  { 'Memoria de las apps de la Tienda. No se borra.' }
            default         { "{0} · modificado el {1:dd/MM/yyyy} · {2}" -f $a.Categoria, $a.Fecha, (Split-Path $a.Ruta -Parent) }
        }
        Add-Info -Grupo "${pre}Archivos más grandes" -Titulo (Split-Path $a.Ruta -Leaf) -Detalle $det -Bytes $a.Tam -Url $a.Ruta
    }

    # Grandes y sin cambios hace más de un año
    foreach ($a in @($e.Viejos | Select-Object -First 15)) {
        Add-Info -Grupo "${pre}Grandes y sin cambios desde hace más de un año" -Titulo (Split-Path $a.Ruta -Leaf) -Detalle ("{0} · última modificación: {1:dd/MM/yyyy} · {2}" -f $a.Categoria, $a.Fecha, (Split-Path $a.Ruta -Parent)) -Bytes $a.Tam -Url $a.Ruta
    }
}

Paso 'Listo' $total
if ($Sync -and $Sync.Cancelado) { return }
Log ("   Revisado en total: {0}." -f (Format-Tamano $granTotal))
Write-TallerLog 'Espacio' ("Revisado: {0} ({1})" -f ($objetivos -join ', '), (Format-Tamano $granTotal))
Publish-Items
