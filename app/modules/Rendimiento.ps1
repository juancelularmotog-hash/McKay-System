#requires -version 5.1
<#
    MCKAY SYSTEM - Módulo Rendimiento
    ------------------------------
    Analizar: prueba de velocidad (procesador, memoria y disco) comparada con
              valores típicos y con tus mediciones anteriores, y revisa lo que
              frena la PC y los datos de la placa de video: plan de energía, TRIM, discos para optimizar, RAM sin
              perfil XMP/DOCP, temperatura y días sin reiniciar.
    Ejecutar: aplica los ajustes marcados (plan de energía, TRIM, optimizar discos).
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

$ArchivoMediciones = Join-Path $TallerDatos 'rendimiento.json'

function Get-Mediciones {
    # En PowerShell 5.1, ConvertFrom-Json devuelve el arreglo entero como un solo objeto: se desarma con ForEach-Object
    if (Test-Path $ArchivoMediciones) { try { $j = Get-Content $ArchivoMediciones -Raw -Encoding UTF8 | ConvertFrom-Json; return @($j | ForEach-Object { $_ }) } catch {} }
    return @()
}

# Procesador: cuántos MB por segundo procesa calculando SHA-256 (1 núcleo y todos los núcleos)
function Test-Procesador {
    $buf = New-Object byte[] (64MB)
    (New-Object Random 7).NextBytes($buf)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $sw = [Diagnostics.Stopwatch]::StartNew(); $n = 0
    while ($sw.Elapsed.TotalSeconds -lt 4) { [void]$sha.ComputeHash($buf); $n++ }
    $uno = [math]::Round($n * 64 / $sw.Elapsed.TotalSeconds)
    # Todos los núcleos: un trabajo por núcleo lógico, en paralelo
    $nucleos = [Environment]::ProcessorCount
    $pool = [runspacefactory]::CreateRunspacePool(1, $nucleos); $pool.Open()
    $tareas = @(foreach ($i in 1..$nucleos) {
        $p = [powershell]::Create(); $p.RunspacePool = $pool
        [void]$p.AddScript({
            $b = New-Object byte[] (16MB); $s = [System.Security.Cryptography.SHA256]::Create()
            $w = [Diagnostics.Stopwatch]::StartNew(); $k = 0
            while ($w.Elapsed.TotalSeconds -lt 4) { [void]$s.ComputeHash($b); $k++ }
            $k * 16 / $w.Elapsed.TotalSeconds
        })
        [pscustomobject]@{ P = $p; H = $p.BeginInvoke() }
    })
    $todos = 0.0
    foreach ($t in $tareas) { foreach ($v in $t.P.EndInvoke($t.H)) { $todos += [double]$v }; $t.P.Dispose() }
    $pool.Close()
    [pscustomobject]@{ UnNucleo = $uno; Todos = [math]::Round($todos); Nucleos = $nucleos }
}

# Memoria: copia de bloques grandes en GB/s
function Test-Memoria {
    $a = New-Object byte[] (256MB); $b = New-Object byte[] (256MB)
    [Array]::Copy($a, $b, $a.Length)   # calentamiento
    $sw = [Diagnostics.Stopwatch]::StartNew(); $n = 0
    while ($sw.Elapsed.TotalSeconds -lt 3) { [Array]::Copy($a, $b, $a.Length); $n++ }
    [math]::Round($n * 0.25 / $sw.Elapsed.TotalSeconds, 1)
}

# Disco: escritura y lectura secuencial de 1 GB con la herramienta oficial de Windows (winsat)
function Test-Disco {
    $letra = $env:SystemDrive.TrimEnd(':')
    $res = [pscustomobject]@{ Lectura = 0; Escritura = 0 }
    # winsat solo corre con permisos de administrador
    if (-not (Test-Admin)) { Log '   Sin permisos de administrador no se puede medir el disco: se saltea.' 'Yellow'; return $res }
    foreach ($tipo in 'read', 'write') {
        try { [void](Invoke-Externo 'winsat.exe' "disk -seq -$tipo -drive $letra" -Silencioso) } catch { continue }
        $txt = $script:SalidaExterna -join "`n"
        if ($txt -match '([\d\.,]+)\s*MB/s') {
            $v = [math]::Round([double]($matches[1] -replace ',', '.'))
            if ($tipo -eq 'read') { $res.Lectura = $v } else { $res.Escritura = $v }
        }
    }
    $res
}

function Comparar { param([double]$Actual, [double]$Anterior)
    if (-not $Anterior) { return '' }
    $d = [math]::Round(($Actual - $Anterior) / $Anterior * 100)
    if ([math]::Abs($d) -lt 5) { ' (igual que la vez anterior)' } elseif ($d -gt 0) { " ($d % mejor que la vez anterior)" } else { " ($(-$d) % peor que la vez anterior)" }
}

if ($Modo -eq 'Analizar') {
    $pasos = 5
    $prev = @(Get-Mediciones) | Select-Object -Last 1
    $enc = Get-CimInstance Win32_SystemEnclosure
    $esNotebook = [bool](@($enc.ChassisTypes) | Where-Object { $_ -in 8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32 })
    $enchufada = $true
    try { Add-Type -AssemblyName System.Windows.Forms; $enchufada = [System.Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus -ne 'Offline' } catch {}
    if (-not $enchufada) { Log '   Aviso: está a batería; los resultados pueden dar más bajos que con el cargador.' 'Yellow' }

    Paso 'Midiendo el procesador (8 segundos)' $pasos
    $cpu = Test-Procesador
    $cpuNombre = "$((Get-CimInstance Win32_Processor | Select-Object -First 1).Name)".Trim()
    Log ("   1 núcleo: {0} MB/s · {1} núcleos: {2} MB/s" -f $cpu.UnNucleo, $cpu.Nucleos, $cpu.Todos)
    Add-Item -Id 'info:cpu1' -Grupo 'Prueba de velocidad' -Titulo 'Procesador, un núcleo' -Detalle ("{0}. Mide la velocidad para tareas comunes (abrir programas, navegar).{1}" -f $cpuNombre, (Comparar $cpu.UnNucleo $prev.CpuUno)) -Tamano "$($cpu.UnNucleo) MB/s" -Marcado $false
    Add-Item -Id 'info:cpuN' -Grupo 'Prueba de velocidad' -Titulo "Procesador, los $($cpu.Nucleos) núcleos" -Detalle ("Mide la potencia para tareas pesadas (compilar, renderizar, simular).{0}" -f (Comparar $cpu.Todos $prev.CpuTodos)) -Tamano "$($cpu.Todos) MB/s" -Marcado $false

    Paso 'Midiendo la memoria RAM' $pasos
    $mem = Test-Memoria
    Log ("   Copia en memoria: {0} GB/s" -f $mem)
    Add-Item -Id 'info:mem' -Grupo 'Prueba de velocidad' -Titulo 'Memoria RAM' -Detalle ("Copia de bloques grandes. Valores típicos: DDR3 5-10 GB/s, DDR4 8-20 GB/s, DDR5 15-35 GB/s.{0}" -f (Comparar $mem $prev.Memoria)) -Tamano "$mem GB/s" -Marcado $false

    Paso 'Midiendo el disco del sistema (unos 30 segundos)' $pasos
    $disco = Test-Disco
    $fisico = Get-PhysicalDisk | Where-Object { $_.DeviceId -eq ((Get-Partition -DriveLetter $env:SystemDrive.TrimEnd(':') -ErrorAction SilentlyContinue).DiskNumber) } | Select-Object -First 1
    $tipoDisco = "$($fisico.MediaType) $($fisico.BusType)".Trim()
    $ref = if ($fisico.BusType -eq 'NVMe') { 'NVMe típico: 1500 a 7000 MB/s' } elseif ($fisico.MediaType -eq 'SSD') { 'SSD SATA típico: 400 a 550 MB/s' } else { 'disco rígido típico: 80 a 200 MB/s' }
    if ($disco.Lectura) {
        Log ("   Lectura: {0} MB/s · Escritura: {1} MB/s" -f $disco.Lectura, $disco.Escritura)
        Add-Item -Id 'info:disco' -Grupo 'Prueba de velocidad' -Titulo "Disco $env:SystemDrive ($tipoDisco)" -Detalle ("Lectura {0} MB/s, escritura {1} MB/s. Referencia: {2}.{3}" -f $disco.Lectura, $disco.Escritura, $ref, (Comparar $disco.Lectura $prev.DiscoLectura)) -Tamano "$($disco.Lectura) MB/s" -Marcado $false
        if ($fisico.MediaType -eq 'HDD') { Add-Item -Id 'info:hdd' -Grupo 'Qué conviene mejorar' -Titulo 'Windows está en un disco rígido (HDD)' -Detalle 'Es lo que más frena una PC hoy. Pasar a un SSD la hace varias veces más rápida al arrancar y abrir programas.' -Marcado $false }
    } elseif (Test-Admin) { Log '   No se pudo medir el disco (winsat no respondió).' 'Yellow' }

    # Placa de video: modelo, memoria, driver y si es integrada o dedicada (solo datos, no es una prueba)
    $claseVideo = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
    $regVideo = @(Get-ChildItem $claseVideo -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' } | ForEach-Object { Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue })
    $placas = @(Get-CimInstance Win32_VideoController | Where-Object { $_.Name -and $_.Name -notmatch '(?i)Basic Display|Remote Display|Virtual|Parsec|Mirage|DameWare|Citrix|Meta Virtual' })
    $nPlaca = 0
    foreach ($v in $placas) {
        $nPlaca++
        $nom = "$($v.Name)".Trim()
        # Memoria de video: AdapterRAM se corta en 4 GB; el registro del driver tiene el valor real
        $vram = 0
        $r = $regVideo | Where-Object { "$($_.DriverDesc)" -eq $nom } | Select-Object -First 1
        if ($r) {
            $q = $r.'HardwareInformation.qwMemorySize'
            if ($q -is [byte[]] -and $q.Length -ge 8) { $vram = [BitConverter]::ToUInt64($q, 0) } elseif ($q) { $vram = [double]$q }
            if (-not $vram) {
                $m = $r.'HardwareInformation.MemorySize'
                if ($m -is [byte[]] -and $m.Length -ge 4) { $vram = [BitConverter]::ToUInt32($m, 0) } elseif ($m) { $vram = [double]$m }
            }
        }
        if (-not $vram -and $v.AdapterRAM -gt 0) { $vram = [double]$v.AdapterRAM }
        $dedicada = $nom -match '(?i)NVIDIA|GeForce|Quadro|RTX|GTX|Radeon\s*(RX|Pro|R[579]|HD\s*[5-8]\d{3}M?)|Arc\s*A\d|FirePro'
        if ($nom -match '(?i)Radeon\(TM\)\s*Graphics|Radeon\s*Vega|Intel.*(UHD|HD|Iris)') { $dedicada = $false }
        $tipo = if ($dedicada) { 'Dedicada' } else { 'Integrada (usa parte de la RAM)' }
        $memTxt = if ($vram -ge 1GB) { "$(Format-Tamano $vram) de memoria de video" } elseif ($vram -gt 0) { "$(Format-Tamano $vram) reservados" } else { '' }
        $fDrv = $null; try { $fDrv = [datetime]$v.DriverDate } catch {}
        $drvTxt = "Driver $($v.DriverVersion)$(if ($fDrv) { ' del ' + $fDrv.ToString('dd/MM/yyyy') })"
        $res = if ($v.CurrentHorizontalResolution) { "Pantalla a $($v.CurrentHorizontalResolution)×$($v.CurrentVerticalResolution)$(if ($v.CurrentRefreshRate) { " · $($v.CurrentRefreshRate) Hz" })" } else { '' }
        $viejo = $fDrv -and $fDrv -lt (Get-Date).AddYears(-1)
        $partes = @($tipo, $memTxt, $drvTxt, $res) | Where-Object { $_ }
        $det = ($partes -join ' · ') + '.'
        if ($viejo) { $det += ' El driver tiene más de un año: en Drivers podés buscar uno más nuevo, sobre todo si jugás o editás video.' }
        Log ("   Placa de video: {0} ({1})" -f $nom, $tipo)
        Add-Item -Id "info:gpu$nPlaca" -Grupo 'Placa de video' -Titulo $nom -Detalle $det -Tamano $(if ($vram -ge 1GB) { Format-Tamano $vram } else { '' }) -Url $(if ($viejo) { 'taller:Drivers' } else { '' }) -Marcado $false
    }
    if ($placas.Count -gt 1 -and @($placas | Where-Object { "$($_.Name)" -match '(?i)NVIDIA|GeForce|Radeon\s*(RX|Pro)|Arc\s*A\d' }).Count) {
        Add-Item -Id 'info:gpudos' -Grupo 'Placa de video' -Titulo 'Tiene dos placas de video' -Detalle 'Windows usa la integrada para ahorrar batería y la dedicada para juegos y programas pesados. Si un juego anda lento, en Configuración > Pantalla > Gráficos podés elegir que use la de alto rendimiento.' -Url 'ms-settings:display-advancedgraphics' -Marcado $false
    }

    Paso 'Revisando lo que puede frenar la PC' $pasos
    $plan = ((& powercfg.exe /getactivescheme) -join ' ')
    if ($plan -match '(?i)a1841308-3541-4fab-bc81-f71556f20b4a|ahorro|power saver') {
        Add-Item -Id 'plan:equilibrado' -Grupo 'Ajustes' -Titulo 'Pasar el plan de energía a Equilibrado' -Detalle 'Está en Ahorro de energía: el procesador trabaja limitado todo el tiempo.' -Marcado $true
    } elseif (-not $esNotebook -and $plan -notmatch '(?i)8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c|alto rendimiento|high performance|ultimate|m.ximo') {
        Add-Item -Id 'plan:alto' -Grupo 'Ajustes' -Titulo 'Usar el plan de energía Alto rendimiento' -Detalle 'En una PC de escritorio mantiene el procesador listo y gasta apenas un poco más de luz.' -Marcado $false
    }
    $trim = ((& fsutil.exe behavior query DisableDeleteNotify) -join ' ')
    if ($trim -match 'NTFS DisableDeleteNotify\s*=\s*1' -and (Get-PhysicalDisk | Where-Object { "$($_.MediaType)" -eq 'SSD' })) {
        Add-Item -Id 'trim' -Grupo 'Ajustes' -Titulo 'Activar TRIM' -Detalle 'Está desactivado: el SSD se va poniendo más lento con el uso.' -Marcado $true
    }
    foreach ($v in @(Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' -and $_.FileSystem -eq 'NTFS' })) {
        $part = Get-Partition -DriveLetter $v.DriveLetter -ErrorAction SilentlyContinue
        $pd = Get-PhysicalDisk | Where-Object { $_.DeviceId -eq "$($part.DiskNumber)" } | Select-Object -First 1
        if ("$($pd.MediaType)" -eq 'HDD') {
            Add-Item -Id "defrag:$($v.DriveLetter)" -Grupo 'Ajustes' -Titulo "Desfragmentar el disco $($v.DriveLetter): (disco rígido)" -Detalle 'Ordena los archivos para que el disco los lea más rápido. Puede tardar bastante; se puede seguir usando la PC.' -Marcado $false
        } elseif ("$($pd.MediaType)" -eq 'SSD') {
            Add-Item -Id "retrim:$($v.DriveLetter)" -Grupo 'Ajustes' -Titulo "Optimizar el SSD $($v.DriveLetter):" -Detalle 'Le avisa al SSD qué espacio quedó libre (lo mismo que hace Windows una vez por semana). Tarda segundos.' -Marcado $true
        }
    }
    # RAM por debajo de su velocidad
    foreach ($m in @(Get-CimInstance Win32_PhysicalMemory)) {
        $pn = ("$($m.PartNumber)" -replace '[^\x20-\x7E]', '').Trim()
        $nom = $null
        if ($pn -match 'KF\d(\d{2})C\d{2}') { $nom = [int]$matches[1] * 100 } elseif ($pn -match '(?<!\d)([2-8]\d{3})C\d{2}') { $nom = [int]$matches[1] }
        if ($nom -and $m.ConfiguredClockSpeed -and $nom -ge $m.ConfiguredClockSpeed * 1.1) {
            Add-Item -Id 'link:xmp' -Grupo 'Qué conviene mejorar' -Titulo "RAM a $($m.ConfiguredClockSpeed) MHz cuando da $nom MHz" -Detalle 'Se activa en el BIOS con el perfil XMP (Intel) o DOCP/EXPO (AMD). McKay System no toca el BIOS: el botón abre una guía.' -Url 'https://www.google.com/search?q=como+activar+XMP+DOCP+BIOS' -Marcado $false
            break
        }
    }
    $ram = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
    if ($ram -le 8) { Add-Item -Id 'info:ram' -Grupo 'Qué conviene mejorar' -Titulo "Tiene $ram GB de RAM" -Detalle 'Alcanza para uso básico; con muchas pestañas o programas abiertos, 16 GB hacen una diferencia grande.' -Marcado $false }
    $os = Get-CimInstance Win32_OperatingSystem
    $dias = [math]::Floor(((Get-Date) - $os.LastBootUpTime).TotalDays)
    if ($dias -ge 7) { Add-Item -Id 'info:uptime' -Grupo 'Qué conviene mejorar' -Titulo "Hace $dias días que no se reinicia" -Detalle 'Reiniciar (no apagar) libera memoria y termina de instalar actualizaciones.' -Marcado $false }
    $inicio = @(Get-CimInstance Win32_StartupCommand).Count
    if ($inicio -gt 8) { Add-Item -Id 'info:inicio' -Grupo 'Qué conviene mejorar' -Titulo "$inicio programas arrancan con Windows" -Detalle 'Desactivá los que no uses desde el módulo Optimizar: arranca más rápido y queda más memoria libre.' -Marcado $false }

    Paso 'Midiendo la temperatura' $pasos
    $temp = $null
    foreach ($z in @(Get-CimInstance -Namespace root/wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction SilentlyContinue)) {
        $t = [math]::Round(($z.CurrentTemperature / 10) - 273.15)
        if ($t -gt 10 -and $t -lt 120 -and ($null -eq $temp -or $t -gt $temp)) { $temp = $t }
    }
    if ($temp) {
        $det = if ($temp -ge 85) { 'Alta: puede estar frenando el procesador. Limpiar ventiladores y cambiar la pasta térmica ayuda mucho.' } elseif ($temp -ge 70) { 'Algo elevada en reposo; vigilala.' } else { 'Normal.' }
        Add-Item -Id 'info:temp' -Grupo 'Prueba de velocidad' -Titulo 'Temperatura (sensor de la placa)' -Detalle "$det Es un dato referencial: no siempre es el sensor del procesador." -Tamano "$temp °C" -Marcado $false
    } else { Log '   Este equipo no informa temperatura a Windows (es normal en muchos modelos).' }

    # Guardar esta medición para comparar la próxima vez
    $nueva = [pscustomobject]@{ Fecha = (Get-Date).ToString('yyyy-MM-dd HH:mm'); CpuUno = $cpu.UnNucleo; CpuTodos = $cpu.Todos; Memoria = $mem; DiscoLectura = $disco.Lectura; DiscoEscritura = $disco.Escritura; Enchufada = $enchufada }
    $lista = New-Object System.Collections.Generic.List[object]
    foreach ($x in (Get-Mediciones)) { $lista.Add($x) }
    $lista.Add($nueva)
    $ultimas = $lista.ToArray() | Select-Object -Last 20
    [IO.File]::WriteAllText($ArchivoMediciones, (ConvertTo-Json @($ultimas) -Depth 3), (New-Object System.Text.UTF8Encoding($true)))

    Publish-Items
    Write-TallerLog 'Rendimiento' ("CPU {0}/{1} MB/s, RAM {2} GB/s, disco {3}/{4} MB/s" -f $cpu.UnNucleo, $cpu.Todos, $mem, $disco.Lectura, $disco.Escritura)
    return
}

# ===================== EJECUTAR =====================
$total = $Ids.Count
$res = New-Object System.Collections.Generic.List[string]
foreach ($id in $Ids) {
    $tipo, $dato = $id -split ':', 2
    try {
        if ($tipo -eq 'plan') {
            Paso 'Cambiando el plan de energía' $total
            $guid = if ($dato -eq 'alto') { '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' } else { '381b4222-f694-41f0-9685-ff5bb260df2e' }
            $code = Invoke-Externo 'powercfg.exe' "/setactive $guid"
            if ($code -ne 0 -and $dato -eq 'alto') { [void](Invoke-Externo 'powercfg.exe' "-duplicatescheme $guid"); $code = Invoke-Externo 'powercfg.exe' "/setactive $guid" }
            $res.Add($(if ($code -eq 0) { "Plan de energía: $(if ($dato -eq 'alto') { 'Alto rendimiento' } else { 'Equilibrado' })." } else { 'Plan de energía: no se pudo cambiar.' }))
        } elseif ($tipo -eq 'trim') {
            Paso 'Activando TRIM' $total
            [void](Invoke-Externo 'fsutil.exe' 'behavior set DisableDeleteNotify 0')
            $res.Add('TRIM activado.')
        } elseif ($tipo -eq 'retrim') {
            Paso "Optimizando el SSD ${dato}:" $total
            Optimize-Volume -DriveLetter $dato -ReTrim -ErrorAction Stop
            $res.Add("SSD ${dato}: optimizado.")
        } elseif ($tipo -eq 'defrag') {
            Paso "Desfragmentando ${dato}: (puede tardar)" $total
            Optimize-Volume -DriveLetter $dato -Defrag -ErrorAction Stop
            $res.Add("Disco ${dato}: desfragmentado.")
        }
        Write-TallerLog 'Rendimiento' "OK: $id"
    } catch {
        Add-Aviso $_.Exception.Message
        Log "   Error: $($_.Exception.Message)" 'Red'
        Write-TallerLog 'Rendimiento' "ERROR en ${id}: $($_.Exception.Message)"
    }
}
Set-Resumen -Titulo 'Ajustes aplicados' -Texto (($res.ToArray()) -join "`n")
