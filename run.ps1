<#
    MCKAY SYSTEM - instalador y lanzador de una linea
    ----------------------------------------------
    Pega esto en PowerShell o en la Terminal:
        irm https://raw.githubusercontent.com/juancelularmotog-hash/McKay-System/main/run.ps1 | iex

    Que hace:
      1. Descarga la ultima version de McKay System desde GitHub.
      2. La guarda en %LOCALAPPDATA%\McKaySystem\app (tus informes e historial no se tocan).
      3. Crea el acceso directo "McKay System" en el menu Inicio y en el Escritorio,
         y la registra en Configuracion > Aplicaciones (con su desinstalador).
      4. Abre la app (los permisos de administrador los pide recien al aplicar algo).
#>
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference    = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    $repo    = 'juancelularmotog-hash/McKay-System'
    $base    = Join-Path $env:LOCALAPPDATA 'McKaySystem'
    # Hasta la 3.0 la carpeta se llamaba TallerPC: se renombra (con tus informes e historial)
    $viejo   = Join-Path $env:LOCALAPPDATA 'TallerPC'
    if ((Test-Path $viejo) -and -not (Test-Path $base)) { try { Rename-Item $viejo 'McKaySystem' -ErrorAction Stop } catch {} }
    $destino = Join-Path $base 'app'
    $zip     = Join-Path $env:TEMP ('mckay_{0}.zip' -f (Get-Random))
    $tmp     = Join-Path $env:TEMP ('mckay_{0}' -f (Get-Random))

    Write-Host ''
    Write-Host '  MCKAY SYSTEM' -ForegroundColor Cyan
    Write-Host '  Descargando la ultima version publicada desde GitHub...'
    try {
        # 1. La ultima version publicada (probada en GitHub antes de salir), con su huella SHA256
        $origen = $null
        try {
            $url = "https://github.com/$repo/releases/latest/download/McKay-System.zip"
            Invoke-WebRequest $url -OutFile $zip -UseBasicParsing
            $huellaArch = "$zip.sha256"
            Invoke-WebRequest "$url.sha256" -OutFile $huellaArch -UseBasicParsing
            $esperada = ((Get-Content $huellaArch -Raw).Trim() -split '\s+')[0].ToLower()
            $real = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
            Remove-Item $huellaArch -Force -ErrorAction SilentlyContinue
            if ($esperada -ne $real) { throw 'La descarga llego danada (la huella no coincide). Volve a intentar.' }
            Expand-Archive -Path $zip -DestinationPath $tmp -Force
            $origen = Join-Path $tmp 'app'
            Write-Host '  Descarga verificada.' -ForegroundColor Green
        } catch {
            if ("$($_.Exception.Message)" -match 'huella') { throw }
            # 2. Si todavia no hay versiones publicadas: lo ultimo del repositorio
            Remove-Item $zip, $tmp -Recurse -Force -ErrorAction SilentlyContinue
            Invoke-WebRequest "https://github.com/$repo/archive/refs/heads/main.zip" -OutFile $zip -UseBasicParsing
            Expand-Archive -Path $zip -DestinationPath $tmp -Force
            $origen = Join-Path (Get-ChildItem $tmp -Directory | Select-Object -First 1).FullName 'app'
        }
        if (-not (Test-Path (Join-Path $origen 'McKaySystem.ps1'))) { throw 'La descarga no tiene los archivos esperados.' }
        # Se guarda la version que estaba, para poder volver a ella desde Acerca de
        if (Test-Path (Join-Path $destino 'version.txt')) {
            $anterior = Join-Path $base 'app.anterior'
            Remove-Item $anterior -Recurse -Force -ErrorAction SilentlyContinue
            Copy-Item -Path $destino -Destination $anterior -Recurse -Force -ErrorAction SilentlyContinue
        }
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

    $app  = Join-Path $destino 'McKaySystem.ps1'
    $args0 = "-NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File `"$app`""
    # Desde la 3.4 la app trae "McKay System.exe": abre todo sin consola (ni Windows Terminal)
    $exe  = Join-Path $destino 'McKay System.exe'
    $hayExe = Test-Path -LiteralPath $exe

    # Id de app de Windows (el mismo que usa la ventana): asi la barra de tareas la muestra
    # como McKay System y no como PowerShell, y anclarla ancla McKay System
    $codigoAppId = @'
using System;
using System.Runtime.InteropServices;
namespace McKayInstalador {
    [StructLayout(LayoutKind.Sequential, Pack = 4)]
    public struct ClavePropiedad { public Guid fmtid; public uint pid; }
    [StructLayout(LayoutKind.Explicit)]
    public struct ValorPropiedad { [FieldOffset(0)] public ushort vt; [FieldOffset(8)] public IntPtr p; [FieldOffset(16)] public IntPtr p2; }
    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99")]
    interface IPropertyStore {
        void GetCount(out uint c);
        void GetAt(uint i, out ClavePropiedad k);
        void GetValue(ref ClavePropiedad k, out ValorPropiedad v);
        void SetValue(ref ClavePropiedad k, ref ValorPropiedad v);
        void Commit();
    }
    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("0000010b-0000-0000-C000-000000000046")]
    interface IPersistFile {
        void GetClassID(out Guid g);
        [PreserveSig] int IsDirty();
        void Load([MarshalAs(UnmanagedType.LPWStr)] string f, uint modo);
        void Save([MarshalAs(UnmanagedType.LPWStr)] string f, [MarshalAs(UnmanagedType.Bool)] bool recordar);
        void SaveCompleted([MarshalAs(UnmanagedType.LPWStr)] string f);
        void GetCurFile([MarshalAs(UnmanagedType.LPWStr)] out string f);
    }
    [ComImport, Guid("00021401-0000-0000-C000-000000000046")] class CShellLink { }
    public static class Acceso {
        // Le pone al acceso directo el mismo Id de app que usa la ventana (System.AppUserModel.ID)
        public static void PonerAppId(string lnk, string id) {
            object o = new CShellLink();
            try {
                IPersistFile pf = (IPersistFile)o;
                pf.Load(lnk, 2);
                IPropertyStore ps = (IPropertyStore)o;
                ClavePropiedad k = new ClavePropiedad();
                k.fmtid = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"); k.pid = 5;
                ValorPropiedad v = new ValorPropiedad();
                v.vt = 31; v.p = Marshal.StringToCoTaskMemUni(id);
                try { ps.SetValue(ref k, ref v); ps.Commit(); } finally { Marshal.FreeCoTaskMem(v.p); }
                pf.Save(lnk, true);
            } finally { Marshal.ReleaseComObject(o); }
        }
    }
}
'@
    $appId = $null
    try {
        if (-not ('McKayInstalador.Acceso' -as [type])) { Add-Type -TypeDefinition $codigoAppId -ErrorAction Stop }
        $appId = 'McKaySystem.App'
    } catch {}

    # Accesos directos con el icono de McKay System: menu Inicio y Escritorio
    $icono = Join-Path $destino 'McKaySystem.ico'
    if (-not (Test-Path $icono)) { $icono = "$env:SystemRoot\System32\shell32.dll,316" }
    $lugares = @(
        @{ Carpeta = [Environment]::GetFolderPath('Programs'); Nombre = 'menu Inicio' }
        @{ Carpeta = [Environment]::GetFolderPath('Desktop');  Nombre = 'Escritorio' }
    )
    foreach ($l in $lugares) {
        try {
            if (-not $l.Carpeta) { continue }
            # El nombre anterior de la app era "Taller PC": se quita su acceso directo
            $viejo = Join-Path $l.Carpeta 'Taller PC.lnk'
            if (Test-Path $viejo) { Remove-Item $viejo -Force -ErrorAction SilentlyContinue }
            $lnk = Join-Path $l.Carpeta 'McKay System.lnk'
            $sc  = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
            if ($hayExe) { $sc.TargetPath = $exe; $sc.Arguments = '' }
            else { $sc.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"; $sc.Arguments = $args0 }
            $sc.WorkingDirectory = $destino
            $sc.IconLocation     = $icono
            $sc.WindowStyle      = 7
            $sc.Description      = 'McKay System: diagnostico y mantenimiento de Windows'
            $sc.Save()
            if ($appId) { try { [McKayInstalador.Acceso]::PonerAppId($lnk, $appId) } catch {} }
            Write-Host "  Acceso directo en el $($l.Nombre): ""McKay System""."
        } catch {}
    }

    # Registro en "Aplicaciones instaladas" de Windows, con su desinstalador
    try {
        Remove-Item 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\TallerPC' -Recurse -Force -ErrorAction SilentlyContinue   # nombre anterior
        $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\McKaySystem'
        if (-not (Test-Path $k)) { New-Item -Path $k -Force | Out-Null }
        $ver = "$(Get-Content (Join-Path $destino 'version.txt') -ErrorAction SilentlyContinue | Select-Object -First 1)".Trim()
        $kb  = [int](((Get-ChildItem $destino -Recurse -File | Measure-Object Length -Sum).Sum) / 1KB)
        $des = Join-Path $destino 'core\Desinstalar.ps1'
        $ps  = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
        $txt = [ordered]@{
            DisplayName     = 'McKay System'
            DisplayVersion  = $ver
            Publisher       = 'Juan (McKay System)'
            DisplayIcon     = (Join-Path $destino 'McKaySystem.ico')
            InstallLocation = $base
            UninstallString = $(if ($hayExe) { "`"$exe`" --ps `"$des`"" } else { "`"$ps`" -NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File `"$des`"" })
            URLInfoAbout    = 'https://juancelularmotog-hash.github.io/McKay-System/'
            HelpLink        = "https://github.com/$repo"
            Comments        = 'Diagnostico y mantenimiento de Windows'
            InstallDate     = (Get-Date -Format 'yyyyMMdd')
        }
        foreach ($n in $txt.Keys) { Set-ItemProperty -Path $k -Name $n -Value $txt[$n] -Type String }
        foreach ($n in 'NoModify', 'NoRepair') { Set-ItemProperty -Path $k -Name $n -Value 1 -Type DWord }
        Set-ItemProperty -Path $k -Name EstimatedSize -Value $kb -Type DWord
        Write-Host '  Registrada en Configuracion > Aplicaciones (desde ahi se desinstala).'
    } catch {}

    Write-Host '  Abriendo McKay System...' -ForegroundColor Green
    if ($hayExe) { Start-Process -FilePath $exe -WorkingDirectory $destino }
    else { Start-Process powershell.exe -WindowStyle Hidden -ArgumentList $args0 }
}
