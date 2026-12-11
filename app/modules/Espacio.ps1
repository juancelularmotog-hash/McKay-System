#requires -version 5.1
<#
    MCKAY SYSTEM - Módulo Qué ocupa el disco
    -------------------------------------
    Paso 1 (Analizar sin Ids): elegís qué discos revisar.
    Paso 2 (Analizar con Ids): recorre los discos elegidos y muestra qué tipo de
            archivos ocupan más, las carpetas más pesadas (también adentro de
            Documentos, Videos, Descargas y los datos de programas), los archivos
            más grandes, los que no cambian hace más de un año, los juegos
            instalados, las grabaciones de juegos, instaladores olvidados y copias
            o máquinas virtuales. Cada cosa tiene un botón para abrirla y decidir vos.
            Todo se ordena según qué hacer: "Sobra" (restos de programas que ya
            no tenés, temporales, instaladores que quedaron), "Revisalo vos" (es
            tuyo), "Juegos" y "No tocar" (Windows lo necesita), con una explicación
            en palabras simples. Al final queda el detalle técnico.
            Arriba la app muestra una barra del disco y 4 tarjetas con los totales
            (vienen como ítems info:esp:*).
    Ejecutar: borra SOLO lo que marcaste de una lista corta de cosas seguras:
              · restos de programas, instaladores y archivos que sobran -> papelera
              · temporales de Windows -> se vacían (las carpetas quedan)
              · grabaciones, capturas y cachés de programación -> se vacía la
                carpeta (su contenido va a la papelera; la carpeta queda vacía)
              · instaladores y comprimidos viejos de Descargas -> papelera
              · archivos grandes tuyos que elijas -> papelera
              Nunca: Windows, programas instalados, juegos, partidas guardadas,
              máquinas virtuales ni las carpetas personales en sí.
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

if ($Modo -eq 'Ejecutar') {
    Add-Type -AssemblyName Microsoft.VisualBasic
    $perfilE = $env:USERPROFILE.TrimEnd('\')
    $winE = $env:windir.TrimEnd('\')
    $vidsE = [Environment]::GetFolderPath('MyVideos'); $fotosE = [Environment]::GetFolderPath('MyPictures')
    $descE = Join-Path $perfilE 'Downloads'
    try { $d = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction Stop).'{374DE290-123F-4565-9164-39C4925E467B}'; if ($d) { $descE = [Environment]::ExpandEnvironmentVariables($d) } } catch {}
    # Carpetas que se pueden vaciar (las usa un programa: la carpeta queda, el contenido va a la papelera)
    $vaciables = @(
        (Join-Path $vidsE 'Captures'), (Join-Path $vidsE 'Radeon ReLive'), (Join-Path $vidsE 'Medal'), (Join-Path $vidsE 'Overwolf'), (Join-Path $vidsE 'NVIDIA'),
        (Join-Path $fotosE 'Screenshots'), (Join-Path $perfilE '.gradle'), (Join-Path $perfilE '.m2'), (Join-Path $perfilE '.nuget\packages'), (Join-Path $env:LOCALAPPDATA 'pip\Cache')
    ) | ForEach-Object { $_.TrimEnd('\') }
    # Nunca: estas carpetas en sí, ni nada adentro de Windows
    $nunca = @($env:SystemDrive, $winE, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, $perfilE, $env:APPDATA, $env:LOCALAPPDATA, (Join-Path $perfilE 'AppData'), (Join-Path $perfilE 'AppData\LocalLow'), $env:OneDrive, $TallerDatos, $AppDir) +
             @($RutasProtegidas | ForEach-Object { "$_" }) + @([Environment]::GetFolderPath('MyDocuments'), $vidsE, $fotosE, [Environment]::GetFolderPath('MyMusic'), [Environment]::GetFolderPath('Desktop'), $descE)
    $nunca = @($nunca | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') })
    function Test-SePuedeBorrar { param([string]$Ruta)
        $r = $Ruta.TrimEnd('\')
        if ($r -notmatch '^[A-Za-z]:\\.+\\.+') { return $false }                       # al menos dos niveles (nada de C:\Algo)
        foreach ($n in $nunca) { if ($r -ieq $n) { return $false } }
        if ($r.StartsWith($winE + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
        if ($r.StartsWith($TallerDatos.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) -or $r.StartsWith($AppDir.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
        if ($r -match '(?i)\\(steamapps|epic games|riot games|xboxgames|my games|virtualbox vms|mobilesync)(\\|$)') { return $false }
        if ($r -match '(?i)^[a-z]:\\(windows\.old|\$windows\.~bt|\$windows\.~ws|esd|recovery|system volume information|\$recycle\.bin)(\\|$)') { return $false }
        if ([IO.Path]::GetExtension($r) -match '^(?i)\.(sys|vhdx?|vmdk|vdi)$') { return $false }
        return $true
    }
    function Send-Papelera { param([string]$Ruta)
        if (Test-Path -LiteralPath $Ruta -PathType Container) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($Ruta, [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs, [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin) }
        else { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($Ruta, [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs, [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin) }
    }
    function Get-Peso { param([string]$Ruta) if (Test-Path -LiteralPath $Ruta -PathType Container) { [double](Get-TamanoCarpeta $Ruta) } else { [double](Get-Item -LiteralPath $Ruta -Force).Length } }

    $total = @($Ids).Count
    $aPapelera = 0.0; $liberado = 0.0; $hechos = 0
    foreach ($id in $Ids) {
        if ($id -notlike 'del:*') { continue }
        $accion, $ruta = ($id.Substring(4)) -split '\|', 2
        try {
            switch ($accion) {
                'temp' {
                    Paso 'Vaciando los temporales' $total
                    $b = Clear-Carpeta @("$winE\Temp", $env:TEMP, "$winE\SoftwareDistribution\Download")
                    $liberado += $b; $hechos++
                    Log "   Temporales: $(Format-Tamano $b) liberados (lo que estaba en uso quedó)." 'Green'
                }
                'instaladores' {
                    Paso 'Mandando a la papelera los instaladores viejos de Descargas' $total
                    $lim = (Get-Date).AddDays(-30)
                    $fs = @(Get-ChildItem -LiteralPath $descE -File -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^(?i)\.(exe|msi|msix|iso|zip|rar|7z|img)$' -and $_.LastWriteTime -lt $lim })
                    foreach ($f in $fs) { try { $t = $f.Length; Send-Papelera $f.FullName; $aPapelera += $t } catch { Add-Aviso "no se pudo: $($f.Name) ($($_.Exception.Message))." } }
                    $hechos++
                    Log "   $(Plural $fs.Count 'archivo' 'archivos') a la papelera." 'Green'
                }
                'vaciar' {
                    $r = $ruta.TrimEnd('\')
                    if (-not ($vaciables -contains $r)) { throw 'No es una carpeta que McKay System vacíe.' }
                    if (-not (Test-Path -LiteralPath $r)) { Log '   Ya no estaba.'; break }
                    Paso "Vaciando $(Split-Path $r -Leaf)" $total
                    foreach ($h in @(Get-ChildItem -LiteralPath $r -Force -ErrorAction SilentlyContinue)) {
                        try { $t = Get-Peso $h.FullName; Send-Papelera $h.FullName; $aPapelera += $t } catch { Add-Aviso "no se pudo: $($h.Name) ($($_.Exception.Message))." }
                    }
                    $hechos++
                    Log "   $(Split-Path $r -Leaf): vacía (la carpeta queda)." 'Green'
                }
                'papelera' {
                    if (-not (Test-SePuedeBorrar $ruta)) { throw 'Es un lugar que McKay System no borra.' }
                    if (-not (Test-Path -LiteralPath $ruta)) { Log '   Ya no estaba.'; break }
                    Paso "Mandando a la papelera: $(Split-Path $ruta -Leaf)" $total
                    $t = Get-Peso $ruta
                    Send-Papelera $ruta
                    if (Test-Path -LiteralPath $ruta) { throw 'Algún archivo está en uso: cerrá el programa (o reiniciá) y volvé a probar.' }
                    $aPapelera += $t; $hechos++
                    Log "   A la papelera: $ruta" 'Green'
                }
            }
            Write-TallerLog 'Espacio' "Borrado: $id"
        } catch {
            Add-Aviso $_.Exception.Message $(if ($ruta) { Split-Path $ruta -Leaf } else { $accion })
            Log "   No se pudo: $($_.Exception.Message)" 'Yellow'
            Write-TallerLog 'Espacio' "ERROR en ${id}: $($_.Exception.Message)"
        }
    }
    $txt = @()
    if ($liberado -gt 0) { $txt += "Se liberaron $(Format-Tamano $liberado) de temporales." }
    if ($aPapelera -gt 0) { $txt += "$(Format-Tamano $aPapelera) fueron a la papelera: el espacio se libera cuando la vacíes (si te arrepentís, lo recuperás desde ahí). Limpiar la puede vaciar." }
    if (-not $txt.Count) { $txt += 'No hizo falta borrar nada.' }
    Set-Resumen -Titulo $(if ($hechos -eq 1) { 'Listo: se borró 1 cosa' } else { "Listo: se borraron $hechos cosas" }) -Texto ($txt -join "`n")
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
$total = $objetivos.Count * 2 + 2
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
$musica = [Environment]::GetFolderPath('MyMusic')
$escritorio = [Environment]::GetFolderPath('Desktop')
$desc = Join-Path $perfil 'Downloads'
try { $d = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction Stop).'{374DE290-123F-4565-9164-39C4925E467B}'; if ($d) { $desc = [Environment]::ExpandEnvironmentVariables($d) } } catch {}
$personales = @($docs, $vids, $fotos, $musica, $escritorio, $desc, $env:OneDrive) | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }
$win = $env:windir.TrimEnd('\')
$progs = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData) | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }

# Grupos: primero qué hacer (sobra / es tuyo / no tocar), al final el detalle técnico
$G_SOBRA = 'Se puede borrar'
$G_TUYO = 'Revisalo vos'
$G_JUEGOS = 'Juegos instalados'
$G_NOTOCAR = 'Más detalle · No tocar: Windows lo necesita'
# Cómo se borra cada cosa desde acá (vacío = solo se abre)
$Vaciables = @((Join-Path $vids 'Captures'), (Join-Path $vids 'Radeon ReLive'), (Join-Path $vids 'Medal'), (Join-Path $vids 'Overwolf'), (Join-Path $vids 'NVIDIA'), (Join-Path $fotos 'Screenshots'),
    (Join-Path $perfil '.gradle'), (Join-Path $perfil '.m2'), (Join-Path $perfil '.nuget\packages'), (Join-Path $env:LOCALAPPDATA 'pip\Cache')) | ForEach-Object { $_.TrimEnd('\') }
function Get-SubTuyo { param([string]$Ruta)
    $ext = [IO.Path]::GetExtension($Ruta).ToLower()
    if ($ext -in '.mp4', '.mkv', '.mov', '.avi', '.wmv', '.webm', '.flv', '.m4v') { return 'Videos y grabaciones' }
    if ($ext -in '.jpg', '.jpeg', '.png', '.heic', '.gif', '.bmp', '.raw', '.cr2', '.nef', '.webp') { return 'Fotos y capturas' }
    if ($ext -in '.exe', '.msi', '.msix', '.iso', '.zip', '.rar', '.7z', '.img') { return 'Descargas e instaladores' }
    if ($ext -in '.mp3', '.wav', '.flac', '.m4a', '.ogg', '.aac') { return 'Música y audio' }
    if ($ext -in '.pdf', '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx', '.txt', '.odt') { return 'Documentos' }
    return 'Otros'
}

# Restos de programas desinstalados (se buscan una sola vez)
$restos = @()
$restosPorRuta = @{}
if (@($objetivos | Where-Object { $env:SystemDrive.StartsWith($_.TrimEnd('\').Substring(0, 2), [StringComparison]::OrdinalIgnoreCase) -or $_ -like "$perfil*" }).Count) {
    Paso 'Buscando restos de programas que desinstalaste' $total
    try { $restos = @(Get-RestosProgramas) } catch { Log "   No se pudieron revisar los restos de programas: $($_.Exception.Message)" 'Yellow' }
    foreach ($r in $restos) { $restosPorRuta[$r.Ruta.TrimEnd('\')] = $r }
}

function Test-Adentro { param([string]$Ruta, [string]$Carpeta) $Carpeta -and ($Ruta.Equals($Carpeta, [StringComparison]::OrdinalIgnoreCase) -or $Ruta.StartsWith($Carpeta + '\', [StringComparison]::OrdinalIgnoreCase)) }

# Qué es algo y qué conviene hacer, en palabras simples.
# Devuelve @(veredicto, etiqueta, explicación); veredicto: sobra | tuyo | juego | programa | notocar
function Get-Veredicto { param([string]$Ruta)
    $r = $Ruta.TrimEnd('\')
    $hoja = (Split-Path $r -Leaf).ToLower()
    switch ($hoja) {
        'pagefile.sys' { return @('notocar', 'No tocar', 'Memoria virtual de Windows: la usa cuando se llena la RAM.') }
        'hiberfil.sys' { return @('notocar', 'No tocar', 'Hibernación e inicio rápido de Windows. Se puede achicar desde Limpiar.') }
        'swapfile.sys' { return @('notocar', 'No tocar', 'Memoria de las apps de la Microsoft Store.') }
        'winre.wim'    { return @('notocar', 'No tocar', 'Recuperación de Windows: sin esto no podés reparar la PC si un día no arranca.') }
    }
    if ($r -match '(?i)^[a-z]:\\(recovery|system volume information)(\\|$)') { return @('notocar', 'No tocar', 'Recuperación de Windows o del fabricante: sirve para reparar o reinstalar la PC.') }
    foreach ($k in $restosPorRuta.Keys) {
        if (Test-Adentro $r $k) {
            $x = $restosPorRuta[$k]
            if ($x.Tipo -eq 'personal') { return @('tuyo', 'Revisalo vos', "De un programa que ya no tenés, pero puede tener datos tuyos (partidas, perfiles o copias).") }
            return @('sobra', 'Sobra', $x.Motivo)
        }
    }
    if ($r -match '(?i)^[a-z]:\\(dell|hp|lenovo|asus|acer|msi|toshiba|samsung)\\') {
        if ($r -match '(?i)retaildemo') { return @('sobra', 'Sobra', 'Videos y fotos del modo demostración que usan las PC de exhibición en los negocios. En tu PC no sirven.') }
        return @('tuyo', 'Revisalo vos', 'Drivers y programas que bajó la herramienta del fabricante. Si ya están instalados, suelen sobrar.')
    }
    if ($r -match '(?i)^[a-z]:\\(windows\.old|\$windows\.~bt|\$windows\.~ws|esd)(\\|$)') { return @('sobra', 'Sobra', 'Restos de una actualización grande de Windows. Se borran desde Limpiar.') }
    if ((Test-Adentro $r "$win\Temp") -or (Test-Adentro $r "$win\SoftwareDistribution\Download") -or $r -match '(?i)\\appdata\\local\\temp(\\|$)') { return @('sobra', 'Sobra', 'Archivos temporales. Se borran desde Limpiar.') }
    if (Test-Adentro $r $win) { return @('notocar', 'No tocar', 'Es parte de Windows.') }
    if ($r -match '(?i)\\(steamapps|epic games|riot games|ea games|xboxgames|gog galaxy\\games|ubisoft game launcher\\games|rockstar games)\\') { return @('juego', 'Juego', 'Juego instalado. Si no lo jugás más, desinstalalo desde su launcher (así no perdés partidas).') }
    foreach ($p in $progs) { if (Test-Adentro $r $p) { return @('programa', 'De un programa', 'Es de un programa instalado: se quita desinstalando el programa (Desinstalar a fondo).') } }
    if ($r -match '(?i)\\appdata\\') { return @('programa', 'De un programa', 'Datos y caché de un programa que tenés instalado.') }
    $ext = [IO.Path]::GetExtension($r).ToLower()
    if ($ext -in '.vhd', '.vhdx', '.vmdk', '.vdi', '.qcow2') { return @('tuyo', 'Revisalo vos', 'Disco de una máquina virtual o de un emulador. Si ya no lo usás, sobra.') }
    if ($ext -in '.iso', '.exe', '.msi', '.zip', '.rar', '.7z', '.img') { return @('tuyo', 'Revisalo vos', 'Instalador o archivo comprimido: si ya lo usaste, suele sobrar.') }
    foreach ($p in $personales) { if (Test-Adentro $r $p) { return @('tuyo', 'Revisalo vos', 'Es tuyo: fijate si lo seguís necesitando.') } }
    return @('tuyo', 'Revisalo vos', '')
}

$granTotal = 0.0
$sumaSobra = 0.0
$script:EspDatos = @{ Total = 0.0; Libre = 0.0; Sobra = 0.0; Tuyo = 0.0; Juegos = 0.0; Windows = 0.0; Disco = '' }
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
    $raiz = $obj.TrimEnd('\')
    function Tam { param([string]$C) $t = $e.TamDe($C); if ($t -lt 0 -and (Test-Path -LiteralPath $C)) { $t = Get-TamanoCarpeta $C }; [double][math]::Max([double]0, [double]$t) }

    Paso "Ordenando lo que encontró en $obj" $total
    $sobra = New-Object System.Collections.Generic.List[object]
    $tuyo = New-Object System.Collections.Generic.List[object]
    $notocar = New-Object System.Collections.Generic.List[object]
    function Add-Lista { param($Lista, [string]$Titulo, [string]$Detalle, [double]$Bytes, [string]$Url, [string]$Sub = '', [string]$Borrar = '')
        if ($Url -and $mostradas.Contains($Url.TrimEnd('\'))) { return }
        if ($Url) { foreach ($m in $mostradas) { if ($m -match '^[A-Za-z]:\\' -and $Url.StartsWith($m + '\', [StringComparison]::OrdinalIgnoreCase)) { return } } }
        # una carpeta tuya entera (ej. Descargas) no tapa lo que tiene adentro
        if ($Url -and -not ($personales -contains $Url.TrimEnd('\'))) { [void]$mostradas.Add($Url.TrimEnd('\')) }
        $Lista.Add([pscustomobject]@{ T = $Titulo; D = $Detalle; B = $Bytes; U = $Url; S = $Sub; X = $Borrar })
    }

    # --- Sobra ---
    foreach ($r in @($restos | Where-Object { $_.Tipo -ne 'personal' -and (Test-Adentro $_.Ruta $raiz -or $raiz -match '^[A-Za-z]:$') -and $_.Ruta.StartsWith($raiz, [StringComparison]::OrdinalIgnoreCase) })) {
        $uso = if ($r.Ultima -gt [datetime]'2000-01-01') { " Último uso: {0:dd/MM/yyyy}." -f $r.Ultima } else { '' }
        $tit = if ($r.Tipo -eq 'instalador') { "Instaladores que quedaron: $(Format-NombreResto $r.Nombre)" } else { "Resto de «$(Format-NombreResto $r.Nombre)», que ya no tenés" }
        Add-Lista $sobra $tit "$($r.Motivo)$uso Va a la papelera, carpeta incluida. · $($r.Ruta)" $r.Bytes $r.Ruta -Borrar $(if ($r.Ruta -match '^[A-Za-z]:\\[^\\]+\\.+') { "papelera|$($r.Ruta)" } else { '' })
    }
    foreach ($c in @(@("$raiz\Windows.old", 'Instalación anterior de Windows (Windows.old)'), @("$raiz\`$WINDOWS.~BT", 'Restos de una actualización de Windows'), @("$raiz\`$Windows.~WS", 'Restos de una actualización de Windows'), @("$raiz\ESD", 'Instalador de una actualización de Windows'))) {
        if (Test-Path -LiteralPath $c[0]) { $t = Tam $c[0]; if ($t -ge 100MB) { Add-Lista $sobra $c[1] "Quedó después de actualizar Windows. Se borra desde Limpiar (o Configuración > Almacenamiento). · $($c[0])" $t $c[0] } }
    }
    if ($raiz -eq $env:SystemDrive) {
        $tmp = (Tam "$win\Temp") + (Tam $env:TEMP) + (Tam "$win\SoftwareDistribution\Download")
        if ($tmp -ge 100MB) { Add-Lista $sobra 'Archivos temporales de Windows y de los programas' 'Se van juntando solos. Se vacían (las carpetas quedan); lo que esté en uso se saltea.' $tmp '' -Borrar 'temp' }
    }

    # --- Es tuyo: revisalo ---
    if ($perfil.StartsWith($raiz, [StringComparison]::OrdinalIgnoreCase)) {
        if (Test-Path -LiteralPath $desc) {
            $inst = @(Get-ChildItem -LiteralPath $desc -File -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^(?i)\.(exe|msi|msix|iso|zip|rar|7z|img)$' })
            $instViejos = @($inst | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-30) })
            if ($instViejos.Count) {
                $suma = [double]($instViejos | Measure-Object Length -Sum).Sum
                if ($suma -ge 50MB) { Add-Lista $tuyo ("{0} con más de un mes en Descargas" -f (Plural $instViejos.Count 'instalador o comprimido' 'instaladores y comprimidos')) 'Si ya instalaste el programa o sacaste lo que tenía adentro, sobran. Van a la papelera solo esos archivos; la carpeta Descargas queda.' $suma $desc -Sub 'Descargas e instaladores' -Borrar 'instaladores' }
            }
            foreach ($f in @($inst | Sort-Object Length -Descending | Select-Object -First 5)) {
                if ($f.Length -ge 200MB) { Add-Lista $tuyo $f.Name ("Instalador o comprimido en Descargas, bajado el {0:dd/MM/yyyy}. Si ya lo usaste, sobra. · {1}" -f $f.LastWriteTime, $f.FullName) $f.Length $f.FullName -Sub 'Descargas e instaladores' -Borrar "papelera|$($f.FullName)" }
            }
        }
    }
    $grab = @(
        @((Join-Path $vids 'Captures'), 'Grabaciones de la barra de juegos (Win + G)'), @((Join-Path $vids 'Radeon ReLive'), 'Grabaciones de AMD ReLive'),
        @((Join-Path $vids 'Medal'), 'Clips de Medal'), @((Join-Path $vids 'Overwolf'), 'Grabaciones de Overwolf / Outplayed'), @((Join-Path $vids 'NVIDIA'), 'Grabaciones de NVIDIA'),
        @((Join-Path $fotos 'Screenshots'), 'Capturas de pantalla de Windows'), @((Join-Path $docs 'My Games'), 'Partidas, capturas y videos de juegos (Documentos\My Games)')
    )
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    if ($steam) { foreach ($s in @(Get-ChildItem (Join-Path ($steam -replace '/', '\') 'userdata\*\760\remote') -Directory -ErrorAction SilentlyContinue)) { $grab += , @($s.FullName, 'Capturas de pantalla de Steam') } }
    foreach ($g in $grab) {
        if (-not $g[0].StartsWith($raiz, [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $g[0])) { continue }
        $t = Tam $g[0]
        $vac = $Vaciables -contains $g[0].TrimEnd('\')
        $sub = if ($g[0] -match '(?i)screenshots|\\760\\remote') { 'Fotos y capturas' } elseif ($g[0] -match '(?i)my games') { 'Otros' } else { 'Videos y grabaciones' }
        $txtB = if ($vac) { 'Si las marcás, se vacía la carpeta (su contenido va a la papelera y la carpeta queda para las próximas). Si querés quedarte con algunas, abrila primero.' } else { 'Abrí la carpeta y quedate con las que quieras.' }
        if ($t -ge 50MB) { Add-Lista $tuyo $g[1] "Se van juntando con el tiempo y casi nunca se miran todas. $txtB · $($g[0])" $t $g[0] -Sub $sub -Borrar $(if ($vac) { "vaciar|$($g[0])" } else { '' }) }
    }
    foreach ($a in @($e.Grandes | Where-Object { $_.Categoria -eq 'Videos' -and -not $_.Ruta.StartsWith($vids, [StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 6)) {
        Add-Lista $tuyo (Split-Path $a.Ruta -Leaf) ("Video grande fuera de la carpeta Videos (modificado el {0:dd/MM/yyyy}). Si lo marcás, va a la papelera. · {1}" -f $a.Fecha, (Split-Path $a.Ruta -Parent)) $a.Tam $a.Ruta -Sub 'Videos y grabaciones' -Borrar "papelera|$($a.Ruta)"
    }
    $copias = @(
        @((Join-Path $env:APPDATA 'Apple Computer\MobileSync\Backup'), 'Copias de seguridad de iPhone o iPad', 'Copias que hizo iTunes o la app Dispositivos de Apple. Si ya tenés todo en iCloud o en el teléfono nuevo, sobran.'),
        @((Join-Path $perfil 'Apple\MobileSync\Backup'), 'Copias de seguridad de iPhone o iPad', 'Copias que hizo iTunes o la app Dispositivos de Apple. Si ya tenés todo en iCloud o en el teléfono nuevo, sobran.'),
        @((Join-Path $perfil 'VirtualBox VMs'), 'Máquinas virtuales de VirtualBox', 'Si ya no las usás, se borran desde VirtualBox.'),
        @((Join-Path $perfil '.android\avd'), 'Emuladores de Android', 'Se borran desde Android Studio si no los usás.'),
        @((Join-Path $env:LOCALAPPDATA 'Docker'), 'Docker', 'Imágenes y contenedores. Se achican con "docker system prune".'),
        @((Join-Path $perfil '.gradle'), 'Caché de Gradle (programación)', 'Se vuelve a bajar sola si la necesitás.'),
        @((Join-Path $perfil '.m2'), 'Caché de Maven (programación)', 'Se vuelve a bajar sola si la necesitás.'),
        @((Join-Path $perfil '.nuget\packages'), 'Caché de NuGet (programación)', 'Se vuelve a bajar sola si la necesitás.'),
        @((Join-Path $env:LOCALAPPDATA 'pip\Cache'), 'Caché de pip (Python)', 'Se vuelve a bajar sola si la necesitás.')
    )
    foreach ($c in $copias) {
        if (-not $c[0].StartsWith($raiz, [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $c[0])) { continue }
        $t = Tam $c[0]
        $vac = $Vaciables -contains $c[0].TrimEnd('\')
        if ($t -ge 100MB) { Add-Lista $tuyo $c[1] "$($c[2])$(if ($vac) { ' Si la marcás, se vacía (la carpeta queda).' }) · $($c[0])" $t $c[0] -Sub 'Copias, máquinas virtuales y cachés' -Borrar $(if ($vac) { "vaciar|$($c[0])" } else { '' }) }
    }
    foreach ($r in @($restos | Where-Object { $_.Tipo -eq 'personal' -and $_.Ruta.StartsWith($raiz, [StringComparison]::OrdinalIgnoreCase) })) {
        $uso = if ($r.Ultima -gt [datetime]'2000-01-01') { " Último uso: {0:dd/MM/yyyy}." -f $r.Ultima } else { '' }
        Add-Lista $tuyo "Datos de «$(Format-NombreResto $r.Nombre)», que ya no tenés instalado" "$($r.Motivo)$uso Abrilo y fijate si hay algo que quieras guardar. · $($r.Ruta)" $r.Bytes $r.Ruta -Sub 'Datos de programas que ya no tenés'
    }
    foreach ($a in @($e.Grandes | Where-Object { $_.Categoria -like 'Discos virtuales*' } | Select-Object -First 6)) {
        $v = Get-Veredicto $a.Ruta
        if ($v[0] -eq 'tuyo') { Add-Lista $tuyo (Split-Path $a.Ruta -Leaf) "$($v[2]) · $(Split-Path $a.Ruta -Parent)" $a.Tam $a.Ruta -Sub 'Copias, máquinas virtuales y cachés' }
    }
    foreach ($nm in @($e.TerminanEn([string[]]@('\node_modules')) | Select-Object -First 5)) {
        if ($nm.Tam -ge 200MB) { Add-Lista $tuyo 'node_modules' "Dependencias de un proyecto de programación: se vuelven a bajar con npm install. Si la marcás, va a la papelera. · $($nm.Ruta)" $nm.Tam $nm.Ruta -Sub 'Copias, máquinas virtuales y cachés' -Borrar "papelera|$($nm.Ruta)" }
    }
    # Grandes y sin tocar hace más de un año: se reparten según qué son
    foreach ($a in @($e.Viejos | Select-Object -First 25)) {
        $v = Get-Veredicto $a.Ruta
        $det = "{0} Sin cambios desde el {1:dd/MM/yyyy}. · {2}" -f $v[2], $a.Fecha, (Split-Path $a.Ruta -Parent)
        switch ($v[0]) {
            'sobra'   { Add-Lista $sobra (Split-Path $a.Ruta -Leaf) $det $a.Tam $a.Ruta -Borrar $(if ($a.Ruta -notmatch '(?i)^[a-z]:\\(windows\.old|\$windows\.~bt|\$windows\.~ws|esd)(\\|$)') { "papelera|$($a.Ruta)" } else { '' }) }
            'tuyo'    {
                $ext = [IO.Path]::GetExtension($a.Ruta).ToLower()
                $ok = $ext -notin '.vhd', '.vhdx', '.vmdk', '.vdi', '.qcow2' -and $a.Ruta -notmatch '(?i)\\(my games|mobilesync|virtualbox vms)\\'
                Add-Lista $tuyo (Split-Path $a.Ruta -Leaf) "$det$(if ($ok) { ' Si lo marcás, va a la papelera.' })" $a.Tam $a.Ruta -Sub (Get-SubTuyo $a.Ruta) -Borrar $(if ($ok) { "papelera|$($a.Ruta)" } else { '' })
            }
            'notocar' { if (-not (Test-Adentro $a.Ruta $win)) { Add-Lista $notocar (Split-Path $a.Ruta -Leaf) $det $a.Tam $a.Ruta } }
        }
    }

    # --- No tocar ---
    foreach ($a in @($e.Grandes | Select-Object -First 30)) {
        $v = Get-Veredicto $a.Ruta
        if ($v[0] -eq 'notocar' -and -not (Test-Adentro $a.Ruta $win)) { Add-Lista $notocar (Split-Path $a.Ruta -Leaf) "$($v[2]) · $(Split-Path $a.Ruta -Parent)" $a.Tam $a.Ruta }
    }
    if ($raiz -eq $env:SystemDrive) {
        $tw = Tam $win
        if ($tw -gt 0) { Add-Lista $notocar 'Windows' 'El sistema en sí. Ocupa más o menos esto en cualquier PC.' $tw $win }
    }

    # --- Resumen en criollo ---
    $sumaS = [double](($sobra | Measure-Object B -Sum).Sum)
    $sumaT = 0.0; foreach ($k in 'Videos', 'Imágenes', 'Música y audio', 'Documentos') { if ($e.TamCategoria.ContainsKey($k)) { $sumaT += $e.TamCategoria[$k] } }
    $sumaJ = if ($e.TamCategoria.ContainsKey('Juegos')) { [double]$e.TamCategoria['Juegos'] } else { 0 }
    $sumaW = 0.0; foreach ($k in 'Windows', 'Programas', 'Datos y caché de programas') { if ($e.TamCategoria.ContainsKey($k)) { $sumaW += $e.TamCategoria[$k] } }
    $sumaSobra += $sumaS
    $sinAcc = if ($e.SinAcceso) { " · {0:N0} carpetas de Windows no se pueden leer (es normal)" -f $e.SinAcceso } else { '' }
    Add-Info -Id "info:total:$obj" -Grupo "${pre}Más detalle · Revisado" -Titulo "Revisado: $obj" -Detalle ("{0:N0} archivos en {1:N0} carpetas{2}." -f $e.Archivos, $e.Carpetas, $sinAcc) -Bytes $e.Total
    # Datos para la barra y las tarjetas de arriba (la app los saca de la lista)
    $libre = 0.0
    if ($raiz -match '^[A-Za-z]:$') { try { $libre = [double](Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$raiz'").FreeSpace } catch {} }
    $sumaTu = [double](($tuyo | Measure-Object B -Sum).Sum)
    $script:EspDatos.Total += $e.Total; $script:EspDatos.Libre += $libre; $script:EspDatos.Sobra += $sumaS
    $script:EspDatos.Tuyo += [math]::Max([double]$sumaT, [double]$sumaTu); $script:EspDatos.Juegos += $sumaJ; $script:EspDatos.Windows += $sumaW
    $script:EspDatos.Disco = if ($varios) { 'Lo revisado' } elseif ($raiz -match '^[A-Za-z]:$') { "Disco $raiz" } else { $obj }
    # Una fila por disco (o carpeta) para la barra de cada uno y el filtro por disco
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $vals = 'total={0};libre={1};sobra={2};tuyo={3};juegos={4};windows={5}' -f ([double]$e.Total).ToString('0', $inv), $libre.ToString('0', $inv), $sumaS.ToString('0', $inv), ([math]::Max([double]$sumaT, [double]$sumaTu)).ToString('0', $inv), ([double]$sumaJ).ToString('0', $inv), ([double]$sumaW).ToString('0', $inv)
    $nomD = if ($raiz -match '^[A-Za-z]:$') { $vol = "$((Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$raiz'").VolumeName)"; if ($raiz -eq $env:SystemDrive) { "$raiz Windows" } elseif ($vol) { "$raiz $vol" } else { "$raiz" } } else { $obj }
    Add-Item -Id ("info:espd|{0}|{1}|{2}" -f $pre, $nomD, $vals) -Grupo '_esp' -Titulo $nomD -Detalle '' -Marcado $false
    foreach ($x in @($sobra | Sort-Object B -Descending)) { Add-Info -Grupo "${pre}$G_SOBRA" -Titulo $x.T -Detalle $x.D -Bytes $x.B -Url $x.U -Id $(if ($x.X) { "del:$($x.X)" } else { '' }) }
    $orden = @('Descargas e instaladores', 'Videos y grabaciones', 'Fotos y capturas', 'Música y audio', 'Documentos', 'Copias, máquinas virtuales y cachés', 'Datos de programas que ya no tenés', 'Otros')
    foreach ($sg in $orden) {
        foreach ($x in @($tuyo | Where-Object { $(if ($_.S) { $_.S } else { 'Otros' }) -eq $sg } | Sort-Object B -Descending | Select-Object -First 12)) {
            Add-Info -Grupo "${pre}$G_TUYO · $sg" -Titulo $x.T -Detalle $x.D -Bytes $x.B -Url $x.U -Id $(if ($x.X) { "del:$($x.X)" } else { '' })
        }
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
        Add-Info -Grupo "${pre}$G_JUEGOS" -Titulo (Split-Path $j.R -Leaf) -Detalle "$($j.L) · si no lo jugás más, desinstalalo desde su launcher (así no perdés partidas guardadas) · $($j.R)" -Bytes $j.T -Url $j.R
    }
    foreach ($x in @($notocar | Sort-Object B -Descending | Select-Object -First 8)) { Add-Info -Grupo "${pre}$G_NOTOCAR" -Titulo $x.T -Detalle $x.D -Bytes $x.B -Url $x.U }

    # --- Detalle técnico (para el que quiera ver todo) ---
    foreach ($kv in @($e.TamCategoria.GetEnumerator() | Sort-Object Value -Descending)) {
        if ($kv.Value -lt 1MB) { continue }
        $cant = $e.CantCategoria[$kv.Key]
        Add-Info -Grupo "${pre}Más detalle · Qué tipo de archivos ocupan más" -Titulo $kv.Key -Detalle ("{0} · {1:N0} archivos · {2} de lo revisado" -f $Explica[$kv.Key], $cant, (Pct $kv.Value $base)) -Bytes $kv.Value
    }
    Add-Carpetas $e $obj "${pre}Más detalle · Carpetas principales" 10 (100MB) $base
    if ($perfil.StartsWith($raiz, [StringComparison]::OrdinalIgnoreCase)) {
        Add-Carpetas $e $perfil "${pre}Más detalle · Tu carpeta de usuario" 10 (50MB) $base
        foreach ($c in @(@($docs, 'Más detalle · Adentro de Documentos'), @($vids, 'Más detalle · Adentro de Videos'), @($desc, 'Más detalle · Adentro de Descargas'), @($fotos, 'Más detalle · Adentro de Imágenes'), @((Join-Path $perfil 'AppData\Local'), 'Más detalle · Datos de programas (AppData\Local)'), @((Join-Path $perfil 'AppData\Roaming'), 'Más detalle · Configuración de programas (AppData\Roaming)'))) {
            if ($c[0] -and (Test-Path -LiteralPath $c[0])) { Add-Carpetas $e $c[0] "$pre$($c[1])" 8 (30MB) $base }
        }
    }
    foreach ($a in @($e.Grandes | Select-Object -First 20)) {
        $v = Get-Veredicto $a.Ruta
        $det = (@("$($v[1]): $($v[2])".Trim(': '), ("modificado el {0:dd/MM/yyyy}" -f $a.Fecha), (Split-Path $a.Ruta -Parent)) | Where-Object { $_ }) -join ' · '
        Add-Info -Grupo "${pre}Más detalle · Archivos más grandes" -Titulo (Split-Path $a.Ruta -Leaf) -Detalle $det -Bytes $a.Tam -Url $a.Ruta
    }
}

Paso 'Listo' $total
if ($Sync -and $Sync.Cancelado) { return }
Log ("   Revisado en total: {0}." -f (Format-Tamano $granTotal))
Write-TallerLog 'Espacio' ("Revisado: {0} ({1})" -f ($objetivos -join ', '), (Format-Tamano $granTotal))
# Totales para la barra y las tarjetas (en bytes, con punto decimal invariante)
foreach ($k in 'Total', 'Libre', 'Sobra', 'Tuyo', 'Juegos', 'Windows') {
    Add-Item -Id ("info:esp:{0}|{1}" -f $k.ToLower(), ([double]$script:EspDatos[$k]).ToString('0', [Globalization.CultureInfo]::InvariantCulture)) -Grupo '_esp' -Titulo $k -Detalle '' -Marcado $false
}
Add-Item -Id "info:esp:disco|$($script:EspDatos.Disco)" -Grupo '_esp' -Titulo 'Disco' -Detalle '' -Marcado $false
Publish-Items
