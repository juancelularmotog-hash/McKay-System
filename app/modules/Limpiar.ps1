#requires -version 5.1
<#
    TALLER PC - Módulo Limpiar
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

function RegNativo { param([string]$Ruta) $Ruta -replace '^HKLM:\\', 'HKLM\' -replace '^HKCU:\\', 'HKCU\' }

if ($Modo -eq 'Analizar') {
    $pasos = 5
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
        if ($rb.Items().Count) { Add-Item -Id 'papelera' -Grupo 'Programas' -Titulo 'Papelera de reciclaje' -Detalle ("{0} elemento(s). Son archivos que borraste vos: revisala antes, porque una vez vaciada no se recuperan." -f $rb.Items().Count) -Tamano (Format-Tamano $tam) -Marcado $false }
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

    Paso 'Buscando drivers viejos que ya no se usan' $pasos
    $clases = @{ Display = 'Placa de video'; MEDIA = 'Sonido'; Net = 'Red'; Bluetooth = 'Bluetooth'; System = 'Chipset'; USB = 'USB'; HIDClass = 'Teclado y touchpad'; Camera = 'Cámara'; Image = 'Cámara'; Extension = 'Extensión de driver'; SoftwareComponent = 'Componente'; Mouse = 'Mouse'; Keyboard = 'Teclado'; Monitor = 'Monitor'; Biometric = 'Lector de huellas'; SCSIAdapter = 'Disco'; HDC = 'Disco'; Printer = 'Impresora' }
    $enUso = @{}
    foreach ($d in @(Get-CimInstance Win32_PnPSignedDriver)) { if ($d.InfName) { $enUso["$($d.InfName)".ToLower()] = $true } }
    $paquetes = @(Get-WindowsDriver -Online -ErrorAction SilentlyContinue | Where-Object { -not $_.Inbox -and "$($_.Driver)" -like 'oem*.inf' -and $_.OriginalFileName })
    $nViejos = 0
    foreach ($grp in ($paquetes | Group-Object { '{0}|{1}' -f (Split-Path $_.OriginalFileName -Leaf).ToLower(), $_.ProviderName })) {
        if ($grp.Count -lt 2) { continue }
        $orden = @($grp.Group | Sort-Object @{ e = { $v = $null; if ([version]::TryParse("$($_.Version)", [ref]$v)) { $v } else { [version]'0.0' } }; Descending = $true }, @{ e = { $_.Date }; Descending = $true })
        $actual = $orden[0]
        foreach ($viejo in ($orden | Select-Object -Skip 1)) {
            if ($enUso.ContainsKey("$($viejo.Driver)".ToLower())) { continue }
            $clase = if ($clases.ContainsKey("$($viejo.ClassName)")) { $clases["$($viejo.ClassName)"] } else { "$($viejo.ClassName)" }
            $tamD = Get-TamanoCarpeta (Split-Path $viejo.OriginalFileName -Parent)
            Add-Item -Id "driver:$($viejo.Driver)" -Grupo 'Drivers y placa de video' -Titulo ("Driver viejo de {0} ({1}): versión {2}" -f $viejo.ProviderName, $clase, $viejo.Version) -Detalle ("Del {0:dd/MM/yyyy}. Ya tenés la versión {1} y esta no la usa ningún dispositivo. Se guarda una copia antes de quitarla." -f $viejo.Date, $actual.Version) -Tamano (Format-Tamano $tamD) -Marcado $true
            $nViejos++
        }
    }
    Log ("   {0} driver(s) viejo(s) que ya no se usan." -f $nViejos)

    Paso 'Revisando Windows' $pasos
    # El análisis de DISM puede tardar más de 5 minutos en algunas PC: acá no se corre.
    # Se ofrece la limpieza sin marcar; si la elegís, DISM decide qué borrar.
    Add-Item -Id 'componentes' -Grupo 'Windows' -Titulo 'Versiones viejas de componentes de Windows' -Detalle 'Limpieza oficial con DISM: borra versiones reemplazadas por actualizaciones. Tarda de 5 a 20 minutos y después no se pueden desinstalar las actualizaciones ya instaladas.' -Tamano 'variable' -Marcado $false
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
    foreach ($k in $ClavesUninst) {
        foreach ($e in @(Get-ChildItem $k -ErrorAction SilentlyContinue)) {
            $p = Get-ItemProperty $e.PSPath -ErrorAction SilentlyContinue
            if (-not $p.DisplayName -or -not $p.UninstallString -or $p.SystemComponent -eq 1 -or "$($p.UninstallString)" -match '(?i)msiexec') { continue }
            $exe = RutaExe $p.UninstallString
            if ((EsRutaCompleta $exe) -and -not (Test-Path -LiteralPath $exe)) {
                Add-Item -Id "uninst:$($e.PSPath -replace '^Microsoft\.PowerShell\.Core\\Registry::', '')" -Grupo 'Restos de programas' -Titulo "En la lista de instalados pero ya borrado: $($p.DisplayName)" -Detalle 'Su desinstalador ya no existe. Solo se quita de la lista.' -Marcado $true
            }
        }
    }

    Publish-Items
    Write-TallerLog 'Limpiar' ("Análisis: {0} ítem(s)" -f $Items.Count)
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
                if ($code -ne 0) { Log '   Windows no lo dejó quitar (lo usa algún dispositivo): queda como está.' 'Yellow'; Remove-Item $destDrv -Recurse -Force -ErrorAction SilentlyContinue; $saltado = $true }
                else { Log '   Quitado (con copia de respaldo).' 'Green' }
            }
            'nav' {
                Paso "Caché de $dato" $total
                $n = $Navegadores | Where-Object { $_.N -eq $dato } | Select-Object -First 1
                if (Get-Process $n.P -ErrorAction SilentlyContinue) { Log "   $dato está abierto: se saltea. Cerralo y volvé a limpiar." 'Yellow'; $saltado = $true }
                else {
                    $b = Clear-Carpeta -Rutas @(Get-CacheNavegador $n)
                    Log ("   Liberado: {0}" -f (Format-Tamano $b)) 'Green'
                }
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
        Write-TallerLog 'Limpiar' "ERROR en ${id}: $($_.Exception.Message)"
    }
}

$libreDespues = Get-EspacioLibre
$ganado = [math]::Max(0, $libreDespues - $libreAntes)
$txt = "Liberaste {0} en {1}. Ahora hay {2} libres." -f (Format-Tamano $ganado), $env:SystemDrive, (Format-Tamano $libreDespues)
if ($mal) { $txt += " $mal tarea(s) no se pudieron hacer (ver el registro)." }
if (Test-Path $respaldo) { $txt += " Copia de respaldo de lo quitado: $respaldo" }
Write-TallerLog 'Limpiar' $txt
Set-Resumen -Titulo 'Limpieza terminada' -Texto $txt
