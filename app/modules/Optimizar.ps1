#requires -version 5.1
<#
    TALLER PC - Módulo Optimizar
    ----------------------------
    Analizar: programas que arrancan con Windows, publicidad y sugerencias de
              Windows, efectos visuales, modo juego y plan de energía.
    Ejecutar: aplica lo marcado y anota cada valor anterior en
              %LOCALAPPDATA%\TallerPC\optimizar.json. La próxima vez que analices,
              aparece la opción "Deshacer" para volver todo como estaba.
    Los programas de inicio se desactivan igual que desde el Administrador de
    tareas: no se borran y se pueden volver a activar ahí mismo.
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

$ArchivoCambios = Join-Path $TallerDatos 'optimizar.json'

# Ajustes de registro: Id => clave, nombre, valor nuevo, descripción
$Ajustes = [ordered]@{
    sugerencias_inicio = @{ G = 'Publicidad y sugerencias de Windows'; T = 'Sin apps sugeridas en el menú Inicio'; D = 'Windows deja de instalar y mostrar apps promocionadas.'; K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; N = 'SubscribedContent-338388Enabled'; V = 0; M = $true }
    sugerencias_config = @{ G = 'Publicidad y sugerencias de Windows'; T = 'Sin sugerencias en Configuración'; D = 'Quita los "consejos" y ofertas dentro de Configuración.'; K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; N = 'SubscribedContent-338393Enabled'; V = 0; M = $true }
    consejos          = @{ G = 'Publicidad y sugerencias de Windows'; T = 'Sin notificaciones de consejos y trucos'; D = 'Menos interrupciones de Windows.'; K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; N = 'SubscribedContent-338389Enabled'; V = 0; M = $true }
    apps_silenciosas  = @{ G = 'Publicidad y sugerencias de Windows'; T = 'Que Windows no instale apps solo'; D = 'Evita juegos y apps que aparecen instaladas sin pedirlas.'; K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; N = 'SilentInstalledAppsEnabled'; V = 0; M = $true }
    id_publicidad     = @{ G = 'Publicidad y sugerencias de Windows'; T = 'Desactivar el identificador de publicidad'; D = 'Las apps dejan de usarlo para mostrarte anuncios personalizados.'; K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo'; N = 'Enabled'; V = 0; M = $true }
    experiencias      = @{ G = 'Publicidad y sugerencias de Windows'; T = 'Sin "experiencias personalizadas"'; D = 'Microsoft deja de usar tus datos de diagnóstico para sugerencias y anuncios.'; K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy'; N = 'TailoredExperiencesWithDiagnosticDataEnabled'; V = 0; M = $true }
    transparencia     = @{ G = 'Efectos visuales'; T = 'Quitar la transparencia de ventanas y barra de tareas'; D = 'Ayuda en equipos con video integrado o poca RAM. Se ve igual pero opaco.'; K = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; N = 'EnableTransparency'; V = 0; M = $false }
    animaciones       = @{ G = 'Efectos visuales'; T = 'Ventanas sin animación al minimizar y maximizar'; D = 'Se siente más ágil en equipos lentos. Se aplica al cerrar sesión.'; K = 'HKCU:\Control Panel\Desktop\WindowMetrics'; N = 'MinAnimate'; V = '0'; M = $false }
    modo_juego        = @{ G = 'Juegos'; T = 'Activar el Modo juego'; D = 'Windows le da prioridad al juego abierto y frena tareas de fondo mientras jugás.'; K = 'HKCU:\Software\Microsoft\GameBar'; N = 'AutoGameModeEnabled'; V = 1; M = $false }
}

# Programas de inicio que casi nunca hace falta que arranquen solos
$NoEsencial = '(?i)spotify|steam|epic|discord|skype|teams|zoom|utorrent|bittorrent|ccleaner|adobe.*(updat|arm|gc)|acrobat|itunes|ituneshelper|ipod|cortana|edge.*autolaunch|msedge|origin|eadm|ea desktop|battle\.net|ubisoft|riot|ganalytics|opera|brave|googleupdate|dropbox|whatsapp|telegram|lghub|razer|nahimic|wallpaper'

function Get-Cambios {
    if (Test-Path $ArchivoCambios) { try { $j = Get-Content $ArchivoCambios -Raw -Encoding UTF8 | ConvertFrom-Json; return @($j | ForEach-Object { $_ }) } catch {} }
    return @()
}

# Lista de programas de inicio con su estado (habilitado o no), igual que el Administrador de tareas
function Get-ProgramasInicio {
    $fuentes = @(
        @{ Run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; Apr = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; Ambito = 'Tu usuario' }
        @{ Run = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run'; Apr = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'; Ambito = 'Todos los usuarios' }
        @{ Run = 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Apr = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32'; Ambito = 'Todos los usuarios' }
    )
    $res = New-Object System.Collections.Generic.List[object]
    foreach ($f in $fuentes) {
        $run = Get-Item $f.Run -ErrorAction SilentlyContinue
        if (-not $run) { continue }
        $apr = Get-Item $f.Apr -ErrorAction SilentlyContinue
        foreach ($n in $run.GetValueNames()) {
            if (-not $n) { continue }
            $hab = $true
            if ($apr) { $v = $apr.GetValue($n); if ($v -is [byte[]] -and $v.Length -and ($v[0] % 2) -eq 1) { $hab = $false } }
            $res.Add([pscustomobject]@{ Nombre = $n; Comando = [string]$run.GetValue($n); Apr = $f.Apr; Ambito = $f.Ambito; Habilitado = $hab })
        }
    }
    # Carpetas de Inicio (accesos directos)
    foreach ($c in @(@{ P = [Environment]::GetFolderPath('Startup'); Apr = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'; Ambito = 'Tu usuario' }, @{ P = [Environment]::GetFolderPath('CommonStartup'); Apr = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'; Ambito = 'Todos los usuarios' })) {
        $apr = Get-Item $c.Apr -ErrorAction SilentlyContinue
        foreach ($a in @(Get-ChildItem $c.P -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' })) {
            $hab = $true
            if ($apr) { $v = $apr.GetValue($a.Name); if ($v -is [byte[]] -and $v.Length -and ($v[0] % 2) -eq 1) { $hab = $false } }
            $res.Add([pscustomobject]@{ Nombre = $a.Name; Comando = $a.FullName; Apr = $c.Apr; Ambito = $c.Ambito; Habilitado = $hab })
        }
    }
    $res.ToArray()
}

if ($Modo -eq 'Analizar') {
    Paso 'Revisando cambios anteriores' 3
    $prev = @(Get-Cambios)
    if ($prev.Count) {
        Add-Item -Id 'deshacer' -Grupo 'Deshacer' -Titulo "Volver atrás los $($prev.Count) cambio(s) que hizo Taller PC" -Detalle ("Hechos el {0}. Si marcás esto, se restaura todo como estaba antes." -f ($prev | Select-Object -Last 1).Fecha) -Marcado $false
    }

    Paso 'Revisando los programas que arrancan con Windows' 3
    foreach ($p in (Get-ProgramasInicio)) {
        if (-not $p.Habilitado) { continue }
        $marcar = $p.Nombre -match $NoEsencial -or $p.Comando -match $NoEsencial
        $esSeg = $p.Nombre -match '(?i)SecurityHealth|Defender|Realtek|Synaptics|ELAN|igfx|Intel|NVIDIA|AMD|Dolby|Waves|OneDrive'
        if ($esSeg) { $marcar = $false }
        $cmdCorto = if ($p.Comando.Length -gt 90) { $p.Comando.Substring(0, 90) + '...' } else { $p.Comando }
        Add-Item -Id "inicio:$($p.Apr)|$($p.Nombre)" -Grupo 'Programas que arrancan con Windows' -Titulo $p.Nombre -Detalle ("{0} · {1}{2}" -f $p.Ambito, $cmdCorto, $(if ($esSeg) { ' · Conviene dejarlo (driver o seguridad).' } elseif ($marcar) { ' · Se puede abrir a mano cuando lo uses.' } else { '' })) -Marcado $marcar
    }

    Paso 'Revisando ajustes de Windows' 3
    foreach ($k in $Ajustes.Keys) {
        $a = $Ajustes[$k]
        $actual = (Get-ItemProperty $a.K -Name $a.N -ErrorAction SilentlyContinue).($a.N)
        if ($null -ne $actual -and "$actual" -eq "$($a.V)") { continue }   # ya está así
        Add-Item -Id "reg:$k" -Grupo $a.G -Titulo $a.T -Detalle $a.D -Marcado $a.M
    }
    Publish-Items
    Write-TallerLog 'Optimizar' ("Análisis: {0} ítem(s)" -f $Items.Count)
    return
}

# ===================== EJECUTAR =====================
$total = $Ids.Count
$res = New-Object System.Collections.Generic.List[string]
$cambios = New-Object System.Collections.Generic.List[object]
$ahora = (Get-Date).ToString('yyyy-MM-dd HH:mm')

if ('deshacer' -in $Ids) {
    Paso 'Volviendo atrás los cambios anteriores' $total
    $ok = 0
    $prev = @(Get-Cambios)
    [array]::Reverse($prev)
    foreach ($c in $prev) {
        try {
            if ($c.Tipo -eq 'inicio') {
                if ($c.Antes) { Set-ItemProperty -Path $c.Clave -Name $c.Nombre -Value ([byte[]]@($c.Antes)) -Type Binary -ErrorAction Stop }
                else { Remove-ItemProperty -Path $c.Clave -Name $c.Nombre -ErrorAction Stop }
            } else {
                if ($null -eq $c.Antes) { Remove-ItemProperty -Path $c.Clave -Name $c.Nombre -ErrorAction SilentlyContinue }
                else { Set-ItemProperty -Path $c.Clave -Name $c.Nombre -Value $c.Antes -ErrorAction Stop }
            }
            $ok++
        } catch { Log "   No se pudo deshacer $($c.Nombre): $($_.Exception.Message)" 'Yellow' }
    }
    Remove-Item $ArchivoCambios -Force -ErrorAction SilentlyContinue
    $res.Add("Deshecho: $ok de $($prev.Count) cambio(s) volvieron como estaban.")
    Write-TallerLog 'Optimizar' "Deshacer: $ok de $($prev.Count)"
}

foreach ($id in ($Ids | Where-Object { $_ -ne 'deshacer' })) {
    $tipo, $dato = $id -split ':', 2
    try {
        if ($tipo -eq 'inicio') {
            $clave, $nombre = $dato -split '\|', 2
            Paso "Desactivando del inicio: $nombre" $total
            if (-not (Test-Path $clave)) { New-Item -Path $clave -Force | Out-Null }
            $antes = (Get-ItemProperty $clave -Name $nombre -ErrorAction SilentlyContinue).$nombre
            # Mismo formato que usa el Administrador de tareas: 03 + fecha de desactivación
            $valor = New-Object byte[] 12
            $valor[0] = 3
            [BitConverter]::GetBytes([DateTime]::Now.ToFileTimeUtc()).CopyTo($valor, 4)
            Set-ItemProperty -Path $clave -Name $nombre -Value $valor -Type Binary -ErrorAction Stop
            $cambios.Add([pscustomobject]@{ Fecha = $ahora; Tipo = 'inicio'; Clave = $clave; Nombre = $nombre; Antes = $(if ($antes) { [int[]]$antes } else { $null }) })
            $res.Add("Ya no arranca solo: $nombre")
        } elseif ($tipo -eq 'reg') {
            $a = $Ajustes[$dato]
            Paso $a.T $total
            if (-not (Test-Path $a.K)) { New-Item -Path $a.K -Force | Out-Null }
            $antes = (Get-ItemProperty $a.K -Name $a.N -ErrorAction SilentlyContinue).($a.N)
            if ($a.V -is [string]) { Set-ItemProperty -Path $a.K -Name $a.N -Value $a.V -Type String -ErrorAction Stop }
            else { Set-ItemProperty -Path $a.K -Name $a.N -Value $a.V -Type DWord -ErrorAction Stop }
            $cambios.Add([pscustomobject]@{ Fecha = $ahora; Tipo = 'reg'; Clave = $a.K; Nombre = $a.N; Antes = $antes })
            $res.Add("Listo: $($a.T)")
        }
        Write-TallerLog 'Optimizar' "OK: $id"
    } catch {
        $res.Add("${id}: no se pudo ($($_.Exception.Message)).")
        Log "   Error: $($_.Exception.Message)" 'Red'
    }
}

if ($cambios.Count) {
    $todos = New-Object System.Collections.Generic.List[object]
    if ('deshacer' -notin $Ids) { foreach ($c in (Get-Cambios)) { $todos.Add($c) } }
    foreach ($c in $cambios) { $todos.Add($c) }
    [IO.File]::WriteAllText($ArchivoCambios, (ConvertTo-Json @($todos.ToArray()) -Depth 4), (New-Object System.Text.UTF8Encoding($true)))
    $res.Add('Todo quedó anotado: si querés volver atrás, analizá de nuevo y marcá "Deshacer".')
}
$txt = ($res.ToArray()) -join "`n"
if ($Ids | Where-Object { $_ -like 'reg:*' }) { $txt += "`nAlgunos ajustes visuales se notan después de cerrar sesión o reiniciar." }
Set-Resumen -Titulo 'Optimización terminada' -Texto $txt
