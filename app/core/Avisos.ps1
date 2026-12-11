#requires -version 5.1
<#
    MCKAY SYSTEM - avisos de Windows (notificaciones al terminar una tarea larga)
#>

$NombreTareaAuto = 'Taller PC - mantenimiento semanal'   # tarea de versiones viejas (con el nombre de entonces): solo se borra

# Muestra una notificación de Windows. $Abrir: archivo o dirección que se abre al tocarla.
function Show-Aviso { param([string]$Titulo, [string]$Texto, [string]$Abrir = '')
    try { if (-not (Get-AjustesApp).Avisos) { return } } catch {}   # apagados en Ajustes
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

# Versiones anteriores podían crear una tarea semanal. Ya no existe: si quedó, se borra.
function Remove-TareaVieja {
    if (Get-ScheduledTask -TaskName $NombreTareaAuto -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $NombreTareaAuto -Confirm:$false -ErrorAction SilentlyContinue
        Write-TallerLog 'App' 'Se quitó la tarea semanal de una versión anterior'
    }
}
