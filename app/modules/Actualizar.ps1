#requires -version 5.1
<#
    MCKAY SYSTEM - Módulo Actualizar
    -----------------------------
    Analizar: programas con fallas de seguridad conocidas o sin soporte,
              componentes que algún programa pidió y no están (Visual C++, .NET,
              WebView2: solo si hay evidencia de que faltan), programas con
              versión nueva (winget), firmas de Defender y la opción de volver a
              la versión anterior de lo que se actualizó. Windows Update no se
              toca: de eso ya se encarga Windows solo.
    Ejecutar: instala solo lo marcado. Lo que desmarcás queda recordado y la
              próxima vez aparece sin marcar. Cada actualización queda anotada
              (versiones.json) para poder volver atrás.
    Consola:  .\Actualizar.ps1            (solo muestra la lista)
              .\Actualizar.ps1 -Modo Ejecutar -Ids 'winget:Google.Chrome','defender'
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

$winget = Get-WingetPath
$config = Get-Config
$ArchivoVersiones = Join-Path $McKayDatos 'versiones.json'

# Programas con fallas de seguridad conocidas: versión mínima segura y su id de winget
$Inseguros = @(
    @{ P = '^WinRAR\b'; Min = '7.13'; W = 'RARLab.WinRAR'; D = 'Las versiones anteriores a la 7.13 tienen una falla que ya se usó para meter virus dentro de archivos .rar.' }
    @{ P = '^7-Zip\b'; Min = '25.01'; W = '7zip.7zip'; D = 'Las versiones anteriores a la 25.01 tienen fallas que se aprovechan con archivos comprimidos armados a propósito.' }
    @{ P = '^VLC media player'; Min = '3.0.21'; W = 'VideoLAN.VLC'; D = 'Las versiones anteriores a la 3.0.21 tienen una falla que se aprovecha con videos armados a propósito.' }
)
# Programas que ya no reciben parches de nadie
$SinSoporte = @(
    @{ P = '^Adobe Flash Player'; D = 'Adobe lo dio de baja en 2020: ya no funciona en ningún lado y no recibe parches.'; M = $true }
    @{ P = '^Adobe Shockwave'; D = 'Sin soporte desde 2019.'; M = $true }
    @{ P = '^Microsoft Silverlight'; D = 'Sin soporte desde 2021.'; M = $true }
    @{ P = '^QuickTime\b'; D = 'Apple lo abandonó en Windows en 2016 y tiene fallas que nunca se corrigieron.'; M = $true }
    @{ P = '^Java(\(TM\))?\s+[67]\b'; D = 'Java 6 y 7 ya no reciben parches de seguridad.'; M = $true }
    @{ P = '^Adobe (Reader|Acrobat Reader|Acrobat) (X|XI|9|8|7)\b'; D = 'Hace años que no recibe parches. Conviene la versión actual de Adobe Acrobat Reader u otro lector de PDF.'; M = $false }
    @{ P = '^Skype(\s+version|\s+\d|™|$)'; D = 'Microsoft cerró Skype en mayo de 2025: ya no funciona.'; M = $false }
    @{ P = '^Python (2\.|3\.[0-9]\.|3\.[0-9] )'; D = 'Esta versión de Python ya no recibe parches. Si no programás, seguramente la instaló otro programa que quizás la siga usando.'; M = $false }
)
$OfficeViejo = '^Microsoft Office\b.*\b(2010|2013|2016|2019)\b'

# Componentes que piden los programas: qué archivo falta => paquete de winget
function Get-ComponentesFaltantes {
    $res = @{}
    $desde = (Get-Date).AddDays(-30)
    $eventos = @()
    $eventos += @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Id = 1000, 1023, 1026; StartTime = $desde } -MaxEvents 400 -ErrorAction SilentlyContinue)
    $eventos += @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'SideBySide'; StartTime = $desde } -MaxEvents 100 -ErrorAction SilentlyContinue)
    $eventos += @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 26; StartTime = $desde } -MaxEvents 100 -ErrorAction SilentlyContinue)
    $vc = @{ '140' = '2015+'; '120' = '2013'; '110' = '2012'; '100' = '2010' }
    foreach ($e in $eventos) {
        $m = "$($e.Message)"
        if (-not $m) { continue }
        # Programa de .NET que no encuentra su versión de .NET
        if ($m -match "(Microsoft\.(WindowsDesktop|NETCore|AspNetCore)\.App)'?,\s*version\s*'?(\d+)\.\d+[^\(]*\((x64|x86|arm64)\)") {
            $fam = @{ 'Microsoft.WindowsDesktop.App' = 'DesktopRuntime'; 'Microsoft.NETCore.App' = 'Runtime'; 'Microsoft.AspNetCore.App' = 'AspNetCore' }[$matches[1]]
            $id = "Microsoft.DotNet.$fam.$($matches[3])"
            $res["$id|$($matches[4])"] = [pscustomobject]@{ W = $id; Arq = $matches[4]; T = ".NET $($matches[3]) ($($matches[4]))"; Ev = 'Un programa no abrió porque le falta esta versión de .NET.' }
            continue
        }
        # Visual C++ viejo (2005/2008) por SideBySide
        if ($e.ProviderName -eq 'SideBySide' -and $m -match 'Microsoft\.VC(80|90)\.') {
            $anio = if ($matches[1] -eq '80') { '2005' } else { '2008' }
            $arq = if ($m -match 'processorArchitecture="?(amd64|x86)') { if ($matches[1] -eq 'amd64') { 'x64' } else { 'x86' } } else { 'x86' }
            $res["vc$anio|$arq"] = [pscustomobject]@{ W = "Microsoft.VCRedist.$anio.$arq"; Arq = ''; T = "Visual C++ $anio ($arq)"; Ev = 'Un programa no abrió porque le falta este componente.' }
            continue
        }
        # Archivos de Visual C++ que faltan o fallan (MSVCP140.dll, VCRUNTIME140.dll, MSVCR120.dll...)
        if ($m -match '(?i)\b(msvcp|vcruntime|msvcr|mfc|vcomp|concrt)(140|120|110|100)(_\d)?\.dll') {
            $ver = $vc[$matches[2]]
            $arq = if ($m -match '(?i)\\syswow64\\|\(x86\)') { 'x86' } else { 'x64' }
            $res["vc$ver|$arq"] = [pscustomobject]@{ W = "Microsoft.VCRedist.$ver.$arq"; Arq = ''; T = "Visual C++ $($ver -replace '\+', '-2022') ($arq)"; Ev = $(if ($e.Id -eq 1000) { 'Un programa se cerró con un error en este componente.' } else { 'Un programa avisó que le falta este componente.' }) }
        }
    }
    $res.Values
}

function Test-VCInstalado { param([string]$Arq)
    $k = if ($Arq -eq 'x64') { 'HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\X64' } else { 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\VisualStudio\14.0\VC\Runtimes\X86' }
    return ((Get-ItemProperty $k -ErrorAction SilentlyContinue).Installed -eq 1)
}

# Versión instalada según winget (para poder volver atrás después)
function Get-VersionInstalada { param([string]$Id)
    [void](Invoke-Externo $winget "list --id `"$Id`" --exact --accept-source-agreements --disable-interactivity" -Silencioso)
    $lineas = $script:SalidaExterna.ToArray()
    for ($i = 1; $i -lt $lineas.Count - 1; $i++) {
        if ($lineas[$i] -notmatch '^-{10,}') { continue }
        $cols = @([regex]::Matches($lineas[$i - 1], '(?<=^|\s)\S+') | ForEach-Object { $_.Index })
        $fila = $lineas[$i + 1]
        if ($fila.Length -gt $cols[1]) { $script:NombreWinget = $fila.Substring(0, $cols[1]).Trim() }
        if ($cols.Count -lt 3 -or $fila.Length -le $cols[2]) { return $null }
        $fin = if ($cols.Count -gt 3) { [math]::Min($cols[3], $fila.Length) } else { $fila.Length }
        $v = $fila.Substring($cols[2], $fin - $cols[2]).Trim()
        if ($v -match '^\d' -and $v -notmatch '…') { return $v }
        return $null
    }
    return $null
}
function Get-Versiones {
    if (Test-Path $ArchivoVersiones) { try { return @(Get-Content $ArchivoVersiones -Raw -Encoding UTF8 | ConvertFrom-Json | ForEach-Object { $_ }) } catch {} }
    return @()
}
function Save-Versiones { param($Lista)
    [IO.File]::WriteAllText($ArchivoVersiones, (ConvertTo-Json @($Lista) -Depth 3), (New-Object System.Text.UTF8Encoding($true)))
}


if ($Modo -eq 'Analizar') {
    $pasos = 4
    # 1. Programas con fallas de seguridad o sin soporte
    Paso 'Buscando programas inseguros o sin soporte' $pasos
    $instalados = @(Get-ProgramasInstalados)
    $yaVistos = @{}
    foreach ($p in $instalados) {
        foreach ($r in $Inseguros) {
            if ($p.Nombre -notmatch $r.P -or $yaVistos.ContainsKey($r.W)) { continue }
            $v = ConvertTo-Version $p.Version
            if ($v -and $v -lt [version]$r.Min) {
                $yaVistos[$r.W] = $true
                Add-Item -Id "fix:$($r.W)" -Grupo 'Con fallas de seguridad conocidas' -Titulo "Actualizar $($p.Nombre)" -Detalle ("Tenés la {0}. {1}" -f $p.Version, $r.D) -Marcado ([bool]$winget)
            }
        }
        foreach ($r in $SinSoporte) {
            if ($p.Nombre -match $r.P) {
                Add-Item -Id "quitar:$($p.Clave)" -Grupo 'Sin soporte: conviene desinstalarlos' -Titulo "Desinstalar $($p.Nombre)" -Detalle $r.D -Marcado $r.M
                break
            }
        }
        if ($p.Nombre -match $OfficeViejo -and -not $yaVistos.ContainsKey('office')) {
            $yaVistos['office'] = $true
            Add-Item -Id 'info:office' -Grupo 'Sin soporte: conviene desinstalarlos' -Titulo "$($p.Nombre) ya no recibe parches" -Detalle 'Microsoft dejó de corregir fallas de seguridad de Office 2010, 2013, 2016 y 2019 (los últimos en octubre de 2025). Sigue andando, pero conviene pasar a una versión actual o a LibreOffice, que es gratis.'
        }
    }

    # 2. Componentes que algún programa pidió y no están
    Paso 'Buscando componentes que faltan (Visual C++, .NET, WebView2)' $pasos
    $faltan = @(Get-ComponentesFaltantes)
    foreach ($c in $faltan) {
        $esVC14 = $c.W -like 'Microsoft.VCRedist.2015+*'
        $hay = $esVC14 -and (Test-VCInstalado ($c.W.Split('.')[-1]))
        $tit = if ($hay) { "Reparar $($c.T)" } else { "Instalar $($c.T)" }
        $det = if ($hay) { "$($c.Ev) Está instalado pero puede estar dañado: se reinstala encima." } else { $c.Ev }
        Add-Item -Id ("comp:{0}|{1}|{2}" -f $c.W, $c.Arq, [int]$hay) -Grupo 'Componentes que pidió un programa' -Titulo $tit -Detalle $det -Marcado ([bool]$winget)
    }
    $es64 = [Environment]::Is64BitOperatingSystem
    foreach ($arq in @(@('x86') + @($(if ($es64) { 'x64' })))) {
        if (-not $arq) { continue }
        if (-not (Test-VCInstalado $arq) -and -not @($faltan | Where-Object { $_.W -eq "Microsoft.VCRedist.2015+.$arq" }).Count) {
            Add-Item -Id "comp:Microsoft.VCRedist.2015+.$arq||0" -Grupo 'Componentes que pidió un programa' -Titulo "Visual C++ 2015-2022 ($arq) no está instalado" -Detalle 'Ningún programa lo pidió todavía, por eso queda sin marcar. Instalalo si algún programa no abre y avisa que falta MSVCP140.dll o VCRUNTIME140.dll.' -Marcado $false
        }
    }
    $wv = 'SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}'
    $hayWV = (Get-ItemProperty "HKLM:\$wv" -ErrorAction SilentlyContinue).pv -or (Get-ItemProperty ('HKCU:\' + ($wv -replace 'WOW6432Node\\', '')) -ErrorAction SilentlyContinue).pv
    if (-not $hayWV) {
        Add-Item -Id 'comp:Microsoft.EdgeWebView2Runtime||0' -Grupo 'Componentes que pidió un programa' -Titulo 'WebView2 no está instalado' -Detalle 'Lo usan Teams, el nuevo Outlook y muchas apps para mostrar su contenido. Queda sin marcar: instalalo si alguna app abre en blanco.' -Marcado $false
    }

    # 3. Programas con versión nueva
    Paso 'Buscando programas con versión nueva (winget)' $pasos
    if ($winget) {
        $excl = @($config.ExcluidosWinget)
        $lista = @(Get-WingetActualizaciones $winget | Where-Object { -not $yaVistos.ContainsKey($_.Id) })
        $noPudo = @{}
        foreach ($n in @($config.NoSeActualiza)) { if ($n -and $n.Id) { $noPudo["$($n.Id)"] = $n } }
        foreach ($a in $lista) {
            $marcar = $a.Id -notin $excl
            $det = if ($a.Version -match 'Unknown|Desconocid|^<') { "Versión instalada desconocida → $($a.Disponible)" } else { "$($a.Version) → $($a.Disponible)" }
            if (-not $marcar) { $det += '  (lo desmarcaste la vez anterior)' }
            # Si la última vez winget no pudo con esta misma versión, no se marca solo y se explica por qué
            $np = $noPudo["$($a.Id)"]
            if ($np -and "$($np.Disponible)" -eq "$($a.Disponible)") {
                $marcar = $false
                $det += "`nLa última vez no se pudo actualizar desde acá: $($np.Motivo)"
            }
            Add-Item -Id "winget:$($a.Id)" -Grupo 'Programas' -Titulo $a.Nombre -Detalle $det -Marcado $marcar
        }
        Log ("   {0} con versión nueva." -f (Plural $lista.Count 'programa' 'programas'))
    } else {
        Log '   winget no está instalado. Se puede instalar desde la Microsoft Store ("Instalador de aplicación").' 'Yellow'
        Add-Item -Id 'link:winget' -Grupo 'Programas' -Titulo 'Instalar winget (Instalador de aplicación)' -Detalle 'Hace falta para actualizar programas. Se instala gratis desde la Microsoft Store.' -Url 'ms-windows-store://pdp/?productid=9NBLGGH4NNS1' -Marcado $false
    }

    # 4. Defender y volver atrás
    Paso 'Revisando las firmas de Microsoft Defender' $pasos
    $mp = $null; try { $mp = Get-MpComputerStatus -ErrorAction Stop } catch {}
    if ($mp) {
        $edad = [math]::Round(((Get-Date) - $mp.AntivirusSignatureLastUpdated).TotalHours)
        Add-Item -Id 'defender' -Grupo 'Seguridad' -Titulo 'Firmas de Microsoft Defender' -Detalle ("Última actualización hace {0} horas" -f $edad) -Marcado ($edad -ge 12)
    }
    if ($winget) {
        $hace = (Get-Date).AddDays(-60)
        $ult = @{}
        foreach ($r in (Get-Versiones)) { try { if ([datetime]$r.Fecha -ge $hace) { $ult[$r.Id] = $r } } catch {} }
        foreach ($r in $ult.Values) {
            Add-Item -Id "volver:$($r.Id)|$($r.Antes)" -Grupo 'Volver a la versión anterior' -Titulo ("{0}: volver de la {1} a la {2}" -f $r.Nombre, $r.Despues, $r.Antes) -Detalle ("Se actualizó el {0:dd/MM/yyyy}. Marcalo solo si la versión nueva te trae problemas; después McKay System no lo vuelve a actualizar hasta que lo marques de nuevo." -f [datetime]$r.Fecha) -Marcado $false
        }
    }
    Publish-Items
    Write-McKayLog 'Actualizar' ("Análisis: {0}" -f (Plural $Items.Count 'ítem' 'ítems'))
    return
}

# ===================== EJECUTAR =====================
$total = @($Ids | Where-Object { $_ -notlike 'info:*' }).Count + 1
$ok = 0; $mal = 0; $reinicio = $false

# Recordar lo que el usuario desmarcó (y olvidar lo que volvió a marcar)
$excl = @(@($config.ExcluidosWinget) + @($Desmarcados | Where-Object { $_ -like 'winget:*' } | ForEach-Object { $_.Substring(7) }) | Where-Object { $_ -and "winget:$_" -notin $Ids } | Select-Object -Unique)
$config | Add-Member -NotePropertyName ExcluidosWinget -NotePropertyValue $excl -Force
Save-Config $config

if (@($Ids | Where-Object { $_ -ne 'defender' -and $_ -notlike 'info:*' }).Count) {
    Paso 'Creando punto de restauración' $total
    [void](New-PuntoRestauracion 'McKay System - antes de actualizar')
}

$wargs = '--exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity'
# Programas que winget no pudo actualizar (para no marcarlos solos la próxima vez)
$noPudo = New-Object System.Collections.Generic.List[object]
foreach ($n in @($config.NoSeActualiza)) { if ($n -and $n.Id -and "winget:$($n.Id)" -notin $Ids -and "fix:$($n.Id)" -notin $Ids) { $noPudo.Add($n) } }

# Qué quiere decir cada código de winget, en palabras simples
function Get-MotivoWinget { param([int]$Code, [string[]]$Salida)
    $txt = ($Salida -join ' ')
    if ($txt -match '(?i)install technology|tecnolog.a de instalaci') { return 'se instaló con otro tipo de instalador. Desinstalalo (Desinstalar a fondo) y volvé a instalarlo desde su página.' }
    switch ($Code) {
        -1978335189 { return 'winget no encuentra cómo actualizarlo solo (suele pasar si se instaló desde la página del programa). Actualizalo desde el menú del propio programa.' }
        -1978334975 { return 'el programa estaba abierto. Cerralo y probá de nuevo.' }
        -1978334959 { return 'el programa estaba abierto. Cerralo y probá de nuevo.' }
        -1978334973 { return 'un archivo del programa estaba en uso. Cerralo (o reiniciá la PC) y probá de nuevo.' }
        -1978334974 { return 'había otra instalación en curso. Esperá a que termine y probá de nuevo.' }
        -1978334971 { return 'no hay espacio suficiente en el disco.' }
        -1978334969 { return 'no hay conexión a internet.' }
        -1978334964 { return 'se canceló en la ventana del instalador.' }
        -1978334961 { return 'lo bloquea una política de la empresa o de la escuela.' }
        -1978334966 { return 'hay que reiniciar la PC antes de actualizarlo.' }
    }
    if ($txt -match '(?i)hash') { return 'el instalador descargado no coincide con el esperado (por seguridad, no se instaló). Probá más tarde.' }
    return "el instalador terminó con el código $Code."
}
# ¿Sigue apareciendo con versión nueva? Es la prueba de que se actualizó de verdad
function Test-SigueDesactualizado { param([string]$Id)
    @(Get-WingetActualizaciones $winget -Id $Id | Where-Object { $_.Id -eq $Id }).Count -gt 0
}
$versiones = New-Object System.Collections.Generic.List[object]
foreach ($v in (Get-Versiones)) { $versiones.Add($v) }

# 0 = OK; -1978335189 = ya está al día; 3010 / 1641 / -1978335215 = OK pero pide reiniciar
function Resultado { param([int]$Code, [string]$Que)
    if ($Code -in 0, -1978335189) { $script:ok++; Log "   Listo: $Que" 'Green'; return $true }
    if ($Code -in 3010, 1641, -1978335215) { $script:ok++; $script:reinicio = $true; Log "   Listo (pide reiniciar): $Que" 'Green'; return $true }
    $script:mal++; Log ("   No se pudo: {0} (código {1})." -f $Que, $Code) 'Red'; Add-Aviso "el instalador terminó con el código $Code." $Que; return $false
}

# 1. Sin soporte: se desinstalan con su propio desinstalador
if (@($Ids | Where-Object { $_ -like 'quitar:*' }).Count) { $instalados = @(Get-ProgramasInstalados) }
foreach ($id in ($Ids | Where-Object { $_ -like 'quitar:*' })) {
    $p = $instalados | Where-Object { $_.Clave -eq $id.Substring(7) } | Select-Object -First 1
    if (-not $p) { continue }
    Paso "Desinstalando $($p.Nombre)" $total
    if (Uninstall-Programa $p) { $ok++; Log '   Desinstalado.' 'Green' } else { $mal++; Log '   Sigue instalado (¿se canceló en su ventana?).' 'Yellow'; Add-Aviso 'sigue instalado (¿se canceló en su ventana?).' }
    Write-McKayLog 'Actualizar' "Sin soporte, desinstalar $($p.Nombre)"
}

# 2. Componentes que faltan o están dañados
foreach ($id in ($Ids | Where-Object { $_ -like 'comp:*' })) {
    $pkg, $arq, $forzar = $id.Substring(5) -split '\|'
    Paso "Instalando $pkg" $total
    $extra = ''
    if ($arq) { $extra += " --architecture $arq" }
    if ($forzar -eq '1') { $extra += ' --force' }
    [void](Resultado (Invoke-Externo $winget "install --id `"$pkg`" $wargs$extra") $pkg)
    Write-McKayLog 'Actualizar' "Componente $pkg"
}

# 3. Actualizaciones (las de seguridad primero), anotando la versión anterior
foreach ($id in @(@($Ids | Where-Object { $_ -like 'fix:*' }) + @($Ids | Where-Object { $_ -like 'winget:*' }))) {
    $pkg = ($id -split ':', 2)[1]
    Paso "Actualizando $pkg" $total
    $script:NombreWinget = ''
    $antes = Get-VersionInstalada $pkg
    $nom = if ($script:NombreWinget) { $script:NombreWinget } else { $pkg }
    $code = Invoke-Externo $winget "upgrade --id `"$pkg`" --include-unknown $wargs"
    $salida = $script:SalidaExterna.ToArray()
    if ($id -like 'fix:*' -and $code -notin 0, 3010, 1641, -1978335215) {
        Log '   winget no lo reconoce como instalado: se instala la versión nueva encima.'
        $code = Invoke-Externo $winget "install --id `"$pkg`" $wargs"
        $salida = $script:SalidaExterna.ToArray()
    }
    # winget a veces termina "bien" sin haber actualizado nada: se comprueba antes de dar el OK
    if ($code -in 0, -1978335189, 3010, 1641, -1978335215 -and (Test-SigueDesactualizado $pkg)) {
        $motivo = Get-MotivoWinget $(if ($code -eq 0) { -1978335189 } else { $code }) $salida
        $mal++; Log "   No se actualizó: $nom sigue con la versión anterior. Motivo: $motivo" 'Red'; Add-Aviso $motivo $nom
        $disp = @(Get-WingetActualizaciones $winget -Id $pkg | Select-Object -First 1)
        $noPudo.Add([pscustomobject]@{ Id = $pkg; Disponible = $(if ($disp.Count) { "$($disp[0].Disponible)" } else { '' }); Motivo = $motivo; Fecha = (Get-Date).ToString('s') })
        Write-McKayLog 'Actualizar' ("{0}: código {1}, pero sigue desactualizado" -f $pkg, $code)
        continue
    }
    if ($code -notin 0, -1978335189, 3010, 1641, -1978335215) {
        $motivo = Get-MotivoWinget $code $salida
        $mal++; Log "   No se pudo: $nom. Motivo: $motivo" 'Red'; Add-Aviso $motivo $nom
        $noPudo.Add([pscustomobject]@{ Id = $pkg; Disponible = ''; Motivo = $motivo; Fecha = (Get-Date).ToString('s') })
        Write-McKayLog 'Actualizar' ("{0}: código {1}" -f $pkg, $code)
        continue
    }
    if (Resultado $code $pkg) {
        $despues = Get-VersionInstalada $pkg
        if ($antes -and $despues -and $antes -ne $despues) {
            $versiones.Add([pscustomobject]@{ Id = $pkg; Nombre = $nom; Antes = $antes; Despues = $despues; Fecha = (Get-Date).ToString('s') })
        }
    }
    Write-McKayLog 'Actualizar' ("{0}: código {1}" -f $pkg, $code)
}

# 4. Volver a la versión anterior
foreach ($id in ($Ids | Where-Object { $_ -like 'volver:*' })) {
    $pkg, $ver = $id.Substring(7) -split '\|', 2
    Paso "Volviendo $pkg a la versión $ver" $total
    $code = Invoke-Externo $winget "install --id `"$pkg`" --version `"$ver`" --force $wargs"
    if (Resultado $code "$pkg $ver") {
        $excl = @(@($config.ExcluidosWinget) + $pkg | Select-Object -Unique)
        $config | Add-Member -NotePropertyName ExcluidosWinget -NotePropertyValue $excl -Force
        Save-Config $config
        foreach ($r in @($versiones | Where-Object { $_.Id -eq $pkg })) { [void]$versiones.Remove($r) }
        Log '   Queda sin marcar en las próximas actualizaciones.'
    } else { Log '   Puede que esa versión ya no esté disponible en winget.' 'Yellow' }
}
$config | Add-Member -NotePropertyName NoSeActualiza -NotePropertyValue @($noPudo | Where-Object { try { [datetime]$_.Fecha -ge (Get-Date).AddDays(-60) } catch { $false } }) -Force
Save-Config $config
$hace = (Get-Date).AddDays(-60)
Save-Versiones @($versiones | Where-Object { try { [datetime]$_.Fecha -ge $hace } catch { $false } })

if ('defender' -in $Ids) {
    Paso 'Actualizando firmas de Defender' $total
    try { Update-MpSignature -ErrorAction Stop; $ok++; Log '   Firmas actualizadas.' 'Green' }
    catch { $mal++; Log "   No se pudieron actualizar: $($_.Exception.Message)" 'Red'; Add-Aviso $_.Exception.Message }
}

$txt = $(if ($ok -eq 0) { 'No se actualizó nada.' } elseif ($ok -eq 1) { 'Se actualizó 1 elemento.' } else { "Se actualizaron $ok elementos." })
if ($mal) { $txt += " $(if ($mal -eq 1) { '1 no se pudo actualizar' } else { "$mal no se pudieron actualizar" }): arriba está el motivo de cada uno. La próxima vez esos vienen sin marcar." }
$tit = if (-not $mal) { 'Todo actualizado' } else { 'Actualización terminada' }   # la app suma ", pero N cosas no se pudieron hacer"
Set-Resumen -Titulo $tit -Texto $txt -Reinicio $reinicio
