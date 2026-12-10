#requires -version 5.1
<#
    TALLER PC - Módulo Instalar apps
    --------------------------------
    Para una PC nueva o recién formateada: marcás programas de la lista y se
    instalan solos con winget, desde sus fuentes oficiales.
    Analizar: muestra el catálogo y marca como "ya instalado" lo que ya tenés.
    Ejecutar: instala lo marcado, en silencio y sin barras de herramientas.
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
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
$AppDir = Split-Path -Parent $PSScriptRoot
. (Join-Path $AppDir 'core\Common.ps1')
. (Join-Path $AppDir 'core\Tareas.ps1')

# Catálogo: grupo, nombre, id de winget, descripción (fuente "msstore" para apps de la Tienda)
$Catalogo = @(
    @('Navegadores', 'Google Chrome', 'Google.Chrome', 'El navegador más usado.'),
    @('Navegadores', 'Mozilla Firefox', 'Mozilla.Firefox', 'Navegador abierto y respetuoso de la privacidad.'),
    @('Navegadores', 'Brave', 'Brave.Brave', 'Bloquea publicidad y rastreadores de fábrica.'),
    @('Comunicación', 'WhatsApp', 'msstore:9NKSQGP7F2NH', 'WhatsApp de escritorio (Microsoft Store).'),
    @('Comunicación', 'Discord', 'Discord.Discord', 'Chat de voz y texto.'),
    @('Comunicación', 'Zoom', 'Zoom.Zoom', 'Videollamadas.'),
    @('Comunicación', 'Telegram', 'Telegram.TelegramDesktop', 'Mensajería.'),
    @('Multimedia', 'VLC', 'VideoLAN.VLC', 'Reproduce cualquier video o audio.'),
    @('Multimedia', 'Spotify', 'Spotify.Spotify', 'Música.'),
    @('Multimedia', 'OBS Studio', 'OBSProject.OBSStudio', 'Grabar la pantalla o hacer streaming.'),
    @('Utilidades', '7-Zip', '7zip.7zip', 'Abre ZIP, RAR y 7z. Gratis y liviano.'),
    @('Utilidades', 'Notepad++', 'Notepad++.Notepad++', 'Editor de texto y código.'),
    @('Utilidades', 'Microsoft PowerToys', 'Microsoft.PowerToys', 'Herramientas extra de Microsoft para Windows.'),
    @('Utilidades', 'Everything', 'voidtools.Everything', 'Encuentra cualquier archivo al instante.'),
    @('Utilidades', 'ShareX', 'ShareX.ShareX', 'Capturas de pantalla y grabaciones cortas.'),
    @('Utilidades', 'HWMonitor', 'CPUID.HWMonitor', 'Temperaturas y ventiladores en tiempo real.'),
    @('Documentos', 'Adobe Acrobat Reader', 'Adobe.Acrobat.Reader.64-bit', 'Lector de PDF.'),
    @('Documentos', 'SumatraPDF', 'SumatraPDF.SumatraPDF', 'Lector de PDF ultra liviano.'),
    @('Documentos', 'LibreOffice', 'TheDocumentFoundation.LibreOffice', 'Oficina gratis: texto, planillas y presentaciones.'),
    @('Juegos', 'Steam', 'Valve.Steam', 'Tienda y biblioteca de juegos.'),
    @('Juegos', 'Epic Games Launcher', 'EpicGames.EpicGamesLauncher', 'Tienda de Epic (juegos gratis cada semana).'),
    @('Estudio y programación', 'Visual Studio Code', 'Microsoft.VisualStudioCode', 'Editor de código.'),
    @('Estudio y programación', 'Git', 'Git.Git', 'Control de versiones.'),
    @('Estudio y programación', 'Python 3', 'Python.Python.3.12', 'Lenguaje Python.'),
    @('Estudio y programación', 'Node.js LTS', 'OpenJS.NodeJS.LTS', 'JavaScript fuera del navegador.'),
    @('Componentes que piden los juegos y programas', 'Visual C++ 2015-2022 (64 bits)', 'Microsoft.VCRedist.2015+.x64', 'Lo necesitan muchísimos programas y juegos.'),
    @('Componentes que piden los juegos y programas', 'Visual C++ 2015-2022 (32 bits)', 'Microsoft.VCRedist.2015+.x86', 'Igual, para programas de 32 bits.'),
    @('Componentes que piden los juegos y programas', '.NET Desktop Runtime 8', 'Microsoft.DotNet.DesktopRuntime.8', 'Lo piden muchos programas modernos.'),
    @('Componentes que piden los juegos y programas', 'DirectX (bibliotecas clásicas)', 'Microsoft.DirectX', 'Para juegos que muestran errores de d3dx9 o xinput.')
)

$winget = Get-WingetPath

if ($Modo -eq 'Analizar') {
    if (-not $winget) {
        Add-Item -Id 'link:winget' -Grupo 'Falta winget' -Titulo 'Instalar winget (Instalador de aplicación)' -Detalle 'Hace falta para instalar programas. Se instala gratis desde la Microsoft Store.' -Url 'ms-windows-store://pdp/?productid=9NBLGGH4NNS1' -Marcado $false
        Publish-Items
        return
    }
    Paso 'Revisando qué programas ya tenés instalados' 1
    [void](Invoke-Externo $winget 'list --accept-source-agreements --disable-interactivity' -Silencioso)
    $instalados = $script:SalidaExterna -join "`n"
    foreach ($c in $Catalogo) {
        $id = $c[2]; $soloId = $id -replace '^msstore:', ''
        $ya = $instalados -match ('(?m)(^|\s)' + [regex]::Escape($soloId) + '(\s|$)')
        if ($ya) { Add-Item -Id "info:$soloId" -Grupo $c[0] -Titulo "$($c[1]) (ya instalado)" -Detalle $c[3] -Marcado $false }
        else { Add-Item -Id "app:$id" -Grupo $c[0] -Titulo $c[1] -Detalle $c[3] -Marcado $false }
    }
    Log ("   {0} programa(s) del catálogo ya están instalados." -f @($Items | Where-Object { $_.Id -like 'info:*' }).Count)
    Publish-Items
    return
}

# ===================== EJECUTAR =====================
$apps = @($Ids | Where-Object { $_ -like 'app:*' } | ForEach-Object { $_.Substring(4) })
$total = $apps.Count
$ok = 0; $mal = New-Object System.Collections.Generic.List[string]
foreach ($a in $apps) {
    $nombre = ($Catalogo | Where-Object { $_[2] -eq $a } | Select-Object -First 1)[1]
    if (-not $nombre) { $nombre = $a }
    Paso "Instalando $nombre" $total
    if ($a -like 'msstore:*') { $argumentos = "install --id $($a.Substring(8)) --source msstore --silent --accept-package-agreements --accept-source-agreements --disable-interactivity" }
    else { $argumentos = "install --id `"$a`" --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity" }
    $code = Invoke-Externo $winget $argumentos
    if ($code -in 0, -1978335189, -1978335135) { $ok++; Log "   Listo: $nombre" 'Green' }   # -1978335135 = ya estaba instalado
    elseif ($code -in 3010, 1641, -1978335215) { $ok++; Log "   Listo (pide reiniciar): $nombre" 'Green' }
    else { $mal.Add($nombre); Log ("   No se pudo instalar {0} (código {1})." -f $nombre, $code) 'Red' }
    Write-TallerLog 'Instalar apps' ("{0}: código {1}" -f $a, $code)
}
$txt = "Se instalaron $ok de $total programa(s)."
if ($mal.Count) { $txt += " No se pudieron instalar: $(($mal.ToArray()) -join ', '). Probá de nuevo más tarde o instalalos desde su web." }
Set-Resumen -Titulo 'Instalación terminada' -Texto $txt
