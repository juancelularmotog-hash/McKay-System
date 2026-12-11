#requires -version 5.1
<#
    MCKAY SYSTEM - Restos de programas desinstalados (solo lee)
    --------------------------------------------------------
    Busca carpetas grandes que quedaron de programas que ya no están instalados:
    en Archivos de programa, ProgramData, AppData (Local, Roaming, LocalLow), las
    carpetas con punto de tu usuario (.AnyLogicPLE y parecidas) y las carpetas
    que dejan los instaladores en la raíz del disco (C:\Autodesk, C:\MSOCache...).
    Una carpeta se considera "resto" solo si:
      - no pertenece a ningún programa instalado (ni por su ruta ni por su nombre),
      - no la usa ningún servicio, tarea, programa de inicio ni proceso abierto,
      - no se modificó en los últimos 3 meses,
      - ocupa 50 MB o más.
    Las que parecen tener datos tuyos (partidas guardadas, perfiles, copias) se
    marcan aparte para que las revises vos. Nunca toca Windows, drivers, la
    recuperación del fabricante ni carpetas de credenciales.
    Lo usan modules\Limpiar.ps1 y modules\Espacio.ps1. Necesita core\Escaner.cs.
#>

$RestosMinimo = 50MB
$RestosDias = 90

# Nombres que nunca se tocan (Windows, drivers, fabricantes, cosas compartidas)
$RestosNunca = '^(?i)(microsoft.*|windows.*|common files|internet explorer|modifiablewindowsapps|windowsapps|packages|package cache|temp|tmp|programs|' +
    'microsoft\.net|dotnet|reference assemblies|msbuild|iis.*|nvidia.*|intel.*|amd|ati.*|realtek.*|dell.*|lenovo.*|hp|hewlett.*|asus.*|acer.*|msi|' +
    'synaptics|elan|conexant|waves|dolby|qualcomm|mediatek|killer.*|rivet.*|regid\..*|usoprivate|usoshared|softwaredistribution|ssh|comms|' +
    'connecteddevicesplatform|crashdumps|d3dscache|peerdistrepub|virtualstore|placeholdertilelogofolder|publishers|isolatedstorage|elevateddiagnostics|' +
    'application data|desktop|documents|start menu|templates|favorites|history|tallerpc.*|mckaysystem.*|uninstall information|windowspowershell|' +
    'google|mozilla|opera software|bravesoftware|apple computer|apple|icloud.*|onedrive|dropbox|' +
    'pip|npm|npm-cache|yarn|nuget|\.nuget|\.gradle|\.m2|\.cache|\.config|\.local|\.ssh|\.gnupg|\.aws|\.azure|\.kube|\.docker|\.vscode|\.android|\.minecraft)$'

# Carpetas que dejan los instaladores en la raíz del disco: sobran aunque el programa esté instalado
$RestosRaiz = @{
    'autodesk' = 'Instaladores que descomprime Autodesk (AutoCAD, Revit, Inventor...). Solo sirven mientras instalás.'
    'msocache' = 'Copia del instalador de Office 2007-2013. Hoy no hace falta.'
    'swsetup'  = 'Drivers y programas que descomprimen los instaladores de HP.'
    'drivers'  = 'Instaladores de drivers ya descomprimidos (los dejan HP, Lenovo y otros).'
    'intel'    = 'Registros y restos de instaladores de Intel.'
    'onedrivetemp' = 'Temporales que dejó OneDrive.'
    'pertemp'  = 'Temporales de diagnósticos de Windows.'
}

function ConvertTo-Llave { param([string]$T) ($T.ToLowerInvariant() -replace '[^a-z0-9]', '') }
# Palabras de un nombre de carpeta (separa "AnyLogicPLE" en "anylogic", "ple")
function Get-Palabras { param([string]$T)
    $t2 = [regex]::Replace($T, '([a-z])([A-Z])', '$1 $2')
    @(($t2 -split '[^A-Za-z0-9]+') | Where-Object { $_.Length -ge 3 } | ForEach-Object { $_.ToLowerInvariant() })
}

# Todo lo que dice "esto está instalado o en uso"
function Get-Duenios {
    $rutas = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $nombres = New-Object System.Collections.Generic.List[string]
    function Add-Ruta { param([string]$R)
        if (-not $R) { return }
        $r = [Environment]::ExpandEnvironmentVariables($R.Trim().Trim('"'))
        if ($r -match '^"?([A-Za-z]:\\[^"]+?\.(exe|dll|ico|bat|cmd))') { $r = Split-Path $matches[1] -Parent }
        if ($r -match '^[A-Za-z]:\\') { [void]$rutas.Add($r.TrimEnd('\')) }
    }
    foreach ($p in @(Get-ProgramasInstalados -IncluirOcultos)) {
        Add-Ruta $p.Ubicacion; Add-Ruta (($p.Icono -split ',')[0]); Add-Ruta ((Split-Comando $p.Desinstalar)[0])
        $nombres.Add($p.Nombre); if ($p.Editor) { $nombres.Add($p.Editor) }
    }
    # Instalados que Windows marca como componentes (no salen en la lista de programas pero existen)
    foreach ($k in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall') {
        foreach ($e in @(Get-ChildItem $k -ErrorAction SilentlyContinue)) {
            $v = Get-ItemProperty $e.PSPath -ErrorAction SilentlyContinue
            if ($v.DisplayName) { $nombres.Add("$($v.DisplayName)") }
            Add-Ruta "$($v.InstallLocation)"
        }
    }
    foreach ($a in @(Get-AppxPackage -ErrorAction SilentlyContinue)) { $nombres.Add($a.Name); Add-Ruta $a.InstallLocation }
    foreach ($s in @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue)) { Add-Ruta "$($s.PathName)" }
    foreach ($pr in @(Get-Process -ErrorAction SilentlyContinue)) { if ($pr.Path) { Add-Ruta (Split-Path $pr.Path -Parent) } }
    foreach ($t in @(Get-ScheduledTask -ErrorAction SilentlyContinue)) { foreach ($ac in @($t.Actions)) { if ($ac.Execute) { Add-Ruta "$($ac.Execute)" } } }
    foreach ($k in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run') {
        $it = Get-Item $k -ErrorAction SilentlyContinue
        if ($it) { foreach ($n in $it.GetValueNames()) { Add-Ruta "$($it.GetValue($n))" } }
    }
    $llaves = @($nombres | Where-Object { $_ } | ForEach-Object { ConvertTo-Llave $_ } | Where-Object { $_.Length -ge 3 } | Select-Object -Unique)
    $primeras = @($nombres | Where-Object { $_ } | ForEach-Object { @(Get-Palabras $_)[0] } | Where-Object { $_ -and $_.Length -ge 4 } | Select-Object -Unique)
    [pscustomobject]@{ Rutas = $rutas; Llaves = $llaves; Primeras = $primeras }
}

# ¿Esta carpeta es de algo instalado o en uso?
function Test-Duenio { param([string]$Carpeta, $Duenios)
    $c = $Carpeta.TrimEnd('\')
    foreach ($r in $Duenios.Rutas) {
        if ($r.Equals($c, [StringComparison]::OrdinalIgnoreCase)) { return 'ruta' }
        if ($r.StartsWith($c + '\', [StringComparison]::OrdinalIgnoreCase)) { return 'adentro' }   # algo instalado vive adentro
        if ($c.StartsWith($r + '\', [StringComparison]::OrdinalIgnoreCase)) { return 'ruta' }      # es parte de algo instalado
    }
    $hoja = Split-Path $c -Leaf
    $llave = ConvertTo-Llave $hoja
    if ($llave.Length -ge 3) {
        foreach ($l in $Duenios.Llaves) {
            if ($l.Contains($llave) -or ($l.Length -ge 5 -and $llave.Contains($l))) { return 'nombre' }
            # mismo comienzo largo: ".AnyLogicPLE" es de "AnyLogic 8.9 Personal Learning Edition"
            $n = [math]::Min($l.Length, $llave.Length); $i = 0
            while ($i -lt $n -and $l[$i] -eq $llave[$i]) { $i++ }
            if ($i -ge 6) { return 'nombre' }
        }
    }
    $pal = @(Get-Palabras $hoja)
    if ($pal.Count -and $pal[0].Length -ge 4) {
        foreach ($p in $Duenios.Primeras) { if ($p -eq $pal[0] -or ($p.Length -ge 5 -and $llave.Contains($p))) { return 'nombre' } }
    }
    return ''
}

# Lista de restos. Cada uno: Ruta, Nombre, Bytes, Ultima, Motivo, Tipo ('resto' | 'instalador' | 'personal')
function Get-RestosProgramas { param([switch]$ConPersonales)
    if (-not ('McKay.Escaner' -as [type])) { Add-Type -Path (Join-Path $AppDir 'core\Escaner.cs') -ErrorAction Stop }
    $duenios = Get-Duenios
    $limite = (Get-Date).AddDays(-$RestosDias)
    $res = New-Object System.Collections.Generic.List[object]
    $perfil = $env:USERPROFILE.TrimEnd('\')
    $bases = @(
        @{ R = $env:ProgramFiles; Hijos = $true }, @{ R = ${env:ProgramFiles(x86)}; Hijos = $true }, @{ R = $env:ProgramData; Hijos = $true }
        @{ R = $env:APPDATA; Hijos = $true }, @{ R = $env:LOCALAPPDATA; Hijos = $true }, @{ R = (Join-Path $perfil 'AppData\LocalLow'); Hijos = $true }
        @{ R = (Join-Path $env:LOCALAPPDATA 'Programs'); Hijos = $true }
    )
    $candidatas = New-Object System.Collections.Generic.List[object]
    foreach ($b in $bases) {
        if (-not $b.R -or -not (Test-Path -LiteralPath $b.R)) { continue }
        foreach ($d in @(Get-ChildItem -LiteralPath $b.R -Directory -Force -ErrorAction SilentlyContinue)) {
            if ($d.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($d.Name -match $RestosNunca) { continue }
            $q = Test-Duenio $d.FullName $duenios
            if (-not $q) { $candidatas.Add($d.FullName); continue }
            # Carpeta de una marca (ej. Autodesk) con algo instalado adentro: se miran sus subcarpetas una por una
            if ($q -eq 'nombre' -or $q -eq 'adentro') {
                foreach ($h in @(Get-ChildItem -LiteralPath $d.FullName -Directory -Force -ErrorAction SilentlyContinue)) {
                    if ($h.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                    if ($h.Name -match $RestosNunca) { continue }
                    if (-not (Test-Duenio $h.FullName $duenios)) { $candidatas.Add($h.FullName) }
                }
            }
        }
    }
    # Carpetas con punto de tu usuario (.AnyLogicPLE, .Autodesk...)
    foreach ($d in @(Get-ChildItem -LiteralPath $perfil -Directory -Force -Filter '.*' -ErrorAction SilentlyContinue)) {
        if ($d.Name -match $RestosNunca) { continue }
        if (-not (Test-Duenio $d.FullName $duenios)) { $candidatas.Add($d.FullName) }
    }
    # Hijos de carpetas de programas que se instalan por usuario ya revisados: evitar repetir padre e hijo
    $vistas = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($c in $candidatas) {
        if ($Sync -and $Sync.Cancelado) { break }
        $padreYa = $false
        foreach ($v in $vistas) { if ($c.StartsWith($v + '\', [StringComparison]::OrdinalIgnoreCase)) { $padreYa = $true; break } }
        if ($padreYa -or -not $vistas.Add($c)) { continue }
        if (Test-RutaProtegida $c) { continue }
        $m = [McKay.Escaner]::Medir($c, 400000)
        if ($m.Tam -lt $RestosMinimo) { continue }
        if ($m.Ultima -gt $limite) { continue }
        $donde = if ($c -match '(?i)\\appdata\\') { 'los datos de programas' } elseif ($c -match '(?i)\\programdata\\') { 'los datos compartidos de programas' } elseif ($c -match '(?i)\\program files') { 'Archivos de programa' } else { 'tu carpeta de usuario' }
        $tipo = if ($m.DatosPersonales) { 'personal' } else { 'resto' }
        $motivo = if ($m.DatosPersonales) { "Ningún programa instalado la usa, pero adentro parece haber datos tuyos (partidas guardadas, perfiles o copias): revisala antes de borrar." }
                  else { "Está en $donde y no es de ningún programa instalado: quedó de algo que desinstalaste." }
        $res.Add([pscustomobject]@{ Ruta = $c; Nombre = (Split-Path $c -Leaf).TrimStart('.'); Bytes = [double]$m.Tam; Ultima = $m.Ultima; Motivo = $motivo; Tipo = $tipo })
    }
    # Carpetas de instaladores en la raíz del disco
    foreach ($d in @(Get-ChildItem -LiteralPath ($env:SystemDrive + '\') -Directory -Force -ErrorAction SilentlyContinue)) {
        $k = $d.Name.ToLowerInvariant()
        if (-not $RestosRaiz.ContainsKey($k)) { continue }
        $m = [McKay.Escaner]::Medir($d.FullName, 400000)
        if ($m.Tam -lt 20MB) { continue }
        $res.Add([pscustomobject]@{ Ruta = $d.FullName; Nombre = $d.Name; Bytes = [double]$m.Tam; Ultima = $m.Ultima; Motivo = $RestosRaiz[$k]; Tipo = 'instalador' })
    }
    # Contenido de demostración que traen algunas PC de fábrica (Dell RetailDemo y parecidos)
    foreach ($d in @(Get-ChildItem -LiteralPath ($env:SystemDrive + '\') -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(?i)(dell|hp|lenovo|asus|acer)$' })) {
        foreach ($rd in @(Get-ChildItem -LiteralPath $d.FullName -Directory -Recurse -Depth 2 -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)retaildemo' } | Select-Object -First 3)) {
            $m = [McKay.Escaner]::Medir($rd.FullName, 400000)
            if ($m.Tam -ge 20MB) { $res.Add([pscustomobject]@{ Ruta = $rd.FullName; Nombre = "Modo demostración de $($d.Name)"; Bytes = [double]$m.Tam; Ultima = $m.Ultima; Motivo = 'Videos y fotos que se muestran en las PC de exhibición de los negocios. No sirven para nada en tu PC.'; Tipo = 'instalador' }) }
        }
    }
    @($res | Sort-Object Bytes -Descending)
}

# Nombre lindo para mostrar (quita versiones y guiones bajos)
function Format-NombreResto { param([string]$N) (($N -replace '[_]+', ' ') -replace '\s+', ' ').Trim() }
