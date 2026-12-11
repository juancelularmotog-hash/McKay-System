#requires -version 5.1
<#
    MCKAY SYSTEM - Módulo Historial de cambios
    -----------------------------------------
    Analizar: junta en una sola lista lo que hizo McKay System y se puede
              deshacer, del más nuevo al más viejo:
                · Optimizar (optimizar.json)
                · El registro único de cambios (cambios.json): ajustes de Seguridad
                · Actualizar: volver a la versión anterior (versiones.json, 60 días)
                · Las copias de respaldo de TallerPC\respaldos:
                    desinstalados_<fecha>  carpetas y archivos movidos, .reg y tareas
                    limpieza_<fecha>       .reg (arranque, servicios, lista de instalados)
                    seguridad_<fecha>      .reg, tareas desactivadas, DNS y reglas del firewall
                    drivers_<fecha>        drivers respaldados
              No cambia nada. Todo viene desmarcado: se deshace solo lo que elijas.
    Ejecutar: crea un punto de restauración y devuelve lo marcado a como estaba.
              Lo que se devuelve sale de la copia de respaldo (no queda duplicado).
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

$BaseRespaldos = Join-Path $TallerDatos 'respaldos'
$ClaveFirewall = 'HKLM:\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\FirewallRules'
$Origenes = @{
    desinstalados = 'Desinstalar a fondo'
    limpieza      = 'Limpiar'
    seguridad     = 'Seguridad'
    drivers       = 'Drivers'
}

# "desinstalados_2026-12-11_0947" -> tipo y fecha
function Get-InfoCarpeta { param([string]$Nombre)
    if ($Nombre -notmatch '^(desinstalados|limpieza|seguridad|drivers)_(\d{4}-\d{2}-\d{2})_(\d{2})(\d{2})$') { return $null }
    $f = [datetime]::MinValue
    [void][datetime]::TryParseExact("$($matches[2]) $($matches[3]):$($matches[4])", 'yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$f)
    [pscustomobject]@{ Tipo = $matches[1]; Fecha = $f; Texto = Format-Fecha $f.ToString('yyyy-MM-dd HH:mm') }
}

# Archivos y carpetas que Move-AlRespaldo guardó como <respaldo>\C\ruta\original.
# Devuelve lo que ya no está en su lugar (lo que de verdad se movió).
function Get-Movidos { param([string]$Carpeta)
    $lista = New-Object System.Collections.Generic.List[object]
    function Visitar { param([string]$Nodo, [string]$Original, [string]$Relativa)
        foreach ($h in @(Get-ChildItem -LiteralPath $Nodo -Force -ErrorAction SilentlyContinue)) {
            $o = Join-Path $Original $h.Name
            $r = Join-Path $Relativa $h.Name
            if (-not (Test-Path -LiteralPath $o)) { $lista.Add([pscustomobject]@{ Relativa = $r; Original = $o; Carpeta = $h.PSIsContainer; Ruta = $h.FullName }) }
            elseif ($h.PSIsContainer) { Visitar $h.FullName $o $r }
        }
    }
    foreach ($u in @(Get-ChildItem -LiteralPath $Carpeta -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^[A-Za-z]$' })) {
        Visitar $u.FullName "$($u.Name):\" $u.Name
    }
    $lista
}

# La primera clave que guarda un .reg (para decir qué es)
function Get-ClaveReg { param([string]$Archivo)
    try { foreach ($l in [IO.File]::ReadLines($Archivo)) { if ($l -match '^\[(HKEY_[^\]]+)\]') { return $matches[1] } } } catch {}
    return ''
}
function Get-TituloReg { param([string]$Archivo, [string]$Tipo)
    $n = [IO.Path]::GetFileNameWithoutExtension($Archivo)
    $clave = Get-ClaveReg $Archivo
    $hoja = if ($clave) { ($clave -split '\\')[-1] } else { $n }
    switch -Regex ($n) {
        '^(inicio|arranque)_(.+)$' { return "$($matches[2]) vuelve a arrancar con Windows" }
        '^servicio_(.+)$'          { return "El servicio $($matches[1]) vuelve como estaba" }
        '^(instalado|lista)_(.+)$' { return "$($matches[2]) vuelve a la lista de programas instalados" }
        '^winlogon_usuario$'       { return 'El inicio de sesión de tu usuario vuelve como estaba' }
        '^winlogon$'               { return 'El inicio de sesión de Windows vuelve como estaba' }
        '^reemplazo_(.+)$'         { return "$($matches[1]) vuelve a abrir lo que abría antes" }
        '^appinit_(.+)$'           { return 'Las DLL que se cargaban con cada programa vuelven a activarse' }
        '^politica_(.+)$'          { return "La política $($matches[1]) vuelve a aplicarse" }
        default                    { return "Configuración de $hoja vuelve a su lugar" }
    }
}

# Borra carpetas que quedaron vacías, desde $Desde hacia arriba hasta la carpeta del respaldo
function Clear-Vacias { param([string]$Desde, [string]$Hasta)
    $d = $Desde
    while ($d -and $d.Length -gt $Hasta.Length -and $d.StartsWith($Hasta, [StringComparison]::OrdinalIgnoreCase)) {
        if (@(Get-ChildItem -LiteralPath $d -Force -ErrorAction SilentlyContinue).Count) { break }
        Remove-Item -LiteralPath $d -Force -ErrorAction SilentlyContinue
        $d = Get-Padre $d
    }
}
function Get-Padre { param([string]$Ruta) if ([string]::IsNullOrEmpty($Ruta)) { '' } else { [IO.Path]::GetDirectoryName($Ruta) } }

# =====================================================================
#  ANALIZAR
# =====================================================================
if ($Modo -eq 'Analizar') {
    Paso 'Buscando los cambios de Optimizar' 4
    $grupos = New-Object System.Collections.Generic.List[object]   # para ordenarlos del más nuevo al más viejo

    $archOpt = Join-Path $TallerDatos 'optimizar.json'
    if (Test-Path $archOpt) {
        $cambios = @(); try { $cambios = @(Get-Content $archOpt -Raw -Encoding UTF8 | ConvertFrom-Json | ForEach-Object { $_ }) } catch {}
        if ($cambios.Count) {
            $ult = "$(($cambios | Select-Object -Last 1).Fecha)"
            $f = [datetime]::MinValue; [void][datetime]::TryParse($ult, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$f)
            if ($f -eq [datetime]::MinValue) { $f = (Get-Item $archOpt).LastWriteTime }
            $nombres = @($cambios | ForEach-Object { "$($_.Nombre)" } | Where-Object { $_ } | Select-Object -First 4)
            $mas = if ($cambios.Count -gt 4) { " y $($cambios.Count - 4) más" } else { '' }
            $grupos.Add([pscustomobject]@{ Fecha = $f; Grupo = "Optimizar · $(Format-Fecha $f.ToString('yyyy-MM-dd HH:mm'))"; Items = @(
                [pscustomobject]@{ Id = 'opt'; Titulo = $(if ($cambios.Count -eq 1) { 'Volver atrás el cambio de Optimizar' } else { "Volver atrás los $($cambios.Count) cambios de Optimizar" }); Detalle = ("Se restaura todo como estaba antes: {0}{1}." -f ($nombres -join ', '), $mas); Tamano = '' }
            ) })
        }
    }

    Paso 'Buscando programas que se actualizaron' 4
    $archVer = Join-Path $TallerDatos 'versiones.json'
    if (Test-Path $archVer) {
        $vers = @(); try { $vers = @(Get-Content $archVer -Raw -Encoding UTF8 | ConvertFrom-Json | ForEach-Object { $_ }) } catch {}
        $hace = (Get-Date).AddDays(-60); $ult = @{}
        foreach ($r in $vers) { $f = [datetime]::MinValue; if ([datetime]::TryParse("$($r.Fecha)", [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$f) -and $f -ge $hace) { $r | Add-Member -NotePropertyName F -NotePropertyValue $f -Force; $ult[$r.Id] = $r } }
        foreach ($r in ($ult.Values | Sort-Object F -Descending)) {
            $grupos.Add([pscustomobject]@{ Fecha = $r.F; Grupo = "Actualizar · $(Format-Fecha $r.F.ToString('yyyy-MM-dd HH:mm'))"; Items = @(
                [pscustomobject]@{ Id = "act:$($r.Id)|$($r.Antes)"; Titulo = ("{0}: volver de la {1} a la {2}" -f $r.Nombre, $r.Despues, $r.Antes); Detalle = 'Marcalo solo si la versión nueva te trae problemas. Necesita internet.'; Tamano = '' }
            ) })
        }
    }

    # Registro único de cambios (ajustes de Seguridad y lo que se sume)
    foreach ($c in @(Get-CambiosApp)) {
        $f = [datetime]::MinValue; [void][datetime]::TryParseExact("$($c.Fecha)", 'yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$f)
        $menos = if ("$($c.Modulo)" -eq 'Seguridad') { ' Ojo: vuelve a dejar ese punto de seguridad como estaba, o sea, menos protegido. Hacelo solo si el cambio te trajo un problema.' } else { '' }
        $grupos.Add([pscustomobject]@{ Fecha = $f; Grupo = "$($c.Modulo) · $(Format-Fecha "$($c.Fecha)")"; Items = @(
            [pscustomobject]@{ Id = "app:$($c.Id)"; Titulo = "Volver atrás: $($c.Titulo)"; Detalle = "Lo deja como estaba antes del cambio.$menos"; Tamano = '' }
        ) })
    }

    Paso 'Revisando las copias de respaldo' 4
    foreach ($c in @(Get-ChildItem -LiteralPath $BaseRespaldos -Directory -ErrorAction SilentlyContinue)) {
        $info = Get-InfoCarpeta $c.Name
        if (-not $info) { continue }
        $filas = New-Object System.Collections.Generic.List[object]
        $grupo = "$($Origenes[$info.Tipo]) · $($info.Texto)"

        if ($info.Tipo -eq 'drivers') {
            $n = @(Get-ChildItem -LiteralPath $c.FullName -Recurse -Filter '*.inf' -ErrorAction SilentlyContinue).Count
            if ($n) { $filas.Add([pscustomobject]@{ Id = "drv:$($c.Name)"; Titulo = "Reinstalar los drivers de este respaldo ($(Plural $n 'driver' 'drivers'))"; Detalle = 'Vuelve a instalar los drivers como estaban ese día. Útil si un driver nuevo trajo problemas. Puede pedir reiniciar.'; Tamano = (Format-Tamano (Get-TamanoCarpeta $c.FullName)) }) }
        }

        # Carpetas y archivos que se movieron al respaldo
        foreach ($m in (Get-Movidos $c.FullName)) {
            $tam = if ($m.Carpeta) { Get-TamanoCarpeta $m.Ruta } else { (Get-Item -LiteralPath $m.Ruta -Force).Length }
            $que = if ($m.Original -match '\.lnk$') { 'El acceso directo' } elseif ($m.Carpeta) { 'La carpeta' } else { 'El archivo' }
            $filas.Add([pscustomobject]@{ Id = "mov:$($c.Name)|$($m.Relativa)"; Titulo = "$que $(Split-Path $m.Original -Leaf) vuelve a su lugar"; Detalle = "Vuelve a $(Get-Padre $m.Original)"; Tamano = (Format-Tamano $tam) })
        }

        # Configuración del registro
        foreach ($r in @(Get-ChildItem -LiteralPath $c.FullName -Filter '*.reg' -File -ErrorAction SilentlyContinue)) {
            $clave = Get-ClaveReg $r.FullName
            $filas.Add([pscustomobject]@{ Id = "reg:$($c.Name)|$($r.Name)"; Titulo = (Get-TituloReg $r.FullName $info.Tipo); Detalle = $(if ($clave) { "Registro: $clave" } else { $r.Name }); Tamano = '' })
        }

        # Tareas programadas (Desinstalar las borró; Seguridad las desactivó)
        foreach ($x in @(Get-ChildItem -LiteralPath $c.FullName -Filter 'tarea_*.xml' -File -ErrorAction SilentlyContinue)) {
            $uri = ''; try { [xml]$doc = [IO.File]::ReadAllText($x.FullName); $uri = "$($doc.Task.RegistrationInfo.URI)" } catch {}
            $nom = if ($uri) { ($uri -split '\\')[-1] } else { $x.BaseName.Substring(6) }
            $verbo = if ($info.Tipo -eq 'seguridad') { 'se vuelve a activar' } else { 'vuelve' }
            $filas.Add([pscustomobject]@{ Id = "tarea:$($c.Name)|$($x.Name)"; Titulo = "La tarea programada $nom $verbo"; Detalle = $(if ($uri) { "Tarea: $uri" } else { $x.Name }); Tamano = '' })
        }

        # Seguridad: DNS y reglas del firewall (anotados en .txt)
        $dns = Join-Path $c.FullName 'dns.txt'
        if (Test-Path -LiteralPath $dns) {
            foreach ($l in @(Get-Content -LiteralPath $dns -Encoding UTF8)) {
                if ($l -match '^Adaptador (\d+) tenía: (.+)$' -and $matches[2].Trim()) {
                    $nomAd = "$((Get-NetAdapter -InterfaceIndex ([int]$matches[1]) -ErrorAction SilentlyContinue).Name)"
                    $filas.Add([pscustomobject]@{ Id = "dns:$($c.Name)|$($matches[1])|$($matches[2].Trim())"; Titulo = "El DNS $(if ($nomAd) { "de $nomAd " })vuelve a ser $($matches[2].Trim())"; Detalle = 'Era el DNS que tenía la conexión antes del cambio.'; Tamano = '' })
                }
            }
        }
        $fw = Join-Path $c.FullName 'reglas_firewall.txt'
        if (Test-Path -LiteralPath $fw) {
            $n = @(Get-Content -LiteralPath $fw -Encoding UTF8 | Where-Object { $_ -match ' = ' }).Count
            $apps = @(Get-Content -LiteralPath $fw -Encoding UTF8 | ForEach-Object { if ($_ -match '\|App=([^|]+)') { Split-Path $matches[1] -Leaf } } | Select-Object -Unique)
            if ($n) { $filas.Add([pscustomobject]@{ Id = "fw:$($c.Name)"; Titulo = "$(if ($n -eq 1) { 'Vuelve 1 regla' } else { "Vuelven $n reglas" }) del firewall$(if ($apps.Count) { " de $($apps -join ', ')" })"; Detalle = 'Esos programas vuelven a poder recibir conexiones. Se aplica al reiniciar.'; Tamano = '' }) }
        }
        foreach ($t in 'carpetas_compartidas', 'proxy') {
            $a = Join-Path $c.FullName "$t.txt"
            if (Test-Path -LiteralPath $a) {
                $txt = (@(Get-Content -LiteralPath $a -Encoding UTF8) -join '; ')
                $filas.Add([pscustomobject]@{ Id = "info:$t|$($c.Name)"; Titulo = $(if ($t -eq 'proxy') { 'El proxy que se quitó' } else { 'Las carpetas que se dejaron de compartir' }); Detalle = "Quedó anotado: $txt. Si lo necesitás, volvé a configurarlo a mano: no se rehace solo porque no se guardaron sus permisos."; Tamano = '' })
            }
        }

        if ($info.Tipo -eq 'desinstalados' -and $filas.Count) {
            $filas.Add([pscustomobject]@{ Id = "info:prog|$($c.Name)"; Titulo = 'El programa en sí no vuelve'; Detalle = 'Esto devuelve los restos que se quitaron (carpetas, configuración, tareas). Para volver a tener el programa, instalalo de nuevo.'; Tamano = '' })
        }
        if ($filas.Count) { $grupos.Add([pscustomobject]@{ Fecha = $info.Fecha; Grupo = $grupo; Items = $filas.ToArray() }) }
    }

    Paso 'Ordenando' 4
    foreach ($g in ($grupos | Sort-Object Fecha -Descending)) {
        foreach ($i in $g.Items) { Add-Item -Id $i.Id -Grupo $g.Grupo -Titulo $i.Titulo -Detalle $i.Detalle -Tamano $i.Tamano -Marcado $false }
    }
    if (-not $Items.Count) {
        Add-Item -Id 'info:vacio' -Grupo 'Nada para deshacer' -Titulo 'Todavía no hay cambios para deshacer' -Detalle 'Cuando Optimizar, Desinstalar a fondo, Limpiar, Seguridad, Drivers o Actualizar cambien algo, va a aparecer acá con su botón para volver atrás.' -Marcado $false
    }
    Publish-Items
    Write-TallerLog 'Historial' ("Análisis: {0}" -f (Plural @($Items | Where-Object { $_.Id -notlike 'info:*' }).Count 'cambio' 'cambios'))
    return
}

# =====================================================================
#  EJECUTAR (deshacer lo marcado)
# =====================================================================
$Ids = @($Ids | Where-Object { $_ -notlike 'info:*' })
$res = New-Object System.Collections.Generic.List[string]
$reinicio = $false
$total = $Ids.Count + 1
$ok = 0

Paso 'Creando punto de restauración' $total
[void](New-PuntoRestauracion 'McKay System - antes de deshacer cambios')

foreach ($id in $Ids) {
    $tipo, $dato = $id -split ':', 2
    try {
        switch ($tipo) {
            'app' {
                $c = @(Get-CambiosApp | Where-Object { $_.Id -eq $dato }) | Select-Object -First 1
                if (-not $c) { throw 'Ese cambio ya no está en el registro.' }
                Paso "Volviendo atrás: $($c.Titulo)" $total
                Undo-CambioApp $c
                Remove-CambioApp $dato
                if ("$($c.Deshacer.Nombre)" -in 'EnableLUA', 'RunAsPPL') { $reinicio = $true }
                $res.Add("Vuelto atrás: $($c.Titulo).")
            }
            'opt' {
                Paso 'Volviendo atrás los cambios de Optimizar' $total
                $r = Invoke-ModuloInterno 'Optimizar' 'Ejecutar' @('deshacer')
                if ($r.Resumen) { foreach ($a in @($r.Resumen.Avisos)) { Add-Aviso "$a" 'Optimizar' }; if ($r.Resumen.Reinicio) { $reinicio = $true } }
                $res.Add('Optimizar: los cambios volvieron como estaban.')
            }
            'act' {
                $pkg = ($dato -split '\|', 2)[0]
                Paso "Volviendo a la versión anterior de $pkg" $total
                $r = Invoke-ModuloInterno 'Actualizar' 'Ejecutar' @("volver:$dato")
                if ($r.Resumen) { foreach ($a in @($r.Resumen.Avisos)) { Add-Aviso "$a" $pkg } }
                $res.Add("$pkg`: se pidió volver a la versión anterior.")
            }
            'drv' {
                $dir = Join-Path $BaseRespaldos $dato
                Paso 'Reinstalando los drivers del respaldo' $total
                $code = Invoke-Externo 'pnputil.exe' "/add-driver `"$dir\*.inf`" /subdirs /install" -Silencioso
                if ($code -notin 0, 3010, 259) { throw "pnputil devolvió $code" }
                if ($code -eq 3010) { $reinicio = $true }
                $res.Add('Drivers: se reinstalaron los del respaldo.')
            }
            'mov' {
                $carpeta, $rel = $dato -split '\|', 2
                $base = Join-Path $BaseRespaldos $carpeta
                $src = Join-Path $base $rel
                $orig = $rel.Substring(0, 1) + ':' + $rel.Substring(1)
                Paso "Devolviendo $(Split-Path $orig -Leaf)" $total
                if (Test-Path -LiteralPath $orig) { throw "ya hay algo en ${orig}: no se pisa" }
                $padre = Get-Padre $orig
                if ($padre -and -not (Test-Path -LiteralPath $padre)) { New-Item -ItemType Directory -Path $padre -Force | Out-Null }
                try { Move-Item -LiteralPath $src -Destination $orig -Force -ErrorAction Stop }
                catch {
                    if (Test-Path -LiteralPath $src -PathType Container) { [void](Invoke-Externo 'robocopy.exe' "`"$src`" `"$orig`" /E /MOVE /R:0 /W:0 /NFL /NDL /NJH /NJS" -Silencioso) }
                    else { throw }
                }
                if (-not (Test-Path -LiteralPath $orig)) { throw "no se pudo devolver a $orig" }
                Clear-Vacias (Get-Padre $src) $base
                $res.Add("Devuelto a su lugar: $orig")
                Write-TallerLog 'Historial' "Devuelto: $orig"
            }
            'reg' {
                $carpeta, $arch = $dato -split '\|', 2
                $f = Join-Path (Join-Path $BaseRespaldos $carpeta) $arch
                Paso "Restaurando $([IO.Path]::GetFileNameWithoutExtension($arch))" $total
                $code = Invoke-Externo 'reg.exe' "import `"$f`"" -Silencioso
                if ($code -ne 0) { throw "reg.exe devolvió $code (puede necesitar permisos de administrador)" }
                if ($arch -match '^(servicio|winlogon|appinit)') { $reinicio = $true }
                $clave = Get-ClaveReg $f
                Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
                $res.Add("Restaurado: $(if ($clave) { $clave } else { $arch })")
                Write-TallerLog 'Historial' "Registro restaurado: $arch"
            }
            'tarea' {
                $carpeta, $arch = $dato -split '\|', 2
                $f = Join-Path (Join-Path $BaseRespaldos $carpeta) $arch
                $txt = [IO.File]::ReadAllText($f)
                [xml]$doc = $txt
                $uri = "$($doc.Task.RegistrationInfo.URI)"
                $tn = ($uri -split '\\')[-1]; $tp = $uri.Substring(0, $uri.Length - $tn.Length); if (-not $tp) { $tp = '\' }
                Paso "Volviendo a poner la tarea $tn" $total
                if ($carpeta -like 'seguridad_*' -and (Get-ScheduledTask -TaskPath $tp -TaskName $tn -ErrorAction SilentlyContinue)) {
                    Enable-ScheduledTask -TaskPath $tp -TaskName $tn -ErrorAction Stop | Out-Null
                } else {
                    Register-ScheduledTask -Xml $txt -TaskName $tn -TaskPath $tp -Force -ErrorAction Stop | Out-Null
                }
                Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue
                $res.Add("Tarea programada otra vez activa: $tn")
                Write-TallerLog 'Historial' "Tarea restaurada: $uri"
            }
            'dns' {
                $carpeta, $idx, $servs = $dato -split '\|', 3
                Paso 'Volviendo al DNS anterior' $total
                Set-DnsClientServerAddress -InterfaceIndex ([int]$idx) -ServerAddresses @($servs -split ',\s*') -ErrorAction Stop
                Clear-DnsClientCache -ErrorAction SilentlyContinue
                $a = Join-Path (Join-Path $BaseRespaldos $carpeta) 'dns.txt'
                $resto = @(Get-Content -LiteralPath $a -Encoding UTF8 | Where-Object { $_ -notmatch "^Adaptador $idx tenía:" })
                if ($resto.Count) { Set-Content -LiteralPath $a -Value $resto -Encoding UTF8 } else { Remove-Item -LiteralPath $a -Force }
                $res.Add("DNS: vuelve a ser $servs.")
            }
            'fw' {
                $a = Join-Path (Join-Path $BaseRespaldos $dato) 'reglas_firewall.txt'
                Paso 'Volviendo a poner las reglas del firewall' $total
                $n = 0
                foreach ($l in @(Get-Content -LiteralPath $a -Encoding UTF8)) {
                    $rid, $val = $l -split ' = ', 2
                    if ($rid -and $val) { Set-ItemProperty -Path $ClaveFirewall -Name $rid.Trim() -Value $val -Type String -ErrorAction Stop; $n++ }
                }
                Remove-Item -LiteralPath $a -Force -ErrorAction SilentlyContinue
                $reinicio = $true
                $res.Add("Firewall: $(Plural $n 'regla restaurada' 'reglas restauradas') (se aplican al reiniciar).")
            }
        }
        $ok++
        Write-TallerLog 'Historial' "OK: $id"
    } catch {
        Log "   No se pudo: $($_.Exception.Message)" 'Yellow'
        Add-Aviso $_.Exception.Message "Deshacer $id"
        Write-TallerLog 'Historial' "ERROR en ${id}: $($_.Exception.Message)"
    }
}

# Copias de respaldo que quedaron vacías
foreach ($c in @(Get-ChildItem -LiteralPath $BaseRespaldos -Directory -ErrorAction SilentlyContinue)) {
    if ((Get-InfoCarpeta $c.Name) -and -not @(Get-ChildItem -LiteralPath $c.FullName -Recurse -File -Force -ErrorAction SilentlyContinue).Count) {
        Remove-Item -LiteralPath $c.FullName -Recurse -Force -ErrorAction SilentlyContinue
    }
}

$tit = if ($ok -eq 1) { 'Se deshizo 1 cambio' } else { "Se deshicieron $ok cambios" }
Set-Resumen -Titulo $tit -Texto (($res.ToArray()) -join "`n") -Reinicio $reinicio
