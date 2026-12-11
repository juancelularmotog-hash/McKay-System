#requires -version 5.1
<#
    MCKAY SYSTEM - Módulo Reparar Windows
    ----------------------------------
    Escalera de reparación con las herramientas oficiales de Windows:
      punto de restauración → DISM → SFC → chkdsk → Windows Update → red → Tienda
    Analizar: revisa qué hace falta y marca solo eso (no cambia nada).
    Ejecutar: corre los pasos marcados en orden. Si DISM confirma que Windows
              está sano, el paso se saltea solo.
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

$Orden = @('restauracion', 'dism', 'sfc', 'chkdsk', 'wu_reset', 'red', 'store')

if ($Modo -eq 'Analizar') {
    Paso 'Revisando el estado de Windows' 3
    $hayPuntos = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue).Count
    Add-Item -Id 'restauracion' -Grupo 'Antes de empezar' -Titulo 'Crear un punto de restauración' -Detalle $(if ($hayPuntos) { "Hay $(Plural $hayPuntos 'punto' 'puntos'); se crea uno nuevo por las dudas." } else { 'No hay ninguno: si está desactivada, se activa la Protección del sistema en C:.' }) -Marcado $true

    [void](Invoke-Externo 'dism.exe' '/Online /Cleanup-Image /CheckHealth /English' -Silencioso)
    $dism = $script:SalidaExterna -join ' '
    if ($dism -match 'No component store corruption detected') {
        Add-Item -Id 'dism' -Grupo 'Archivos de Windows' -Titulo 'Reparar componentes de Windows (DISM)' -Detalle 'No hace falta: DISM no encontró daños.' -Tamano '10-20 min' -Marcado $false
    } elseif ($dism -match 'cannot be repaired') {
        Add-Item -Id 'dism' -Grupo 'Archivos de Windows' -Titulo 'Reparar componentes de Windows (DISM)' -Detalle 'DISM dice que hay daños que no puede reparar solo. Se intenta igual; si falla, hace falta reinstalar Windows sin borrar archivos.' -Tamano '10-20 min' -Marcado $true
    } else {
        Add-Item -Id 'dism' -Grupo 'Archivos de Windows' -Titulo 'Reparar componentes de Windows (DISM)' -Detalle 'Hay daños reparables (o no se pudo verificar). Descarga de Windows Update las piezas sanas.' -Tamano '10-20 min' -Marcado $true
    }
    Add-Item -Id 'sfc' -Grupo 'Archivos de Windows' -Titulo 'Verificar y reparar archivos de sistema (SFC)' -Detalle 'Revisa todos los archivos protegidos de Windows y repone los dañados.' -Tamano '10-15 min' -Marcado $true

    Paso 'Revisando el disco' 3
    [void](Invoke-Externo 'fsutil.exe' "dirty query $env:SystemDrive" -Silencioso)
    $sucio = ($script:SalidaExterna -join ' ') -match '(?i)\bis dirty|est. desfasad|est. marcad|sucio'
    $evNtfs = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Ntfs', 'Microsoft-Windows-Ntfs'; Id = 55, 98, 137, 140; StartTime = (Get-Date).AddDays(-30) } -MaxEvents 20 -ErrorAction SilentlyContinue).Count
    Add-Item -Id 'chkdsk' -Grupo 'Disco' -Titulo "Revisar el disco $env:SystemDrive (chkdsk /scan)" -Detalle $(if ($sucio -or $evNtfs) { "Windows registró $(Plural $evNtfs 'aviso' 'avisos') del sistema de archivos en el último mes." } else { 'Sin avisos recientes del sistema de archivos. Revisión en línea, sin reiniciar.' }) -Tamano '2-10 min' -Marcado ([bool]($sucio -or $evNtfs))

    Paso 'Revisando Windows Update, la red y la Tienda' 3
    $wuErr = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WindowsUpdateClient'; Id = 20; StartTime = (Get-Date).AddDays(-30) } -MaxEvents 50 -ErrorAction SilentlyContinue).Count
    Add-Item -Id 'wu_reset' -Grupo 'Windows Update' -Titulo 'Reiniciar los componentes de Windows Update' -Detalle $(if ($wuErr -ge 3) { "Hubo $wuErr instalaciones fallidas en 30 días: esto suele destrabarlas." } else { 'Usalo si las actualizaciones fallan o se quedan trabadas.' }) -Tamano '1 min' -Marcado ($wuErr -ge 3)
    Add-Item -Id 'red' -Grupo 'Red' -Titulo 'Reparar la conexión de red' -Detalle 'Reinicia Winsock y TCP/IP y limpia la caché DNS. Usalo si no anda internet. Hay que reiniciar después.' -Tamano '1 min' -Marcado $false
    Add-Item -Id 'store' -Grupo 'Microsoft Store' -Titulo 'Reparar la Microsoft Store' -Detalle 'Limpia la caché de la Tienda. Usalo si no descarga o no abre.' -Tamano '1 min' -Marcado $false

    Publish-Items
    Write-TallerLog 'Reparar' ("Análisis: DISM '{0}', NTFS {1}, WU con error {2}" -f $(if ($dism -match 'No component store corruption') { 'sano' } else { 'revisar' }), $evNtfs, $wuErr)
    return
}

# ===================== EJECUTAR =====================
$elegidos = @($Orden | Where-Object { $_ -in $Ids })
$total = $elegidos.Count
$res = New-Object System.Collections.Generic.List[string]
$reinicio = $false

foreach ($paso in $elegidos) {
    try {
        switch ($paso) {
            'restauracion' {
                Paso 'Creando punto de restauración' $total
                if (New-PuntoRestauracion 'McKay System - antes de reparar') { $res.Add('Punto de restauración: listo.') } else { $res.Add('Punto de restauración: no se pudo crear.') }
            }
            'dism' {
                Paso 'DISM: verificando y reparando componentes (10 a 20 minutos)' $total
                [void](Invoke-Externo 'dism.exe' '/Online /Cleanup-Image /CheckHealth /English' -Silencioso)
                if (($script:SalidaExterna -join ' ') -match 'No component store corruption detected') {
                    Log '   DISM ya confirma que los componentes están sanos: se saltea.' 'Green'
                    $res.Add('DISM: no hacía falta, los componentes están sanos.')
                } else {
                    $code = Invoke-Externo 'dism.exe' '/Online /Cleanup-Image /RestoreHealth'
                    $res.Add($(if ($code -eq 0) { 'DISM: componentes reparados.' } else { "DISM: terminó con código $code (ver registro)." }))
                }
            }
            'sfc' {
                Paso 'SFC: revisando archivos de sistema (10 a 15 minutos)' $total
                [void](Invoke-Externo 'sfc.exe' '/scannow' -Unicode)
                $s = $script:SalidaExterna -join ' '
                if ($s -match '(?i)did not find any integrity violations|no encontr. ninguna infracci') { $res.Add('SFC: no encontró archivos dañados.') }
                elseif ($s -match '(?i)successfully repaired|repar. correctamente|los repar') { $res.Add('SFC: encontró archivos dañados y los reparó.'); $reinicio = $true }
                elseif ($s -match '(?i)unable to fix|no pudo reparar|no se pudieron') { $res.Add('SFC: encontró archivos dañados que no pudo reparar. Volvé a correr DISM y después SFC.') }
                else { $res.Add('SFC: terminó (ver el detalle en el registro).') }
            }
            'chkdsk' {
                Paso "Revisando el disco $env:SystemDrive" $total
                $code = Invoke-Externo 'chkdsk.exe' "$env:SystemDrive /scan"
                $res.Add($(if ($code -eq 0) { 'Disco: sin errores.' } else { 'Disco: encontró problemas. Se pueden reparar con "chkdsk C: /f" al reiniciar.' }))
            }
            'wu_reset' {
                Paso 'Reiniciando los componentes de Windows Update' $total
                $svcs = 'wuauserv', 'bits', 'cryptsvc', 'msiserver'
                Stop-Service $svcs -Force -ErrorAction SilentlyContinue
                $sello = Get-Date -Format 'yyyyMMdd_HHmm'
                foreach ($c in "$env:windir\SoftwareDistribution", "$env:windir\System32\catroot2") {
                    if (Test-Path $c) { Rename-Item $c "$(Split-Path $c -Leaf).tallerpc_$sello" -ErrorAction SilentlyContinue }
                }
                Start-Service $svcs -ErrorAction SilentlyContinue
                $res.Add('Windows Update: componentes reiniciados (las carpetas viejas quedaron renombradas, no borradas).')
            }
            'red' {
                Paso 'Reparando la red' $total
                [void](Invoke-Externo 'netsh.exe' 'winsock reset')
                [void](Invoke-Externo 'netsh.exe' 'int ip reset')
                [void](Invoke-Externo 'ipconfig.exe' '/flushdns')
                $res.Add('Red: Winsock, TCP/IP y DNS reiniciados.')
                $reinicio = $true
            }
            'store' {
                Paso 'Reparando la Microsoft Store' $total
                Start-Process wsreset.exe -Wait -WindowStyle Hidden -ErrorAction Stop
                Get-Process WinStore.App -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
                $res.Add('Microsoft Store: caché limpia.')
            }
        }
        Write-TallerLog 'Reparar' "OK: $paso"
    } catch {
        Add-Aviso $_.Exception.Message
        Log "   Error: $($_.Exception.Message)" 'Red'
        Write-TallerLog 'Reparar' "ERROR en ${paso}: $($_.Exception.Message)"
    }
}

Set-Resumen -Titulo 'Reparación terminada' -Texto ($res -join "`n") -Reinicio $reinicio
