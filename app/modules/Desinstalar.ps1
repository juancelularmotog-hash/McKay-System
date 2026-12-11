#requires -version 5.1
<#
    TALLER PC - Módulo Desinstalar a fondo
    --------------------------------------
    Paso 1 (Analizar sin Ids): lista de programas instalados para elegir.
    Paso 2 (Analizar con Ids): para cada programa elegido muestra qué se va a
            hacer: desinstalarlo con su propio desinstalador y qué restos se van
            a buscar después (carpetas y configuración en el registro).
    Ejecutar: crea un punto de restauración, desinstala y, solo si el programa
            quedó desinstalado, lleva los restos marcados a una carpeta de
            respaldo (TallerPC\respaldos\desinstalados_<fecha>). No se borra nada
            directamente: si algo hacía falta, se puede devolver a su lugar.
    Los drivers, Visual C++, .NET y otros componentes que usan muchos programas
    no aparecen en la lista para no romper nada.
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

# Lo que no se ofrece desinstalar desde acá (lo necesita Windows u otros programas)
$NoTocar = '(?i)driver|controlador|chipset|redistributable|visual c\+\+|\.net (runtime|framework|desktop)|microsoft \.net|asp\.net|webview2|directx|microsoft edge|windows (sdk|software development|app runtime|desktop runtime)|vcredist|msxml|update for|security update|hotfix|realtek|synaptics|\belan\b|intel\(r\) (management|serial io|rapid)|amd (chipset|ryzen master)|nvidia (graphics|physx|hd audio|frameview|usbc)|taller pc'

# Nombres de carpeta que no identifican a un programa: se sube un nivel
$Genericos = '^(?i)(application|app|apps|bin|bin64|x64|x86|program|programs|current|common files|data|user data|microsoft|windows|temp|packages|update|updater|install|setup|uninstall|default)$'

function Limpiar-Nombre { param([string]$Texto)
    $t = $Texto -replace '\(.*?\)', '' -replace '\b(v(ersion)?\s*)?\d+(\.\d+)+\S*', '' -replace '\b(x64|x86|64-bit|32-bit|64 bits|32 bits)\b', ''
    ($t -replace '\s{2,}', ' ').Trim(' ', '-', '_', ',')
}
function Limpiar-Editor { param([string]$Texto)
    $t = $Texto -replace '(?i)[,\.]?\s*\b(inc|llc|ltd|limited|corporation|corp|gmbh|s\.?a\.?|s\.?r\.?l\.?|co|company|software|technologies|b\.?v\.?)\b\.?', ''
    ($t -replace '\s{2,}', ' ').Trim(' ', ',', '.')
}

# Carpeta donde está instalado el programa (o la del desinstalador si no la declara)
function Get-CarpetaPrograma { param($P)
    $dir = $P.Ubicacion
    if (-not $dir -or -not (Test-Path -LiteralPath $dir)) {
        $exe = (Split-Comando $(if ($P.Icono) { ($P.Icono -split ',')[0] } else { $P.Desinstalar }))[0]
        if ($exe -match '(?i)\\(msiexec|rundll32|explorer)\.exe$' -or -not (Test-Path -LiteralPath $exe)) { $exe = (Split-Comando $P.Desinstalar)[0] }
        if ($exe -match '(?i)\\(msiexec|rundll32)\.exe$' -or -not (Test-Path -LiteralPath $exe)) { return $null }
        $dir = Split-Path $exe -Parent
    }
    while ($dir -and (Split-Path $dir -Leaf) -match $Genericos) { $dir = Split-Path $dir -Parent }
    return $dir
}

$Bases = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, $env:APPDATA, $env:LOCALAPPDATA, (Join-Path $env:LOCALAPPDATA 'Programs')) | Where-Object { $_ } | Select-Object -Unique
function Test-RutaSegura { param([string]$Ruta)
    if (-not $Ruta -or (Test-RutaProtegida $Ruta)) { return $false }
    if ($Ruta -match '(?i)^[a-z]:\\windows(\\|$)') { return $false }
    foreach ($b in $Bases) {
        $bb = $b.TrimEnd('\') + '\'
        if ($Ruta.TrimEnd('\') -ieq $b.TrimEnd('\')) { return $false }          # nunca la carpeta base entera
        if (($Ruta.TrimEnd('\') + '\').StartsWith($bb, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

# Restos posibles de un programa: carpetas con su nombre y claves de su configuración
function Get-Restos { param($P, $Todos)
    $carpetas = New-Object System.Collections.Generic.List[string]
    $dir = Get-CarpetaPrograma $P
    $nombres = New-Object System.Collections.Generic.List[string]
    $editores = New-Object System.Collections.Generic.List[string]
    if ($dir -and (Test-RutaSegura $dir)) {
        $carpetas.Add($dir)
        $nombres.Add((Split-Path $dir -Leaf))
        $padre = Split-Path $dir -Parent
        if ($padre -and ($Bases -notcontains $padre.TrimEnd('\'))) { $editores.Add((Split-Path $padre -Leaf)) }
    }
    $limpio = Limpiar-Nombre $P.Nombre
    if ($limpio.Length -ge 3) { $nombres.Add($limpio) }
    $ed = Limpiar-Editor $P.Editor
    if ($ed.Length -ge 3 -and $ed -notmatch '^(?i)microsoft') { $editores.Add($ed) }
    $nombres = @($nombres | Where-Object { $_ -notmatch $Genericos -and $_.Length -ge 3 } | Select-Object -Unique)
    $editores = @($editores | Where-Object { $_ -notmatch $Genericos -and $_ -notmatch '^(?i)microsoft' } | Select-Object -Unique)

    foreach ($b in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, $env:APPDATA, $env:LOCALAPPDATA, (Join-Path $env:LOCALAPPDATA 'Programs'))) {
        if (-not $b) { continue }
        foreach ($n in $nombres) {
            foreach ($c in @((Join-Path $b $n)) + @($editores | ForEach-Object { Join-Path (Join-Path $b $_) $n })) {
                if ((Test-Path -LiteralPath $c) -and (Test-RutaSegura $c)) { $carpetas.Add((Get-Item -LiteralPath $c).FullName.TrimEnd('\')) }
            }
        }
    }
    # Que no sea la carpeta de otro programa que sigue instalado
    $otros = @($Todos | Where-Object { $_.Clave -ne $P.Clave } | ForEach-Object { $_.Ubicacion; (Split-Comando $_.Desinstalar)[0] } | Where-Object { $_ -match '^[A-Za-z]:\\' })
    $finales = New-Object System.Collections.Generic.List[string]
    foreach ($c in ($carpetas | Select-Object -Unique)) {
        $cc = $c.TrimEnd('\') + '\'
        $compartida = $false
        foreach ($o in $otros) { $oo = $o.TrimEnd('\') + '\'; if ($oo.StartsWith($cc, [StringComparison]::OrdinalIgnoreCase) -or ($cc.StartsWith($oo, [StringComparison]::OrdinalIgnoreCase) -and $oo.Length -gt 4)) { $compartida = $true; break } }
        if ($compartida) { continue }
        if (@($finales | Where-Object { $cc.StartsWith($_.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) }).Count) { continue }   # ya está incluida su carpeta madre
        $finales.Add($c)
    }

    $claves = New-Object System.Collections.Generic.List[string]
    foreach ($n in $nombres) {
        $cand = @("HKCU:\Software\$n") + @($editores | ForEach-Object { "HKCU:\Software\$_\$n"; "HKLM:\SOFTWARE\$_\$n"; "HKLM:\SOFTWARE\WOW6432Node\$_\$n" })
        foreach ($k in $cand) { if ($k -notmatch '(?i)\\(classes|policies|microsoft|wow6432node\\microsoft)\\?$' -and (Test-Path $k)) { $claves.Add($k) } }
    }
    [pscustomobject]@{ Carpetas = $finales.ToArray(); Claves = @($claves | Select-Object -Unique) }
}

function Get-Lista { @(Get-ProgramasInstalados | Where-Object { $_.Nombre -notmatch $NoTocar -and $_.Editor -notmatch '(?i)^(intel|realtek|nvidia corporation)$' }) }

# ===================== PASO 1: elegir programas =====================
if ($Modo -eq 'Analizar' -and -not $Ids.Count) {
    Paso 'Leyendo los programas instalados' 1
    $lista = @(Get-Lista | Sort-Object Nombre)
    foreach ($p in $lista) {
        $partes = @()
        if ($p.Editor) { $partes += $p.Editor }
        if ($p.Version) { $partes += "versión $($p.Version)" }
        if ($p.Fecha) { $partes += ('instalado el {0:dd/MM/yyyy}' -f $p.Fecha) }
        $tam = if ($p.TamanoKB -gt 0) { Format-Tamano ($p.TamanoKB * 1KB) } else { '' }
        $letra = $p.Nombre.Substring(0, 1).ToUpper()
        if ($letra -notmatch '[A-ZÁÉÍÓÚÑ]') { $letra = '#' }
        $num = 0L; if ($p.Fecha -is [datetime]) { $num = [long]$p.Fecha.ToString('yyyyMMdd') }
        Add-Item -Id "prog:$($p.Clave)" -Grupo $letra -Titulo $p.Nombre -Detalle ($partes -join ' · ') -Tamano $tam -Marcado $false -Imagen "$($p.Icono)" -Fecha $num
    }
    Log ("   {0} programa(s). Las apps de la Tienda que vienen con Windows se quitan desde Optimizar." -f $lista.Count)
    if ($Sync) { $Sync.Fase = 'Elegir' }
    Publish-Items
    return
}

# ===================== PASO 2: revisar qué se va a hacer =====================
if ($Modo -eq 'Analizar') {
    $todos = @(Get-ProgramasInstalados)
    $elegidos = @($Ids | Where-Object { $_ -like 'prog:*' } | ForEach-Object { $_.Substring(5) })
    Add-Item -Id 'info:como' -Grupo 'Cómo funciona' -Titulo 'Nada se borra directo' -Detalle 'Primero se usa el desinstalador del propio programa. Después, solo si quedó desinstalado, los restos marcados se llevan a una carpeta de respaldo de Taller PC. Si algo hacía falta, se puede devolver a su lugar.'
    $n = 0
    foreach ($clave in $elegidos) {
        $p = $todos | Where-Object { $_.Clave -eq $clave } | Select-Object -First 1
        if (-not $p) { continue }
        $n++
        Paso "Revisando $($p.Nombre)" $elegidos.Count
        $forma = if ($p.Desinstalar -match '(?i)msiexec' -or $p.Silencioso) { 'Se desinstala solo, sin ventanas.' } else { 'Se abre su desinstalador: seguí sus pasos.' }
        $g = $p.Nombre
        Add-Item -Id "desinst:$clave" -Grupo $g -Titulo "Desinstalar $($p.Nombre)" -Detalle $forma -Marcado $true
        $r = Get-Restos $p $todos
        foreach ($c in $r.Carpetas) {
            $esDatos = ($c.StartsWith($env:APPDATA, [StringComparison]::OrdinalIgnoreCase) -or $c.StartsWith($env:LOCALAPPDATA, [StringComparison]::OrdinalIgnoreCase)) -and -not $c.StartsWith((Join-Path $env:LOCALAPPDATA 'Programs'), [StringComparison]::OrdinalIgnoreCase)
            $tam = Format-Tamano (Get-TamanoCarpeta $c)
            if ($esDatos) {
                Add-Item -Id "resto:$clave|$c" -Grupo $g -Titulo "Configuración y datos: $c" -Detalle 'Ajustes, perfiles o partidas guardadas del programa. Marcalo solo si no lo vas a volver a usar.' -Tamano $tam -Marcado $false
            } else {
                Add-Item -Id "resto:$clave|$c" -Grupo $g -Titulo "Carpeta del programa: $c" -Detalle 'Lo que el desinstalador deja olvidado. Si ya no existe después de desinstalar, se saltea.' -Tamano $tam -Marcado $true
            }
        }
        foreach ($k in $r.Claves) {
            Add-Item -Id "reg:$clave|$k" -Grupo $g -Titulo "Configuración en el registro: $($k -replace '^HKCU:', 'HKCU' -replace '^HKLM:', 'HKLM')" -Detalle 'Se guarda una copia (.reg) antes de quitarla.' -Marcado $true
        }
        if (-not $r.Carpetas.Count -and -not $r.Claves.Count) { Add-Item -Id "info:sinrestos:$clave" -Grupo $g -Titulo 'No se encontraron restos para revisar' -Detalle 'Igual, después de desinstalar se vuelve a mirar su carpeta.' }
    }
    Publish-Items
    Write-TallerLog 'Desinstalar' "Revisión de $n programa(s)"
    return
}

# ===================== EJECUTAR =====================
$todos = @(Get-ProgramasInstalados)
$desinst = @($Ids | Where-Object { $_ -like 'desinst:*' } | ForEach-Object { $_.Substring(8) })
$total = $desinst.Count + 1
$respaldo = Join-Path $TallerDatos ('respaldos\desinstalados_{0:yyyy-MM-dd_HHmm}' -f (Get-Date))
$script:PideReinicio = $false
$res = New-Object System.Collections.Generic.List[string]
$movido = 0.0

Paso 'Creando punto de restauración' $total
[void](New-PuntoRestauracion 'Taller PC - antes de desinstalar')

foreach ($clave in $desinst) {
    if ($Sync -and $Sync.Cancelado) { break }
    $p = $todos | Where-Object { $_.Clave -eq $clave } | Select-Object -First 1
    if (-not $p) { continue }
    Paso "Desinstalando $($p.Nombre)" $total
    $ok = Uninstall-Programa $p
    if (-not $ok) {
        $res.Add("$($p.Nombre): no se desinstaló (¿se canceló en su ventana?). No se tocó nada más.")
        Log '   Sigue instalado: no se buscan restos.' 'Yellow'
        Write-TallerLog 'Desinstalar' "No se desinstaló: $($p.Nombre)"
        continue
    }
    Log '   Desinstalado.' 'Green'
    $nRestos = 0
    foreach ($id in ($Ids | Where-Object { $_ -like "resto:$clave|*" })) {
        $ruta = $id.Substring(("resto:$clave|").Length)
        if (-not (Test-Path -LiteralPath $ruta)) { continue }
        $b = Move-AlRespaldo $ruta $respaldo
        if ($b -or -not (Test-Path -LiteralPath $ruta)) { $movido += $b; $nRestos++; Log "   Resto guardado en respaldo: $ruta" 'Green' }
    }
    foreach ($id in ($Ids | Where-Object { $_ -like "reg:$clave|*" })) {
        $k = $id.Substring(("reg:$clave|").Length)
        if (-not (Test-Path $k)) { continue }
        if (-not (Test-Path $respaldo)) { New-Item -ItemType Directory -Path $respaldo -Force | Out-Null }
        $nat = $k -replace '^HKCU:\\', 'HKCU\' -replace '^HKLM:\\', 'HKLM\'
        $f = Join-Path $respaldo ((($nat -replace '[^\w\.-]', '_')) + '.reg')
        [void](Invoke-Externo 'reg.exe' "export `"$nat`" `"$f`" /y" -Silencioso)
        if (Test-Path $f) { Remove-Item -Path $k -Recurse -Force -ErrorAction SilentlyContinue; $nRestos++; Log "   Configuración quitada (copia en .reg): $nat" 'Green' }
    }
    # Accesos directos del menú Inicio que quedaron apuntando a nada
    $nomLnk = Limpiar-Nombre $p.Nombre
    $shell = New-Object -ComObject WScript.Shell
    if ($nomLnk.Length -ge 3) { foreach ($m in @([Environment]::GetFolderPath('Programs'), [Environment]::GetFolderPath('CommonPrograms'))) {
        foreach ($lnk in @(Get-ChildItem $m -Recurse -Filter *.lnk -ErrorAction SilentlyContinue)) {
            try {
                $dest = $shell.CreateShortcut($lnk.FullName).TargetPath
                if ($dest -and $dest -match '^[A-Za-z]:\\' -and -not (Test-Path -LiteralPath $dest) -and $lnk.BaseName.IndexOf($nomLnk, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                    Remove-Item -LiteralPath $lnk.FullName -Force; $nRestos++
                }
            } catch {}
        }
    } }
    $res.Add(("{0}: desinstalado{1}." -f $p.Nombre, $(if ($nRestos) { " y $nRestos resto(s) quitado(s)" } else { '' })))
    Write-TallerLog 'Desinstalar' ("Desinstalado: {0} ({1} restos)" -f $p.Nombre, $nRestos)
}

$txt = ($res.ToArray()) -join "`n"
if ($movido -gt 0 -or (Test-Path $respaldo)) {
    $txt += "`n`nLos restos ({0}) están en {1}. Si todo anda bien, Limpiar los borra después de 30 días; si algo hacía falta, copialo de vuelta a su lugar." -f (Format-Tamano $movido), $respaldo
}
Set-Resumen -Titulo 'Desinstalación terminada' -Texto $txt -Reinicio $script:PideReinicio
