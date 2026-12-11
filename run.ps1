<#
    TALLER PC - instalador y lanzador de una linea
    ----------------------------------------------
    Pega esto en PowerShell o en la Terminal:
        irm https://raw.githubusercontent.com/juancelularmotog-hash/taller-pc/main/run.ps1 | iex

    Que hace:
      1. Descarga la ultima version de Taller PC desde GitHub.
      2. La guarda en %LOCALAPPDATA%\TallerPC\app (tus informes e historial no se tocan).
      3. Crea el acceso directo "Taller PC" en el menu Inicio y en el Escritorio,
         y la registra en Configuracion > Aplicaciones (con su desinstalador).
      4. Abre la app (pide permiso de administrador).
#>
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference    = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    $repo    = 'juancelularmotog-hash/taller-pc'
    $base    = Join-Path $env:LOCALAPPDATA 'TallerPC'
    $destino = Join-Path $base 'app'
    $zip     = Join-Path $env:TEMP ('tallerpc_{0}.zip' -f (Get-Random))
    $tmp     = Join-Path $env:TEMP ('tallerpc_{0}' -f (Get-Random))

    Write-Host ''
    Write-Host '  TALLER PC' -ForegroundColor Cyan
    Write-Host '  Descargando la ultima version desde GitHub...'
    try {
        Invoke-WebRequest "https://github.com/$repo/archive/refs/heads/main.zip" -OutFile $zip -UseBasicParsing
        Expand-Archive -Path $zip -DestinationPath $tmp -Force
        $origen = Join-Path (Get-ChildItem $tmp -Directory | Select-Object -First 1).FullName 'app'
        if (-not (Test-Path (Join-Path $origen 'TallerPC.ps1'))) { throw 'La descarga no tiene los archivos esperados.' }
        if (Test-Path $destino) { Remove-Item $destino -Recurse -Force }
        New-Item -ItemType Directory -Path $destino -Force | Out-Null
        Copy-Item -Path (Join-Path $origen '*') -Destination $destino -Recurse -Force
        Get-ChildItem $destino -Recurse -File | Unblock-File
    } catch {
        Write-Host "  No se pudo instalar: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host '  Revisa la conexion a internet y volve a intentar.'
        return
    } finally {
        Remove-Item $zip, $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }

    $app  = Join-Path $destino 'TallerPC.ps1'
    $args0 = "-NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File `"$app`""

    # Accesos directos con el icono de Taller PC: menu Inicio y Escritorio
    $icono = Join-Path $destino 'TallerPC.ico'
    if (-not (Test-Path $icono)) { $icono = "$env:SystemRoot\System32\shell32.dll,316" }
    $lugares = @(
        @{ Carpeta = [Environment]::GetFolderPath('Programs'); Nombre = 'menu Inicio' }
        @{ Carpeta = [Environment]::GetFolderPath('Desktop');  Nombre = 'Escritorio' }
    )
    foreach ($l in $lugares) {
        try {
            if (-not $l.Carpeta) { continue }
            $lnk = Join-Path $l.Carpeta 'Taller PC.lnk'
            $sc  = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
            $sc.TargetPath       = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
            $sc.Arguments        = $args0
            $sc.WorkingDirectory = $destino
            $sc.IconLocation     = $icono
            $sc.WindowStyle      = 7
            $sc.Description      = 'Taller PC: diagnostico y mantenimiento de Windows'
            $sc.Save()
            Write-Host "  Acceso directo en el $($l.Nombre): ""Taller PC""."
        } catch {}
    }

    # Registro en "Aplicaciones instaladas" de Windows, con su desinstalador
    try {
        $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\TallerPC'
        if (-not (Test-Path $k)) { New-Item -Path $k -Force | Out-Null }
        $ver = "$(Get-Content (Join-Path $destino 'version.txt') -ErrorAction SilentlyContinue | Select-Object -First 1)".Trim()
        $kb  = [int](((Get-ChildItem $destino -Recurse -File | Measure-Object Length -Sum).Sum) / 1KB)
        $des = Join-Path $destino 'core\Desinstalar.ps1'
        $ps  = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
        $txt = [ordered]@{
            DisplayName     = 'Taller PC'
            DisplayVersion  = $ver
            Publisher       = 'Taller PC'
            DisplayIcon     = (Join-Path $destino 'TallerPC.ico')
            InstallLocation = $base
            UninstallString = "`"$ps`" -NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File `"$des`""
            URLInfoAbout    = 'https://juancelularmotog-hash.github.io/taller-pc/'
            HelpLink        = "https://github.com/$repo"
            Comments        = 'Diagnostico y mantenimiento de Windows'
            InstallDate     = (Get-Date -Format 'yyyyMMdd')
        }
        foreach ($n in $txt.Keys) { Set-ItemProperty -Path $k -Name $n -Value $txt[$n] -Type String }
        foreach ($n in 'NoModify', 'NoRepair') { Set-ItemProperty -Path $k -Name $n -Value 1 -Type DWord }
        Set-ItemProperty -Path $k -Name EstimatedSize -Value $kb -Type DWord
        Write-Host '  Registrada en Configuracion > Aplicaciones (desde ahi se desinstala).'
    } catch {}

    Write-Host '  Abriendo Taller PC...' -ForegroundColor Green
    Start-Process powershell.exe -ArgumentList $args0
}
