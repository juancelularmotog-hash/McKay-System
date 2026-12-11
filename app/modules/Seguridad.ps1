#requires -version 5.1
<#
    TALLER PC - Módulo Seguridad
    ----------------------------
    Analizar: Defender (protección en tiempo real, firmas, análisis, amenazas,
              exclusiones), firewall, Control de cuentas, SmartScreen, Secure Boot,
              BitLocker, escritorio remoto, archivo hosts, proxy, programas sin
              firma que arrancan solos y extensiones de los navegadores.
    Ejecutar: activa protecciones apagadas, quita exclusiones que elijas y corre
              análisis de Defender. Nada se marca solo si no hace falta.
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

function Get-Extensiones {
    $la = $env:LOCALAPPDATA
    $navs = @(
        @{ N = 'Chrome'; B = "$la\Google\Chrome\User Data" }
        @{ N = 'Edge';   B = "$la\Microsoft\Edge\User Data" }
        @{ N = 'Brave';  B = "$la\BraveSoftware\Brave-Browser\User Data" }
    )
    $res = New-Object System.Collections.Generic.List[object]
    foreach ($n in $navs) {
        if (-not (Test-Path $n.B)) { continue }
        foreach ($perfil in @(Get-ChildItem $n.B -Directory | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' })) {
            foreach ($ext in @(Get-ChildItem (Join-Path $perfil.FullName 'Extensions') -Directory -ErrorAction SilentlyContinue)) {
                $man = Get-ChildItem $ext.FullName -Recurse -Filter manifest.json -ErrorAction SilentlyContinue | Select-Object -First 1
                if (-not $man) { continue }
                try { $j = Get-Content $man.FullName -Raw -Encoding UTF8 | ConvertFrom-Json } catch { continue }
                $nombre = "$($j.name)"
                if ($nombre -match '^__MSG_(.+)__$') {
                    $clave = $matches[1]
                    $loc = Get-ChildItem (Join-Path $man.DirectoryName '_locales') -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -in 'es', 'es_419', 'en', 'en_US' } | Select-Object -First 1
                    if ($loc) { try { $m = Get-Content (Join-Path $loc.FullName 'messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json; $p = $m.PSObject.Properties | Where-Object { $_.Name -ieq $clave } | Select-Object -First 1; if ($p) { $nombre = "$($p.Value.message)" } } catch {} }
                }
                if ($nombre -and $nombre -notmatch '^__MSG_' -and $ext.Name -notin 'nmmhkkegccagdldgiimedpiccmgmieda', 'ghbmnnjooekpmoecnnnilnnbdlolhkhi') {   # pagos y Docs sin conexión de Google
                    $res.Add([pscustomobject]@{ Navegador = $n.N; Nombre = $nombre; Permisos = @($j.permissions) + @($j.host_permissions) })
                }
            }
        }
    }
    $res.ToArray()
}

if ($Modo -eq 'Analizar') {
    $pasos = 4
    Paso 'Revisando Microsoft Defender' $pasos
    $mp = $null; try { $mp = Get-MpComputerStatus -ErrorAction Stop } catch {}
    $otroAv = @(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue | Where-Object { $_.displayName -notmatch 'Defender' })
    if ($otroAv.Count) {
        Add-Item -Id 'info:av' -Grupo 'Antivirus' -Titulo "Antivirus instalado: $(($otroAv | ForEach-Object { $_.displayName }) -join ', ')" -Detalle 'Con otro antivirus activo, Defender queda en pausa: es normal. Tené uno solo.' -Marcado $false
    } elseif ($mp) {
        if (-not $mp.RealTimeProtectionEnabled) { Add-Item -Id 'rt_on' -Grupo 'Antivirus' -Titulo 'Activar la protección en tiempo real' -Detalle 'Está apagada: los archivos no se revisan al abrirlos o descargarlos.' -Marcado $true }
        else { Add-Item -Id 'info:rt' -Grupo 'Antivirus' -Titulo 'Protección en tiempo real activa' -Detalle 'Defender revisa cada archivo al abrirlo.' -Marcado $false }
        $horas = [math]::Round(((Get-Date) - $mp.AntivirusSignatureLastUpdated).TotalHours)
        Add-Item -Id 'firmas' -Grupo 'Antivirus' -Titulo 'Actualizar las firmas de virus' -Detalle "Última actualización hace $horas horas." -Marcado ($horas -ge 24)
        $completo = if ($mp.FullScanAge -lt 10000) { "hace $($mp.FullScanAge) días" } else { 'nunca' }
        $rapido = if ($mp.QuickScanAge -lt 10000) { "hace $($mp.QuickScanAge) días" } else { 'nunca' }
        Add-Item -Id 'scan_rapido' -Grupo 'Antivirus' -Titulo 'Análisis rápido' -Detalle "Revisa los lugares donde suele esconderse el malware. Último: $rapido." -Tamano '5-15 min' -Marcado ($mp.QuickScanAge -ge 7)
        Add-Item -Id 'scan_completo' -Grupo 'Antivirus' -Titulo 'Análisis completo' -Detalle "Revisa todos los archivos. Último: $completo. Se puede seguir usando la PC mientras tanto." -Tamano '30-120 min' -Marcado $false
        if (-not $mp.IsTamperProtected) { Add-Item -Id 'link:tamper' -Grupo 'Antivirus' -Titulo 'Protección contra alteraciones apagada' -Detalle 'Evita que un malware apague Defender. Se activa a mano en Seguridad de Windows > Protección antivirus > Administrar la configuración.' -Url 'windowsdefender://threatsettings' -Marcado $false }
        try {
            $amen = @(Get-MpThreatDetection -ErrorAction Stop | Where-Object { $_.InitialDetectionTime -gt (Get-Date).AddDays(-90) })
            if ($amen.Count) { Add-Item -Id 'info:amenazas' -Grupo 'Antivirus' -Titulo "$($amen.Count) amenaza(s) detectada(s) en 90 días" -Detalle 'Defender ya las bloqueó. Si se repiten, revisá qué estás descargando.' -Marcado $false }
        } catch {}
        try {
            $pref = Get-MpPreference -ErrorAction Stop
            foreach ($e in @($pref.ExclusionPath | Where-Object { $_ -and $_ -notmatch 'N/A' })) { Add-Item -Id "excl_ruta:$e" -Grupo 'Exclusiones del antivirus (Defender no revisa esto)' -Titulo $e -Detalle 'Marcalo para que Defender vuelva a revisarlo. Dejalo si lo agregaste vos a propósito (por ejemplo, un juego).' -Marcado $false }
            foreach ($e in @($pref.ExclusionProcess | Where-Object { $_ -and $_ -notmatch 'N/A' })) { Add-Item -Id "excl_proc:$e" -Grupo 'Exclusiones del antivirus (Defender no revisa esto)' -Titulo "Programa: $e" -Detalle 'Marcalo para quitar la exclusión.' -Marcado $false }
            foreach ($e in @($pref.ExclusionExtension | Where-Object { $_ -and $_ -notmatch 'N/A' })) { Add-Item -Id "excl_ext:$e" -Grupo 'Exclusiones del antivirus (Defender no revisa esto)' -Titulo "Tipo de archivo: $e" -Detalle 'Excluir un tipo de archivo entero es riesgoso. Marcalo para quitarla.' -Marcado $true }
        } catch {}
    }

    Paso 'Revisando las protecciones de Windows' $pasos
    $fwOff = @(Get-NetFirewallProfile | Where-Object { -not $_.Enabled })
    if ($fwOff.Count) { Add-Item -Id 'firewall_on' -Grupo 'Protecciones de Windows' -Titulo 'Activar el firewall' -Detalle ("Apagado en: {0}." -f (($fwOff | ForEach-Object { $_.Name }) -join ', ')) -Marcado $true }
    else { Add-Item -Id 'info:fw' -Grupo 'Protecciones de Windows' -Titulo 'Firewall activado' -Detalle 'En los tres perfiles de red.' -Marcado $false }
    $sys = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    if ($sys.EnableLUA -ne 1) { Add-Item -Id 'uac_on' -Grupo 'Protecciones de Windows' -Titulo 'Activar el Control de cuentas de usuario' -Detalle 'Está apagado: cualquier programa puede cambiar el sistema sin pedir permiso. Requiere reiniciar.' -Marcado $true }
    elseif ($sys.ConsentPromptBehaviorAdmin -eq 0) { Add-Item -Id 'uac_avisar' -Grupo 'Protecciones de Windows' -Titulo 'Volver a pedir confirmación en el Control de cuentas' -Detalle 'Está configurado para no avisar nunca.' -Marcado $true }
    $ss = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer').SmartScreenEnabled
    if ($ss -eq 'Off') { Add-Item -Id 'smartscreen_on' -Grupo 'Protecciones de Windows' -Titulo 'Activar SmartScreen' -Detalle 'Avisa antes de abrir programas descargados desconocidos.' -Marcado $true }
    $sb = $null; try { $sb = Confirm-SecureBootUEFI -ErrorAction Stop } catch {}
    if ($sb -eq $false) { Add-Item -Id 'info:secureboot' -Grupo 'Protecciones de Windows' -Titulo 'Arranque seguro (Secure Boot) apagado' -Detalle 'Protege contra malware que arranca antes que Windows. Se activa en el BIOS; Taller PC no toca el BIOS.' -Marcado $false }
    $ocultas = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -ErrorAction SilentlyContinue).HideFileExt
    if ($ocultas -ne 0) { Add-Item -Id 'extensiones' -Grupo 'Protecciones de Windows' -Titulo 'Mostrar la extensión de los archivos' -Detalle 'Windows esconde el final del nombre (.pdf, .exe). Así, un virus llamado "factura.pdf.exe" aparece como "factura.pdf". Con esto ves el nombre completo. Se nota al abrir una carpeta nueva.' -Marcado $true }
    $rdp = (Get-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server').fDenyTSConnections
    if ($rdp -eq 0) { Add-Item -Id 'rdp_off' -Grupo 'Protecciones de Windows' -Titulo 'Desactivar el escritorio remoto' -Detalle 'Está activado: permite conectarse a esta PC desde otra. Desactivalo si no lo usás.' -Marcado $false }
    try {
        $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop
        if ("$($bl.VolumeStatus)" -ne 'FullyDecrypted') { Add-Item -Id 'link:bitlocker' -Grupo 'Protecciones de Windows' -Titulo 'El disco está cifrado con BitLocker' -Detalle 'Asegurate de tener guardada la clave de recuperación: sin ella podés perder tus archivos si algo falla.' -Url 'https://aka.ms/myrecoverykey' -Marcado $false }
    } catch {}

    Paso 'Buscando cambios sospechosos' $pasos
    $hosts = @(Get-Content "$env:windir\System32\drivers\etc\hosts" | Where-Object { $_ -match '^\s*[^#\s]' -and $_ -notmatch '^\s*(127\.0\.0\.1|::1)\s+localhost\s*$' })
    if ($hosts.Count) { Add-Item -Id 'link:hosts' -Grupo 'Cambios sospechosos' -Titulo "El archivo hosts tiene $($hosts.Count) entrada(s) agregadas" -Detalle (($hosts | Select-Object -First 3) -join ' · ') -Url "$env:windir\System32\drivers\etc\hosts" -Marcado $false }
    $ie = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    if ($ie.ProxyEnable -eq 1 -or $ie.AutoConfigURL) { Add-Item -Id 'proxy_off' -Grupo 'Cambios sospechosos' -Titulo 'Quitar el proxy configurado' -Detalle ("Proxy: {0} {1}. Si no lo pusiste vos ni tu trabajo, puede ser un malware que espía la navegación." -f $ie.ProxyServer, $ie.AutoConfigURL) -Marcado $false }
    foreach ($s in @(Get-CimInstance Win32_StartupCommand)) {
        $cmd = "$($s.Command)"
        $exe = if ($cmd -match '^"([^"]+)"') { $matches[1] } else { ($cmd -split '\s+')[0] }
        $exe = [Environment]::ExpandEnvironmentVariables($exe)
        if ($exe -match '(?i)\\AppData\\|\\Temp\\|\\ProgramData\\|\\Users\\Public\\' -and (Test-Path -LiteralPath $exe)) {
            $sig = Get-AuthenticodeSignature -LiteralPath $exe
            if ($sig.Status -ne 'Valid') { Add-Item -Id "info:sinfirma" -Grupo 'Cambios sospechosos' -Titulo "Programa sin firma que arranca solo: $($s.Name)" -Detalle "$exe. Si no lo reconocés, desactivalo desde Optimizar y analizalo con Defender." -Marcado $false }
        }
    }

    Paso 'Revisando las extensiones de los navegadores' $pasos
    foreach ($x in (Get-Extensiones)) {
        $todo = [bool](@($x.Permisos) | Where-Object { "$_" -match '<all_urls>|^\*://\*/\*|^https?://\*/\*' })
        $det = if ($todo) { 'Puede leer y cambiar todas las páginas que visitás. Dejala solo si la reconocés y la usás.' } else { 'Permisos limitados.' }
        Add-Item -Id 'info:ext' -Grupo "Extensiones de los navegadores (se quitan desde el navegador)" -Titulo "$($x.Nombre) ($($x.Navegador))" -Detalle $det -Marcado $false
    }

    Publish-Items
    Write-TallerLog 'Seguridad' ("Análisis: {0} ítem(s)" -f $Items.Count)
    return
}

# ===================== EJECUTAR =====================
$orden = @('rt_on', 'firewall_on', 'uac_on', 'uac_avisar', 'smartscreen_on', 'extensiones', 'rdp_off', 'proxy_off', 'firmas')
$lista = @($orden | Where-Object { $_ -in $Ids }) + @($Ids | Where-Object { $_ -like 'excl_*' }) + @(@('scan_rapido', 'scan_completo') | Where-Object { $_ -in $Ids })
$total = $lista.Count
$res = New-Object System.Collections.Generic.List[string]
$reinicio = $false
foreach ($id in $lista) {
    $tipo, $dato = $id -split ':', 2
    try {
        if ($tipo -eq 'rt_on') { Paso 'Activando la protección en tiempo real' $total; Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction Stop; $res.Add('Protección en tiempo real: activada.') }
        elseif ($tipo -eq 'firewall_on') { Paso 'Activando el firewall' $total; Set-NetFirewallProfile -Profile Domain, Public, Private -Enabled True -ErrorAction Stop; $res.Add('Firewall: activado.') }
        elseif ($tipo -eq 'uac_on') { Paso 'Activando el Control de cuentas' $total; Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name EnableLUA -Value 1 -ErrorAction Stop; $reinicio = $true; $res.Add('Control de cuentas: activado (falta reiniciar).') }
        elseif ($tipo -eq 'uac_avisar') { Paso 'Configurando el Control de cuentas' $total; Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' -Name ConsentPromptBehaviorAdmin -Value 5 -ErrorAction Stop; $res.Add('Control de cuentas: vuelve a pedir confirmación.') }
        elseif ($tipo -eq 'smartscreen_on') { Paso 'Activando SmartScreen' $total; Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' -Name SmartScreenEnabled -Value 'Warn' -ErrorAction Stop; $res.Add('SmartScreen: activado.') }
        elseif ($tipo -eq 'extensiones') {
            Paso 'Mostrando la extensión de los archivos' $total
            Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name HideFileExt -Value 0 -Type DWord -ErrorAction Stop
            $res.Add('Extensiones de archivo: ahora se ven (se vuelve atrás en el Explorador: Ver > Mostrar > Extensiones de nombre de archivo).')
        }
        elseif ($tipo -eq 'rdp_off') { Paso 'Desactivando el escritorio remoto' $total; Set-ItemProperty 'HKLM:\System\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -Value 1 -ErrorAction Stop; $res.Add('Escritorio remoto: desactivado.') }
        elseif ($tipo -eq 'proxy_off') {
            Paso 'Quitando el proxy' $total
            $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
            $ie = Get-ItemProperty $k
            Write-TallerLog 'Seguridad' ("Proxy anterior: {0} {1}" -f $ie.ProxyServer, $ie.AutoConfigURL)
            Set-ItemProperty $k -Name ProxyEnable -Value 0; Remove-ItemProperty $k -Name AutoConfigURL -ErrorAction SilentlyContinue
            $res.Add('Proxy: quitado (el valor anterior quedó anotado en el registro de acciones).')
        }
        elseif ($tipo -eq 'firmas') { Paso 'Actualizando las firmas de Defender' $total; Update-MpSignature -ErrorAction Stop; $res.Add('Firmas de Defender: actualizadas.') }
        elseif ($tipo -eq 'excl_ruta') { Paso "Quitando exclusión: $dato" $total; Remove-MpPreference -ExclusionPath $dato -ErrorAction Stop; $res.Add("Exclusión quitada: $dato") }
        elseif ($tipo -eq 'excl_proc') { Paso "Quitando exclusión: $dato" $total; Remove-MpPreference -ExclusionProcess $dato -ErrorAction Stop; $res.Add("Exclusión quitada: $dato") }
        elseif ($tipo -eq 'excl_ext') { Paso "Quitando exclusión: $dato" $total; Remove-MpPreference -ExclusionExtension $dato -ErrorAction Stop; $res.Add("Exclusión quitada: $dato") }
        elseif ($tipo -eq 'scan_rapido') {
            Paso 'Análisis rápido de Defender (5 a 15 minutos)' $total
            Start-MpScan -ScanType QuickScan -ErrorAction Stop
            $n = @(Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { $_.InitialDetectionTime -gt (Get-Date).AddHours(-1) }).Count
            $res.Add($(if ($n) { "Análisis rápido: encontró $n amenaza(s) y Defender las bloqueó. Revisalas en Seguridad de Windows." } else { 'Análisis rápido: no encontró nada.' }))
        }
        elseif ($tipo -eq 'scan_completo') {
            Paso 'Análisis completo de Defender (puede tardar más de una hora)' $total
            Start-MpScan -ScanType FullScan -ErrorAction Stop
            $n = @(Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { $_.InitialDetectionTime -gt (Get-Date).AddHours(-3) }).Count
            $res.Add($(if ($n) { "Análisis completo: encontró $n amenaza(s) y Defender las bloqueó." } else { 'Análisis completo: no encontró nada.' }))
        }
        Write-TallerLog 'Seguridad' "OK: $id"
    } catch {
        $res.Add("${id}: no se pudo ($($_.Exception.Message)).")
        Log "   Error: $($_.Exception.Message)" 'Red'
        Write-TallerLog 'Seguridad' "ERROR en ${id}: $($_.Exception.Message)"
    }
}
Set-Resumen -Titulo 'Seguridad: terminado' -Texto (($res.ToArray()) -join "`n") -Reinicio $reinicio
