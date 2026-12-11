#requires -version 5.1
<#
    MCKAY SYSTEM - Pruebas automáticas
    ----------------------------------
    Las corre GitHub en una máquina Windows con PowerShell 5.1 cada vez que se
    sube un cambio. Si algo falla, la versión no se publica.
      1. Lee todos los .ps1 con el analizador de PowerShell (errores de sintaxis).
      2. Compila el código C# de core\.
      3. Arma la ventana y prueba cada pantalla con datos de ejemplo (McKaySystem.ps1 -Prueba).
      4. Corre cada módulo en modo Analizar (solo mira, no cambia nada) y busca
         errores de programación.
    Los problemas salen como anotaciones (::error / ::warning) en GitHub.
#>
$ErrorActionPreference = 'Continue'
$raiz = Split-Path -Parent $PSScriptRoot
$app = Join-Path $raiz 'app'
$fallas = 0
$okMods = New-Object System.Collections.Generic.List[string]

Write-Host '== 1. Sintaxis'
foreach ($f in @(Get-ChildItem $raiz -Recurse -Filter *.ps1 | Where-Object { $_.FullName -notmatch '\\\.git\\' })) {
    $tok = $null; $err = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tok, [ref]$err)
    foreach ($e in @($err)) { Write-Host "::error file=$($f.FullName.Substring($raiz.Length + 1)),line=$($e.Extent.StartLineNumber)::$($e.Message)"; $fallas++ }
}

Write-Host '== 2. C#'
foreach ($cs in @(Get-ChildItem (Join-Path $app 'core') -Filter *.cs)) {
    try { Add-Type -Path $cs.FullName -ErrorAction Stop; Write-Host "   OK $($cs.Name)" }
    catch { Write-Host "::error file=app/core/$($cs.Name)::$($_.Exception.Message)"; $fallas++ }
}
# El lanzador "McKay System.exe" (se compila igual que al publicar)
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$raiz = Split-Path -Parent $app
$salida = & $csc /nologo /target:winexe /win32icon:"$app\McKaySystem.ico" /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll "/out:$env:TEMP\McKay-prueba.exe" "$raiz\lanzador\McKaySystem.cs" 2>&1
if ($LASTEXITCODE) { Write-Host "::error file=lanzador/McKaySystem.cs::No compila: $($salida -join ' ')"; $fallas++ } else { Write-Host '   OK McKay System.exe' }

Write-Host '== 3. Interfaz (con cada tema de colores)'
foreach ($tema in 'Dedalo', 'Oscuro', 'Claro') {
    Write-Host "   Tema $tema"
    $env:MCKAY_TEMA = $tema
    $p = Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Sta -File `"$app\McKaySystem.ps1`" -Prueba" -NoNewWindow -PassThru
    $null = $p.Handle   # sin esto, ExitCode queda vacío
    if (-not $p.WaitForExit(180000)) { try { $p.Kill() } catch {}; Write-Host "::error::La interfaz ($tema) no terminó en 3 minutos."; $fallas++ }
    elseif ($p.ExitCode -ne 0) { Write-Host "::error::La prueba de la interfaz ($tema) falló (código $($p.ExitCode))."; $fallas++ }
}
$env:MCKAY_TEMA = $null

Write-Host '== 4. Módulos (Analizar)'
$perfil = $env:USERPROFILE
$casos = @(
    @('Diagnostico', '', 900),
    @('Asistente', '', 120),
    @('Asistente', 'sintoma:lenta,sintoma:internet,sintoma:sonido,sintoma:calor,sintoma:cuelga,sintoma:pantallazo,sintoma:arranque,sintoma:espacio,sintoma:bateria', 600),
    @('Espacio', '', 60),
    @('Espacio', "carpeta:$perfil", 600),
    @('Limpiar', '', 300),
    @('Optimizar', '', 300),
    @('Seguridad', '', 300),
    @('Actualizar', '', 300),
    @('Drivers', '', 300),
    @('Reparar', '', 300),
    @('Rendimiento', '', 300),
    @('Red', '', 300),
    @('Desinstalar', '', 300),
    @('Ficha', '', 120),
    @('Historial', '', 120)
)
foreach ($c in $casos) {
    $nombre = "$($c[0])$(if ($c[1]) { ' (con elección)' })"
    $ini = Get-Date
    $arg = "-NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\Modulo.ps1`" -Modulo $($c[0])"
    if ($c[1]) { $arg += " -Ids `"$($c[1])`"" }
    $p = Start-Process powershell.exe -ArgumentList $arg -NoNewWindow -PassThru
    $null = $p.Handle
    if (-not $p.WaitForExit($c[2] * 1000)) { try { $p.Kill() } catch {}; Write-Host "::warning::$nombre no terminó en $($c[2]) s (se cortó)."; continue }
    $seg = [int]((Get-Date) - $ini).TotalSeconds
    if ($p.ExitCode -ne 0) { Write-Host "::error::$nombre falló (código $($p.ExitCode), $seg s)."; $fallas++ } else { Write-Host "   OK $nombre ($seg s)"; $okMods.Add("$nombre $seg s") }
}

Write-Host "::notice::Módulos sin errores: $($okMods -join ' · ')"
Write-Host ''
Write-Host "Total: $fallas $(if ($fallas -eq 1) { 'falla' } else { 'fallas' })"
exit $(if ($fallas) { 1 } else { 0 })
