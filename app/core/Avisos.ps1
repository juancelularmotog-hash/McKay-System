#requires -version 5.1
<#
    TALLER PC - avisos de Windows (notificaciones) y mantenimiento automático
#>

$NombreTareaAuto = 'Taller PC - mantenimiento semanal'

# Muestra una notificación de Windows. $Abrir: archivo o dirección que se abre al tocarla.
function Show-Aviso { param([string]$Titulo, [string]$Texto, [string]$Abrir = '')
    try {
        [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime]
        $esc = { param($s) [System.Security.SecurityElement]::Escape("$s") }
        $lanzar = ''
        if ($Abrir) {
            $uri = if ($Abrir -match '^[A-Za-z]:\\') { ([Uri]$Abrir).AbsoluteUri } else { $Abrir }
            $lanzar = " activationType=`"protocol`" launch=`"$(& $esc $uri)`""
        }
        $xml = "<toast$lanzar><visual><binding template=`"ToastGeneric`"><text>$(& $esc $Titulo)</text><text>$(& $esc $Texto)</text></binding></visual></toast>"
        $doc = New-Object Windows.Data.Xml.Dom.XmlDocument
        $doc.LoadXml($xml)
        $toast = New-Object Windows.UI.Notifications.ToastNotification $doc
        # Identificador de Windows PowerShell: está registrado en todas las PC, así el aviso se muestra sin instalar nada
        $appId = '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe'
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($appId).Show($toast)
    } catch {}
}

function Get-MantenimientoAuto {
    $t = Get-ScheduledTask -TaskName $NombreTareaAuto -ErrorAction SilentlyContinue
    if (-not $t) { return $null }
    $info = Get-ScheduledTaskInfo -TaskName $NombreTareaAuto -ErrorAction SilentlyContinue
    [pscustomobject]@{ Activa = ($t.State -ne 'Disabled'); Ultima = $info.LastRunTime; Proxima = $info.NextRunTime }
}

# Programa el mantenimiento: domingos a las 20 h; si la PC estaba apagada, corre apenas se prende
function Enable-MantenimientoAuto { param([string]$AppDir)
    $script = Join-Path $AppDir 'modules\Automatico.ps1'
    $accion = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`""
    $cuando = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At 20:00
    $quien  = New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Highest
    $ajuste = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 2) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $NombreTareaAuto -Action $accion -Trigger $cuando -Principal $quien -Settings $ajuste -Description 'Diagnóstico, limpieza liviana y firmas de Defender. Creado por Taller PC; se quita desde la app.' -Force -ErrorAction Stop | Out-Null
    Write-TallerLog 'Automático' 'Mantenimiento semanal activado (domingos 20 h)'
}

function Disable-MantenimientoAuto {
    Unregister-ScheduledTask -TaskName $NombreTareaAuto -Confirm:$false -ErrorAction SilentlyContinue
    Write-TallerLog 'Automático' 'Mantenimiento semanal desactivado'
}
