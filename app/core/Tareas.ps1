#requires -version 5.1
<#
    MCKAY SYSTEM - motor común de los módulos de mantenimiento
    -------------------------------------------------------
    Cada módulo (Actualizar, Limpiar, Reparar, Drivers) funciona en dos pasos:
      1. Analizar: arma una lista de ítems (con casilla) y no cambia nada.
      2. Ejecutar: aplica solo los ítems que el usuario dejó marcados.
    Los ítems se identifican con un Id del tipo "tipo:dato" (ej. "winget:Google.Chrome"),
    así el paso 2 no depende de nada guardado del paso 1.

    Funciona dentro de la app (con $Sync) o solo en una consola.
#>

$Items = New-Object System.Collections.Generic.List[object]
$PasoN = 0

function Log { param([string]$Texto = '', [string]$Color = 'Gray')
    if ($Sync) { $Sync.Log.Enqueue($Texto) } else { Write-Host $Texto -ForegroundColor $Color }
}

# Lo que no se pudo hacer al aplicar: aparece en la pantalla final, con el motivo
$Avisos = New-Object System.Collections.Generic.List[string]
function Add-Aviso { param([string]$Motivo, [string]$Que = '')
    if (-not $Que) { $Que = $script:PasoActual }
    $Avisos.Add(("{0}: {1}" -f $Que, $Motivo))
}

function Paso { param([string]$Titulo, [int]$Total = 0)
    $script:PasoN++
    $script:PasoActual = $Titulo
    if ($Sync) { $Sync.Paso = $script:PasoN; if ($Total) { $Sync.Total = $Total }; $Sync.Estado = $Titulo }
    Log ''
    Log ">> $Titulo" 'Cyan'
}

# Agrega un ítem a la lista que ve el usuario
#   Marcado: si viene tildado por defecto | Url: en vez de casilla muestra un botón "Abrir"
#   Imagen: ruta de un .exe/.ico para mostrar su ícono real | Fecha: número aaaammdd para ordenar
#   Oculto: solo se ve si se activa "Mostrar también los ocultos" (Desinstalar a fondo)
# ---------- Registro único de cambios (lo lee Historial de cambios) ----------
# Cada cambio guarda cómo volverlo atrás. Tipos de "Deshacer":
#   reg      Clave, Nombre, Existia, Valor, TipoReg   -> vuelve a poner el valor (o lo borra si no existía)
#   mp       Param, Valor                              -> Set-MpPreference -<Param> <Valor>
#   firewall Perfiles                                  -> vuelve a apagar esos perfiles
#   usuario  Sufijo (-500/-501)                        -> vuelve a activar la cuenta
#   smb1                                               -> vuelve a activar SMBv1
#   redperfil Indice, Categoria                        -> vuelve a poner la categoría de red
$ArchivoCambiosApp = Join-Path $McKayDatos 'cambios.json'
function Get-CambiosApp {
    if (Test-Path $ArchivoCambiosApp) { try { return @(Get-Content $ArchivoCambiosApp -Raw -Encoding UTF8 | ConvertFrom-Json | ForEach-Object { $_ }) } catch {} }
    return @()
}
function Save-CambiosApp { param($Lista)
    [IO.File]::WriteAllText($ArchivoCambiosApp, (ConvertTo-Json @($Lista) -Depth 5), (New-Object System.Text.UTF8Encoding($true)))
}
function Add-CambioApp { param([string]$Modulo, [string]$Titulo, [hashtable]$Deshacer)
    try {
        $l = @(Get-CambiosApp)
        $l += [pscustomobject]@{ Id = [guid]::NewGuid().ToString('N').Substring(0, 12); Fecha = (Get-Date).ToString('yyyy-MM-dd HH:mm'); Modulo = $Modulo; Titulo = $Titulo; Deshacer = [pscustomobject]$Deshacer }
        Save-CambiosApp ($l | Select-Object -Last 300)
    } catch {}
}
function Remove-CambioApp { param([string]$Id) Save-CambiosApp @(Get-CambiosApp | Where-Object { $_.Id -ne $Id }) }
# Valor actual de un valor del registro (para poder volver a él)
function Get-RegAntes { param([string]$Clave, [string]$Nombre)
    $r = @{ Tipo = 'reg'; Clave = $Clave; Nombre = $Nombre; Existia = $false; Valor = $null; TipoReg = 'String' }
    try {
        $k = Get-Item -Path $Clave -ErrorAction Stop
        $v = $k.GetValue($Nombre, $null, 'DoNotExpandEnvironmentNames')
        if ($null -ne $v) { $r.Existia = $true; $r.Valor = $v; $r.TipoReg = "$($k.GetValueKind($Nombre))" }
    } catch {}
    $r
}
# Vuelve atrás un cambio del registro único
function Undo-CambioApp { param($C)
    $d = $C.Deshacer
    switch ("$($d.Tipo)") {
        'reg' {
            if ($d.Existia) {
                if (-not (Test-Path $d.Clave)) { New-Item -Path $d.Clave -Force | Out-Null }
                Set-ItemProperty -Path $d.Clave -Name $d.Nombre -Value $d.Valor -Type $d.TipoReg -ErrorAction Stop
            } else { Remove-ItemProperty -Path $d.Clave -Name $d.Nombre -ErrorAction SilentlyContinue }
        }
        'mp' { $p = @{}; $p[$d.Param] = $d.Valor; Set-MpPreference @p -ErrorAction Stop }
        'firewall' { if (@($d.Perfiles).Count) { Set-NetFirewallProfile -Profile @($d.Perfiles) -Enabled False -ErrorAction Stop } }
        'usuario' { Get-LocalUser | Where-Object { "$($_.SID)" -like "*$($d.Sufijo)" } | Enable-LocalUser -ErrorAction Stop }
        'smb1' { Set-SmbServerConfiguration -EnableSMB1Protocol $true -Force -ErrorAction Stop }
        'redperfil' { Set-NetConnectionProfile -InterfaceIndex ([int]$d.Indice) -NetworkCategory $d.Categoria -ErrorAction Stop }
        default { throw "No se sabe cómo deshacer este cambio ($($d.Tipo))." }
    }
}

function Add-Item { param([string]$Id, [string]$Grupo, [string]$Titulo, [string]$Detalle = '', [string]$Tamano = '', [bool]$Marcado = $true, [string]$Url = '', [string]$Imagen = '', [long]$Fecha = 0, [bool]$Oculto = $false)
    $Items.Add([pscustomobject]@{ Id = $Id; Grupo = $Grupo; Titulo = $Titulo; Detalle = $Detalle; Tamano = $Tamano; Marcado = $Marcado; Url = $Url; Imagen = $Imagen; Fecha = $Fecha; Oculto = $Oculto })
}

function Format-Tamano { param([double]$Bytes)
    if ($Bytes -ge 1GB) { [string]::Format($McKayEs, '{0:N1} GB', $Bytes / 1GB) }
    elseif ($Bytes -ge 1MB) { [string]::Format($McKayEs, '{0:N0} MB', $Bytes / 1MB) }
    elseif ($Bytes -gt 0) { [string]::Format($McKayEs, '{0:N0} KB', [math]::Max(1, $Bytes / 1KB)) }
    else { '0 MB' }
}

# Tamaño de una carpeta (o de varias). $DiasMin: solo archivos sin tocar hace al menos N días.
function Get-TamanoCarpeta { param([string[]]$Rutas, [int]$DiasMin = 0, [string]$Filtro = '*')
    $limite = (Get-Date).AddDays(-$DiasMin)
    $total = 0.0
    foreach ($r in $Rutas) {
        if (-not (Test-Path -LiteralPath $r)) { continue }
        foreach ($f in (Get-ChildItem -LiteralPath $r -Recurse -Force -File -Filter $Filtro -ErrorAction SilentlyContinue)) {
            if ($DiasMin -le 0 -or $f.LastWriteTime -lt $limite) { $total += $f.Length }
        }
    }
    return $total
}

# CANDADO: carpetas personales que McKay System nunca borra, pase lo que pase
$RutasProtegidas = @(
    [Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('MyDocuments'), [Environment]::GetFolderPath('MyPictures'),
    [Environment]::GetFolderPath('MyVideos'), [Environment]::GetFolderPath('MyMusic'), (Join-Path $env:USERPROFILE 'Downloads'),
    (Join-Path $env:USERPROFILE 'Desktop'), (Join-Path $env:USERPROFILE 'Documents'), (Join-Path $env:USERPROFILE 'Pictures'),
    $env:OneDrive, $env:OneDriveConsumer, $env:OneDriveCommercial
) | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') + '\' } | Select-Object -Unique

function Test-RutaProtegida { param([string]$Ruta)
    $r = $Ruta.TrimEnd('\') + '\'
    foreach ($p in $RutasProtegidas) {
        if ($r.StartsWith($p, [StringComparison]::OrdinalIgnoreCase)) { return $true }   # adentro de una carpeta personal
        if ($p.StartsWith($r, [StringComparison]::OrdinalIgnoreCase)) { return $true }   # contiene una carpeta personal (ej. todo el perfil)
    }
    return $false
}

# Borra el contenido de carpetas; lo que está en uso se saltea. Devuelve los bytes liberados.
# Nunca entra a las carpetas personales (ver $RutasProtegidas).
function Clear-Carpeta { param([string[]]$Rutas, [int]$DiasMin = 0, [string]$Filtro = '*')
    $limite = (Get-Date).AddDays(-$DiasMin)
    $liberado = 0.0
    foreach ($r in $Rutas) {
        if (-not (Test-Path -LiteralPath $r)) { continue }
        if (Test-RutaProtegida $r) { Log "   Protegida, no se toca: $r" 'Yellow'; Write-McKayLog 'Limpiar' "CANDADO: se evitó borrar en $r"; continue }
        foreach ($f in (Get-ChildItem -LiteralPath $r -Recurse -Force -File -Filter $Filtro -ErrorAction SilentlyContinue)) {
            if ($DiasMin -gt 0 -and $f.LastWriteTime -ge $limite) { continue }
            if (Test-RutaProtegida $f.FullName) { continue }
            $len = $f.Length
            try { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop; $liberado += $len } catch {}
        }
        # carpetas vacías que quedaron
        Get-ChildItem -LiteralPath $r -Recurse -Force -Directory -ErrorAction SilentlyContinue | Sort-Object { $_.FullName.Length } -Descending |
            ForEach-Object { if (-not (Get-ChildItem -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue)) { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue } }
    }
    return $liberado
}

# Ejecuta un programa externo y va pasando su salida al log. Devuelve el código de salida.
function Invoke-Externo { param([string]$Exe, [string]$Argumentos, [switch]$Silencioso, [switch]$Unicode)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.Arguments = $Argumentos
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    if ($Unicode) { $psi.StandardOutputEncoding = [System.Text.Encoding]::Unicode }   # sfc escribe en UTF-16
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    [void]$p.Start()
    if ($Sync) { $Sync.PidExterno = $p.Id }   # para poder cancelarlo desde la app
    $script:SalidaExterna = New-Object System.Collections.Generic.List[string]
    while (-not $p.StandardOutput.EndOfStream) {
        $l = ($p.StandardOutput.ReadLine() -replace "`0", '').TrimEnd()
        $l = ($l -split "`r")[-1]
        if ($l.Trim() -and $l -notmatch '^\s*[-\\|/]\s*$') {
            $script:SalidaExterna.Add($l)
            if (-not $Silencioso) { Log "   $l" }
        }
    }
    $err = $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    if ($Sync) { $Sync.PidExterno = 0 }
    if ($err.Trim()) { foreach ($l in ($err -split "`r?`n")) { if ($l.Trim()) { $script:SalidaExterna.Add($l); if (-not $Silencioso) { Log "   $l" } } } }
    return $p.ExitCode
}

# --- Punto de restauración ------------------------------------------------
function New-PuntoRestauracion { param([string]$Descripcion = 'McKay System')
    Log '   Creando punto de restauración...'
    try { Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop } catch {}
    $antes = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue).Count
    try {
        Checkpoint-Computer -Description $Descripcion -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningAction SilentlyContinue
    } catch { Log "   No se pudo crear: $($_.Exception.Message)" 'Yellow'; return $false }
    $despues = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue).Count
    if ($despues -gt $antes) { Log '   Punto de restauración creado.' 'Green' }
    else { Log '   Windows no creó uno nuevo porque ya hay uno de las últimas 24 horas (sirve igual para volver atrás).' 'Yellow' }
    Write-McKayLog 'Restauración' "Punto de restauración: $Descripcion"
    return $true
}

# --- winget ---------------------------------------------------------------
function Get-WingetPath {
    $c = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    $p = Get-ChildItem "$env:ProgramFiles\WindowsApps\Microsoft.DesktopAppInstaller_*_x64__8wekyb3d8bbwe\winget.exe" -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending | Select-Object -First 1
    if ($p) { return $p.FullName }
    $u = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
    if (Test-Path $u) { return $u }
    return $null
}

# Lee la tabla de "winget upgrade" (en cualquier idioma) usando las posiciones del encabezado
# Con -Id revisa un solo programa (sirve para comprobar si una actualización se hizo de verdad)
function Get-WingetActualizaciones { param([string]$Winget, [string]$Id = '')
    $filtro = if ($Id) { "--id `"$Id`" --exact " } else { '' }
    [void](Invoke-Externo $Winget ('upgrade ' + $filtro + '--include-unknown --accept-source-agreements --disable-interactivity') -Silencioso)
    $lineas = $script:SalidaExterna.ToArray()
    $iSep = -1
    for ($i = 0; $i -lt $lineas.Count; $i++) { if ($lineas[$i] -match '^-{10,}') { $iSep = $i; break } }
    if ($iSep -lt 1) { return @() }
    $enc = $lineas[$iSep - 1]
    $cols = @([regex]::Matches($enc, '(?<=^|\s)\S+') | ForEach-Object { $_.Index })
    if ($cols.Count -lt 4) { return @() }
    $res = New-Object System.Collections.Generic.List[object]
    for ($i = $iSep + 1; $i -lt $lineas.Count; $i++) {
        $l = $lineas[$i]
        if (-not $l.Trim() -or $l.Length -lt $cols[3]) { break }
        $campo = { param($n) $ini = $cols[$n]; $fin = if ($n + 1 -lt $cols.Count) { $cols[$n + 1] } else { $l.Length }
                   if ($ini -ge $l.Length) { '' } else { $l.Substring($ini, [math]::Min($fin, $l.Length) - $ini).Trim() } }
        $id = & $campo 1
        if (-not $id -or $id -match '\s') { continue }
        $res.Add([pscustomobject]@{ Nombre = (& $campo 0); Id = $id; Version = (& $campo 2); Disponible = (& $campo 3); Origen = $(if ($cols.Count -gt 4) { & $campo 4 } else { '' }) })
    }
    return $res
}

# --- Windows Update (API oficial de Windows) -------------------------------
function Get-WUPendientes { param([ValidateSet('Software', 'Driver')][string]$Tipo = 'Software')
    $ses = New-Object -ComObject Microsoft.Update.Session
    $ses.ClientApplicationID = 'McKay System'
    $res = $ses.CreateUpdateSearcher().Search("IsInstalled=0 and IsHidden=0 and Type='$Tipo'")
    @(foreach ($u in $res.Updates) { $u })
}

function Install-WUActualizaciones { param([string[]]$UpdateIds)
    $ses = New-Object -ComObject Microsoft.Update.Session
    $ses.ClientApplicationID = 'McKay System'
    $busq = $ses.CreateUpdateSearcher()
    $todas = $busq.Search("IsInstalled=0 and IsHidden=0").Updates
    $col = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($u in $todas) {
        if ($u.Identity.UpdateID -in $UpdateIds) {
            if (-not $u.EulaAccepted) { try { $u.AcceptEula() } catch {} }
            [void]$col.Add($u)
        }
    }
    if ($col.Count -eq 0) { Log '   No se encontraron las actualizaciones elegidas (quizás ya se instalaron).'; return [pscustomobject]@{ Ok = 0; Error = 0; Reinicio = $false } }
    Log ("   Descargando {0}..." -f (Plural $col.Count 'actualización' 'actualizaciones'))
    $dl = $ses.CreateUpdateDownloader(); $dl.Updates = $col; [void]$dl.Download()
    Log '   Instalando...'
    $inst = $ses.CreateUpdateInstaller(); $inst.Updates = $col
    $r = $inst.Install()
    $ok = 0; $er = 0
    for ($i = 0; $i -lt $col.Count; $i++) {
        $c = $r.GetUpdateResult($i).ResultCode   # 2 = correcto, 3 = correcto con errores
        if ($c -in 2, 3) { $ok++; Log "   OK: $($col.Item($i).Title)" 'Green' } else { $er++; Log "   FALLÓ: $($col.Item($i).Title) (código $c)" 'Red' }
    }
    [pscustomobject]@{ Ok = $ok; Error = $er; Reinicio = [bool]$r.RebootRequired }
}

# --- Preferencias del usuario (ej. programas que no quiere actualizar) -----
function Get-Config {
    $f = Join-Path $McKayDatos 'config.json'
    if (Test-Path $f) { try { return (Get-Content $f -Raw -Encoding UTF8 | ConvertFrom-Json) } catch {} }
    return [pscustomobject]@{ ExcluidosWinget = @() }
}
function Save-Config { param($Config)
    $f = Join-Path $McKayDatos 'config.json'
    [IO.File]::WriteAllText($f, ($Config | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($true)))
}

function Get-EspacioLibre { (Get-PSDrive ($env:SystemDrive.TrimEnd(':'))).Free }

# Resumen final que ve el usuario
function Set-Resumen { param([string]$Titulo, [string]$Texto, [bool]$Reinicio = $false)
    if ($Sync) { $Sync.Resumen = [pscustomobject]@{ Titulo = $Titulo; Texto = $Texto; Reinicio = $Reinicio; Avisos = $Avisos.ToArray() } }
    foreach ($a in $Avisos) { Log "   No se pudo: $a" 'Yellow' }
    Log ''
    Log "== $Titulo" 'Green'
    Log $Texto
    if ($Reinicio) { Log 'Hace falta reiniciar la PC para terminar.' 'Yellow' }
}

function Publish-Items {
    if ($Sync) { $Sync.Items = $Items.ToArray() }
    else { $Items | Format-Table Grupo, Titulo, Tamano, Marcado, Id -AutoSize | Out-String -Width 200 | Write-Host }
}

# --- Programas instalados (los mismos que muestra "Aplicaciones instaladas") ---
function ConvertTo-Version { param([string]$Texto)
    if ($Texto -match '\d+(\.\d+){1,3}') { $v = $null; if ([version]::TryParse($matches[0], [ref]$v)) { return $v } }
    if ($Texto -match '^\s*(\d+)') { return [version]"$($matches[1]).0" }
    return $null
}

# -IncluirOcultos: también los componentes que Windows no muestra (SystemComponent o "hijos" de otro
# programa). Vienen con Oculto = $true. Las actualizaciones de Windows nunca se incluyen.
function Get-ProgramasInstalados { param([switch]$IncluirOcultos)
    $claves = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall')
    $res = New-Object System.Collections.Generic.List[object]
    $vistos = @{}
    foreach ($k in $claves) {
        foreach ($e in @(Get-ChildItem $k -ErrorAction SilentlyContinue)) {
            $p = Get-ItemProperty $e.PSPath -ErrorAction SilentlyContinue
            $nombre = "$($p.DisplayName)".Trim()
            if (-not $nombre -or -not $p.UninstallString) { continue }
            if ("$($p.ReleaseType)" -match '(?i)update|hotfix' -or $nombre -match '\(KB\d{6,}\)|^(Security )?Update for|^Hotfix for') { continue }
            $oculto = ($p.SystemComponent -eq 1 -or [bool]$p.ParentKeyName)
            if ($oculto -and -not $IncluirOcultos) { continue }
            $clave = $e.Name   # HKEY_LOCAL_MACHINE\SOFTWARE\...
            $llave = "$nombre|$($p.DisplayVersion)"
            if ($vistos.ContainsKey($llave)) { continue }
            $vistos[$llave] = $true
            $fecha = $null
            if ("$($p.InstallDate)" -match '^(\d{4})(\d{2})(\d{2})$') { try { $fecha = Get-Date -Year $matches[1] -Month $matches[2] -Day $matches[3] } catch {} }
            $res.Add([pscustomobject]@{
                Nombre = $nombre; Version = "$($p.DisplayVersion)"; Editor = "$($p.Publisher)".Trim()
                Ubicacion = "$($p.InstallLocation)".Trim().Trim('"').TrimEnd('\')
                Desinstalar = "$($p.UninstallString)".Trim(); Silencioso = "$($p.QuietUninstallString)".Trim()
                Icono = "$($p.DisplayIcon)".Trim(); TamanoKB = [double]("0$($p.EstimatedSize)" -replace '[^\d]', ''); Fecha = $fecha; Clave = $clave; Oculto = $oculto
            })
        }
    }
    $res.ToArray()
}

# Separa "C:\ruta\desinstalar.exe /x algo" en programa y argumentos
function Split-Comando { param([string]$Comando)
    $c = [Environment]::ExpandEnvironmentVariables($Comando.Trim())
    if ($c -match '^"([^"]+)"\s*(.*)$') { return @($matches[1], $matches[2]) }
    if ($c -match '^(.+?\.exe)\s*(.*)$') { return @($matches[1], $matches[2]) }
    return @($c, '')
}

# Cómo se va a desinstalar un programa (mismas reglas que Bulk Crap Uninstaller):
#   msi        : instalador de Windows, en silencio (necesita permisos si es para todos los usuarios)
#   msi-ventana: instalador de Windows sin permisos: muestra su ventana para poder pedirlos
#   silencioso : el programa declara su propio comando silencioso (QuietUninstallString)
#   inno       : desinstalador Inno Setup (unins000.exe), que acepta /VERYSILENT
#   ventana    : cualquier otro (NSIS, InstallShield...): se abre su ventana y se siguen sus pasos
#   store      : app de la Microsoft Store
function Get-FormaDesinstalar { param($P)
    if ($P.EsStore) { return 'store' }
    $u = "$($P.Desinstalar)"
    if ($u -match '(?i)steam://uninstall/\d+') { return 'steam' }
    if ($u -match '(?i)msiexec' -and $u -match '(\{[0-9A-Fa-f\-]{36}\})') {
        if ((Test-Admin) -or "$($P.Clave)" -like 'HKEY_CURRENT_USER*') { return 'msi' } else { return 'msi-ventana' }
    }
    if ($P.Silencioso) { return 'silencioso' }
    $exe = (Split-Comando $u)[0]
    try { if ([IO.Path]::GetFileNameWithoutExtension($exe) -match '^(?i)unins\d{3}$' -and (Test-Path -LiteralPath $exe)) { return 'inno' } } catch {}
    return 'ventana'
}

# ¿Figura como instalado pero ya no está? (CheckIsValid de BCU)
#   - MSI: Windows Installer ya no conoce el producto
#   - otro: la ruta del desinstalador es completa y el archivo no existe
function Test-EntradaRota { param($P)
    $u = "$($P.Desinstalar)"
    if (-not $u) { return $false }
    if ($u -match '(?i)msiexec' -and $u -match '(\{[0-9A-Fa-f\-]{36}\})') {
        $guid = $matches[1]
        try {
            if (-not $script:InstaladorMsi) { $script:InstaladorMsi = New-Object -ComObject WindowsInstaller.Installer }
            return ([int]$script:InstaladorMsi.ProductState($guid) -eq -1)
        } catch { return $false }
    }
    $exe = (Split-Comando $u)[0] -replace '^\\\?\?\\', ''
    if ($exe -notmatch '^[A-Za-z]:\\') { return $false }
    return -not (Test-Path -LiteralPath $exe)
}

# Desinstala con el desinstalador del propio programa. Devuelve $true si quedó desinstalado.
function Uninstall-Programa { param($Programa)
    $ruta = "Registry::$($Programa.Clave)"
    $u = $Programa.Desinstalar
    $forma = Get-FormaDesinstalar $Programa
    if ($forma -eq 'steam' -and $u -match '(?i)steam://uninstall/(\d+)') {
        # Steam pide confirmar en su propia ventana y borra el juego él mismo: se espera a que lo saque de la lista
        Log '   Steam te pide confirmar en su ventana: aceptá para desinstalar el juego.' 'Yellow'
        try { Start-Process "steam://uninstall/$($matches[1])" } catch { Log "   No se pudo abrir Steam: $($_.Exception.Message)" 'Red'; return $false }
        $limite = (Get-Date).AddMinutes(10)
        while ((Test-Path $ruta) -and (Get-Date) -lt $limite -and -not ($Sync -and $Sync.Cancelado)) { Start-Sleep -Seconds 2 }
        return -not (Test-Path $ruta)
    }
    if ($forma -eq 'msi' -and $u -match '(\{[0-9A-Fa-f\-]{36}\})') {
        Log '   Desinstalando en silencio (instalador de Windows)...'
        $code = Invoke-Externo 'msiexec.exe' "/x $($matches[1]) /qn REBOOT=ReallySuppress /norestart" -Silencioso
        if ($code -in 3010, 1641) { $script:PideReinicio = $true }
        Start-Sleep -Seconds 2
        return -not (Test-Path $ruta)
    }
    if ($forma -eq 'msi-ventana' -and $u -match '(\{[0-9A-Fa-f\-]{36}\})') {
        $exe = "$env:windir\System32\msiexec.exe"; $argumentos = "/x $($matches[1]) REBOOT=ReallySuppress"
        Log '   Se abre el instalador de Windows: confirmá y aceptá el permiso que pide.' 'Yellow'
    } elseif ($forma -eq 'silencioso') {
        $exe, $argumentos = Split-Comando $Programa.Silencioso
        Log '   Desinstalando en silencio (comando del propio programa)...'
    } elseif ($forma -eq 'inno') {
        $exe = (Split-Comando $u)[0]; $argumentos = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART'
        Log '   Desinstalando en silencio (Inno Setup)...'
    } else {
        $exe, $argumentos = Split-Comando $u
        Log '   Se abre el desinstalador del programa: seguí sus pasos en esa ventana.' 'Yellow'
    }
    if (-not (Test-Path -LiteralPath $exe)) { Log "   No se encontró el desinstalador: $exe" 'Yellow'; return $false }
    $inicio = Get-Date
    try {
        $proc = if ($argumentos) { Start-Process -FilePath $exe -ArgumentList $argumentos -PassThru } else { Start-Process -FilePath $exe -PassThru }
        if ($Sync) { $Sync.PidExterno = $proc.Id }
        $proc.WaitForExit()
    } catch { Log "   No se pudo abrir el desinstalador: $($_.Exception.Message)" 'Red'; return $false }
    # Muchos desinstaladores se copian a Temp y siguen desde ahí: esperar a que terminen (máximo 15 minutos)
    $limite = $inicio.AddMinutes(15)
    while ((Test-Path $ruta) -and (Get-Date) -lt $limite -and -not ($Sync -and $Sync.Cancelado)) {
        $vivos = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)^(au_|un_a|un_|unins|uninst|_iu|setup|msiexec)' -or $_.Path -eq $exe } | Where-Object { try { $_.StartTime -ge $inicio.AddSeconds(-2) } catch { $false } })
        if (-not $vivos.Count) { break }
        Start-Sleep -Seconds 2
    }
    if ($Sync) { $Sync.PidExterno = 0 }
    Start-Sleep -Seconds 1
    return -not (Test-Path $ruta)
}

# Lleva una carpeta a la carpeta de respaldo (misma estructura de rutas) en lugar de borrarla.
# Devuelve los bytes movidos. Nunca toca las carpetas personales.
function Move-AlRespaldo { param([string]$Ruta, [string]$DestinoBase)
    if (-not (Test-Path -LiteralPath $Ruta)) { return 0 }
    if (Test-RutaProtegida $Ruta) { Log "   Protegida, no se toca: $Ruta" 'Yellow'; Write-McKayLog 'Desinstalar' "CANDADO: se evitó mover $Ruta"; return 0 }
    $bytes = Get-TamanoCarpeta $Ruta
    $dest = Join-Path $DestinoBase ($Ruta -replace ':', '')
    New-Item -ItemType Directory -Path (Split-Path $dest -Parent) -Force | Out-Null
    try { Move-Item -LiteralPath $Ruta -Destination $dest -Force -ErrorAction Stop }
    catch { [void](Invoke-Externo 'robocopy.exe' "`"$Ruta`" `"$dest`" /E /MOVE /R:0 /W:0 /NFL /NDL /NJH /NJS" -Silencioso) }
    return $bytes
}

# Corre otro módulo dentro de este (mismo log de la app) y devuelve sus ítems o su resumen.
# Lo usan el Asistente y el Mantenimiento completo para no repetir código.
function Invoke-ModuloInterno { param([string]$Nombre, [string]$ModoSub = 'Analizar', [string[]]$IdsSub = @())
    $s = $Sync
    if (-not $s) { $s = [hashtable]::Synchronized(@{ Log = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]' }) }
    $s.Items = $null; $s.Resumen = $null
    $ruta = Join-Path (Join-Path $McKayAppDir 'modules') "$Nombre.ps1"
    & $ruta -Modo $ModoSub -Ids $IdsSub -Sync $s | Out-Null
    $r = [pscustomobject]@{ Items = @($s.Items); Resumen = $s.Resumen }
    $s.Items = $null; $s.Resumen = $null
    $r
}
