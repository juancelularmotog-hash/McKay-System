#requires -version 5.1
<#
    MCKAY SYSTEM - aplicación principal
    --------------------------------
    Ventana clara con estilo Windows 11 que reúne todos los módulos.
    Se abre desde el menú Inicio o con el comando de instalación:
        irm https://raw.githubusercontent.com/juancelularmotog-hash/taller-pc/main/run.ps1 | iex
#>
param([switch]$SinElevar, [switch]$Lanzado, [switch]$Prueba, [switch]$PedirPermisos)   # -Prueba: arma la ventana, prueba las pantallas sin mostrarlas y sale (lo usan las pruebas automáticas)

$AppDir = $PSScriptRoot
. (Join-Path $AppDir 'core\Common.ps1')
. (Join-Path $AppDir 'core\Avisos.ps1')

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

# --- Pantalla de carga ----------------------------------------------------
# Aparece apenas abrís la app y se cierra cuando la ventana principal ya se ve.
# Si la app tiene que pedir permiso de administrador, la muestra este proceso
# y la cierra cuando el proceso con permisos avisa que su ventana está lista.
$NombreEventoListo = 'Local\TallerPC_VentanaLista'
$script:Splash = $null
function Show-Splash {
    if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { return }
    try {
        $x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="McKay System" Width="460" Height="300"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="NoResize" Topmost="True"
        WindowStartupLocation="CenterScreen" ShowInTaskbar="False" FontFamily="Segoe UI Variable Text, Segoe UI">
  <Border Margin="20" CornerRadius="16" Background="#FFFFFF" BorderBrush="#E2E6EC" BorderThickness="1">
    <Border.Effect><DropShadowEffect BlurRadius="28" ShadowDepth="4" Direction="270" Opacity="0.18"/></Border.Effect>
    <Grid>
      <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
      <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center" Margin="0,6,0,0">
        <Image x:Name="imgSplash" Width="76" Height="76" HorizontalAlignment="Center" RenderOptions.BitmapScalingMode="HighQuality"/>
        <TextBlock Text="McKay System" FontSize="25" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" Foreground="#13161B" HorizontalAlignment="Center" Margin="0,14,0,0"/>
        <TextBlock Text="Diagnóstico y mantenimiento de Windows" FontSize="12.5" Foreground="#5B6370" HorizontalAlignment="Center" Margin="0,3,0,0"/>
      </StackPanel>
      <StackPanel Grid.Row="1" Margin="40,0,40,24">
        <Grid Height="4">
          <Border CornerRadius="2" Background="#E8EBF0"/>
          <Border x:Name="bdSplashBar" CornerRadius="2" HorizontalAlignment="Left" Width="20">
            <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,0"><GradientStop Color="#245BE8" Offset="0"/><GradientStop Color="#4FE0FF" Offset="1"/></LinearGradientBrush></Border.Background>
          </Border>
        </Grid>
        <Grid Margin="0,9,0,0">
          <TextBlock x:Name="txtSplashPaso" Text="Abriendo..." FontSize="11.5" Foreground="#5B6370"/>
          <TextBlock Text="Versión $TallerVersion" FontSize="11" Foreground="#8B93A0" HorizontalAlignment="Right"/>
        </Grid>
      </StackPanel>
    </Grid>
  </Border>
</Window>
"@
        $w = [Windows.Markup.XamlReader]::Parse($x)
        try {
            $ic = Join-Path $AppDir 'TallerPC.ico'
            if (Test-Path $ic) { $w.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object System.Uri($ic)), [System.Windows.Media.Imaging.BitmapCreateOptions]::None, [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad) }
            $lg = Join-Path $AppDir 'logo.png'
            if (Test-Path $lg) { $w.FindName('imgSplash').Source = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object System.Uri($lg)), [System.Windows.Media.Imaging.BitmapCreateOptions]::None, [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad) }
        } catch {}
        $w.Show()
        $script:Splash = $w
        Set-Splash 'Abriendo...' 8
    } catch { $script:Splash = $null }
}
# Avanza la barra de la pantalla de carga y dice qué está haciendo
function Set-Splash { param([string]$Texto, [double]$Pct)
    $W = $script:Splash
    if (-not $W) { return }
    try {
        if ($Texto) { $W.FindName('txtSplashPaso').Text = $Texto }
        $bar = $W.FindName('bdSplashBar')
        $total = 380.0
        $a = New-Object System.Windows.Media.Animation.DoubleAnimation($bar.ActualWidth, [math]::Max(20, $total * [math]::Min(100, $Pct) / 100), (New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(260))))
        $bar.BeginAnimation([System.Windows.FrameworkElement]::WidthProperty, $a)
    } catch {}
    Update-Splash $W
}
# Deja que la pantalla de carga se dibuje (no hay un bucle de mensajes todavía)
function Update-Splash { param($W)
    if ($W) { try { $W.Dispatcher.Invoke([Action]{}, [Windows.Threading.DispatcherPriority]::ContextIdle) } catch {} }
}
function Close-Splash {
    if ($script:Splash) {
        $w = $script:Splash; $script:Splash = $null
        try {
            # Se desvanece en lugar de cortarse de golpe
            $a = New-Object System.Windows.Media.Animation.DoubleAnimation(1, 0, (New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(180))))
            $a.Add_Completed({ try { $w.Close() } catch {} }.GetNewClosure())
            $w.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $a)
        } catch { try { $w.Close() } catch {} }
    }
}
# Avisa al proceso que pidió el permiso que ya puede cerrar su pantalla de carga
function Send-VentanaLista {
    if (-not $Lanzado) { return }
    try { $ev = [System.Threading.EventWaitHandle]::OpenExisting($NombreEventoListo); [void]$ev.Set(); $ev.Dispose() } catch {}
}

# --- Permisos de administrador y modo STA (WPF lo necesita) -------------
# Desde la 2.6 la ventana se abre SIN permisos de administrador: los pide recién al aplicar
# (core\Elevado.ps1). Este bloque queda para quien abre la app con -PedirPermisos.
if ($PedirPermisos -and -not (Test-Admin) -and -not $SinElevar -and -not $Prueba) {
    Show-Splash
    $evento = $null
    try { $evento = New-Object System.Threading.EventWaitHandle($false, [System.Threading.EventResetMode]::ManualReset, $NombreEventoListo) } catch {}
    try {
        $hijo = Start-Process powershell.exe -Verb RunAs -PassThru -ErrorAction Stop -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File `"$PSCommandPath`" -Lanzado"
        if ($script:Splash -and $evento) {
            # La pantalla de carga queda hasta que la ventana con permisos aparece (o 45 s como mucho)
            Set-Splash 'Abriendo con permisos de administrador...' 30
            $hasta = (Get-Date).AddSeconds(45)
            while ((Get-Date) -lt $hasta) {
                Update-Splash $script:Splash
                if ($evento.WaitOne(80)) { break }
                $termino = $false; try { $termino = $hijo.HasExited } catch {}
                if ($termino) { break }
            }
        }
        if ($script:Splash) { try { $script:Splash.Close() } catch {}; $script:Splash = $null }
        exit
    } catch { $SinElevar = $true }   # dijo que no: seguimos con permisos limitados (la pantalla de carga sigue)
}
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File `"$PSCommandPath`" -SinElevar"
    exit
}

Add-Type -AssemblyName System.Windows.Forms
try { Add-Type -Namespace TallerPC -Name Dwm -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(System.IntPtr hwnd, int attr, ref int val, int size); [DllImport("shell32.dll")] public static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string id);' } catch {}
# Identidad propia en Windows: la barra de tareas la muestra como "McKay System" (no como PowerShell),
# con su ícono, separada de otras ventanas de PowerShell, y al anclarla se ancla McKay System.
# Tiene que ir antes de mostrar cualquier ventana. Los accesos directos llevan el mismo Id (run.ps1).
$TallerAppId = 'TallerPC.App'
try { [void][TallerPC.Dwm]::SetCurrentProcessExplicitAppUserModelID($TallerAppId) } catch {}
if (-not $script:Splash -and -not $Lanzado) { Show-Splash }

function Show-Error { param([string]$Texto)
    Close-Splash; Send-VentanaLista
    Write-TallerLog 'App' "ERROR: $Texto"
    [System.Windows.MessageBox]::Show($Texto, 'McKay System', 'OK', 'Error') | Out-Null
}

# --- Colores (diseño claro) ------------------------------------------------
$Pal = @{
    BG = '#EDF0F4'; SUR = '#F7F8FA'; SRF = '#FFFFFF'; INK = '#13161B'; MUTE = '#5B6370'; SOFT = '#8B93A0'
    LINE = '#E2E6EC'; LINE2 = '#EDF0F4'; HOV = '#E6E9EE'
    ACC = '#1D5BD6'; ACCH = '#1A50BD'; ACCT = '#EBF2FE'; ACCB = '#C7D8F8'
    OK = '#0B7A55'; OKT = '#E3F4EC'; WARN = '#9A5700'; WARNT = '#FDF0DC'; BAD = '#B4291F'; BADT = '#FCE8E6'; GRAYT = '#EEF0F3'
}
# Colores de los íconos de las listas. La regla de toda la app:
#   verde = bien o hecho · ámbar = revisar · rojo = problema · pizarra/gris = información
#   el azul queda solo para botones, links y lo seleccionado (nunca para decir si algo está bien o mal)
# Azul y Violeta quedaron como nombres viejos: hoy son el tono "información" (pizarra), sin violeta.
$Tonos = @{
    Azul  = @('#41506A', '#ECEFF4'); Verde = @('#0C8A6A', '#E1F3EE'); Violeta = @('#41506A', '#ECEFF4')
    Gris  = @('#5B6370', '#EEF0F3'); Rojo = @($Pal.BAD, $Pal.BADT); Ambar = @($Pal.WARN, $Pal.WARNT)
}
# Puntaje: 70 o más bien (verde), 50 a 69 regular (ámbar), menos de 50 mal (rojo). Igual que el informe.
function ColorValorApp { param([int]$v) if ($v -ge 70) { $Pal.OK } elseif ($v -ge 50) { $Pal.WARN } else { $Pal.BAD } }
function FondoDeColor { param([string]$c) if ($c -eq $Pal.OK) { $Pal.OKT } elseif ($c -eq $Pal.WARN) { $Pal.WARNT } elseif ($c -eq $Pal.BAD) { $Pal.BADT } else { $Pal.GRAYT } }
function Glifo { param([string]$Hex) [string][char][Convert]::ToInt32($Hex, 16) }   # glifo de Segoe Fluent Icons

# --- Menú lateral ---------------------------------------------------------
$Menu = @(
    @{ K = 'Inicio';        I = 'E80F'; T = 'Inicio' }
    @{ K = 'Mantenimiento'; I = 'E945'; T = 'Mantenimiento completo' }
    @{ K = 'Asistente';     I = 'E897'; T = '¿Qué le pasa a mi PC?' }
    @{ G = 'Revisar' }
    @{ K = 'Diag';          I = 'E95E'; T = 'Diagnóstico' }
    @{ K = 'Espacio';       I = 'E8B7'; T = 'Qué ocupa el disco' }
    @{ K = 'Rendimiento';   I = 'EC4A'; T = 'Rendimiento' }
    @{ K = 'Seguridad';     I = 'EA18'; T = 'Seguridad' }
    @{ K = 'Red';           I = 'E701'; T = 'Internet y red' }
    @{ G = 'Mantener' }
    @{ K = 'Actualizar';    I = 'E895'; T = 'Actualizar' }
    @{ K = 'Limpiar';       I = 'E74D'; T = 'Limpiar' }
    @{ K = 'Optimizar';     I = 'E9E9'; T = 'Optimizar' }
    @{ K = 'Desinstalar';   I = 'E7B8'; T = 'Desinstalar a fondo' }
    @{ G = 'Reparar' }
    @{ K = 'Reparar';       I = 'E90F'; T = 'Reparar Windows' }
    @{ K = 'Drivers';       I = 'EC7A'; T = 'Drivers' }
    @{ K = 'Historial';     I = 'E81C'; T = 'Historial de cambios' }
    @{ K = 'Ficha';         I = 'E8A5'; T = 'Ficha técnica' }
)
$NavTitulo = @{}; $NavIcono = @{}
foreach ($m in $Menu) { if ($m.K) { $NavTitulo[$m.K] = $m.T; $NavIcono[$m.K] = $m.I } }

$ModInfo = @{
    Actualizar = @{ T = 'Actualizar'; S = 'Actualizar.ps1'; D = 'Primero lo urgente: programas con fallas de seguridad conocidas o que ya no tienen soporte. Después, componentes que algún programa pidió y no están (Visual C++, .NET, WebView2: nada se instala por las dudas), versiones nuevas de tus programas con winget y firmas de Defender. Si una actualización te trae problemas, desde acá volvés a la versión anterior. Windows Update no se toca: de eso ya se encarga Windows.' }
    Desinstalar = @{ T = 'Desinstalar a fondo'; S = 'Desinstalar.ps1'; D = 'Elegís programas, revisás qué se va a quitar y recién ahí se aplica: primero su propio desinstalador y después los restos que deja (carpetas y configuración). Nada se borra directo: los restos van a una carpeta de respaldo por si algo hacía falta. Incluye apps de la Microsoft Store, juegos de Steam y programas sin desinstalador. Los drivers y componentes que usan Windows u otros programas quedan ocultos (se pueden mostrar con un botón).' }
    Limpiar    = @{ T = 'Limpiar'; S = 'Limpiar.ps1'; D = 'Solo cosas de Windows, de drivers y de programas: temporales, registros viejos, volcados de errores, drivers viejos que ya no se usan, restos de instaladores de NVIDIA y AMD, caché de navegadores y de apps instaladas (Discord, Teams, Steam, Battle.net, EA, Ubisoft, Riot, Xbox, Adobe...), espacio de puntos de restauración y restos de programas desinstalados (incluidos accesos directos rotos del menú Inicio). Tus archivos (Escritorio, Documentos, Descargas, Imágenes, Videos, Música y OneDrive) tienen un candado: nunca se tocan.' }
    Reparar    = @{ T = 'Reparar Windows'; S = 'Reparar.ps1'; D = 'Herramientas oficiales de Windows en orden: punto de restauración, DISM, SFC, revisión de disco, Windows Update, red y Tienda. El análisis marca solo lo que hace falta.' }
    Mantenimiento = @{ T = 'Mantenimiento completo'; S = 'Mantenimiento.ps1'; D = 'Analiza Seguridad, Limpiar, Actualizar, Drivers, Reparar Windows y Optimizar juntos (3 a 5 minutos) y te deja marcado solo lo recomendado. Revisás la lista, tocás Aplicar y se hace todo en orden, con punto de restauración antes de actualizar.' }
    Asistente  = @{ T = '¿Qué le pasa a mi PC?'; S = 'Asistente.ps1'; D = 'Marcá lo que le pasa a la PC. El asistente hace solo los chequeos de ese problema, te explica lo que encontró y te propone arreglos, de lo más simple a lo más profundo.' }
    Red        = @{ T = 'Internet y red'; S = 'Red.ps1'; D = 'Mide la velocidad, la estabilidad y la señal del Wi-Fi, compara servidores DNS y revisa si tu canal está saturado. Tarda 1 a 2 minutos; no uses internet mientras mide. Guarda cada medición para comparar.' }
    Ficha      = @{ T = 'Ficha técnica'; S = 'Ficha.ps1'; D = 'Una página para imprimir o mandar con todo el equipo: procesador, placa madre, cada memoria RAM (marca, modelo y ranura), placa de video, pantalla, red, discos (marca, modelo, salud, desgaste y horas de uso), batería con su historial, licencia de Windows y el último puntaje. Ideal para vender o comprar una PC usada.' }
    Rendimiento = @{ T = 'Rendimiento'; S = 'Rendimiento.ps1'; D = 'Prueba de velocidad del procesador, la memoria y el disco, comparada con valores típicos y con tus mediciones anteriores. Además busca lo que frena la PC. Tarda alrededor de un minuto; conviene tener el cargador enchufado y no usar la PC mientras mide.' }
    Seguridad  = @{ T = 'Seguridad'; S = 'Seguridad.ps1'; D = 'No hace análisis de virus (para eso está Windows Defender): revisa lo que Defender no te muestra. Las amenazas que encontró y los rastros que dejaron, programas de acceso remoto (AnyDesk, TeamViewer...) y cuentas de administrador que no son la tuya, carpetas compartidas y red, escondites típicos de virus (tareas, servicios, registro), navegador secuestrado, macros de Office y protecciones de Windows apagadas. Antes de cambiar algo guarda una copia.' }
    Optimizar  = @{ T = 'Optimizar'; S = 'Optimizar.ps1'; D = 'Programas y tareas programadas que arrancan solos, actualizadores que quedan corriendo de fondo, apps que siguen activas cerradas, apps que vienen con Windows y casi nadie usa, funciones de IA, Edge de fondo, publicidad, privacidad básica y efectos visuales. Cada ajuste se puede deshacer desde acá, y después de reiniciar ves el antes y después.' }
    Espacio    = @{ T = 'Qué ocupa el disco'; S = 'Espacio.ps1'; D = 'Elegís qué discos revisar y te muestra qué ocupa lugar, separado en: lo que se puede borrar, lo tuyo (videos, descargas, capturas), juegos y Windows. Lo seguro se borra desde acá y va a la papelera.' }
    Historial  = @{ T = 'Historial de cambios'; S = 'Historial.ps1'; D = 'Todo lo que cambió McKay System y se puede deshacer, del más nuevo al más viejo: ajustes de Optimizar, actualizaciones, restos de programas desinstalados, configuración que quitó Limpiar o Seguridad y drivers respaldados.' }
    Drivers    = @{ T = 'Drivers'; S = 'Drivers.ps1'; D = 'Dispositivos con problemas, drivers nuevos de Windows Update y links a la web de tu fabricante y de tu placa de video. Antes de instalar respalda todos tus drivers.' }
}
# Una línea bajo el título de cada módulo
$ModSub = @{
    Actualizar = 'Tus programas y Defender. Windows Update lo sigue manejando Windows.'
    Desinstalar = 'El desinstalador del programa y después sus restos, con respaldo.'
    Limpiar = 'Solo Windows, drivers y apps. Tus archivos nunca se tocan.'
    Reparar = 'Herramientas oficiales de Windows, de la más simple a la más profunda.'
    Mantenimiento = 'Analiza todo, deja marcado lo recomendado y lo aplica en orden.'
    Asistente = 'Marcá qué le pasa y revisa solo eso.'
    Red = 'Velocidad, estabilidad, Wi-Fi y servidores DNS.'
    Ficha = 'Todo el hardware (RAM, placa, discos, video) en una página.'
    Rendimiento = 'Velocidad real del procesador, la memoria y el disco.'
    Seguridad = 'Rastros de virus, acceso remoto, red y protecciones de Windows.'
    Optimizar = 'Arranque, segundo plano, publicidad y privacidad. Todo se puede deshacer.'
    Drivers = 'Dispositivos con problemas y drivers nuevos, con respaldo antes.'
    Historial = 'Lo que cambió la app, con su botón para volver atrás.'
    Espacio = 'Qué ocupa lugar en tus discos, y borrar desde acá lo que es seguro.'
}
# Descripción corta de la pantalla de inicio de cada módulo (el detalle va en los chips de "Qué revisa")
$ModCorto = @{
    Actualizar = 'Busca versiones nuevas de tus programas, los que tienen fallas de seguridad y los componentes que faltan. Si una actualización trae problemas, desde acá volvés a la anterior.'
    Desinstalar = 'Elegís programas y ves qué se va a quitar antes de hacerlo: primero su propio desinstalador y después los restos que deja, que van a una carpeta de respaldo.'
    Limpiar = 'Encuentra temporales, cachés y restos que Windows y los programas van acumulando. Tus archivos personales nunca se tocan.'
    Reparar = 'Usa las herramientas oficiales de Windows (DISM, SFC y la revisión de disco) y marca solo las que hacen falta.'
    Mantenimiento = 'Revisa todo junto en 3 a 5 minutos y deja marcado solo lo recomendado. Vos revisás la lista y aplicás.'
    Asistente = 'Marcá lo que le pasa a la PC y se revisa solo eso, con arreglos de lo más simple a lo más profundo.'
    Red = 'Mide la velocidad, la estabilidad y el Wi-Fi, y compara servidores DNS. Mientras mide, no uses internet.'
    Ficha = 'Arma una página con todo el hardware de la PC, lista para imprimir o mandar. Sirve para vender o comprar una PC usada.'
    Rendimiento = 'Mide la velocidad real del procesador, la memoria y el disco, y la compara con valores típicos y con tus mediciones anteriores.'
    Seguridad = 'Revisa lo que Defender no te muestra: rastros de virus, acceso remoto, cuentas, red y protecciones apagadas. No es un antivirus.'
    Optimizar = 'Encuentra lo que frena el arranque y lo que queda corriendo de fondo, más publicidad y privacidad. Cada cambio se puede deshacer.'
    Espacio = 'Te muestra qué ocupa lugar en tus discos, separado en lo que se puede borrar, lo que es tuyo, juegos y Windows. Lo seguro se borra desde acá mismo y va a la papelera.'
    Drivers = 'Busca dispositivos con problemas y drivers nuevos en Windows Update. Antes de instalar, respalda los tuyos.'
    Historial = 'Junta en una lista todo lo que cambió McKay System y se puede deshacer. Elegís qué volver atrás y vuelve a como estaba.'
}
# Nota de tranquilidad al pie del panel de detalle
$ModNota = @{
    Limpiar = 'Tus carpetas personales tienen candado: nunca se tocan.'
    Actualizar = 'Antes de instalar se crea un punto de restauración.'
    Optimizar = 'Cada cambio queda anotado y se puede deshacer.'
    Desinstalar = 'Los restos van a una carpeta de respaldo, no se borran.'
    Reparar = 'Antes de reparar se crea un punto de restauración.'
    Drivers = 'Antes de instalar se respaldan todos tus drivers.'
    Historial = 'Todo viene desmarcado: se deshace solo lo que elijas.'
    Mantenimiento = 'Se aplica en orden y con punto de restauración.'
    Espacio = 'Lo que borrás desde acá va a la papelera: si te arrepentís, lo recuperás.'
}
# Palabras para el buscador de arriba
$Claves = @{
    Inicio = 'resumen principal puntaje'
    Mantenimiento = 'todo completo un clic mantener mantenimiento general'
    Asistente = 'problema anda lenta lento se traba cuelga error falla ayuda no funciona no anda se calienta pantallazo azul sonido no se escucha bateria'
    Diag = 'diagnostico analizar revisar salud estado puntaje informe hardware disco ram bateria'
    Rendimiento = 'rendimiento velocidad lenta lento rapido procesador memoria ram disco ssd arranque benchmark'
    Seguridad = 'seguridad virus antivirus defender firewall malware hackeo extensiones proxy hosts extension archivos ocultas anydesk teamviewer acceso remoto estafa cuentas compartida smb dns ransomware macros navegador secuestrado'
    Red = 'internet red wifi wi-fi lento conexion velocidad ping dns señal router'
    Actualizar = 'actualizar actualizacion programas versiones winget visual c++ net webview defender inseguro'
    Limpiar = 'limpiar espacio disco lleno liberar temporales basura cache papelera drivers viejos juegos battle.net ea ubisoft riot xbox adobe premiere accesos directos rotos'
    Optimizar = 'optimizar arranque inicio programas que arrancan segundo plano publicidad privacidad telemetria efectos tareas programadas copilot recall inteligencia artificial ia edge'
    Desinstalar = 'desinstalar quitar borrar programa restos eliminar aplicacion'
    Reparar = 'reparar arreglar sfc dism chkdsk windows roto dañado'
    Drivers = 'drivers controladores dispositivos placa de video sonido bluetooth bios'
    Historial = 'historial cambios deshacer volver atras restaurar recuperar respaldo arrepenti me equivoque'
    Ficha = 'ficha tecnica especificaciones vender comprar equipo modelo imprimir'
    Espacio = 'espacio disco lleno que ocupa pesa pesado carpetas archivos grandes videos juegos documentos descargas grabaciones capturas'
}

# Ítem de las listas de los módulos (casilla con aviso de cambio para que WPF la actualice)
if (-not ('TallerPC.Item' -as [type])) {
    Add-Type -TypeDefinition @'
namespace TallerPC {
    public class Item : System.ComponentModel.INotifyPropertyChanged {
        public string Id { get; set; }
        public string Grupo { get; set; }
        public string Titulo { get; set; }
        public string Detalle { get; set; }
        public string Tamano { get; set; }
        public string Url { get; set; }
        public string VerCheck { get; set; }
        public string VerBoton { get; set; }
        public string TextoBoton { get; set; }
        public string Icono { get; set; }
        public string Tinta { get; set; }
        public string Fondo { get; set; }
        public object Imagen { get; set; }
        public double OrdenTam { get; set; }
        public long OrdenFecha { get; set; }
        public string Busca { get; set; }
        public bool Oculto { get; set; }
        private bool marcado;
        public bool Marcado {
            get { return marcado; }
            set { marcado = value; if (PropertyChanged != null) PropertyChanged(this, new System.ComponentModel.PropertyChangedEventArgs("Marcado")); }
        }
        public event System.ComponentModel.PropertyChangedEventHandler PropertyChanged;
    }
}
'@
}

# --- Menú lateral en XAML ---------------------------------------------------
$tplNav = '<RadioButton x:Name="nav@K" Tag="@K" Style="{StaticResource Nav}" GroupName="nav"><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="28"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions><TextBlock x:Name="ico@K" Style="{StaticResource Ico}" Text="&#x@I;" FontSize="15" Foreground="{{MUTE}}"/><TextBlock Grid.Column="1" Text="@T" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/><Border x:Name="bdgB@K" Grid.Column="2" Background="#E4E8EE" CornerRadius="9" Padding="7,1" VerticalAlignment="Center" Visibility="Collapsed"><TextBlock x:Name="bdg@K" FontSize="11" FontWeight="SemiBold" Foreground="{{MUTE}}"/></Border></Grid></RadioButton>'
$navXaml = foreach ($m in $Menu) {
    if ($m.G) { '<TextBlock Text="' + $m.G + '" Foreground="{{MUTE}}" FontSize="11.5" FontWeight="SemiBold" Margin="10,7,0,2"/>'; continue }
    $tplNav.Replace('@K', $m.K).Replace('@I', $m.I).Replace('@T', $m.T)
}

# --- Ventana (XAML) -------------------------------------------------------
$Xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="McKay System" Width="1240" Height="720" MinWidth="960" MinHeight="600"
        WindowStartupLocation="CenterScreen" Background="{{BG}}" Foreground="{{INK}}"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13.5" UseLayoutRounding="True">
  <WindowChrome.WindowChrome>
    <WindowChrome CaptionHeight="44" ResizeBorderThickness="6" GlassFrameThickness="0,0,0,1" CornerRadius="0" UseAeroCaptionButtons="False"/>
  </WindowChrome.WindowChrome>
  <Window.Resources>
    <Style x:Key="Ico" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="16"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style x:Key="H1" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe UI Variable Display, Segoe UI"/>
      <Setter Property="FontSize" Value="26"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
    </Style>
    <Style x:Key="H2" TargetType="TextBlock">
      <Setter Property="FontSize" Value="14.5"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
    </Style>
    <Style x:Key="Mute" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{{MUTE}}"/>
      <Setter Property="FontSize" Value="12.5"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>
    <Style x:Key="Etq" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{{MUTE}}"/>
      <Setter Property="FontSize" Value="11.5"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
    </Style>

    <!-- Tarjeta blanca con sombra suave (la sombra va aparte para que el texto quede nítido) -->
    <Style x:Key="Card" TargetType="ContentControl">
      <Setter Property="Padding" Value="18"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ContentControl">
            <Grid>
              <Border CornerRadius="12" Background="{{SRF}}" Margin="1,2,1,0">
                <Border.Effect><DropShadowEffect BlurRadius="12" ShadowDepth="1" Direction="270" Opacity="0.08" Color="#101828"/></Border.Effect>
              </Border>
              <Border CornerRadius="12" Background="{{SRF}}" BorderBrush="{{LINE}}" BorderThickness="1" Padding="{TemplateBinding Padding}">
                <ContentPresenter/>
              </Border>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Botones -->
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Background" Value="{{SRF}}"/>
      <Setter Property="Foreground" Value="{{INK}}"/>
      <Setter Property="BorderBrush" Value="#D6DBE2"/>
      <Setter Property="FontSize" Value="13.5"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="Height" Value="34"/>
      <Setter Property="Padding" Value="14,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="t_bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="7" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t_bd" Property="Background" Value="#F3F5F8"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="t_bd" Property="Background" Value="#E9EDF2"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="t_bd" Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="BtnSm" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Height" Value="30"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Padding" Value="12,0"/>
    </Style>
    <Style x:Key="BtnAcc" TargetType="Button">
      <Setter Property="Background" Value="{{ACC}}"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="FontSize" Value="13.5"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Height" Value="34"/>
      <Setter Property="Padding" Value="16,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="t_bd" Background="{TemplateBinding Background}" BorderBrush="{{ACCH}}" BorderThickness="1" CornerRadius="7" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t_bd" Property="Background" Value="{{ACCH}}"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="t_bd" Property="Background" Value="#17459F"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="t_bd" Property="Opacity" Value="0.45"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="BtnLink" TargetType="Button">
      <Setter Property="Foreground" Value="{{ACC}}"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="t_bd" Background="Transparent" CornerRadius="6" Padding="6,4">
              <ContentPresenter VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t_bd" Property="Background" Value="{{ACCT}}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Plano" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Foreground" Value="{{INK}}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="t_bd" Background="Transparent">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t_bd" Property="Opacity" Value="0.88"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Tile" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Foreground" Value="{{INK}}"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Grid>
              <Border CornerRadius="12" Background="{{SRF}}" Margin="1,2,1,0">
                <Border.Effect><DropShadowEffect BlurRadius="12" ShadowDepth="1" Direction="270" Opacity="0.08" Color="#101828"/></Border.Effect>
              </Border>
              <Border x:Name="t_tlsh" CornerRadius="12" Background="{{SRF}}" Margin="1,2,1,0" Visibility="Hidden">
                <Border.Effect><DropShadowEffect BlurRadius="18" ShadowDepth="3" Direction="270" Opacity="0.13" Color="#101828"/></Border.Effect>
              </Border>
              <Border x:Name="t_bd" CornerRadius="12" Background="{{SRF}}" BorderBrush="{{LINE}}" BorderThickness="1" Padding="14,12">
                <ContentPresenter HorizontalAlignment="Stretch"/>
              </Border>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t_bd" Property="BorderBrush" Value="{{ACCB}}"/><Setter TargetName="t_tlsh" Property="Visibility" Value="Visible"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Cap" TargetType="Button">
      <Setter Property="Width" Value="46"/>
      <Setter Property="Height" Value="44"/>
      <Setter Property="Foreground" Value="{{INK}}"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="t_bd" Background="Transparent">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t_bd" Property="Background" Value="#E1E5EB"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="t_bd" Property="Background" Value="#D5DAE1"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="CapCerrar" TargetType="Button">
      <Setter Property="Width" Value="46"/>
      <Setter Property="Height" Value="44"/>
      <Setter Property="Foreground" Value="{{INK}}"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="t_bd" Background="Transparent">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t_bd" Property="Background" Value="#C42B1C"/><Setter Property="Foreground" Value="#FFFFFF"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="t_bd" Property="Background" Value="#A82418"/><Setter Property="Foreground" Value="#FFFFFF"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Menú lateral -->
    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#2C323B"/>
      <Setter Property="FontSize" Value="13.5"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Grid Margin="0,0,0,1">
              <Border x:Name="t_sh" CornerRadius="7" Background="{{SRF}}" Visibility="Collapsed">
                <Border.Effect><DropShadowEffect BlurRadius="6" ShadowDepth="1" Direction="270" Opacity="0.10" Color="#101828"/></Border.Effect>
              </Border>
              <Border x:Name="t_bd" Background="Transparent" CornerRadius="7" Height="27" Padding="10,0">
                <ContentPresenter VerticalAlignment="Center"/>
              </Border>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t_bd" Property="Background" Value="{{HOV}}"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="t_bd" Property="Background" Value="{{SRF}}"/>
                <Setter TargetName="t_sh" Property="Visibility" Value="Visible"/>
                <Setter Property="FontWeight" Value="SemiBold"/>
                <Setter Property="Foreground" Value="{{INK}}"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Casillas y opciones -->
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="{{INK}}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Grid Width="18" Height="18" VerticalAlignment="Center">
                <Border x:Name="t_box" CornerRadius="5" Background="{{SRF}}" BorderBrush="#A5ADB9" BorderThickness="1"/>
                <Path x:Name="t_mark" Data="M4.2,9.2 L7.5,12.3 L13.8,5.6" Stroke="#FFFFFF" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" Visibility="Collapsed"/>
              </Grid>
              <ContentPresenter Margin="10,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t_box" Property="BorderBrush" Value="{{ACC}}"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="t_box" Property="Background" Value="{{ACC}}"/>
                <Setter TargetName="t_box" Property="BorderBrush" Value="{{ACC}}"/>
                <Setter TargetName="t_mark" Property="Visibility" Value="Visible"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="RadioButton">
      <Setter Property="Foreground" Value="{{INK}}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Margin" Value="0,4"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Grid Width="18" Height="18" VerticalAlignment="Center">
                <Ellipse x:Name="t_ring" Fill="{{SRF}}" Stroke="#A5ADB9" StrokeThickness="1"/>
                <Ellipse x:Name="t_dot" Width="8" Height="8" Fill="#FFFFFF" Visibility="Collapsed"/>
              </Grid>
              <ContentPresenter Margin="10,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t_ring" Property="Stroke" Value="{{ACC}}"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="t_ring" Property="Fill" Value="{{ACC}}"/>
                <Setter TargetName="t_ring" Property="Stroke" Value="{{ACC}}"/>
                <Setter TargetName="t_dot" Property="Visibility" Value="Visible"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ProgressBar">
      <Setter Property="Height" Value="6"/>
      <Setter Property="Foreground" Value="{{ACC}}"/>
      <Setter Property="Background" Value="#E9EDF2"/>
      <Setter Property="Maximum" Value="100"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ProgressBar">
            <Grid>
              <Border x:Name="PART_Track" Background="{TemplateBinding Background}" CornerRadius="3"/>
              <Border x:Name="PART_Indicator" Background="{TemplateBinding Foreground}" CornerRadius="3" HorizontalAlignment="Left"/>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Barras de desplazamiento finas -->
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="10"/>
      <Setter Property="MinWidth" Value="10"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True" Margin="2">
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb">
                      <Border x:Name="t_th" Background="#C3CAD4" CornerRadius="3"/>
                      <ControlTemplate.Triggers>
                        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t_th" Property="Background" Value="#9EA7B3"/></Trigger>
                      </ControlTemplate.Triggers>
                    </ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Width" Value="Auto"/>
          <Setter Property="MinWidth" Value="0"/>
          <Setter Property="Height" Value="10"/>
          <Setter Property="MinHeight" Value="10"/>
          <Setter Property="Template">
            <Setter.Value>
              <ControlTemplate TargetType="ScrollBar">
                <Track x:Name="PART_Track" IsDirectionReversed="False" Margin="2">
                  <Track.Thumb>
                    <Thumb>
                      <Thumb.Template>
                        <ControlTemplate TargetType="Thumb">
                          <Border Background="#C3CAD4" CornerRadius="3"/>
                        </ControlTemplate>
                      </Thumb.Template>
                    </Thumb>
                  </Track.Thumb>
                </Track>
              </ControlTemplate>
            </Setter.Value>
          </Setter>
        </Trigger>
      </Style.Triggers>
    </Style>

    <!-- Listas con filas redondeadas -->
    <Style x:Key="Lista" TargetType="ListBox">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="ScrollViewer.HorizontalScrollBarVisibility" Value="Disabled"/>
      <Setter Property="ItemContainerStyle">
        <Setter.Value>
          <Style TargetType="ListBoxItem">
            <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
              <Setter.Value>
                <ControlTemplate TargetType="ListBoxItem">
                  <Border x:Name="t_row" Background="Transparent" BorderBrush="Transparent" BorderThickness="1" CornerRadius="8" Margin="6,1" Padding="10,6">
                    <ContentPresenter/>
                  </Border>
                  <ControlTemplate.Triggers>
                    <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t_row" Property="Background" Value="#F4F6F9"/></Trigger>
                    <Trigger Property="IsSelected" Value="True">
                      <Setter TargetName="t_row" Property="Background" Value="{{ACCT}}"/>
                      <Setter TargetName="t_row" Property="BorderBrush" Value="{{ACCB}}"/>
                    </Trigger>
                  </ControlTemplate.Triggers>
                </ControlTemplate>
              </Setter.Value>
            </Setter>
          </Style>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Fila de "qué hacer" (Inicio y Diagnóstico) -->
    <DataTemplate x:Key="TplHallazgo">
      <Border BorderBrush="{{LINE2}}" BorderThickness="0,1,0,0" Padding="16,10">
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="46"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <Border Width="34" Height="34" CornerRadius="9" Background="{Binding Fondo}" HorizontalAlignment="Left" VerticalAlignment="Center">
            <TextBlock Text="{Binding Icono}" Foreground="{Binding Tinta}" Style="{StaticResource Ico}" HorizontalAlignment="Center"/>
          </Border>
          <StackPanel Grid.Column="1" VerticalAlignment="Center" Margin="0,0,12,0">
            <DockPanel LastChildFill="True">
              <Border DockPanel.Dock="Right" Background="{Binding Fondo}" CornerRadius="9" Padding="7,1" Margin="8,0,0,0" VerticalAlignment="Center">
                <TextBlock Text="{Binding Etiqueta}" Foreground="{Binding Tinta}" FontSize="11" FontWeight="SemiBold"/>
              </Border>
              <TextBlock Text="{Binding Componente}" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
            </DockPanel>
            <TextBlock Text="{Binding Detalle}" Foreground="{{MUTE}}" FontSize="12.5" TextTrimming="CharacterEllipsis" ToolTip="{Binding Detalle}"/>
          </StackPanel>
          <Button Grid.Column="2" Style="{StaticResource BtnSm}" Content="{Binding Boton}" Tag="{Binding Destino}" VerticalAlignment="Center"/>
        </Grid>
      </Border>
    </DataTemplate>
    <Style x:Key="TarjetaSintoma" TargetType="ToggleButton">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ToggleButton">
            <Grid>
              <Border x:Name="t_tsh" CornerRadius="12" Background="{{SRF}}" Margin="1,2,1,0" Visibility="Hidden">
                <Border.Effect><DropShadowEffect BlurRadius="16" ShadowDepth="2" Direction="270" Opacity="0.12" Color="#101828"/></Border.Effect>
              </Border>
              <Border x:Name="t_tb" Background="{{SRF}}" BorderBrush="{{LINE}}" BorderThickness="1" CornerRadius="12" Padding="12,10">
                <Grid>
                  <ContentPresenter/>
                  <Border x:Name="t_tchk" Width="20" Height="20" CornerRadius="10" Background="{{ACC}}" HorizontalAlignment="Right" VerticalAlignment="Top" Visibility="Collapsed">
                    <TextBlock Style="{StaticResource Ico}" Text="&#xE73E;" FontSize="11" Foreground="#FFFFFF" HorizontalAlignment="Center"/>
                  </Border>
                </Grid>
              </Border>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t_tb" Property="BorderBrush" Value="{{ACCB}}"/><Setter TargetName="t_tsh" Property="Visibility" Value="Visible"/></Trigger>
              <Trigger Property="IsChecked" Value="True"><Setter TargetName="t_tb" Property="BorderBrush" Value="{{ACC}}"/><Setter TargetName="t_tb" Property="Background" Value="{{ACCT}}"/><Setter TargetName="t_tchk" Property="Visibility" Value="Visible"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid x:Name="raiz">
    <Grid.RowDefinitions>
      <RowDefinition Height="44"/>
      <RowDefinition Height="*"/>
    </Grid.RowDefinitions>

    <!-- Barra de título propia: se arrastra desde cualquier parte libre -->
    <Grid Grid.Row="0">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="236"/>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="Auto"/>
      </Grid.ColumnDefinitions>
      <StackPanel Orientation="Horizontal" Margin="16,0,0,0" VerticalAlignment="Center">
        <Image x:Name="imgLogoBarra" Width="20" Height="20" RenderOptions.BitmapScalingMode="HighQuality"/>
        <TextBlock Text="McKay System" FontSize="12.5" FontWeight="SemiBold" Margin="9,0,0,0" VerticalAlignment="Center"/>
      </StackPanel>
      <Border Grid.Column="1" Width="420" Height="30" HorizontalAlignment="Center" Background="{{SRF}}" BorderBrush="{{LINE}}" BorderThickness="1" CornerRadius="7" WindowChrome.IsHitTestVisibleInChrome="True">
        <Grid Margin="10,0,8,0">
          <Grid.ColumnDefinitions><ColumnDefinition Width="22"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <TextBlock Style="{StaticResource Ico}" Text="&#xE721;" FontSize="13" Foreground="{{SOFT}}"/>
          <TextBlock x:Name="txtBuscarPh" Grid.Column="1" Text="Buscar o contar qué le pasa a tu PC" Foreground="{{SOFT}}" FontSize="13" VerticalAlignment="Center" IsHitTestVisible="False"/>
          <TextBox x:Name="txtBuscar" Grid.Column="1" Background="Transparent" BorderThickness="0" FontSize="13" VerticalAlignment="Center" Padding="0" Foreground="{{INK}}" CaretBrush="{{INK}}"/>
          <Border Grid.Column="2" BorderBrush="{{LINE}}" BorderThickness="1" CornerRadius="4" Padding="5,0" VerticalAlignment="Center" IsHitTestVisible="False">
            <TextBlock Text="Ctrl K" FontSize="11" Foreground="{{MUTE}}"/>
          </Border>
        </Grid>
      </Border>
      <Popup x:Name="popBuscar" Grid.Column="1" PlacementTarget="{Binding ElementName=txtBuscar}" Placement="Bottom" VerticalOffset="10" HorizontalOffset="-34" StaysOpen="False" AllowsTransparency="True">
        <Border Width="420" Background="{{SRF}}" BorderBrush="{{LINE}}" BorderThickness="1" CornerRadius="10" Padding="0,6" Margin="0,0,12,12">
          <Border.Effect><DropShadowEffect BlurRadius="18" ShadowDepth="3" Direction="270" Opacity="0.14" Color="#101828"/></Border.Effect>
          <ListBox x:Name="lstBuscar" Style="{StaticResource Lista}" MaxHeight="320">
            <ListBox.ItemTemplate>
              <DataTemplate>
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="34"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <TextBlock Text="{Binding Icono}" Style="{StaticResource Ico}" FontSize="15" Foreground="{{ACC}}"/>
                  <StackPanel Grid.Column="1">
                    <TextBlock Text="{Binding Titulo}" FontWeight="SemiBold"/>
                    <TextBlock Text="{Binding Sub}" Foreground="{{MUTE}}" FontSize="12" TextTrimming="CharacterEllipsis"/>
                  </StackPanel>
                </Grid>
              </DataTemplate>
            </ListBox.ItemTemplate>
          </ListBox>
        </Border>
      </Popup>
      <StackPanel Grid.Column="2" Orientation="Horizontal" WindowChrome.IsHitTestVisibleInChrome="True">
        <Button x:Name="btnAcerca" Style="{StaticResource Cap}" Width="40" ToolTip="Acerca de McKay System">
          <TextBlock Style="{StaticResource Ico}" Text="&#xE946;" FontSize="14" Foreground="{{MUTE}}"/>
        </Button>
        <Button x:Name="btnMin" Style="{StaticResource Cap}" ToolTip="Minimizar"><TextBlock Style="{StaticResource Ico}" Text="&#xE921;" FontSize="10"/></Button>
        <Button x:Name="btnMax" Style="{StaticResource Cap}" ToolTip="Maximizar"><TextBlock x:Name="txtMaxIco" Style="{StaticResource Ico}" Text="&#xE922;" FontSize="10"/></Button>
        <Button x:Name="btnCerrar" Style="{StaticResource CapCerrar}" ToolTip="Cerrar"><TextBlock Style="{StaticResource Ico}" Text="&#xE8BB;" FontSize="10"/></Button>
      </StackPanel>
    </Grid>

    <Grid Grid.Row="1">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="236"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>

      <!-- Menú lateral -->
      <ScrollViewer Grid.Column="0" VerticalScrollBarVisibility="Auto">
        <StackPanel Margin="10,0,10,10">
          <Button x:Name="btnEquipo" Style="{StaticResource Plano}" Margin="2,2,2,6" ToolTip="Ver la ficha técnica de esta PC">
            <Grid>
              <Border CornerRadius="10" Background="{{SRF}}" Margin="1,2,1,0">
                <Border.Effect><DropShadowEffect BlurRadius="8" ShadowDepth="1" Direction="270" Opacity="0.08" Color="#101828"/></Border.Effect>
              </Border>
              <Border CornerRadius="10" Background="{{SRF}}" BorderBrush="{{LINE}}" BorderThickness="1" Padding="10,8">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="42"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <Border Width="32" Height="32" CornerRadius="8" Background="#ECEFF4" HorizontalAlignment="Left">
                    <TextBlock x:Name="txtPcIco" Style="{StaticResource Ico}" Text="&#xE770;" FontSize="16" Foreground="#41506A" HorizontalAlignment="Center"/>
                  </Border>
                  <StackPanel Grid.Column="1" VerticalAlignment="Center">
                    <TextBlock x:Name="txtPcNombre" FontSize="13" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                    <TextBlock x:Name="txtPcModelo" FontSize="12" Foreground="{{MUTE}}" TextTrimming="CharacterEllipsis"/>
                  </StackPanel>
                  <TextBlock Grid.Column="2" Style="{StaticResource Ico}" Text="&#xE76C;" FontSize="10" Foreground="{{SOFT}}" VerticalAlignment="Center"/>
                </Grid>
              </Border>
            </Grid>
          </Button>
          {{NAV}}
        </StackPanel>
      </ScrollViewer>

      <!-- Contenido -->
      <Border Grid.Column="1" Background="{{SUR}}" CornerRadius="10,0,0,0" BorderBrush="{{LINE}}" BorderThickness="1,1,0,0">
        <Grid>

          <!-- ============ INICIO ============ -->
          <ScrollViewer x:Name="pgInicio" VerticalScrollBarVisibility="Auto">
            <StackPanel Margin="28,22,28,20">
              <Grid>
                <StackPanel>
                  <TextBlock x:Name="txtFechaHoy" Style="{StaticResource Mute}"/>
                  <TextBlock x:Name="txtSaludo" Style="{StaticResource H1}" Margin="0,1,0,0"/>
                </StackPanel>
                <Button x:Name="btnMantener" Style="{StaticResource BtnAcc}" HorizontalAlignment="Right" VerticalAlignment="Bottom">
                  <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ico}" Text="&#xE945;" FontSize="14" Margin="0,0,8,0"/><TextBlock Text="Mantenimiento completo"/></StackPanel>
                </Button>
              </Grid>

              <Border x:Name="bxAdmin" Background="{{GRAYT}}" CornerRadius="8" Padding="12,4,6,4" Margin="0,12,0,0" Visibility="Collapsed">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="22"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <TextBlock Style="{StaticResource Ico}" Text="&#xE72E;" FontSize="13" Foreground="{{MUTE}}" VerticalAlignment="Center"/>
                  <TextBlock Grid.Column="1" Foreground="{{MUTE}}" FontSize="12.5" TextTrimming="CharacterEllipsis" VerticalAlignment="Center" Text="Abierta sin permisos de administrador: Windows te los pide recién cuando aplicás algo."/>
                  <Button x:Name="btnReabrirAdmin" Grid.Column="2" Style="{StaticResource BtnLink}" Content="Abrir con permisos" Margin="8,0,0,0" VerticalAlignment="Center"/>
                </Grid>
              </Border>

              <Border x:Name="bxNuevaVer" Background="{{ACCT}}" BorderBrush="{{ACCB}}" BorderThickness="1" CornerRadius="10" Padding="14,10" Margin="0,14,0,0" Visibility="Collapsed">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="26"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <TextBlock Style="{StaticResource Ico}" Text="&#xE896;" FontSize="15" Foreground="{{ACC}}" VerticalAlignment="Center"/>
                  <TextBlock x:Name="txtNuevaVer" Grid.Column="1" Foreground="{{INK}}" FontSize="12.5" TextWrapping="Wrap" VerticalAlignment="Center"/>
                  <StackPanel Grid.Column="2" Orientation="Horizontal" Margin="12,0,0,0" VerticalAlignment="Center">
                    <Button x:Name="btnNuevaVerLuego" Style="{StaticResource Btn}" Content="Más tarde" Margin="0,0,8,0"/>
                    <Button x:Name="btnNuevaVerAct" Style="{StaticResource BtnAcc}" Content="Actualizar"/>
                  </StackPanel>
                </Grid>
              </Border>

              <Border x:Name="bxSugerencia" CornerRadius="12" Background="{{SRF}}" BorderBrush="{{OK}}" BorderThickness="2" Padding="16,12" Margin="0,14,0,0" Visibility="Collapsed">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <Border x:Name="bdSugIco" Width="38" Height="38" CornerRadius="10" Background="{{OKT}}" VerticalAlignment="Center">
                    <TextBlock x:Name="txtSugIco" Style="{StaticResource Ico}" FontSize="17" Foreground="{{OK}}" HorizontalAlignment="Center"/>
                  </Border>
                  <StackPanel Grid.Column="1" Margin="14,0,12,0" VerticalAlignment="Center">
                    <TextBlock x:Name="txtSugTit" FontSize="15" FontWeight="SemiBold" TextWrapping="Wrap"/>
                    <TextBlock x:Name="txtSugSub" Style="{StaticResource Mute}" TextWrapping="Wrap" Margin="0,2,0,0"/>
                  </StackPanel>
                  <Button x:Name="btnSugerencia" Grid.Column="2" Style="{StaticResource BtnAcc}" VerticalAlignment="Center"/>
                </Grid>
              </Border>

              <ContentControl x:Name="bxVacio" Style="{StaticResource Card}" Margin="0,16,0,0" Padding="24">
                <StackPanel>
                  <TextBlock Text="Todavía no analizaste esta PC" FontSize="19" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>
                  <TextBlock Style="{StaticResource Mute}" FontSize="13" Margin="0,6,0,16" Text="El diagnóstico revisa el hardware, Windows, los drivers, los discos y la seguridad, y te da un puntaje con lo que conviene hacer primero. Solo mira: no cambia nada."/>
                  <Button x:Name="btnAnalizarVacio" Style="{StaticResource BtnAcc}" Content="Hacer el primer diagnóstico" HorizontalAlignment="Left"/>
                </StackPanel>
              </ContentControl>

              <Grid x:Name="gdResumen" Margin="0,16,0,0" Visibility="Collapsed">
                <Grid.ColumnDefinitions>
                  <ColumnDefinition Width="*"/>
                  <ColumnDefinition Width="16"/>
                  <ColumnDefinition Width="292"/>
                </Grid.ColumnDefinitions>
                <StackPanel Grid.Column="0">
                  <ContentControl Style="{StaticResource Card}" Padding="20,16">
                    <Grid>
                      <Grid.ColumnDefinitions><ColumnDefinition Width="84"/><ColumnDefinition Width="170"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                      <Grid Width="84" Height="84">
                        <Ellipse Stroke="#E8EBF0" StrokeThickness="7"/>
                        <Path x:Name="arcInicio" StrokeThickness="7" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                        <TextBlock x:Name="txtScore" FontSize="23" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                      </Grid>
                      <StackPanel Grid.Column="1" Margin="18,0,12,0" VerticalAlignment="Center">
                        <TextBlock x:Name="txtScoreTit" FontSize="17" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" TextWrapping="Wrap"/>
                        <TextBlock x:Name="txtScoreSub" Style="{StaticResource Mute}" Margin="0,3,0,0"/>
                      </StackPanel>
                      <ItemsControl x:Name="lstCats" Grid.Column="2" VerticalAlignment="Center">
                        <ItemsControl.ItemTemplate>
                          <DataTemplate>
                            <Grid Margin="0,3">
                              <Grid.ColumnDefinitions><ColumnDefinition Width="86"/><ColumnDefinition Width="*"/><ColumnDefinition Width="30"/></Grid.ColumnDefinitions>
                              <TextBlock Text="{Binding Nombre}" FontSize="12.5" Foreground="{{MUTE}}"/>
                              <Grid Grid.Column="1" Height="5" VerticalAlignment="Center">
                                <Border Background="#E9EDF2" CornerRadius="2.5"/>
                                <Grid>
                                  <Grid.ColumnDefinitions><ColumnDefinition Width="{Binding Lleno}"/><ColumnDefinition Width="{Binding Vacio}"/></Grid.ColumnDefinitions>
                                  <Border Background="{Binding Color}" CornerRadius="2.5"/>
                                </Grid>
                              </Grid>
                              <TextBlock Grid.Column="2" Text="{Binding Valor}" FontSize="12.5" FontWeight="Medium" HorizontalAlignment="Right"/>
                            </Grid>
                          </DataTemplate>
                        </ItemsControl.ItemTemplate>
                      </ItemsControl>
                    </Grid>
                  </ContentControl>
                  <StackPanel x:Name="bxVivo" Margin="0,14,0,0">
                    <Grid>
                      <TextBlock Text="Ahora mismo" FontSize="14" FontWeight="SemiBold"/>
                      <TextBlock Text="Se actualiza cada 2 segundos" FontSize="12" Foreground="{{SOFT}}" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                    </Grid>
                    <UniformGrid Rows="1" Margin="0,8,-10,0">
                      <ContentControl x:Name="ccVivoCpu" Style="{StaticResource Card}" Padding="14,10" Margin="0,0,10,0">
                        <StackPanel>
                          <StackPanel Orientation="Horizontal">
                            <TextBlock Style="{StaticResource Ico}" Text="&#xE9D9;" FontSize="12" Foreground="{{MUTE}}" Margin="0,1,6,0"/>
                            <TextBlock Text="Procesador" FontSize="12" Foreground="{{MUTE}}"/>
                          </StackPanel>
                          <TextBlock x:Name="txtVivoCpu" Text="…" FontSize="19" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                            <Grid Height="5" Margin="0,7,0,0">
                              <Border Background="#E9EDF2" CornerRadius="2.5"/>
                              <Grid>
                                <Grid.ColumnDefinitions><ColumnDefinition x:Name="cVivoCpuA" Width="0*"/><ColumnDefinition x:Name="cVivoCpuB" Width="100*"/></Grid.ColumnDefinitions>
                                <Border x:Name="bdVivoCpu" Background="{{OK}}" CornerRadius="2.5"/>
                              </Grid>
                            </Grid>
                        </StackPanel>
                      </ContentControl>
                      <ContentControl x:Name="ccVivoRam" Style="{StaticResource Card}" Padding="14,10" Margin="0,0,10,0">
                        <StackPanel>
                          <StackPanel Orientation="Horizontal">
                            <TextBlock Style="{StaticResource Ico}" Text="&#xE964;" FontSize="12" Foreground="{{MUTE}}" Margin="0,1,6,0"/>
                            <TextBlock Text="Memoria RAM" FontSize="12" Foreground="{{MUTE}}"/>
                          </StackPanel>
                          <TextBlock x:Name="txtVivoRam" Text="…" FontSize="19" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                            <Grid Height="5" Margin="0,7,0,0">
                              <Border Background="#E9EDF2" CornerRadius="2.5"/>
                              <Grid>
                                <Grid.ColumnDefinitions><ColumnDefinition x:Name="cVivoRamA" Width="0*"/><ColumnDefinition x:Name="cVivoRamB" Width="100*"/></Grid.ColumnDefinitions>
                                <Border x:Name="bdVivoRam" Background="{{OK}}" CornerRadius="2.5"/>
                              </Grid>
                            </Grid>
                        </StackPanel>
                      </ContentControl>
                      <ContentControl x:Name="ccVivoRed" Style="{StaticResource Card}" Padding="14,10" Margin="0,0,10,0">
                        <StackPanel>
                          <StackPanel Orientation="Horizontal">
                            <TextBlock Style="{StaticResource Ico}" Text="&#xE701;" FontSize="12" Foreground="{{MUTE}}" Margin="0,1,6,0"/>
                            <TextBlock Text="Internet" FontSize="12" Foreground="{{MUTE}}"/>
                          </StackPanel>
                          <TextBlock x:Name="txtVivoRed" Text="…" FontSize="19" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                            <TextBlock x:Name="txtVivoRedSub" FontSize="11.5" Foreground="{{MUTE}}" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                        </StackPanel>
                      </ContentControl>
                      <ContentControl x:Name="ccVivoUp" Style="{StaticResource Card}" Padding="14,10" Margin="0,0,10,0">
                        <StackPanel>
                          <StackPanel Orientation="Horizontal">
                            <TextBlock Style="{StaticResource Ico}" Text="&#xE7E8;" FontSize="12" Foreground="{{MUTE}}" Margin="0,1,6,0"/>
                            <TextBlock Text="Encendida hace" FontSize="12" Foreground="{{MUTE}}"/>
                          </StackPanel>
                          <TextBlock x:Name="txtVivoUp" Text="…" FontSize="19" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                            <TextBlock x:Name="txtVivoUpSub" FontSize="11.5" Foreground="{{MUTE}}" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                        </StackPanel>
                      </ContentControl>
                      <ContentControl x:Name="ccVivoBat" Style="{StaticResource Card}" Padding="14,10" Margin="0,0,10,0">
                        <StackPanel>
                          <StackPanel Orientation="Horizontal">
                            <TextBlock Style="{StaticResource Ico}" Text="&#xE83F;" FontSize="12" Foreground="{{MUTE}}" Margin="0,1,6,0"/>
                            <TextBlock Text="Batería" FontSize="12" Foreground="{{MUTE}}"/>
                          </StackPanel>
                          <TextBlock x:Name="txtVivoBat" Text="…" FontSize="19" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                            <TextBlock x:Name="txtVivoBatSub" FontSize="11.5" Foreground="{{MUTE}}" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                        </StackPanel>
                      </ContentControl>
                    </UniformGrid>
                    <Border Background="{{SUR}}" BorderBrush="{{LINE}}" BorderThickness="1" CornerRadius="8" Padding="12,7" Margin="0,8,0,0">
                      <Grid>
                        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                        <TextBlock Style="{StaticResource Ico}" Text="&#xE9D2;" FontSize="12" Foreground="{{MUTE}}" Margin="0,1,8,0"/>
                        <TextBlock x:Name="txtTopProc" Grid.Column="1" FontSize="12.5" Foreground="{{MUTE}}" TextTrimming="CharacterEllipsis" Text="Viendo qué programas consumen más..."/>
                      </Grid>
                    </Border>
                  </StackPanel>
                  <ContentControl Style="{StaticResource Card}" Padding="0,0,0,4" Margin="0,14,0,0">
                    <StackPanel>
                      <Grid Margin="16,13,16,9">
                        <TextBlock Text="Qué hacer primero" Style="{StaticResource H2}"/>
                        <TextBlock Text="De lo más importante a lo menos" Style="{StaticResource Mute}" FontSize="12" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                      </Grid>
                      <TextBlock x:Name="txtTodoVacio" Style="{StaticResource Mute}" Margin="16,0,16,12" Visibility="Collapsed" Text="Nada pendiente: la PC está en orden."/>
                      <ItemsControl x:Name="lstTodo" ItemTemplate="{StaticResource TplHallazgo}"/>
                    </StackPanel>
                  </ContentControl>
                  <ContentControl Style="{StaticResource Card}" Padding="18,13,18,6" Margin="0,14,0,0">
                    <StackPanel>
                      <Grid>
                        <TextBlock Text="Cómo viene tu PC" Style="{StaticResource H2}"/>
                        <TextBlock x:Name="txtEvoDelta" Style="{StaticResource Mute}" FontSize="12" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                      </Grid>
                      <Canvas x:Name="cvEvo" Height="64" Margin="0,10,0,4" ClipToBounds="False" SnapsToDevicePixels="True"/>
                      <Grid x:Name="gdEvoEje" Margin="0,0,0,6">
                        <TextBlock x:Name="txtEvoDesde" FontSize="11" Foreground="{{SOFT}}"/>
                        <TextBlock x:Name="txtEvoHasta" FontSize="11" Foreground="{{SOFT}}" HorizontalAlignment="Right"/>
                      </Grid>
                      <TextBlock x:Name="txtHistVacio" Style="{StaticResource Mute}" Margin="0,0,0,8" Visibility="Collapsed" TextWrapping="Wrap" Text="Con el próximo diagnóstico vas a ver acá cómo cambia el puntaje."/>
                      <TextBlock x:Name="txtCambiosTit" Text="Qué cambió" FontSize="12" FontWeight="SemiBold" Foreground="{{MUTE}}" Margin="0,4,0,0" Visibility="Collapsed"/>
                      <ItemsControl x:Name="lstCambios" Margin="0,2,0,6">
                        <ItemsControl.ItemTemplate>
                          <DataTemplate>
                            <Grid Margin="0,3">
                              <Grid.ColumnDefinitions><ColumnDefinition Width="16"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                              <Ellipse Width="7" Height="7" Fill="{Binding Color}" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="0,6,0,0"/>
                              <StackPanel Grid.Column="1">
                                <TextBlock Text="{Binding Texto}" FontSize="12.5" TextWrapping="Wrap"/>
                                <TextBlock Text="{Binding Sub}" Visibility="{Binding SubVis}" FontSize="11.5" Foreground="{{MUTE}}" TextWrapping="Wrap"/>
                              </StackPanel>
                              <TextBlock Grid.Column="2" Text="{Binding Valor}" FontSize="12" Foreground="{Binding ColorValor}" Margin="8,0,0,0" VerticalAlignment="Top"/>
                            </Grid>
                          </DataTemplate>
                        </ItemsControl.ItemTemplate>
                      </ItemsControl>
                      <ItemsControl x:Name="lstHist">
                        <ItemsControl.ItemTemplate>
                          <DataTemplate>
                            <Border BorderBrush="{{LINE2}}" BorderThickness="0,1,0,0" Padding="0,7">
                              <Grid>
                                <Grid.ColumnDefinitions><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                                <Ellipse Width="7" Height="7" Fill="{Binding Color}" HorizontalAlignment="Left" VerticalAlignment="Center"/>
                                <StackPanel Grid.Column="1" VerticalAlignment="Center">
                                  <TextBlock Text="{Binding Titulo}" FontSize="13" FontWeight="Medium"/>
                                  <TextBlock Text="{Binding Fecha}" FontSize="12" Foreground="{{MUTE}}"/>
                                </StackPanel>
                                <Button Grid.Column="2" Style="{StaticResource BtnLink}" Content="Ver informe" Tag="{Binding Html}" VerticalAlignment="Center"/>
                              </Grid>
                            </Border>
                          </DataTemplate>
                        </ItemsControl.ItemTemplate>
                      </ItemsControl>
                    </StackPanel>
                  </ContentControl>
                </StackPanel>

                <StackPanel Grid.Column="2">
                  <ContentControl Style="{StaticResource Card}" Padding="18,15">
                    <StackPanel>
                      <Grid>
                        <TextBlock Text="Disco C:" Style="{StaticResource Mute}"/>
                        <TextBlock x:Name="txtDiscoTotal" Style="{StaticResource Mute}" HorizontalAlignment="Right"/>
                      </Grid>
                      <StackPanel Orientation="Horizontal" Margin="0,4,0,0">
                        <TextBlock x:Name="txtDiscoLibre" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>
                        <TextBlock Text=" libres" Style="{StaticResource Mute}" FontSize="13" VerticalAlignment="Bottom" Margin="4,0,0,5"/>
                      </StackPanel>
                      <Grid Height="7" Margin="0,10,0,0">
                        <Border Background="#E8EBF0" CornerRadius="3.5"/>
                        <Grid>
                          <Grid.ColumnDefinitions><ColumnDefinition x:Name="cDiscoA" Width="0*"/><ColumnDefinition x:Name="cDiscoB" Width="100*"/></Grid.ColumnDefinitions>
                          <Border Background="#BCC4CF" CornerRadius="3.5"/>
                        </Grid>
                      </Grid>
                      <TextBlock x:Name="txtDiscoSalud" FontSize="12" Foreground="{{MUTE}}" Margin="0,9,0,0" TextWrapping="Wrap" Visibility="Collapsed"/>
                      <Button x:Name="btnDiscoLimpiar" Style="{StaticResource BtnLink}" HorizontalAlignment="Left" Margin="-6,8,0,0">
                        <StackPanel Orientation="Horizontal"><TextBlock x:Name="txtDiscoLink" Text="Ver qué se puede limpiar"/><TextBlock Style="{StaticResource Ico}" Text="&#xE76C;" FontSize="11" Margin="6,1,0,0"/></StackPanel>
                      </Button>
                    </StackPanel>
                  </ContentControl>
                  <ContentControl Style="{StaticResource Card}" Padding="18,13,18,10" Margin="0,14,0,0">
                    <StackPanel>
                      <TextBlock Text="Protección" Style="{StaticResource H2}"/>
                      <ItemsControl x:Name="lstProteccion" Margin="0,5,0,0">
                        <ItemsControl.ItemTemplate>
                          <DataTemplate>
                            <Grid Margin="0,3">
                              <Grid.ColumnDefinitions><ColumnDefinition Width="16"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                              <Ellipse Width="7" Height="7" Fill="{Binding Color}" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="0,6,0,0"/>
                              <StackPanel Grid.Column="1">
                                <TextBlock Text="{Binding Texto}" FontSize="12.5" TextWrapping="Wrap"/>
                                <TextBlock Text="{Binding Sub}" Visibility="{Binding SubVis}" FontSize="11.5" Foreground="{{MUTE}}" TextWrapping="Wrap"/>
                              </StackPanel>
                              <TextBlock Grid.Column="2" Text="{Binding Valor}" FontSize="12" Foreground="{Binding ColorValor}" Margin="8,0,0,0" VerticalAlignment="Top"/>
                            </Grid>
                          </DataTemplate>
                        </ItemsControl.ItemTemplate>
                      </ItemsControl>
                      <Button x:Name="btnProteccion" Style="{StaticResource BtnLink}" HorizontalAlignment="Left" Margin="-6,4,0,0" Content="Ir a Seguridad" Visibility="Collapsed"/>
                    </StackPanel>
                  </ContentControl>
                  <ContentControl Style="{StaticResource Card}" Padding="18,13,18,10" Margin="0,14,0,0">
                    <StackPanel>
                      <TextBlock Text="Tu último mantenimiento" Style="{StaticResource H2}"/>
                      <ItemsControl x:Name="lstUltimos" Margin="0,5,0,0">
                        <ItemsControl.ItemTemplate>
                          <DataTemplate>
                            <Grid Margin="0,3">
                              <Grid.ColumnDefinitions><ColumnDefinition Width="16"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                              <Ellipse Width="7" Height="7" Fill="{Binding Color}" HorizontalAlignment="Left" VerticalAlignment="Top" Margin="0,6,0,0"/>
                              <StackPanel Grid.Column="1">
                                <TextBlock Text="{Binding Texto}" FontSize="12.5" TextWrapping="Wrap"/>
                                <TextBlock Text="{Binding Sub}" Visibility="{Binding SubVis}" FontSize="11.5" Foreground="{{MUTE}}" TextWrapping="Wrap"/>
                              </StackPanel>
                              <TextBlock Grid.Column="2" Text="{Binding Valor}" FontSize="12" Foreground="{Binding ColorValor}" Margin="8,0,0,0" VerticalAlignment="Top"/>
                            </Grid>
                          </DataTemplate>
                        </ItemsControl.ItemTemplate>
                      </ItemsControl>
                    </StackPanel>
                  </ContentControl>
                </StackPanel>
              </Grid>

            </StackPanel>
          </ScrollViewer>

          <!-- ============ DIAGNÓSTICO ============ -->
          <ScrollViewer x:Name="pgDiag" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
            <StackPanel Margin="28,20,28,20">
              <Grid>
                <StackPanel Margin="0,0,330,0">
                  <TextBlock Text="Diagnóstico" Style="{StaticResource H1}"/>
                  <TextBlock x:Name="txtDiagSub" Style="{StaticResource Mute}" Margin="0,1,0,0" Text="Revisa hardware, Windows, drivers, discos, batería y seguridad. Solo mira: no cambia nada."/>
                </StackPanel>
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Bottom">
                  <Button x:Name="btnDiagInforme" Style="{StaticResource Btn}" Margin="0,0,8,0">
                    <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ico}" Text="&#xE8A5;" FontSize="14" Margin="0,0,8,0"/><TextBlock Text="Ver informe"/></StackPanel>
                  </Button>
                  <Button x:Name="btnIniciar" Style="{StaticResource BtnAcc}">
                    <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ico}" Text="&#xE95E;" FontSize="14" Margin="0,0,8,0"/><TextBlock x:Name="txtIniciar" Text="Diagnosticar ahora"/></StackPanel>
                  </Button>
                </StackPanel>
              </Grid>

              <ContentControl x:Name="bxProgreso" Style="{StaticResource Card}" Margin="0,14,0,0" Padding="20,18" Visibility="Collapsed">
                <StackPanel>
                  <TextBlock Text="Diagnosticando tu PC" FontSize="19" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>
                  <TextBlock x:Name="txtPaso" Style="{StaticResource Mute}" Margin="0,3,0,0" Text="Preparando..."/>
                  <Grid Height="6" Margin="0,14,0,0">
                    <Border Background="#E9EDF2" CornerRadius="3"/>
                    <Grid>
                      <Grid.ColumnDefinitions><ColumnDefinition x:Name="cDiagA" Width="0*"/><ColumnDefinition x:Name="cDiagB" Width="100*"/></Grid.ColumnDefinitions>
                      <Border Background="{{ACC}}" CornerRadius="3"/>
                    </Grid>
                  </Grid>
                  <Grid Margin="0,10,0,0">
                    <Button x:Name="btnDiagLog" Style="{StaticResource BtnLink}" HorizontalAlignment="Left" Margin="-6,0,0,0">
                      <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ico}" Text="&#xE70D;" FontSize="11" Margin="0,1,6,0"/><TextBlock x:Name="txtDiagLogBtn" Text="Ver detalle técnico"/></StackPanel>
                    </Button>
                    <TextBlock x:Name="txtDiagTiempo" Style="{StaticResource Mute}" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                  </Grid>
                  <TextBox x:Name="txtLog" Margin="0,8,0,0" Height="200" IsReadOnly="True" FontFamily="Cascadia Mono, Consolas" FontSize="12" Visibility="Collapsed"
                           Background="{{SUR}}" Foreground="{{INK}}" BorderBrush="{{LINE}}" Padding="8"
                           VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" TextWrapping="NoWrap"/>
                </StackPanel>
              </ContentControl>

              <ContentControl x:Name="bxFin" Style="{StaticResource Card}" Margin="0,14,0,0" Padding="20,18" Visibility="Collapsed">
                <StackPanel>
                  <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition Width="62"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <Border x:Name="bdFinIco" Width="48" Height="48" CornerRadius="24" Background="{{OKT}}" HorizontalAlignment="Left">
                      <TextBlock x:Name="txtFinIco" Style="{StaticResource Ico}" Text="&#xE73E;" FontSize="20" Foreground="{{OK}}" HorizontalAlignment="Center"/>
                    </Border>
                    <StackPanel Grid.Column="1" VerticalAlignment="Center">
                      <TextBlock x:Name="txtFin" FontSize="19" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" TextWrapping="Wrap"/>
                      <TextBlock x:Name="txtFinSub" Style="{StaticResource Mute}" Margin="0,3,0,0"/>
                    </StackPanel>
                  </Grid>
                  <WrapPanel x:Name="wpFin" Margin="0,14,0,0">
                    <Button x:Name="btnVerInforme" Style="{StaticResource BtnAcc}" Content="Ver informe" Margin="0,0,8,0"/>
                    <Button x:Name="btnCopiarIA" Style="{StaticResource Btn}" Content="Copiar para una IA" Margin="0,0,8,0"/>
                    <Button x:Name="btnCarpeta" Style="{StaticResource Btn}" Content="Abrir carpeta de informes"/>
                  </WrapPanel>
                </StackPanel>
              </ContentControl>

              <ContentControl x:Name="bxDiagVacio" Style="{StaticResource Card}" Margin="0,14,0,0" Padding="24">
                <StackPanel>
                  <TextBlock Text="Todavía no hay diagnósticos" FontSize="17" FontWeight="SemiBold"/>
                  <TextBlock Style="{StaticResource Mute}" FontSize="13" Margin="0,4,0,0" Text="Tocá Diagnosticar ahora: tarda entre 5 y 8 minutos y podés seguir usando la PC."/>
                </StackPanel>
              </ContentControl>

              <StackPanel x:Name="gdDiagRes" Visibility="Collapsed">
                <Grid Margin="0,14,0,0">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="320"/><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <ContentControl Style="{StaticResource Card}" Padding="18,14">
                    <Grid>
                      <Grid.ColumnDefinitions><ColumnDefinition Width="92"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                      <Grid Width="92" Height="92">
                        <Ellipse Stroke="#E8EBF0" StrokeThickness="7"/>
                        <Path x:Name="arcDiag" StrokeThickness="7" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                        <TextBlock x:Name="txtDiagScore" FontSize="26" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                      </Grid>
                      <StackPanel Grid.Column="1" Margin="16,0,0,0" VerticalAlignment="Center">
                        <TextBlock x:Name="txtDiagTit" FontSize="16" FontWeight="SemiBold" TextWrapping="Wrap"/>
                        <TextBlock x:Name="txtDiagDelta" Style="{StaticResource Mute}"/>
                        <ItemsControl x:Name="lstHistBar" Margin="0,8,0,0" Height="48">
                          <ItemsControl.ItemsPanel>
                            <ItemsPanelTemplate><StackPanel Orientation="Horizontal"/></ItemsPanelTemplate>
                          </ItemsControl.ItemsPanel>
                          <ItemsControl.ItemTemplate>
                            <DataTemplate>
                              <StackPanel Margin="0,0,6,0" VerticalAlignment="Bottom">
                                <Border Background="{Binding Fondo}" CornerRadius="6" Padding="7,3" MinWidth="34">
                                  <TextBlock Text="{Binding Puntos}" FontSize="12" FontWeight="SemiBold" Foreground="{Binding Color}" HorizontalAlignment="Center"/>
                                </Border>
                                <TextBlock Text="{Binding Etiqueta}" FontSize="10.5" Foreground="{{MUTE}}" HorizontalAlignment="Center" Margin="0,3,0,0"/>
                              </StackPanel>
                            </DataTemplate>
                          </ItemsControl.ItemTemplate>
                        </ItemsControl>
                      </StackPanel>
                    </Grid>
                  </ContentControl>
                  <ItemsControl x:Name="lstDiagCats" Grid.Column="2">
                    <ItemsControl.ItemsPanel>
                      <ItemsPanelTemplate><UniformGrid Columns="2"/></ItemsPanelTemplate>
                    </ItemsControl.ItemsPanel>
                    <ItemsControl.ItemTemplate>
                      <DataTemplate>
                        <Border Background="{{SRF}}" BorderBrush="{{LINE}}" BorderThickness="1" CornerRadius="12" Padding="14,11" Margin="0,0,10,10">
                          <Grid>
                            <Grid.ColumnDefinitions><ColumnDefinition Width="44"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border Width="34" Height="34" CornerRadius="9" Background="{Binding Fondo}" HorizontalAlignment="Left">
                              <TextBlock Text="{Binding Icono}" Style="{StaticResource Ico}" Foreground="{Binding Tinta}" HorizontalAlignment="Center"/>
                            </Border>
                            <StackPanel Grid.Column="1" VerticalAlignment="Center" Margin="0,0,8,0">
                              <TextBlock Text="{Binding Nombre}" FontSize="13" Foreground="{{MUTE}}"/>
                              <Grid Height="5" Margin="0,6,0,0">
                                <Border Background="#E9EDF2" CornerRadius="2.5"/>
                                <Grid>
                                  <Grid.ColumnDefinitions><ColumnDefinition Width="{Binding Lleno}"/><ColumnDefinition Width="{Binding Vacio}"/></Grid.ColumnDefinitions>
                                  <Border Background="{Binding Color}" CornerRadius="2.5"/>
                                </Grid>
                              </Grid>
                            </StackPanel>
                            <TextBlock Grid.Column="2" Text="{Binding Valor}" FontSize="22" FontWeight="SemiBold" Foreground="{Binding Color}" VerticalAlignment="Center" FontFamily="Segoe UI Variable Display, Segoe UI"/>
                          </Grid>
                        </Border>
                      </DataTemplate>
                    </ItemsControl.ItemTemplate>
                  </ItemsControl>
                </Grid>
                <ContentControl Style="{StaticResource Card}" Padding="0,0,0,4" Margin="0,4,0,0">
                  <StackPanel>
                    <Grid Margin="16,13,16,9">
                      <TextBlock Text="Lo que encontró" Style="{StaticResource H2}"/>
                      <TextBlock x:Name="txtDiagCuenta" Style="{StaticResource Mute}" FontSize="12" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                    </Grid>
                    <ItemsControl x:Name="lstDiag" ItemTemplate="{StaticResource TplHallazgo}"/>
                  </StackPanel>
                </ContentControl>
              </StackPanel>

              <ContentControl Style="{StaticResource Card}" Margin="0,14,0,0" Padding="20,16">
                <StackPanel>
                  <TextBlock Text="Opciones del próximo diagnóstico" Style="{StaticResource H2}" Margin="0,0,0,8"/>
                  <RadioButton x:Name="rbNormal" GroupName="modo" IsChecked="True" Content="Normal: 5 a 8 minutos"/>
                  <RadioButton x:Name="rbCompleto" GroupName="modo" Content="Completo: 15 a 25 minutos (además verifica los archivos de Windows)"/>
                  <CheckBox x:Name="chkAnon" IsChecked="True" Margin="0,10,0,0" Content="Ocultar datos personales en el informe (usuario, nombre del equipo, números de serie)"/>
                  <Border Height="1" Background="{{LINE2}}" Margin="0,14"/>
                  <Grid>
                    <StackPanel Margin="0,0,200,0">
                      <TextBlock Text="Pruebas manuales" FontWeight="SemiBold"/>
                      <TextBlock x:Name="txtManual" Style="{StaticResource Mute}" Margin="0,2,0,0"/>
                    </StackPanel>
                    <Button x:Name="btnManual" Style="{StaticResource Btn}" Content="Hacer pruebas manuales" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                  </Grid>
                </StackPanel>
              </ContentControl>
            </StackPanel>
          </ScrollViewer>

          <!-- ============ MÓDULO (todos los demás) ============ -->
          <Grid x:Name="pgModulo" Visibility="Collapsed">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="*"/>
              <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <Grid Grid.Column="0" Margin="24,20,24,0">
              <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="*"/>
                <RowDefinition Height="Auto"/>
              </Grid.RowDefinitions>

              <Grid Grid.Row="0">
                <StackPanel Margin="0,0,190,0">
                  <TextBlock x:Name="txtModTit" Style="{StaticResource H1}" TextTrimming="CharacterEllipsis"/>
                  <StackPanel Orientation="Horizontal" Margin="0,1,0,0">
                    <TextBlock Style="{StaticResource Ico}" Text="&#xE72E;" FontSize="12" Foreground="{{MUTE}}" Margin="0,0,6,0"/>
                    <TextBlock x:Name="txtModSub" Style="{StaticResource Mute}" TextWrapping="NoWrap" TextTrimming="CharacterEllipsis"/>
                  </StackPanel>
                </StackPanel>
                <Button x:Name="btnModAnalizar" Style="{StaticResource Btn}" HorizontalAlignment="Right" VerticalAlignment="Bottom">
                  <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ico}" Text="&#xE72C;" FontSize="13" Margin="0,0,8,0"/><TextBlock x:Name="txtModAnalizar" Text="Analizar"/></StackPanel>
                </Button>
              </Grid>

              <StackPanel Grid.Row="1">
                <ContentControl x:Name="bxModInicio" Style="{StaticResource Card}" Margin="0,16,0,0" Padding="22,20">
                  <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition Width="62"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <Border Width="46" Height="46" CornerRadius="12" Background="{{ACCT}}" HorizontalAlignment="Left" VerticalAlignment="Top">
                      <TextBlock x:Name="txtModIniIco" Style="{StaticResource Ico}" FontSize="20" Foreground="{{ACC}}" HorizontalAlignment="Center"/>
                    </Border>
                    <StackPanel Grid.Column="1">
                      <TextBlock Text="Primero, un análisis" FontSize="17" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>
                      <TextBlock x:Name="txtModDesc" Style="{StaticResource Mute}" FontSize="13" Margin="0,4,0,0" LineHeight="19"/>
                      <TextBlock x:Name="txtModRevisaEtq" Text="Qué revisa" Style="{StaticResource Etq}" Margin="0,14,0,6"/>
                      <ItemsControl x:Name="lstModRevisa">
                        <ItemsControl.ItemsPanel><ItemsPanelTemplate><WrapPanel/></ItemsPanelTemplate></ItemsControl.ItemsPanel>
                        <ItemsControl.ItemTemplate>
                          <DataTemplate>
                            <Border Background="{{SUR}}" BorderBrush="{{LINE}}" BorderThickness="1" CornerRadius="15" Padding="10,5" Margin="0,0,8,8">
                              <StackPanel Orientation="Horizontal">
                                <TextBlock Text="{Binding Ico}" Style="{StaticResource Ico}" FontSize="13" Foreground="{{ACC}}" Margin="0,0,7,0"/>
                                <TextBlock Text="{Binding T}" FontSize="12.5"/>
                              </StackPanel>
                            </Border>
                          </DataTemplate>
                        </ItemsControl.ItemTemplate>
                      </ItemsControl>
                      <WrapPanel Margin="0,4,0,0">
                        <StackPanel Orientation="Horizontal" Margin="0,0,18,4">
                          <TextBlock Style="{StaticResource Ico}" Text="&#xE916;" FontSize="12" Foreground="{{MUTE}}" Margin="0,0,6,0"/>
                          <TextBlock x:Name="txtModDura" Style="{StaticResource Mute}"/>
                        </StackPanel>
                        <StackPanel Orientation="Horizontal" Margin="0,0,0,4">
                          <TextBlock Style="{StaticResource Ico}" Text="&#xE81C;" FontSize="12" Foreground="{{MUTE}}" Margin="0,0,6,0"/>
                          <TextBlock x:Name="txtModUltima" Style="{StaticResource Mute}"/>
                        </StackPanel>
                      </WrapPanel>
                      <TextBlock Style="{StaticResource Mute}" Margin="0,8,0,14" Text="El análisis solo mira: no cambia nada hasta que vos elijas y apliques."/>
                      <Button x:Name="btnModEmpezar" Style="{StaticResource BtnAcc}" HorizontalAlignment="Left" Content="Analizar ahora"/>
                    </StackPanel>
                  </Grid>
                </ContentControl>

                <ContentControl x:Name="bxModResumen" Style="{StaticResource Card}" Margin="0,14,0,0" Padding="18,13" Visibility="Collapsed">
                  <Grid>
                    <StackPanel>
                      <TextBlock x:Name="txtModResLbl" Style="{StaticResource Mute}"/>
                      <TextBlock x:Name="txtModResNum" FontSize="28" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>
                    </StackPanel>
                    <TextBlock x:Name="txtModResSub" Style="{StaticResource Mute}" HorizontalAlignment="Right" VerticalAlignment="Bottom" TextAlignment="Right" MaxWidth="330" Margin="0,0,0,4"/>
                  </Grid>
                </ContentControl>

                <ItemsControl x:Name="lstTablero" Margin="0,14,-10,0" Visibility="Collapsed">
                  <ItemsControl.ItemsPanel><ItemsPanelTemplate><UniformGrid Rows="1"/></ItemsPanelTemplate></ItemsControl.ItemsPanel>
                  <ItemsControl.ItemTemplate>
                    <DataTemplate>
                      <ContentControl Style="{StaticResource Card}" Padding="16,12" Margin="0,0,10,0" ToolTip="{Binding Det}" ToolTipService.ShowDuration="30000">
                        <StackPanel>
                          <StackPanel Orientation="Horizontal">
                            <TextBlock Text="{Binding Ico}" Style="{StaticResource Ico}" FontSize="13" Foreground="{{ACC}}" Margin="0,0,7,0"/>
                            <TextBlock Text="{Binding Etiqueta}" FontSize="12" Foreground="{{MUTE}}" TextTrimming="CharacterEllipsis"/>
                          </StackPanel>
                          <TextBlock Text="{Binding Valor}" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" Margin="0,4,0,0" TextTrimming="CharacterEllipsis"/>
                          <TextBlock Text="{Binding Sub}" FontSize="11.5" Foreground="{Binding Color}" TextWrapping="Wrap" Margin="0,2,0,0"/>
                        </StackPanel>
                      </ContentControl>
                    </DataTemplate>
                  </ItemsControl.ItemTemplate>
                </ItemsControl>

                <ContentControl x:Name="bxModProg" Style="{StaticResource Card}" Margin="0,16,0,0" Padding="20,18" Visibility="Collapsed">
                  <StackPanel>
                    <Grid>
                      <StackPanel Margin="0,0,110,0">
                        <TextBlock x:Name="txtModProgTit" FontSize="19" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>
                        <TextBlock x:Name="txtModPaso" Style="{StaticResource Mute}" Margin="0,3,0,0"/>
                      </StackPanel>
                      <Button x:Name="btnModCancelar" Style="{StaticResource Btn}" Content="Cancelar" HorizontalAlignment="Right" VerticalAlignment="Center"/>
                    </Grid>
                    <Grid Height="6" Margin="0,16,0,0">
                      <Border Background="#E9EDF2" CornerRadius="3"/>
                      <Grid>
                        <Grid.ColumnDefinitions><ColumnDefinition x:Name="cModA" Width="0*"/><ColumnDefinition x:Name="cModB" Width="100*"/></Grid.ColumnDefinitions>
                        <Border Background="{{ACC}}" CornerRadius="3"/>
                      </Grid>
                    </Grid>
                    <TextBlock x:Name="txtModTiempo" Style="{StaticResource Mute}" Margin="0,8,0,0"/>
                  </StackPanel>
                </ContentControl>

                <ContentControl x:Name="bxModFin" Style="{StaticResource Card}" Margin="0,16,0,0" Padding="20,18" Visibility="Collapsed">
                  <StackPanel>
                    <Grid>
                      <Grid.ColumnDefinitions><ColumnDefinition Width="62"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                      <Border x:Name="bdModFinIco" Width="48" Height="48" CornerRadius="24" Background="{{OKT}}" HorizontalAlignment="Left" VerticalAlignment="Top">
                        <TextBlock x:Name="txtModFinIco" Style="{StaticResource Ico}" Text="&#xE73E;" FontSize="20" Foreground="{{OK}}" HorizontalAlignment="Center"/>
                      </Border>
                      <StackPanel Grid.Column="1">
                        <TextBlock x:Name="txtModFin" FontSize="19" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" TextWrapping="Wrap"/>
                        <TextBlock x:Name="txtModFinSub" Style="{StaticResource Mute}" FontSize="13" Margin="0,4,0,0" LineHeight="19"/>
                      </StackPanel>
                    </Grid>
                    <WrapPanel Margin="62,16,0,0">
                      <Button x:Name="btnModReiniciar" Style="{StaticResource BtnAcc}" Content="Reiniciar ahora" Margin="0,0,8,8" Visibility="Collapsed"/>
                      <Button x:Name="btnModOtra" Style="{StaticResource Btn}" Content="Analizar de nuevo" Margin="0,0,8,8"/>
                      <Button x:Name="btnModInicio" Style="{StaticResource Btn}" Content="Volver al inicio" Margin="0,0,8,8"/>
                      <Button x:Name="btnModDiag" Style="{StaticResource Btn}" Content="Diagnosticar para comparar" Margin="0,0,8,8"/>
                    </WrapPanel>
                  </StackPanel>
                </ContentControl>

                <Button x:Name="btnModLog" Style="{StaticResource BtnLink}" HorizontalAlignment="Left" Margin="-6,10,0,0" Visibility="Collapsed">
                  <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ico}" Text="&#xE70D;" FontSize="11" Margin="0,1,6,0"/><TextBlock x:Name="txtModLogBtn" Text="Ver detalle técnico"/></StackPanel>
                </Button>
                <TextBox x:Name="txtModLog" Margin="0,6,0,0" Height="200" IsReadOnly="True" FontFamily="Cascadia Mono, Consolas" FontSize="12" Visibility="Collapsed"
                         Background="{{SRF}}" Foreground="{{INK}}" BorderBrush="{{LINE}}" Padding="8"
                         VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" TextWrapping="NoWrap"/>
              </StackPanel>

              <ScrollViewer x:Name="bxModTiles" Grid.Row="2" Margin="0,12,0,0" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
                <ItemsControl x:Name="lstTiles" VerticalAlignment="Top">
                  <ItemsControl.ItemsPanel><ItemsPanelTemplate><UniformGrid Columns="3"/></ItemsPanelTemplate></ItemsControl.ItemsPanel>
                  <ItemsControl.ItemTemplate>
                    <DataTemplate>
                      <ToggleButton IsChecked="{Binding Marcado, Mode=TwoWay}" Style="{StaticResource TarjetaSintoma}" Margin="0,0,10,10" Height="108" ToolTip="{Binding Detalle}">
                        <Grid VerticalAlignment="Center" Margin="4,0,0,0">
                          <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                          <Border Width="38" Height="38" CornerRadius="10" Background="{Binding Fondo}" VerticalAlignment="Center">
                            <TextBlock Text="{Binding Icono}" Style="{StaticResource Ico}" FontSize="17" Foreground="{Binding Tinta}" HorizontalAlignment="Center"/>
                          </Border>
                          <StackPanel Grid.Column="1" Margin="12,0,22,0" VerticalAlignment="Center">
                            <TextBlock Text="{Binding Titulo}" FontWeight="SemiBold" FontSize="14" TextWrapping="Wrap"/>
                            <TextBlock Text="{Binding Detalle}" Foreground="{{MUTE}}" FontSize="12" TextWrapping="Wrap" TextTrimming="CharacterEllipsis" MaxHeight="34" Margin="0,2,0,0"/>
                          </StackPanel>
                        </Grid>
                      </ToggleButton>
                    </DataTemplate>
                  </ItemsControl.ItemTemplate>
                </ItemsControl>
              </ScrollViewer>

              <ContentControl x:Name="bxModLista" Grid.Row="2" Style="{StaticResource Card}" Margin="0,12,0,0" Padding="0,4" Visibility="Collapsed">
                <Grid>
                <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
                <StackPanel x:Name="bxEspacio" Margin="14,10,14,6" Visibility="Collapsed">
                  <WrapPanel x:Name="wpEspDiscos" Margin="0,0,0,8" Visibility="Collapsed"/>
                  <StackPanel x:Name="spEspBarras"/>
                  <WrapPanel Margin="0,6,0,0">
                    <StackPanel Orientation="Horizontal" Margin="0,0,14,0"><Ellipse Width="8" Height="8" Fill="#0C8A6A" VerticalAlignment="Center" Margin="0,0,5,0"/><TextBlock Text="Se puede borrar" FontSize="11.5" Foreground="{{MUTE}}"/></StackPanel>
                    <StackPanel Orientation="Horizontal" Margin="0,0,14,0"><Ellipse Width="8" Height="8" Fill="#D98A1C" VerticalAlignment="Center" Margin="0,0,5,0"/><TextBlock Text="Tuyo" FontSize="11.5" Foreground="{{MUTE}}"/></StackPanel>
                    <StackPanel Orientation="Horizontal" Margin="0,0,14,0"><Ellipse Width="8" Height="8" Fill="#8A96AD" VerticalAlignment="Center" Margin="0,0,5,0"/><TextBlock Text="Juegos" FontSize="11.5" Foreground="{{MUTE}}"/></StackPanel>
                    <StackPanel Orientation="Horizontal" Margin="0,0,14,0"><Ellipse Width="8" Height="8" Fill="#4A5568" VerticalAlignment="Center" Margin="0,0,5,0"/><TextBlock Text="Windows y programas" FontSize="11.5" Foreground="{{MUTE}}"/></StackPanel>
                    <StackPanel Orientation="Horizontal" Margin="0,0,14,0"><Ellipse Width="8" Height="8" Fill="#C3CAD5" VerticalAlignment="Center" Margin="0,0,5,0"/><TextBlock Text="Otros" FontSize="11.5" Foreground="{{MUTE}}"/></StackPanel>
                    <StackPanel Orientation="Horizontal"><Ellipse Width="8" Height="8" Stroke="#C3CAD5" StrokeThickness="1" VerticalAlignment="Center" Margin="0,0,5,0"/><TextBlock Text="Libre" FontSize="11.5" Foreground="{{MUTE}}"/></StackPanel>
                  </WrapPanel>
                  <UniformGrid Columns="4" Margin="0,10,-8,0">
                    <Button x:Name="btnEspSobra" Style="{StaticResource Plano}" Tag="sobra" Margin="0,0,8,0">
                      <Border x:Name="bdEspSobra" CornerRadius="10" Background="{{SUR}}" BorderBrush="{{LINE}}" BorderThickness="1" Padding="12,8">
                        <StackPanel>
                          <StackPanel Orientation="Horizontal">
                            <Ellipse Width="8" Height="8" Fill="#0C8A6A" VerticalAlignment="Center" Margin="0,0,6,0"/>
                            <TextBlock Text="Se puede borrar" FontSize="12" Foreground="{{MUTE}}"/>
                          </StackPanel>
                          <TextBlock x:Name="txtEspSobra" FontSize="20" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" Margin="0,1,0,0"/>
                          <TextBlock Text="lo marcás y se borra" FontSize="11.5" Foreground="{{SOFT}}" TextTrimming="CharacterEllipsis"/>
                        </StackPanel>
                      </Border>
                    </Button>
                    <Button x:Name="btnEspTuyo" Style="{StaticResource Plano}" Tag="tuyo" Margin="0,0,8,0">
                      <Border x:Name="bdEspTuyo" CornerRadius="10" Background="{{SUR}}" BorderBrush="{{LINE}}" BorderThickness="1" Padding="12,8">
                        <StackPanel>
                          <StackPanel Orientation="Horizontal">
                            <Ellipse Width="8" Height="8" Fill="#D98A1C" VerticalAlignment="Center" Margin="0,0,6,0"/>
                            <TextBlock Text="Revisalo vos" FontSize="12" Foreground="{{MUTE}}"/>
                          </StackPanel>
                          <TextBlock x:Name="txtEspTuyo" FontSize="20" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" Margin="0,1,0,0"/>
                          <TextBlock Text="videos, descargas, capturas" FontSize="11.5" Foreground="{{SOFT}}" TextTrimming="CharacterEllipsis"/>
                        </StackPanel>
                      </Border>
                    </Button>
                    <Button x:Name="btnEspJuegos" Style="{StaticResource Plano}" Tag="juegos" Margin="0,0,8,0">
                      <Border x:Name="bdEspJuegos" CornerRadius="10" Background="{{SUR}}" BorderBrush="{{LINE}}" BorderThickness="1" Padding="12,8">
                        <StackPanel>
                          <StackPanel Orientation="Horizontal">
                            <Ellipse Width="8" Height="8" Fill="#8A96AD" VerticalAlignment="Center" Margin="0,0,6,0"/>
                            <TextBlock Text="Juegos" FontSize="12" Foreground="{{MUTE}}"/>
                          </StackPanel>
                          <TextBlock x:Name="txtEspJuegos" FontSize="20" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" Margin="0,1,0,0"/>
                          <TextBlock Text="se quitan desde su launcher" FontSize="11.5" Foreground="{{SOFT}}" TextTrimming="CharacterEllipsis"/>
                        </StackPanel>
                      </Border>
                    </Button>
                    <Button x:Name="btnEspWindows" Style="{StaticResource Plano}" Tag="detalle" Margin="0,0,8,0">
                      <Border x:Name="bdEspWindows" CornerRadius="10" Background="{{SUR}}" BorderBrush="{{LINE}}" BorderThickness="1" Padding="12,8">
                        <StackPanel>
                          <StackPanel Orientation="Horizontal">
                            <Ellipse Width="8" Height="8" Fill="#4A5568" VerticalAlignment="Center" Margin="0,0,6,0"/>
                            <TextBlock Text="Windows y programas" FontSize="12" Foreground="{{MUTE}}"/>
                          </StackPanel>
                          <TextBlock x:Name="txtEspWindows" FontSize="20" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" Margin="0,1,0,0"/>
                          <TextBlock Text="no se toca · más detalle" FontSize="11.5" Foreground="{{SOFT}}" TextTrimming="CharacterEllipsis"/>
                        </StackPanel>
                      </Border>
                    </Button>
                  </UniformGrid>
                  <TextBlock x:Name="txtEspTab" FontSize="12" Foreground="{{MUTE}}" Margin="2,10,0,0" TextWrapping="Wrap"/>
                </StackPanel>
                <Grid x:Name="bxModFiltro" Margin="14,8,14,6" Visibility="Collapsed">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                  <Grid Width="300" HorizontalAlignment="Left" Margin="0,0,12,0">
                    <TextBox x:Name="txtModFiltro" Height="32" Padding="30,6,8,0" FontSize="13" BorderBrush="{{LINE}}" Background="{{SUR}}" VerticalContentAlignment="Top"/>
                    <TextBlock Style="{StaticResource Ico}" Text="&#xE721;" FontSize="13" Foreground="{{MUTE}}" Margin="10,0,0,0" HorizontalAlignment="Left" IsHitTestVisible="False"/>
                    <TextBlock x:Name="txtModFiltroPh" Text="Buscar un programa" Foreground="{{SOFT}}" FontSize="13" Margin="31,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
                  </Grid>
                  <StackPanel Grid.Row="1" Grid.ColumnSpan="2" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,6,0,0" HorizontalAlignment="Left">
                    <TextBlock Text="Mostrar:" Style="{StaticResource Mute}" VerticalAlignment="Center" Margin="0,0,4,0"/>
                    <Button x:Name="btnTipoTodos" Style="{StaticResource BtnLink}" Content="Todos" Tag="todos"/>
                    <Button x:Name="btnTipoProg" Style="{StaticResource BtnLink}" Content="Programas" Tag="prog"/>
                    <Button x:Name="btnTipoStore" Style="{StaticResource BtnLink}" Content="Apps de la Store" Tag="app"/>
                  </StackPanel>
                  <Button x:Name="btnVerOcultos" Grid.Row="1" Grid.ColumnSpan="2" Style="{StaticResource BtnLink}" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,6,0,0" Content="Mostrar también los ocultos"/>
                  <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                    <TextBlock Text="Ordenar:" Style="{StaticResource Mute}" VerticalAlignment="Center" Margin="0,0,4,0"/>
                    <Button x:Name="btnOrdAz" Style="{StaticResource BtnLink}" Content="A-Z" Tag="az"/>
                    <Button x:Name="btnOrdTam" Style="{StaticResource BtnLink}" Content="Más pesados" Tag="tam"/>
                    <Button x:Name="btnOrdNuevo" Style="{StaticResource BtnLink}" Content="Más nuevos" Tag="nuevo"/>
                    <Button x:Name="btnOrdViejo" Style="{StaticResource BtnLink}" Content="Más viejos" Tag="viejo"/>
                  </StackPanel>
                </Grid>
                <ListBox x:Name="lstMod" Grid.Row="1" Style="{StaticResource Lista}">
                  <ListBox.GroupStyle>
                    <GroupStyle>
                      <GroupStyle.HeaderTemplate>
                        <DataTemplate>
                          <TextBlock Text="{Binding Name}" FontSize="11.5" FontWeight="SemiBold" Foreground="{{MUTE}}" Margin="16,10,0,3"/>
                        </DataTemplate>
                      </GroupStyle.HeaderTemplate>
                    </GroupStyle>
                  </ListBox.GroupStyle>
                  <ListBox.ItemTemplate>
                    <DataTemplate>
                      <Grid MinHeight="32">
                        <Grid.ColumnDefinitions><ColumnDefinition Width="30"/><ColumnDefinition Width="42"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                        <CheckBox IsChecked="{Binding Marcado, Mode=TwoWay}" Visibility="{Binding VerCheck}" VerticalAlignment="Center"/>
                        <Border Grid.Column="1" Width="30" Height="30" CornerRadius="8" Background="{Binding Fondo}" HorizontalAlignment="Left" VerticalAlignment="Center">
                          <Grid>
                            <TextBlock Text="{Binding Icono}" Style="{StaticResource Ico}" FontSize="15" Foreground="{Binding Tinta}" HorizontalAlignment="Center"/>
                            <Image Source="{Binding Imagen}" Width="24" Height="24" RenderOptions.BitmapScalingMode="HighQuality"/>
                          </Grid>
                        </Border>
                        <StackPanel Grid.Column="2" VerticalAlignment="Center" Margin="0,0,12,0">
                          <TextBlock Text="{Binding Titulo}" FontWeight="Medium" TextTrimming="CharacterEllipsis"/>
                          <TextBlock Text="{Binding Detalle}" Foreground="{{MUTE}}" FontSize="12.5" TextTrimming="CharacterEllipsis"/>
                        </StackPanel>
                        <TextBlock Grid.Column="3" Text="{Binding Tamano}" FontWeight="Medium" VerticalAlignment="Center" Margin="0,0,10,0"/>
                        <Button Grid.Column="4" Style="{StaticResource BtnSm}" Content="{Binding TextoBoton}" Tag="{Binding Url}" Visibility="{Binding VerBoton}" VerticalAlignment="Center"/>
                      </Grid>
                    </DataTemplate>
                  </ListBox.ItemTemplate>
                </ListBox>
                </Grid>
              </ContentControl>

              <Grid x:Name="bxModPie" Grid.Row="3" Height="58" Visibility="Collapsed">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                  <TextBlock x:Name="txtModSel" FontSize="12.5" Foreground="{{MUTE}}" VerticalAlignment="Center" Margin="0,0,10,0"/>
                  <Button x:Name="btnModTodos" Style="{StaticResource BtnLink}" Content="Marcar todo"/>
                  <Button x:Name="btnModNinguno" Style="{StaticResource BtnLink}" Content="Ninguno"/>
                </StackPanel>
                <Button x:Name="btnModAplicar" Style="{StaticResource BtnAcc}" HorizontalAlignment="Right" VerticalAlignment="Center">
                  <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ico}" Text="&#xE73E;" FontSize="13" Margin="0,0,8,0"/><TextBlock x:Name="txtModAplicar" Text="Aplicar lo marcado"/></StackPanel>
                </Button>
              </Grid>
            </Grid>

            <!-- Panel de detalle del elemento elegido -->
            <Border x:Name="bxModDet" Grid.Column="1" Width="290" Background="{{SRF}}" BorderBrush="{{LINE}}" BorderThickness="1,0,0,0" Visibility="Collapsed">
              <Grid Margin="20,20,20,16">
                <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                <StackPanel x:Name="spDetVacio">
                  <Border Width="40" Height="40" CornerRadius="11" Background="{{GRAYT}}" HorizontalAlignment="Left">
                    <TextBlock Style="{StaticResource Ico}" Text="&#xE946;" FontSize="18" Foreground="{{MUTE}}" HorizontalAlignment="Center"/>
                  </Border>
                  <TextBlock Text="Detalle" FontSize="16" FontWeight="SemiBold" Margin="0,12,0,0"/>
                  <TextBlock x:Name="txtDetVacioSub" Style="{StaticResource Mute}" FontSize="13" Margin="0,4,0,0" LineHeight="19" Text="Tocá un elemento de la lista para ver qué es y qué pasa si lo aplicás."/>
                </StackPanel>
                <ScrollViewer x:Name="spDet" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
                  <StackPanel>
                    <Grid>
                      <Border x:Name="bdDetIco" Width="40" Height="40" CornerRadius="11" HorizontalAlignment="Left">
                        <TextBlock x:Name="txtDetIco" Style="{StaticResource Ico}" FontSize="19" HorizontalAlignment="Center"/>
                      </Border>
                      <Border x:Name="bdDetEstado" CornerRadius="9" Padding="8,2" HorizontalAlignment="Right" VerticalAlignment="Center">
                        <TextBlock x:Name="txtDetEstado" FontSize="11.5" FontWeight="SemiBold"/>
                      </Border>
                    </Grid>
                    <TextBlock x:Name="txtDetTit" FontSize="16.5" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" TextWrapping="Wrap" Margin="0,12,0,0"/>
                    <TextBlock x:Name="txtDetGrupo" Style="{StaticResource Mute}" Margin="0,1,0,0"/>
                    <TextBlock Text="Qué es" Style="{StaticResource Etq}" Margin="0,16,0,0"/>
                    <TextBlock x:Name="txtDetDet" FontSize="13" TextWrapping="Wrap" LineHeight="19" Margin="0,3,0,0"/>
                    <Button x:Name="btnDetAbrir" Style="{StaticResource Btn}" HorizontalAlignment="Left" Margin="0,14,0,0" Visibility="Collapsed">
                      <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ico}" Text="&#xE8A7;" FontSize="13" Margin="0,0,8,0"/><TextBlock Text="Abrir"/></StackPanel>
                    </Button>
                  </StackPanel>
                </ScrollViewer>
                <Border Grid.Row="1" Background="{{SUR}}" BorderBrush="{{LINE2}}" BorderThickness="1" CornerRadius="10" Padding="11,9" Margin="0,12,0,0">
                  <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition Width="26"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <TextBlock Style="{StaticResource Ico}" Text="&#xE72E;" FontSize="14" Foreground="{{ACC}}" VerticalAlignment="Top" Margin="0,1,0,0"/>
                    <TextBlock x:Name="txtDetNota" Grid.Column="1" FontSize="12.5" TextWrapping="Wrap" Foreground="#2C323B"/>
                  </Grid>
                </Border>
              </Grid>
            </Border>
          </Grid>

          <!-- ============ ACERCA DE ============ -->
          <ScrollViewer x:Name="pgAcerca" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
            <StackPanel Margin="28,20,28,20" MaxWidth="760" HorizontalAlignment="Left">
              <ContentControl Style="{StaticResource Card}" Padding="22,20">
                <Grid>
                  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <Image x:Name="imgLogoAcerca" Width="64" Height="64" VerticalAlignment="Center" RenderOptions.BitmapScalingMode="HighQuality"/>
                  <StackPanel Grid.Column="1" Margin="18,0,0,0" VerticalAlignment="Center">
                    <TextBlock Text="McKay System" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>
                    <TextBlock Text="Diagnóstico y mantenimiento de Windows, sin instalar nada raro." Style="{StaticResource Mute}" Margin="0,2,0,0"/>
                    <TextBlock x:Name="txtVersion" Style="{StaticResource Mute}" FontSize="12" Margin="0,6,0,0"/>
                  </StackPanel>
                </Grid>
              </ContentControl>
              <ContentControl Style="{StaticResource Card}" Margin="0,14,0,0" Padding="20,16">
                <StackPanel>
                  <TextBlock Text="Actualizaciones" Style="{StaticResource H2}"/>
                  <TextBlock x:Name="txtAct" Style="{StaticResource Mute}" Margin="0,3,0,12" Text="McKay System se descarga siempre desde GitHub. Podés ver si hay una versión nueva."/>
                  <WrapPanel>
                    <Button x:Name="btnBuscarAct" Style="{StaticResource BtnAcc}" Content="Buscar actualizaciones" Margin="0,0,8,0"/>
                    <Button x:Name="btnInstalarAct" Style="{StaticResource Btn}" Content="Actualizar ahora" Visibility="Collapsed" Margin="0,0,8,0"/>
                    <Button x:Name="btnVolverVer" Style="{StaticResource Btn}" Visibility="Collapsed"/>
                  </WrapPanel>
                </StackPanel>
              </ContentControl>
              <ContentControl Style="{StaticResource Card}" Margin="0,14,0,0" Padding="20,16">
                <StackPanel>
                  <TextBlock Text="Ajustes" Style="{StaticResource H2}"/>
                  <Grid Margin="0,10,0,0">
                    <Grid.ColumnDefinitions><ColumnDefinition Width="200"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <TextBlock Text="Cómo te saluda" VerticalAlignment="Center"/>
                    <StackPanel Grid.Column="1" Orientation="Horizontal">
                      <TextBox x:Name="txtAjNombre" Width="220" Height="30" Padding="8,5,8,0" FontSize="13" BorderBrush="{{LINE}}" Background="{{SUR}}" VerticalContentAlignment="Top"/>
                      <TextBlock Text="vacío = tu nombre de Windows" Style="{StaticResource Mute}" FontSize="12" VerticalAlignment="Center" Margin="10,0,0,0"/>
                    </StackPanel>
                  </Grid>
                  <Grid Margin="0,10,0,0">
                    <Grid.ColumnDefinitions><ColumnDefinition Width="200"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <TextBlock Text="Al abrir, mostrar" VerticalAlignment="Center"/>
                    <StackPanel Grid.Column="1" Orientation="Horizontal">
                      <RadioButton x:Name="rbAbrirInicio" Content="Inicio" GroupName="abrir" Margin="0,0,16,0"/>
                      <RadioButton x:Name="rbAbrirDiag" Content="Diagnóstico" GroupName="abrir" Margin="0,0,16,0"/>
                      <RadioButton x:Name="rbAbrirAsis" Content="¿Qué le pasa a mi PC?" GroupName="abrir"/>
                    </StackPanel>
                  </Grid>
                  <Grid Margin="0,10,0,0">
                    <Grid.ColumnDefinitions><ColumnDefinition Width="200"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <TextBlock Text="Avisos de Windows" VerticalAlignment="Center"/>
                    <CheckBox x:Name="chkAjAvisos" Grid.Column="1" Content="Avisarme cuando termina una tarea larga"/>
                  </Grid>
                  <TextBlock x:Name="txtAjGuardado" Style="{StaticResource Mute}" FontSize="12" Margin="0,10,0,0" Text="Los cambios se guardan solos."/>
                </StackPanel>
              </ContentControl>
              <ContentControl Style="{StaticResource Card}" Margin="0,14,0,0" Padding="20,16">
                <StackPanel>
                  <TextBlock Text="Tus datos" Style="{StaticResource H2}"/>
                  <TextBlock x:Name="txtDatos" Style="{StaticResource Mute}" Margin="0,3,0,12"/>
                  <WrapPanel>
                    <Button x:Name="btnDatos" Style="{StaticResource Btn}" Content="Abrir carpeta de datos" Margin="0,0,8,0"/>
                    <Button x:Name="btnLogs" Style="{StaticResource Btn}" Content="Ver registro de acciones"/>
                  </WrapPanel>
                </StackPanel>
              </ContentControl>
              <ContentControl Style="{StaticResource Card}" Margin="0,14,0,0" Padding="20,16">
                <StackPanel>
                  <TextBlock Text="Código abierto" Style="{StaticResource H2}"/>
                  <TextBlock Style="{StaticResource Mute}" Margin="0,3,0,12" Text="Todo el código está en GitHub: cualquiera puede leer qué hace cada módulo."/>
                  <WrapPanel>
                    <Button x:Name="btnGitHub" Style="{StaticResource Btn}" Content="Ver en GitHub" Margin="0,0,8,0"/>
                    <Button x:Name="btnWeb" Style="{StaticResource Btn}" Content="Página de McKay System"/>
                  </WrapPanel>
                </StackPanel>
              </ContentControl>
              <ContentControl Style="{StaticResource Card}" Margin="0,14,0,0" Padding="20,16">
                <StackPanel>
                  <TextBlock Text="Créditos y licencias" Style="{StaticResource H2}"/>
                  <TextBlock Style="{StaticResource Mute}" Margin="0,3,0,0" Text="McKay System es software libre con licencia MIT, hecho por Juan."/>
                  <TextBlock Style="{StaticResource Mute}" Margin="0,8,0,12" Text="La búsqueda de restos de Desinstalar a fondo está adaptada de Bulk Crap Uninstaller, de Marcin Szeniak (licencia Apache 2.0)."/>
                  <WrapPanel>
                    <Button x:Name="btnLicencias" Style="{StaticResource Btn}" Content="Ver licencias" Margin="0,0,8,0"/>
                    <Button x:Name="btnBCU" Style="{StaticResource Btn}" Content="Bulk Crap Uninstaller"/>
                  </WrapPanel>
                </StackPanel>
              </ContentControl>
            </StackPanel>
          </ScrollViewer>

        </Grid>
      </Border>
    </Grid>

    <!-- Cuadro de confirmación propio (en lugar de los carteles grises de Windows) -->
    <Grid x:Name="ovDlg" Grid.RowSpan="2" Visibility="Collapsed" Background="#5913161B">
      <Border Width="470" Background="{{SRF}}" CornerRadius="12" Padding="24,22" HorizontalAlignment="Center" VerticalAlignment="Center" BorderBrush="{{LINE}}" BorderThickness="1">
        <Border.Effect><DropShadowEffect BlurRadius="30" ShadowDepth="6" Direction="270" Opacity="0.22"/></Border.Effect>
        <StackPanel>
          <Grid>
            <Grid.ColumnDefinitions><ColumnDefinition Width="54"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Border x:Name="bdDlgIco" Width="40" Height="40" CornerRadius="11" Background="{{ACCT}}" HorizontalAlignment="Left" VerticalAlignment="Top">
              <TextBlock x:Name="txtDlgIco" Style="{StaticResource Ico}" FontSize="18" Foreground="{{ACC}}" HorizontalAlignment="Center"/>
            </Border>
            <StackPanel Grid.Column="1">
              <TextBlock x:Name="txtDlgTit" FontSize="17" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" TextWrapping="Wrap"/>
              <TextBlock x:Name="txtDlgTxt" Style="{StaticResource Mute}" FontSize="13" Margin="0,6,0,0" LineHeight="19"/>
            </StackPanel>
          </Grid>
          <ItemsControl x:Name="lstDlg" Margin="54,12,0,0" MaxHeight="230">
            <ItemsControl.Template><ControlTemplate><ScrollViewer VerticalScrollBarVisibility="Auto"><ItemsPresenter/></ScrollViewer></ControlTemplate></ItemsControl.Template>
            <ItemsControl.ItemTemplate>
              <DataTemplate>
                <Grid Margin="0,2">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="20"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                  <TextBlock Style="{StaticResource Ico}" Text="&#xE73E;" FontSize="11" Foreground="{{OK}}" VerticalAlignment="Top" Margin="0,3,0,0"/>
                  <TextBlock Grid.Column="1" Text="{Binding}" FontSize="13" TextWrapping="Wrap"/>
                </Grid>
              </DataTemplate>
            </ItemsControl.ItemTemplate>
          </ItemsControl>
          <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,22,0,0">
            <Button x:Name="btnDlgNo" Style="{StaticResource Btn}" Content="Cancelar" Margin="0,0,8,0" MinWidth="100"/>
            <Button x:Name="btnDlgSi" Style="{StaticResource BtnAcc}" Content="Aceptar" MinWidth="100"/>
          </StackPanel>
        </StackPanel>
      </Border>
    </Grid>
  </Grid>
</Window>
'@

try {
    $Xaml = $Xaml.Replace('{{NAV}}', ($navXaml -join "`n"))
    foreach ($k in $Pal.Keys) { $Xaml = $Xaml.Replace("{{$k}}", $Pal[$k]) }
    $Win = [Windows.Markup.XamlReader]::Parse($Xaml)
} catch {
    # Si la ventana no se puede crear, la app no llega a mostrar el aviso de versión nueva.
    # Por eso se busca acá: si en GitHub hay otra versión, se ofrece instalarla en el momento.
    $fallo = $_.Exception.Message
    Close-Splash; Send-VentanaLista
    Write-TallerLog 'App' "ERROR al crear la ventana: $fallo"
    $remota = ''
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $remota = "$(Invoke-RestMethod "https://raw.githubusercontent.com/$TallerRepo/main/app/version.txt?t=$([DateTime]::Now.Ticks)" -TimeoutSec 10 -UseBasicParsing)".Trim()
    } catch {}
    if ($remota -match '^\d+(\.\d+)+$' -and $remota -ne $TallerVersion) {
        $r = [System.Windows.MessageBox]::Show("McKay System no pudo abrirse, pero ya hay una versión nueva ($remota) que puede arreglarlo.`n`n¿Instalarla ahora? Tarda unos segundos y se abre sola.", 'McKay System', 'YesNo', 'Warning')
        if ($r -eq 'Yes') {
            Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command `"irm https://raw.githubusercontent.com/$TallerRepo/main/run.ps1 | iex`""
        }
    } else {
        [System.Windows.MessageBox]::Show("No se pudo crear la ventana: $fallo", 'McKay System', 'OK', 'Error') | Out-Null
    }
    exit 1
}
Set-Splash 'Preparando las secciones...' 45

# Referencias a los controles con nombre (los de las plantillas quedan en $null: no se usan)
$nombres = ([regex]::Matches($Xaml, 'x:Name="([^"]+)"') | ForEach-Object { $_.Groups[1].Value }) | Select-Object -Unique
foreach ($n in $nombres) { if ($n -notlike 't_*' -and $n -notlike 'PART_*') { Set-Variable -Name $n -Value $Win.FindName($n) -Scope Script } }

$Brush = New-Object System.Windows.Media.BrushConverter
$Inv   = [Globalization.CultureInfo]::InvariantCulture
$Es    = $Inv
try { $Es = [Globalization.CultureInfo]::GetCultureInfo('es-AR') } catch {}
function Pincel { param([string]$Hex) $Brush.ConvertFromString($Hex) }

# --- Utilidades de la interfaz -------------------------------------------
# Arco del puntaje: $Tam = lado del círculo, $Grosor = grosor del trazo
function Set-Arco { param($Trazo, [int]$Valor, [double]$Tam, [double]$Grosor)
    $c  = $Tam / 2; $r = ($Tam - $Grosor) / 2
    $a  = [math]::Min([math]::Max($Valor, 0.5), 99.9) / 100 * 2 * [math]::PI
    $x1 = $c + $r * [math]::Sin($a); $y1 = $c - $r * [math]::Cos($a)
    $gr = if ($a -gt [math]::PI) { 1 } else { 0 }
    $d  = [string]::Format($Inv, 'M {0:0.##},{1:0.##} A {2:0.##},{2:0.##} 0 {3} 1 {4:0.##},{5:0.##}', $c, ($c - $r), $r, $gr, $x1, $y1)
    $Trazo.Data   = [System.Windows.Media.Geometry]::Parse($d)
    $Trazo.Stroke = Pincel (ColorValorApp $Valor)
}

# Cuadro de confirmación propio. $AlAceptar se ejecuta si tocan el botón principal.
# Los datos que necesite se dejan en $script:DlgDatos (los scriptblocks no guardan variables locales).
$script:DlgAccion = $null; $script:DlgDatos = $null
function Show-Dialogo { param([string]$Titulo, [string]$Texto = '', [string[]]$Lista = @(), [string]$Si = 'Aceptar', [string]$No = 'Cancelar', [string]$Icono = 'E946', [string]$Tono = 'Azul', [scriptblock]$AlAceptar = $null)
    $txtDlgTit.Text = $Titulo
    $txtDlgTxt.Text = $Texto; $txtDlgTxt.Visibility = if ($Texto) { 'Visible' } else { 'Collapsed' }
    $lstDlg.ItemsSource = @($Lista); $lstDlg.Visibility = if (@($Lista).Count) { 'Visible' } else { 'Collapsed' }
    $btnDlgSi.Content = $Si
    $btnDlgNo.Content = $No; $btnDlgNo.Visibility = if ($No) { 'Visible' } else { 'Collapsed' }
    $txtDlgIco.Text = Glifo $Icono
    $txtDlgIco.Foreground = Pincel $Tonos[$Tono][0]; $bdDlgIco.Background = Pincel $Tonos[$Tono][1]
    $script:DlgAccion = $AlAceptar
    $ovDlg.Visibility = 'Visible'
    [void]$btnDlgSi.Focus()
}
function Close-Dialogo { $ovDlg.Visibility = 'Collapsed' }

# Cuándo se usó un módulo por última vez (según el registro de acciones)
$NombreLog = @{ Ficha = 'Ficha técnica' }
function Get-UltimaVez { param([string]$Clave)
    $nom = if ($NombreLog.ContainsKey($Clave)) { $NombreLog[$Clave] } else { $Clave }
    $archivos = @(Get-ChildItem (Join-Path $TallerDatos 'logs') -Filter '*.log' -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 2)
    foreach ($a in $archivos) {
        $lineas = @(Get-Content $a.FullName -Encoding UTF8 -ErrorAction SilentlyContinue | Where-Object { $_.Contains("[$nom]") -and $_ -notmatch 'Cancelado|ERROR|iniciado \(' })
        if (-not $lineas.Count) { continue }
        $l = $lineas[-1]
        $fecha = $null; try { $fecha = [datetime]::ParseExact($l.Substring(0, 19), 'yyyy-MM-dd HH:mm:ss', $Inv) } catch {}
        if (-not $fecha) { continue }
        $dias = ((Get-Date).Date - $fecha.Date).Days
        $cuando = if ($dias -eq 0) { "hoy a las $($fecha.ToString('HH:mm'))" } elseif ($dias -eq 1) { "ayer a las $($fecha.ToString('HH:mm'))" } elseif ($dias -lt 30) { "hace $dias días" } else { "el $($fecha.ToString('dd/MM/yyyy'))" }
        $que = if ($l -match 'Análisis: (\d+) ítem') { " · encontró $(Plural ([int]$matches[1]) 'cosa' 'cosas')" } else { '' }
        return "Última vez: $cuando$que"
    }
    return 'Todavía no lo usaste en esta PC'
}

# Ícono real de un programa (del .exe o .ico que dice su instalador). Se guarda en memoria.
Add-Type -AssemblyName System.Drawing
$script:CacheIconos = @{}
function Get-IconoPrograma { param([string]$Ruta)
    if (-not $Ruta) { return $null }
    $r = [Environment]::ExpandEnvironmentVariables($Ruta.Trim())
    if ($r -match '^"?([^",]+)"?\s*(,\s*-?\d+)?$') { $r = $matches[1].Trim() }
    if ($script:CacheIconos.ContainsKey($r)) { return $script:CacheIconos[$r] }
    $img = $null
    try {
        if ($r -match '^[A-Za-z]:\\' -and (Test-Path -LiteralPath $r -PathType Leaf)) {
            if ($r -match '(?i)\.(ico|png)$') {
                $img = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object System.Uri($r)), [System.Windows.Media.Imaging.BitmapCreateOptions]::None, [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
            } elseif ($r -match '(?i)\.(exe|dll)$') {
                $ic = [System.Drawing.Icon]::ExtractAssociatedIcon($r)
                if ($ic) {
                    $img = [System.Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($ic.Handle, [System.Windows.Int32Rect]::Empty, [System.Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions())
                    $img.Freeze(); $ic.Dispose()
                }
            }
        }
    } catch { $img = $null }
    $script:CacheIconos[$r] = $img
    return $img
}

# Buscador y orden de la lista (por ahora en Desinstalar a fondo)
$script:GrupoSintoma = @{}
$script:Orden = 'az'; $script:FiltroQ = ''; $script:Tipo = 'todos'; $script:VerOcultos = $false
$script:ModTablero = $false; $script:ModTiles = $false
function Update-FiltroOrden {
    $v = $lstMod.Items
    $q = "$($txtModFiltro.Text)".Trim()
    $txtModFiltroPh.Visibility = if ($q) { 'Collapsed' } else { 'Visible' }
    $script:FiltroQ = if ($q) { (Get-SinAcentos $q).ToLower() } else { '' }
    if ($q -or $script:Tipo -ne 'todos' -or -not $script:VerOcultos) {
        $v.Filter = [Predicate[object]]{ param($o)
            try {
                if ($script:Tipo -eq 'app' -and -not "$($o.Id)".StartsWith('app:')) { return $false }
                if ($script:Tipo -eq 'prog' -and "$($o.Id)".StartsWith('app:')) { return $false }
                if ($o.Oculto -and -not $script:VerOcultos) { return $false }
                return (-not $script:FiltroQ) -or "$($o.Busca)".Contains($script:FiltroQ)
            } catch { return $true }
        }
    } else { $v.Filter = $null }
    $v.SortDescriptions.Clear(); $v.GroupDescriptions.Clear()
    switch ($script:Orden) {
        'tam'   { $v.SortDescriptions.Add((New-Object System.ComponentModel.SortDescription('OrdenTam', [System.ComponentModel.ListSortDirection]::Descending))) }
        'nuevo' { $v.SortDescriptions.Add((New-Object System.ComponentModel.SortDescription('OrdenFecha', [System.ComponentModel.ListSortDirection]::Descending))) }
        'viejo' { $v.SortDescriptions.Add((New-Object System.ComponentModel.SortDescription('OrdenFecha', [System.ComponentModel.ListSortDirection]::Ascending))) }
        default { $v.GroupDescriptions.Add((New-Object System.Windows.Data.PropertyGroupDescription 'Grupo')) }
    }
    foreach ($b in $btnOrdAz, $btnOrdTam, $btnOrdNuevo, $btnOrdViejo) { $b.FontWeight = if ("$($b.Tag)" -eq $script:Orden) { [System.Windows.FontWeights]::Bold } else { [System.Windows.FontWeights]::Normal } }
    foreach ($b in $btnTipoTodos, $btnTipoProg, $btnTipoStore) { $b.FontWeight = if ("$($b.Tag)" -eq $script:Tipo) { [System.Windows.FontWeights]::Bold } else { [System.Windows.FontWeights]::Normal } }
    $nOc = @($script:ModItems | Where-Object { $_.Oculto }).Count
    $btnVerOcultos.Visibility = if ($nOc) { 'Visible' } else { 'Collapsed' }
    $btnVerOcultos.Content = if ($script:VerOcultos) { "Esconder los ocultos ($nOc)" } else { "Mostrar también los ocultos ($nOc)" }
}

# Barra de progreso hecha con dos columnas proporcionales (lleno / vacío)
function Set-Barra { param($A, $B, [double]$Pct)
    $p = [math]::Min(100, [math]::Max(0, $Pct))
    $A.Width = New-Object System.Windows.GridLength($p, [System.Windows.GridUnitType]::Star)
    $B.Width = New-Object System.Windows.GridLength((100 - $p), [System.Windows.GridUnitType]::Star)
}
function New-Proporcion { param([double]$Pct)
    $p = [math]::Min(100, [math]::Max(0, $Pct))
    @((New-Object System.Windows.GridLength($p, [System.Windows.GridUnitType]::Star)), (New-Object System.Windows.GridLength((100 - $p), [System.Windows.GridUnitType]::Star)))
}

function Format-Bytes { param([double]$Bytes)
    if ($Bytes -ge 1GB) { [string]::Format($TallerEs, '{0:N1} GB', $Bytes / 1GB) } elseif ($Bytes -ge 1MB) { [string]::Format($TallerEs, '{0:N0} MB', $Bytes / 1MB) } elseif ($Bytes -gt 0) { [string]::Format($TallerEs, '{0:N0} KB', [math]::Max(1, $Bytes / 1KB)) } else { '0 MB' }
}
# "1,2 GB" / "860 MB" (como los escribe Format-Tamano en esta misma PC) a bytes
function ConvertTo-Bytes { param([string]$Texto)
    if ($Texto -notmatch '([\d\.,\s]+)\s*(KB|MB|GB|TB)\b') { return 0 }
    $num = ($matches[1] -replace '\s', ''); $uni = $matches[2].ToUpper(); $v = 0.0
    if (-not [double]::TryParse($num, [Globalization.NumberStyles]::Number, $TallerEs, [ref]$v)) { return 0 }
    switch ($uni) { 'KB' { $v * 1KB } 'MB' { $v * 1MB } 'GB' { $v * 1GB } 'TB' { $v * 1TB } }
}

function Format-FechaCorta { param([string]$Texto)
    try {
        $f = [datetime]::ParseExact($Texto, 'yyyy-MM-dd HH:mm', $Inv)
        if ($f.Date -eq (Get-Date).Date) { return 'hoy, ' + $f.ToString('HH:mm') }
        if ($f.Date -eq (Get-Date).Date.AddDays(-1)) { return 'ayer, ' + $f.ToString('HH:mm') }
        return $f.ToString('dd/MM/yyyy')
    } catch { return $Texto }
}

function Get-TituloPuntaje { param([int]$v)
    if ($v -ge 85) { 'Tu PC está muy bien' } elseif ($v -ge 70) { 'Tu PC está bien' } elseif ($v -ge 50) { 'Tu PC necesita atención' } else { 'Tu PC tiene problemas' }
}

# Qué revisa cada módulo (chips de la pantalla de inicio del módulo) y cuánto tarda
$ModRevisa = @{
    Mantenimiento = @(@('EA18', 'Seguridad'), @('E74D', 'Limpieza'), @('E895', 'Actualizaciones'), @('EC7A', 'Drivers'), @('E90F', 'Reparar Windows'), @('E713', 'Ajustes de Optimizar'))
    Rendimiento   = @(@('E770', 'Procesador'), @('E770', 'Memoria RAM'), @('EDA2', 'Disco'), @('E7F4', 'Placa de video'), @('E7E8', 'Plan de energía'), @('E946', 'Qué conviene mejorar'))
    Seguridad     = @(@('E7BA', 'Rastros de virus'), @('E77B', 'Acceso remoto y cuentas'), @('E701', 'Red y carpetas compartidas'), @('E72E', 'Escondites de virus'), @('E774', 'Navegador y Office'), @('EA18', 'Protecciones de Windows'))
    Red           = @(@('EC4A', 'Velocidad'), @('E701', 'Estabilidad (ping)'), @('E701', 'Señal y canal del Wi-Fi'), @('E774', 'DNS más rápido'))
    Actualizar    = @(@('E895', 'Programas desactualizados'), @('EA18', 'Con fallas de seguridad'), @('E7BA', 'Sin soporte'), @('E7B8', 'Componentes que faltan'), @('EA18', 'Lista de virus de Defender'))
    Limpiar       = @(@('E74D', 'Temporales y cachés'), @('E774', 'Navegadores y apps'), @('EC7A', 'Drivers viejos'), @('E7B8', 'Restos de programas'), @('E770', 'Windows'))
    Optimizar     = @(@('E7E8', 'Lo que demora el arranque'), @('E9E9', 'Programas y tareas que arrancan solos'), @('E7B8', 'Apps de fondo'), @('E72E', 'Publicidad y privacidad'), @('E734', 'IA de Windows'), @('E774', 'Edge'))
    Desinstalar   = @(@('E7B8', 'Programas y apps de la Store'), @('E7FC', 'Juegos de Steam'), @('E8B7', 'Programas sin desinstalador'), @('E74D', 'Restos con puntaje de confianza'), @('E81C', 'Copia de respaldo'))
    Reparar       = @(@('E90F', 'Archivos de Windows (DISM y SFC)'), @('EDA2', 'Disco'), @('E895', 'Windows Update'), @('E701', 'Red'), @('E7B8', 'Microsoft Store'))
    Drivers       = @(@('E7BA', 'Dispositivos con problemas'), @('E895', 'Drivers de Windows Update'), @('E81C', 'Copia de respaldo'))
    Historial     = @(@('E9E9', 'Ajustes de Optimizar'), @('E895', 'Versiones anteriores'), @('E7B8', 'Restos de desinstalados'), @('E74D', 'Lo que quitó Limpiar'), @('EA18', 'Lo que quitó Seguridad'), @('EC7A', 'Drivers respaldados'))
    Ficha         = @(@('E770', 'Procesador y placa'), @('E770', 'Cada memoria RAM'), @('EDA2', 'Discos'), @('E7F4', 'Video y pantalla'), @('E701', 'Red y sonido'), @('E83F', 'Batería'))
}
$ModDura = @{
    Mantenimiento = 'Tarda de 3 a 5 minutos'; Rendimiento = 'Tarda alrededor de 1 minuto'; Seguridad = 'Tarda menos de 1 minuto'; Red = 'Tarda de 1 a 2 minutos'
    Actualizar = 'Tarda de 1 a 2 minutos'; Limpiar = 'Tarda menos de 1 minuto'; Optimizar = 'Tarda menos de 1 minuto'; Desinstalar = 'Tarda unos segundos'
    Reparar = 'Tarda 1 o 2 minutos'; Drivers = 'Tarda de 1 a 3 minutos'; Ficha = 'Tarda unos segundos'; Historial = 'Tarda unos segundos'
}
# Texto del botón de aplicar y del resumen, según el módulo
$ModVerbo = @{ Espacio = 'Borrar'; Historial = 'Deshacer'; Limpiar = 'Limpiar'; Actualizar = 'Actualizar'; Ficha = 'Generar ficha'; Desinstalar = 'Desinstalar'; Optimizar = 'Optimizar'; Seguridad = 'Arreglar'; Reparar = 'Reparar'; Drivers = 'Instalar'; Red = 'Aplicar'; Rendimiento = 'Aplicar'; Mantenimiento = 'Hacer el mantenimiento' }
$ModResumen = @{ Espacio = 'Para borrar'; Historial = 'Cambios para deshacer'; Ficha = 'Secciones incluidas'; Desinstalar = 'Se va a hacer'; Optimizar = 'Cambios marcados'; Seguridad = 'Arreglos marcados'; Reparar = 'Reparaciones marcadas'; Drivers = 'Drivers marcados'; Mantenimiento = 'Tareas marcadas' }
# Módulos que no necesitan confirmación (no cambian nada en la PC)
$ModSinConfirmar = @('Ficha')
# Mediciones que se muestran como tablero (número grande) en lugar de en la lista
$Tableros = @{
    Red = [ordered]@{ 'info:bajada' = @('E896', 'Bajada'); 'info:subida' = @('E898', 'Subida'); 'info:internet' = @('E701', 'Ping a internet'); 'info:router' = @('E701', 'Ping al router') }
    Rendimiento = [ordered]@{ 'info:cpu1' = @('E770', 'Procesador (1 núcleo)'); 'info:cpuN' = @('E770', 'Procesador (todos)'); 'info:mem' = @('E770', 'Memoria RAM'); 'info:disco' = @('EDA2', 'Disco') }
}

# Íconos de los síntomas de "¿Qué le pasa a mi PC?" (glifo de Segoe Fluent Icons y color)
$IconosSintoma = @{
    lenta = @('EC4A', 'Azul'); internet = @('E701', 'Azul'); sonido = @('E767', 'Violeta'); calor = @('E706', 'Ambar')
    cuelga = @('E783', 'Rojo'); pantallazo = @('E7BA', 'Rojo'); arranque = @('E7E8', 'Azul'); espacio = @('EDA2', 'Azul'); bateria = @('E83F', 'Ambar')
}

# Ícono y colores de un grupo de la lista según de qué se trata
function Get-EstiloGrupo { param([string]$Grupo, [string]$Clave)
    $g = $Grupo.ToLower()
    if ($Clave -eq 'Historial') {
        if ($g -match '^optimizar') { return @((Glifo 'E9E9'), $Tonos.Azul) }
        if ($g -match '^actualizar') { return @((Glifo 'E895'), $Tonos.Azul) }
        if ($g -match '^desinstalar') { return @((Glifo 'E7B8'), $Tonos.Azul) }
        if ($g -match '^limpiar') { return @((Glifo 'E74D'), $Tonos.Azul) }
        if ($g -match '^seguridad') { return @((Glifo 'EA18'), $Tonos.Azul) }
        if ($g -match '^drivers') { return @((Glifo 'EC7A'), $Tonos.Azul) }
        return @((Glifo 'E81C'), $Tonos.Gris)
    }
    if ($g -eq 'placa de video') { return @((Glifo 'E7F4'), $Tonos.Azul) }
    if ($Clave -eq 'Espacio') {
        if ($g -match 'elegí|elegi|rápido|rapido') { return @((Glifo 'EDA2'), $Tonos.Azul) }
        if ($g -match 'se puede borrar') { return @((Glifo 'E74D'), $Tonos.Verde) }
        if ($g -match 'revisalo vos · videos') { return @((Glifo 'E714'), $Tonos.Ambar) }
        if ($g -match 'revisalo vos · fotos') { return @((Glifo 'E91B'), $Tonos.Ambar) }
        if ($g -match 'revisalo vos · descargas') { return @((Glifo 'E896'), $Tonos.Ambar) }
        if ($g -match 'revisalo vos · música|revisalo vos · musica') { return @((Glifo 'E8D6'), $Tonos.Ambar) }
        if ($g -match 'revisalo vos · documentos') { return @((Glifo 'E8A5'), $Tonos.Ambar) }
        if ($g -match 'revisalo vos · copias') { return @((Glifo 'E8F1'), $Tonos.Ambar) }
        if ($g -match 'revisalo vos · datos') { return @((Glifo 'E7B8'), $Tonos.Ambar) }
        if ($g -match 'revisalo') { return @((Glifo 'E77B'), $Tonos.Ambar) }
        if ($g -match 'juegos') { return @((Glifo 'E7FC'), $Tonos.Azul) }
        if ($g -match 'no tocar') { return @((Glifo 'E72E'), $Tonos.Gris) }
        if ($g -match 'tipo de archivo') { return @((Glifo 'E8F1'), $Tonos.Azul) }
        if ($g -match 'archivos más grandes|archivos mas grandes') { return @((Glifo 'E8A5'), $Tonos.Azul) }
        return @((Glifo 'E8B7'), $Tonos.Azul)
    }
    if ($Clave -eq 'Desinstalar') {
        if ($g -match 'restos seguros') { return @((Glifo 'E74D'), $Tonos.Verde) }
        if ($g -match 'revisalos') { return @((Glifo 'E77B'), $Tonos.Ambar) }
        if ($g -match 'cómo funciona|como funciona') { return @((Glifo 'E946'), $Tonos.Gris) }
        return @((Glifo 'E7B8'), $Tonos.Azul)
    }
    if ($Clave -eq 'Seguridad') {
        if ($g -match 'amenaza|rastro|escondite') { return @((Glifo 'E7BA'), $Tonos.Rojo) }
        if ($g -match 'remoto|cuentas') { return @((Glifo 'E77B'), $Tonos.Ambar) }
        if ($g -match '^red') { return @((Glifo 'E701'), $Tonos.Ambar) }
        if ($g -match 'navegador|extensiones') { return @((Glifo 'E774'), $Tonos.Ambar) }
        if ($g -match 'exclusiones') { return @((Glifo 'E7BA'), $Tonos.Ambar) }
        return @((Glifo 'EA18'), $Tonos.Verde)
    }
    if ($g -match 'segur|falla|sin soporte|urgente|peligr') { return @((Glifo 'E7BA'), $Tonos.Rojo) }
    if ($g -match 'driver|placa|dispositivo|bios') { return @((Glifo 'EC7A'), $Tonos.Azul) }
    if ($g -match 'deshacer|anterior|volver|respaldo') { return @((Glifo 'E7A7'), $Tonos.Azul) }
    if ($g -match 'antes y desp|cómo funciona|como funciona|informaci') { return @((Glifo 'E946'), $Tonos.Gris) }
    if ($g -match 'privacidad|publicidad|sugerencias') { return @((Glifo 'EA18'), $Tonos.Violeta) }
    if ($g -match 'funciones de ia') { return @((Glifo 'E734'), $Tonos.Violeta) }
    if ($g -match 'arranc|segundo plano|actualizadores|efectos|activas|edge') { return @((Glifo 'EC4A'), $Tonos.Azul) }
    if ($g -match 'app|navegador|programa|componente|tienda') { return @((Glifo 'E71D'), $Tonos.Violeta) }
    if ($g -match 'windows|sistema|disco') { return @((Glifo 'E770'), $Tonos.Azul) }
    if ($g -match 'resto|revis|papelera') { return @((Glifo 'E74D'), $Tonos.Gris) }
    $ico = if ($NavIcono.ContainsKey($Clave)) { Glifo $NavIcono[$Clave] } else { Glifo 'E946' }
    return @($ico, $Tonos.Azul)
}

# Fila de "qué hacer" a partir de un hallazgo del diagnóstico
function New-Hallazgo { param($P)
    $niv = "$($P.Nivel)"
    $e = switch ($niv) {
        'FALLA'   { @('Urgente', (Glifo 'E7BA'), $Pal.BAD, $Pal.BADT) }
        'REVISAR' { @('Revisar', (Glifo 'E7BA'), $Pal.WARN, $Pal.WARNT) }
        'MEJORA'  { @('Mejora', (Glifo 'E945'), $Tonos.Azul[0], $Tonos.Azul[1]) }
        default   { @('Info', (Glifo 'E946'), $Pal.MUTE, $Pal.GRAYT) }
    }
    $mod = "$($P.Modulo)"
    if ("$($P.Componente)" -match '^Windows Update') { $mod = 'ms-settings:windowsupdate' }
    $det = if ($P.Accion) { "$($P.Detalle) · $($P.Accion)" } else { "$($P.Detalle)" }
    [pscustomobject]@{
        Componente = "$($P.Componente)"; Detalle = $det; Etiqueta = $e[0]; Icono = $e[1]; Tinta = $e[2]; Fondo = $e[3]
        Boton   = $(if ($mod -like 'ms-settings:*') { 'Abrir ajustes' } elseif ($NavTitulo.ContainsKey($mod)) { if ($NavTitulo[$mod].Length -le 12) { "Ir a $($NavTitulo[$mod])" } else { $NavTitulo[$mod] } } else { 'Ver informe' })
        Destino = $(if ($mod -like 'ms-settings:*' -or $NavTitulo.ContainsKey($mod)) { $mod } else { 'INFORME' })
    }
}

function Open-Archivo { param([string]$Ruta)
    if ($Ruta -and (Test-Path $Ruta)) { Start-Process $Ruta } else { Show-Error "No se encontró el archivo:`n$Ruta" }
}
function Open-Destino { param([string]$U)
    if (-not $U) { return }
    if ($U -like 'taller:*') { Go-To $U.Substring(7) }
    elseif ($U -match '^(https?|ms-[\w-]+|windowsdefender):') { Start-Process $U }
    elseif (Test-Path -LiteralPath $U -PathType Container) { Start-Process explorer.exe "`"$U`"" }
    elseif (Test-Path -LiteralPath $U) { Start-Process explorer.exe "/select,`"$U`"" }
}

function Set-Badge { param([string]$Clave, [string]$Texto)
    $b = $Win.FindName("bdgB$Clave"); $t = $Win.FindName("bdg$Clave")
    if (-not $b) { return }
    if ($Texto) { $t.Text = $Texto; $b.Visibility = 'Visible' } else { $b.Visibility = 'Collapsed' }
    if ($Clave -eq 'Limpiar') { Update-Disco }
}

function Set-NavActivo { param([string]$Clave)
    foreach ($m in $Menu) {
        if (-not $m.K) { continue }
        $i = $Win.FindName("ico$($m.K)")
        if ($i) { $i.Foreground = if ($m.K -eq $Clave) { Pincel $Pal.ACC } else { Pincel $Pal.MUTE } }
    }
}

# Aparición suave de una sección (opacidad y un leve desplazamiento hacia arriba)
function Show-Aparecer { param($El)
    try {
        $dur = New-Object System.Windows.Duration([TimeSpan]::FromMilliseconds(190))
        $ease = New-Object System.Windows.Media.Animation.CubicEase; $ease.EasingMode = 'EaseOut'
        $a = New-Object System.Windows.Media.Animation.DoubleAnimation(0, 1, $dur); $a.EasingFunction = $ease
        $El.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $a)
        $tt = New-Object System.Windows.Media.TranslateTransform
        $El.RenderTransform = $tt
        $b = New-Object System.Windows.Media.Animation.DoubleAnimation(8, 0, $dur); $b.EasingFunction = $ease
        $tt.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $b)
    } catch {}
}
# El puntaje sube de 0 a su valor (número y arco) la primera vez que se muestra
function Start-ContarPuntaje { param([int]$Hasta)
    if ($script:TimerCuenta) { $script:TimerCuenta.Stop() }
    $script:CuentaHasta = $Hasta; $script:CuentaIni = Get-Date
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(16)
    $t.Add_Tick({
        $p = ((Get-Date) - $script:CuentaIni).TotalMilliseconds / 750
        if ($p -ge 1) { $v = $script:CuentaHasta; $script:TimerCuenta.Stop() } else { $v = [int][math]::Round($script:CuentaHasta * (1 - [math]::Pow(1 - $p, 3))) }
        $txtScore.Text = "$v"
        Set-Arco $arcInicio ([math]::Max(1, $v)) 84 7
        $arcInicio.Stroke = Pincel (ColorValorApp $script:CuentaHasta)
    })
    $script:TimerCuenta = $t
    $txtScore.Text = '0'
    $t.Start()
}

function Show-Pagina { param([string]$Clave)
    if ($script:TrabajoMod -and $ModInfo.ContainsKey($Clave) -and $Clave -ne $script:ModActual) {
        Show-Dialogo -Titulo "Esperá a que termine $($ModInfo[$script:ModActual].T)" -Texto 'Cuando termine, vas a poder abrir otra sección.' -Si 'Entendido' -No '' -Icono 'E916'
        $Win.FindName("nav$($script:ModActual)").IsChecked = $true
        return
    }
    foreach ($p in $pgInicio, $pgDiag, $pgAcerca, $pgModulo) { $p.Visibility = 'Collapsed' }
    Set-NavActivo $Clave
    if ($ModInfo.ContainsKey($Clave)) { Show-Modulo $Clave; Show-Aparecer $pgModulo; return }
    switch ($Clave) {
        'Diag'   { $pgDiag.Visibility = 'Visible'; Update-Manual; Show-Aparecer $pgDiag }
        'Acerca' {
            $pgAcerca.Visibility = 'Visible'; Show-Aparecer $pgAcerca
            foreach ($m in $Menu) { if ($m.K) { $r = $Win.FindName("nav$($m.K)"); if ($r.IsChecked) { $r.IsChecked = $false } } }
        }
        default  { $pgInicio.Visibility = 'Visible'; Update-Disco; Show-Aparecer $pgInicio }
    }
}

function Go-To { param([string]$Clave)
    $rb = $Win.FindName("nav$Clave")
    if ($rb) { if ($rb.IsChecked) { Show-Pagina $Clave } else { $rb.IsChecked = $true } }
    else { Show-Pagina $Clave }
}

function Update-Manual {
    $m = Get-PruebasManuales
    $txtManual.Text = if ($m) { "Hechas $(Format-Fecha "$($m.Fecha)"): el próximo diagnóstico las incluye." }
                      else { 'Parlantes, micrófono, cámara, pantalla, teclado, touchpad, cargador y USB. Se abren en una ventana aparte.' }
}

function Update-Disco {
    try {
        $d = New-Object System.IO.DriveInfo ($env:SystemDrive.TrimEnd(':'))
        $txtDiscoLibre.Text = Format-Bytes $d.AvailableFreeSpace
        $txtDiscoTotal.Text = 'de ' + (Format-Bytes $d.TotalSize)
        Set-Barra $cDiscoA $cDiscoB (100 * ($d.TotalSize - $d.AvailableFreeSpace) / [math]::Max([double]1, [double]$d.TotalSize))
    } catch {}
    $b = $Win.FindName('bdgBLimpiar')
    $txtDiscoLink.Text = if ($b -and $b.Visibility -eq 'Visible') { "$($bdgLimpiar.Text) se pueden liberar" } else { 'Ver qué se puede limpiar' }
}

# Llena Inicio y Diagnóstico con el último diagnóstico guardado
# Mini gráfico del puntaje en los últimos diagnósticos (tarjeta "Cómo viene tu PC")
function Show-Evolucion { param($Hist)
    $cvEvo.Children.Clear()
    $h = @($Hist); [array]::Reverse($h)   # del más viejo al más nuevo
    if ($h.Count -lt 2) {
        $cvEvo.Visibility = 'Collapsed'; $gdEvoEje.Visibility = 'Collapsed'; $txtEvoDelta.Text = ''
        return
    }
    $cvEvo.Visibility = 'Visible'; $gdEvoEje.Visibility = 'Visible'
    $ancho = 248.0; $alto = 64.0; $m = 7.0
    $y = { param([int]$v) $m + ($alto - 2 * $m) * (1 - [math]::Max(0, [math]::Min(100, $v)) / 100.0) }
    $dx = ($ancho - 2 * $m) / ($h.Count - 1)
    # Líneas guía en 50 y 70 (donde cambia el color)
    foreach ($g in 50, 70) {
        $ln = New-Object System.Windows.Shapes.Line
        $ln.X1 = 0; $ln.X2 = $ancho; $ln.Y1 = & $y $g; $ln.Y2 = $ln.Y1
        $ln.Stroke = Pincel '#E6E9EE'; $ln.StrokeThickness = 1; $ln.StrokeDashArray = [System.Windows.Media.DoubleCollection]::Parse('3 3')
        [void]$cvEvo.Children.Add($ln)
    }
    $pl = New-Object System.Windows.Shapes.Polyline
    $pl.Stroke = Pincel '#A3ACB9'; $pl.StrokeThickness = 2; $pl.StrokeLineJoin = 'Round'
    for ($i = 0; $i -lt $h.Count; $i++) { [void]$pl.Points.Add((New-Object System.Windows.Point(($m + $i * $dx), (& $y ([int]$h[$i].Total))))) }
    [void]$cvEvo.Children.Add($pl)
    for ($i = 0; $i -lt $h.Count; $i++) {
        $v = [int]$h[$i].Total
        $ult = ($i -eq $h.Count - 1)
        $d = if ($ult) { 10.0 } else { 7.0 }
        $el = New-Object System.Windows.Shapes.Ellipse
        $el.Width = $d; $el.Height = $d; $el.Fill = Pincel (ColorValorApp $v); $el.Stroke = Pincel '#FFFFFF'; $el.StrokeThickness = 1.5
        $el.ToolTip = "$v de 100 · $(Format-FechaCorta "$($h[$i].Fecha)")"
        [System.Windows.Controls.Canvas]::SetLeft($el, $m + $i * $dx - $d / 2)
        [System.Windows.Controls.Canvas]::SetTop($el, (& $y $v) - $d / 2)
        [void]$cvEvo.Children.Add($el)
    }
    $dif = [int]$h[-1].Total - [int]$h[-2].Total
    $txtEvoDelta.Text = if ($dif -gt 0) { "+$dif desde el anterior" } elseif ($dif -lt 0) { "$dif desde el anterior" } else { 'Igual que el anterior' }
    $txtEvoDelta.Foreground = Pincel $(if ($dif -gt 0) { $Pal.OK } elseif ($dif -lt 0) { $Pal.BAD } else { $Pal.MUTE })
    $txtEvoDesde.Text = Format-FechaCorta "$($h[0].Fecha)"
    $txtEvoHasta.Text = Format-FechaCorta "$($h[-1].Fecha)"
}

# =====================================================================
#  INICIO EN VIVO: procesador, RAM, internet, encendida, batería, lo que
#  más consume, protección y salud del disco. Lo mide un runspace aparte
#  (para no trabar la ventana) y un temporizador de 2 s lo muestra.
# =====================================================================
$script:Vivo = [hashtable]::Synchronized(@{ Activo = $true; Fin = $false; Cpu = -1; RamUsada = 0.0; RamTotal = 0.0; Baja = -1.0; Sube = -1.0; Arranque = $null; Top = @(); Prot = $null; ProtVer = 0; Disco = $null })
$script:VivoScript = {
    param($V)
    $ErrorActionPreference = 'SilentlyContinue'
    $nucleos = [math]::Max(1, [Environment]::ProcessorCount)
    $prevNet = $null; $prevT = $null; $prevCpu = @{}; $prevCpuT = $null; $vuelta = 0; $desc = @{}
    while (-not $V.Fin) {
        if (-not $V.Activo) { Start-Sleep -Milliseconds 700; continue }
        try { $V.Cpu = [int](Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction Stop).PercentProcessorTime } catch {}
        try {
            $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
            $V.RamTotal = [double]$os.TotalVisibleMemorySize * 1024; $V.RamUsada = $V.RamTotal - [double]$os.FreePhysicalMemory * 1024
            if (-not $V.Arranque) { $V.Arranque = $os.LastBootUpTime }
        } catch {}
        try {
            $rx = 0.0; $tx = 0.0
            foreach ($n in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
                if ("$($n.OperationalStatus)" -ne 'Up' -or "$($n.NetworkInterfaceType)" -match 'Loopback|Tunnel') { continue }
                $st = $n.GetIPv4Statistics(); $rx += [double]$st.BytesReceived; $tx += [double]$st.BytesSent
            }
            $ahora = [DateTime]::UtcNow
            if ($prevNet) { $dt = ($ahora - $prevT).TotalSeconds; if ($dt -gt 0) { $V.Baja = [math]::Max([double]0, ($rx - $prevNet[0]) * 8 / $dt); $V.Sube = [math]::Max([double]0, ($tx - $prevNet[1]) * 8 / $dt) } }
            $prevNet = @($rx, $tx); $prevT = $ahora
        } catch {}
        # Lo que más consume (cada 4 s): RAM sumada por programa y % de procesador entre dos mediciones
        if ($vuelta % 2 -eq 0) {
            try {
                $ahora = [DateTime]::UtcNow
                $g = @{}
                foreach ($pr in [System.Diagnostics.Process]::GetProcesses()) {
                    if ($pr.Id -eq $PID -or $pr.Id -le 4 -or $pr.ProcessName -in 'Idle', 'System', 'Registry', 'Memory Compression', 'svchost', 'csrss', 'dwm', 'lsass', 'services', 'wininit', 'smss', 'fontdrvhost') { continue }
                    $k = $pr.ProcessName
                    if (-not $g.ContainsKey($k)) { $g[$k] = @{ Ram = 0.0; Cpu = 0.0; Ruta = '' } }
                    $g[$k].Ram += [double]$pr.WorkingSet64
                    try { $g[$k].Cpu += $pr.TotalProcessorTime.TotalSeconds } catch {}
                    if (-not $g[$k].Ruta -and -not $desc.ContainsKey($k)) { try { $g[$k].Ruta = $pr.MainModule.FileName } catch {} }
                }
                $dt = if ($prevCpuT) { ($ahora - $prevCpuT).TotalSeconds } else { 0 }
                $lista = foreach ($k in $g.Keys) {
                    $pc = if ($dt -gt 0 -and $prevCpu.ContainsKey($k)) { [math]::Max([double]0, ($g[$k].Cpu - $prevCpu[$k]) / $dt / $nucleos * 100) } else { 0.0 }
                    if (-not $desc.ContainsKey($k)) {
                        $d = ''
                        if ($g[$k].Ruta) { try { $d = "$([Diagnostics.FileVersionInfo]::GetVersionInfo($g[$k].Ruta).FileDescription)".Trim() } catch {} }
                        $desc[$k] = if ($d -and $d.Length -le 40) { $d } else { $k }
                    }
                    [pscustomobject]@{ Nombre = $desc[$k]; Ram = $g[$k].Ram; Cpu = $pc }
                }
                $prevCpu = @{}; foreach ($k in $g.Keys) { $prevCpu[$k] = $g[$k].Cpu }; $prevCpuT = $ahora
                $top = @($lista | Sort-Object Ram -Descending | Select-Object -First 3)
                $cpuMax = $lista | Sort-Object Cpu -Descending | Select-Object -First 1
                if ($cpuMax -and $cpuMax.Cpu -ge 20 -and -not ($top | Where-Object { $_.Nombre -eq $cpuMax.Nombre })) { $top = @($cpuMax) + @($top | Select-Object -First 2) }
                $V.Top = $top
            } catch {}
        }
        # Protección y salud del disco: al empezar y cada 5 minutos
        if ($vuelta % 150 -eq 0) {
            try {
                $p = @{ Rt = $null; Edad = $null; OtroAV = ''; Firewall = $null; Reinicio = $false }
                try { $mp = Get-MpComputerStatus -ErrorAction Stop; if ("$($mp.AMRunningMode)" -match 'Normal|^$') { $p.Rt = [bool]$mp.RealTimeProtectionEnabled; $p.Edad = [int]$mp.AntivirusSignatureAge } } catch {}
                try { $p.OtroAV = (@(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction Stop | Where-Object { "$($_.displayName)" -notmatch 'Defender' } | ForEach-Object { "$($_.displayName)" }) -join ', ') } catch {}
                try { $perf = @(Get-NetFirewallProfile -ErrorAction Stop); $p.Firewall = (@($perf | Where-Object { "$($_.Enabled)" -eq 'True' }).Count -eq $perf.Count) } catch {}
                $p.Reinicio = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
                $V.Prot = [pscustomobject]$p
            } catch {}
            try {
                $part = Get-Partition -DriveLetter ($env:SystemDrive.TrimEnd(':')) -ErrorAction Stop
                $pd = Get-PhysicalDisk -ErrorAction Stop | Where-Object { "$($_.DeviceId)" -eq "$($part.DiskNumber)" } | Select-Object -First 1
                $rc = $null; try { $rc = $pd | Get-StorageReliabilityCounter -ErrorAction Stop } catch {}
                $V.Disco = [pscustomobject]@{ Salud = "$($pd.HealthStatus)"; Tipo = "$($pd.MediaType)"; Bus = "$($pd.BusType)"; Desgaste = $(if ($rc) { $rc.Wear } else { $null }); Temp = $(if ($rc) { $rc.Temperature } else { $null }) }
            } catch {}
            $V.ProtVer++
        }
        $vuelta++
        Start-Sleep -Milliseconds 2000
    }
}
function Start-Vivo {
    try {
        $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'MTA'; $rs.Open()
        $ps = [powershell]::Create(); $ps.Runspace = $rs
        [void]$ps.AddScript($script:VivoScript).AddArgument($script:Vivo)
        $script:VivoPS = $ps; [void]$ps.BeginInvoke()
    } catch {}
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromSeconds(2)
    $t.Add_Tick({ Update-Vivo })
    $script:VivoTimer = $t; $t.Start()
}
function Format-Velocidad { param([double]$Bits)
    if ($Bits -lt 0) { return '…' }
    if ($Bits -ge 1e6) { [string]::Format($TallerEs, '{0:N1} Mb/s', $Bits / 1e6) } else { [string]::Format($TallerEs, '{0:N0} kb/s', $Bits / 1e3) }
}
function Set-BarraVivo { param($A, $B, $Borde, [double]$Pct)
    $p = [math]::Max([double]0, [math]::Min([double]100, $Pct))
    $A.Width = New-Object System.Windows.GridLength($p, [System.Windows.GridUnitType]::Star)
    $B.Width = New-Object System.Windows.GridLength((100 - $p), [System.Windows.GridUnitType]::Star)
    $Borde.Background = Pincel $(if ($p -ge 90) { $Pal.BAD } elseif ($p -ge 75) { $Pal.WARN } else { $Pal.OK })
}
function Update-Vivo {
    $V = $script:Vivo
    $V.Activo = ($pgInicio.Visibility -eq 'Visible' -and $Win.WindowState -ne 'Minimized')
    if (-not $V.Activo) { return }
    if ($V.Cpu -ge 0) { $txtVivoCpu.Text = "$($V.Cpu) %"; Set-BarraVivo $cVivoCpuA $cVivoCpuB $bdVivoCpu $V.Cpu }
    if ($V.RamTotal -gt 0) {
        $txtVivoRam.Text = [string]::Format($TallerEs, '{0:N1} de {1:N0} GB', $V.RamUsada / 1GB, $V.RamTotal / 1GB)
        Set-BarraVivo $cVivoRamA $cVivoRamB $bdVivoRam (100 * $V.RamUsada / $V.RamTotal)
    }
    $txtVivoRed.Text = "↓ $(Format-Velocidad $V.Baja)"; $txtVivoRedSub.Text = "↑ $(Format-Velocidad $V.Sube)"
    if ($V.Arranque) {
        $up = (Get-Date) - [datetime]$V.Arranque
        $txtVivoUp.Text = if ($up.TotalDays -ge 1) { Plural ([math]::Floor($up.TotalDays)) 'día' 'días' } elseif ($up.TotalHours -ge 1) { Plural ([math]::Floor($up.TotalHours)) 'hora' 'horas' } else { "$([math]::Max(1, [math]::Floor($up.TotalMinutes))) min" }
        $txtVivoUpSub.Text = if ($up.TotalDays -ge 7) { 'conviene reiniciar' } else { 'desde el último reinicio' }
        $txtVivoUpSub.Foreground = Pincel $(if ($up.TotalDays -ge 7) { $Pal.WARN } else { $Pal.MUTE })
        $script:DiasEncendida = $up.TotalDays
    }
    try {
        $pw = [System.Windows.Forms.SystemInformation]::PowerStatus
        if ([int]($pw.BatteryChargeStatus -band [System.Windows.Forms.BatteryChargeStatus]::NoSystemBattery) -ne 0 -or "$($pw.BatteryChargeStatus)" -eq 'Unknown') { $ccVivoBat.Visibility = 'Collapsed' }
        else {
            $ccVivoBat.Visibility = 'Visible'
            $pct = [int][math]::Round($pw.BatteryLifePercent * 100)
            $txtVivoBat.Text = "$pct %"
            $txtVivoBatSub.Text = if ("$($pw.PowerLineStatus)" -eq 'Online') { if ($pct -ge 99) { 'enchufada, completa' } else { 'cargando' } }
                elseif ($pw.BatteryLifeRemaining -gt 0) { $m = [int]($pw.BatteryLifeRemaining / 60); "quedan ~$(if ($m -ge 60) { "$([math]::Floor($m / 60)) h $($m % 60) min" } else { "$m min" })" }
                else { 'a batería' }
        }
    } catch { $ccVivoBat.Visibility = 'Collapsed' }
    $top = @($V.Top)
    if ($top.Count) {
        $txtTopProc.Text = 'Lo que más consume ahora: ' + (($top | ForEach-Object { "$($_.Nombre) $(Format-Bytes $_.Ram)$(if ($_.Cpu -ge 1) { ' · ' + [string]::Format($TallerEs, '{0:N0} %', $_.Cpu) })" }) -join '   ·   ')
    }
    if ($V.ProtVer -ne $script:ProtVista) { $script:ProtVista = $V.ProtVer; Update-Proteccion; Update-DiscoSalud; Update-Sugerencia }
}
function Update-Proteccion {
    $p = $script:Vivo.Prot
    if (-not $p) { return }
    $filas = New-Object System.Collections.Generic.List[object]
    $mal = $false
    function Fila { param($T, $S, [string]$Estado) $filas.Add([pscustomobject]@{ Texto = $T; Sub = $S; SubVis = $(if ($S) { 'Visible' } else { 'Collapsed' }); Color = (Pincel $(switch ($Estado) { 'ok' { $Pal.OK } 'mal' { $Pal.BAD } 'rev' { $Pal.WARN } default { $Pal.SOFT } })); Valor = ''; ColorValor = (Pincel $Pal.MUTE) }) }
    if ($null -ne $p.Rt) {
        if ($p.Rt) { Fila 'Antivirus activo (Microsoft Defender)' $(if ($null -ne $p.Edad -and $p.Edad -gt 3) { "La lista de virus tiene $($p.Edad) días: conviene actualizarla." } else { 'Lista de virus al día.' }) $(if ($null -ne $p.Edad -and $p.Edad -gt 3) { 'rev' } else { 'ok' }); if ($p.Edad -gt 3) { $mal = $true } }
        else { Fila 'La protección en tiempo real está apagada' 'Defender no está revisando lo que abrís.' 'mal'; $mal = $true }
    } elseif ($p.OtroAV) { Fila "Antivirus activo: $($p.OtroAV)" 'Defender queda en espera porque usás otro antivirus.' 'ok' }
    else { Fila 'No se pudo ver el estado del antivirus' '' 'info' }
    if ($null -ne $p.Firewall) { if ($p.Firewall) { Fila 'Firewall activado' '' 'ok' } else { Fila 'El firewall está apagado en alguna red' '' 'mal'; $mal = $true } }
    if ($p.Reinicio) { Fila 'Windows necesita reiniciar' 'Para terminar de instalar actualizaciones.' 'rev' } else { Fila 'Sin reinicios pendientes' '' 'ok' }
    $lstProteccion.ItemsSource = $filas.ToArray()
    $btnProteccion.Visibility = if ($mal) { 'Visible' } else { 'Collapsed' }
}
function Update-DiscoSalud {
    $d = $script:Vivo.Disco
    if (-not $d) { $txtDiscoSalud.Visibility = 'Collapsed'; return }
    $partes = @()
    $tipo = if ($d.Bus -eq 'NVMe') { 'SSD NVMe' } elseif ($d.Tipo -eq 'SSD') { 'SSD' } elseif ($d.Tipo -eq 'HDD') { 'Disco rígido' } else { 'Disco' }
    $salud = switch ($d.Salud) { 'Healthy' { 'salud buena' } 'Warning' { 'salud: revisar' } 'Unhealthy' { 'salud: falla' } default { '' } }
    $partes += "$tipo$(if ($salud) { ", $salud" })"
    if ($null -ne $d.Desgaste -and $d.Tipo -eq 'SSD' -or $d.Bus -eq 'NVMe') { if ($null -ne $d.Desgaste) { $partes += "desgaste $($d.Desgaste) %" } }
    if ($d.Temp -gt 0) { $partes += "$($d.Temp) °C" }
    $txtDiscoSalud.Text = $partes -join ' · '
    $txtDiscoSalud.Foreground = Pincel $(if ($d.Salud -eq 'Unhealthy') { $Pal.BAD } elseif ($d.Salud -eq 'Warning' -or $d.Desgaste -ge 80) { $Pal.WARN } else { $Pal.MUTE })
    $txtDiscoSalud.Visibility = 'Visible'
}
# Lo último que hizo cada sección (sale del registro de acciones)
function Get-UltimasAcciones {
    $res = New-Object System.Collections.Generic.List[object]
    $lineas = @()
    foreach ($a in @(Get-ChildItem (Join-Path $TallerDatos 'logs') -Filter '*.log' -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 3)) { $lineas += @(Get-Content $a.FullName -Encoding UTF8 -ErrorAction SilentlyContinue) }
    $buscar = @(
        @('Limpieza', '[Limpiar] Liberaste', 'Limpiar'),
        @('Optimización', '[Optimizar] Ejecutar iniciado', 'Optimizar'),
        @('Actualización de programas', '[Actualizar] Ejecutar iniciado', 'Actualizar'),
        @('Revisión de seguridad', '[Seguridad] Análisis', 'Seguridad')
    )
    foreach ($b in $buscar) {
        $l = @($lineas | Where-Object { $_.Contains($b[1]) } | Sort-Object | Select-Object -Last 1)
        $fecha = $null
        if ($l.Count) { try { $fecha = [datetime]::ParseExact($l[0].Substring(0, 19), 'yyyy-MM-dd HH:mm:ss', $Inv) } catch {} }
        if ($fecha) {
            $dias = ((Get-Date).Date - $fecha.Date).Days
            $cuando = if ($dias -eq 0) { 'hoy' } elseif ($dias -eq 1) { 'ayer' } elseif ($dias -lt 60) { "hace $dias días" } else { "hace $([math]::Floor($dias / 30)) meses" }
            $sub = if ($b[0] -eq 'Limpieza' -and $l[0] -match 'Liberaste ([\d\.,]+ [KMGT]?B)') { "liberó $($matches[1])" } else { '' }
            $res.Add([pscustomobject]@{ Texto = $b[0]; Sub = $sub; SubVis = $(if ($sub) { 'Visible' } else { 'Collapsed' }); Valor = $cuando; Dias = $dias; Color = (Pincel $(if ($dias -gt 45) { $Pal.WARN } else { $Pal.OK })); ColorValor = (Pincel $(if ($dias -gt 45) { $Pal.WARN } else { $Pal.MUTE })) })
        } else {
            $res.Add([pscustomobject]@{ Texto = $b[0]; Sub = 'todavía no la hiciste en esta PC'; SubVis = 'Visible'; Valor = ''; Dias = 9999; Color = (Pincel $Pal.SOFT); ColorValor = (Pincel $Pal.MUTE) })
        }
    }
    $res.ToArray()
}
# Qué cambió entre los dos últimos diagnósticos
function Update-Cambios { param($Hist)
    $filas = New-Object System.Collections.Generic.List[object]
    if (@($Hist).Count -ge 2) {
        $a = $Hist[1]; $b = $Hist[0]
        $antes = @{}; foreach ($c in @($a.Categorias | Where-Object { $_ })) { $antes["$($c.Nombre)"] = [int]$c.Valor }
        foreach ($c in @($b.Categorias | Where-Object { $_ })) {
            $n = "$($c.Nombre)"; if (-not $antes.ContainsKey($n)) { continue }
            $d = [int]$c.Valor - $antes[$n]
            if ($d -ne 0) { $filas.Add([pscustomobject]@{ Texto = $n; Sub = ''; SubVis = 'Collapsed'; Valor = "$($antes[$n]) → $([int]$c.Valor) $(if ($d -gt 0) { '↑' } else { '↓' })"; Color = (Pincel $(if ($d -gt 0) { $Pal.OK } else { $Pal.WARN })); ColorValor = (Pincel $(if ($d -gt 0) { $Pal.OK } else { $Pal.WARN })) }) }
        }
        $pa = @($a.Prioridades | Where-Object { $_ } | ForEach-Object { "$($_.Componente)" })
        $pb = @($b.Prioridades | Where-Object { $_ } | ForEach-Object { "$($_.Componente)" })
        foreach ($x in @($pa | Where-Object { $_ -notin $pb } | Select-Object -First 2)) { $filas.Add([pscustomobject]@{ Texto = "Se arregló: $x"; Sub = ''; SubVis = 'Collapsed'; Valor = '✓'; Color = (Pincel $Pal.OK); ColorValor = (Pincel $Pal.OK) }) }
        foreach ($x in @($pb | Where-Object { $_ -notin $pa } | Select-Object -First 2)) { $filas.Add([pscustomobject]@{ Texto = "Nuevo: $x"; Sub = ''; SubVis = 'Collapsed'; Valor = 'revisar'; Color = (Pincel $Pal.WARN); ColorValor = (Pincel $Pal.WARN) }) }
    }
    $lstCambios.ItemsSource = @($filas | Select-Object -First 5)
    $txtCambiosTit.Visibility = if ($filas.Count) { 'Visible' } else { 'Collapsed' }
}
# Una sola sugerencia, la más útil para hacer ahora
# La batería gastada pasó a ser solo un dato (2.0.2): diagnósticos viejos que la marcaban como alarma no la muestran
function Get-PriosVigentes { param($H) @($H.Prioridades | Where-Object { $_ -and -not ("$($_.Componente)" -eq 'Batería' -and "$($_.Nivel)" -in 'FALLA', 'REVISAR') }) }
function Update-Sugerencia {
    $hist = @(Get-Historial -Max 1)
    $prios = if ($hist.Count) { @(Get-PriosVigentes $hist[0]) } else { @() }
    $sug = $null; $script:SugComp = ''
    $falla = $prios | Where-Object { "$($_.Nivel)" -eq 'FALLA' } | Select-Object -First 1
    $p = $script:Vivo.Prot
    $libre = 1.0; try { $di = New-Object System.IO.DriveInfo ($env:SystemDrive.TrimEnd(':')); $libre = $di.AvailableFreeSpace / [double]$di.TotalSize } catch {}
    $ult = @(Get-UltimasAcciones)
    $limp = $ult | Where-Object { $_.Texto -eq 'Limpieza' } | Select-Object -First 1
    if ($falla) {
        $h = New-Hallazgo $falla
        $sug = @('mal', 'E7BA', "$($falla.Componente)", "$($falla.Detalle)", $h.Boton, "hallazgo:$($h.Destino)")
        $script:SugComp = "$($falla.Componente)"
    } elseif ($p -and $p.Reinicio) {
        $sug = @('rev', 'E777', 'Windows necesita reiniciar', 'Hay actualizaciones esperando un reinicio para terminar de instalarse. Guardá lo que estés haciendo antes.', 'Reiniciar ahora', 'reiniciar')
    } elseif ($p -and ($p.Rt -eq $false -or $p.Firewall -eq $false)) {
        $sug = @('mal', 'EA18', 'Hay una protección de Windows apagada', 'El antivirus o el firewall no están funcionando del todo.', 'Ir a Seguridad', 'Seguridad')
    } elseif ($libre -lt 0.10) {
        $sug = @('rev', 'EDA2', "Te queda poco espacio en $env:SystemDrive", "Menos del 10 % libre: Windows se pone lento y no puede actualizarse.", 'Ver qué ocupa', 'Espacio')
    } elseif ($script:DiasEncendida -ge 7) {
        $sug = @('rev', 'E777', "Hace $([math]::Floor($script:DiasEncendida)) días que no reiniciás", 'Reiniciar (no apagar) libera memoria y termina actualizaciones pendientes.', 'Reiniciar ahora', 'reiniciar')
    } elseif (-not $hist.Count) {
        $sug = @('info', 'E95E', 'Todavía no analizaste esta PC', 'El diagnóstico tarda unos minutos y solo mira: no cambia nada.', 'Diagnosticar', 'diagnosticar')
    } elseif (((Get-Date) - (Get-FechaHist $hist[0])).TotalDays -gt 30) {
        $sug = @('info', 'E95E', "Hace $([math]::Floor(((Get-Date) - (Get-FechaHist $hist[0])).TotalDays)) días del último diagnóstico", 'Conviene repetirlo una vez por mes para ver cómo viene la PC.', 'Diagnosticar', 'diagnosticar')
    } elseif ($limp -and $limp.Dias -gt 30) {
        $sug = @('info', 'E74D', $(if ($limp.Dias -ge 9999) { 'Todavía no limpiaste esta PC' } else { "Hace $($limp.Dias) días que no limpiás" }), 'Temporales, cachés y restos de programas se van juntando solos.', 'Ir a Limpiar', 'Limpiar')
    } else {
        $rev = $prios | Where-Object { "$($_.Nivel)" -eq 'REVISAR' } | Select-Object -First 1
        if ($rev) { $h = New-Hallazgo $rev; $sug = @('rev', 'E7BA', "$($rev.Componente)", "$($rev.Detalle)", $h.Boton, "hallazgo:$($h.Destino)"); $script:SugComp = "$($rev.Componente)" }
    }
    if (-not $sug) {
        $sug = @('ok', 'E73E', 'Tu PC está en orden', 'No hay nada urgente para hacer. Si querés, el mantenimiento completo revisa todo junto.', 'Mantenimiento completo', 'Mantenimiento')
    }
    $tinta = switch ($sug[0]) { 'mal' { $Pal.BAD } 'rev' { $Pal.WARN } 'ok' { $Pal.OK } default { $Tonos.Azul[0] } }
    $fondo = switch ($sug[0]) { 'mal' { $Pal.BADT } 'rev' { $Pal.WARNT } 'ok' { $Pal.OKT } default { $Tonos.Azul[1] } }
    $bxSugerencia.BorderBrush = Pincel $tinta; $bdSugIco.Background = Pincel $fondo; $txtSugIco.Foreground = Pincel $tinta
    $txtSugIco.Text = Glifo $sug[1]; $txtSugTit.Text = $sug[2]; $txtSugSub.Text = $sug[3]
    $btnSugerencia.Content = $sug[4]; $btnSugerencia.Tag = $sug[5]
    $bxSugerencia.Visibility = 'Visible'
}
function Get-FechaHist { param($H)
    $f = [datetime]::MinValue
    if ([datetime]::TryParse("$($H.Fecha)", $Inv, [Globalization.DateTimeStyles]::None, [ref]$f)) { return $f }
    return (Get-Date)
}
$btnSugerencia.Add_Click({
    $t = "$($this.Tag)"
    switch -Wildcard ($t) {
        'reiniciar' { Show-Dialogo -Titulo '¿Reiniciar la PC ahora?' -Texto 'Guardá lo que tengas abierto. Se reinicia enseguida.' -Si 'Reiniciar' -No 'Ahora no' -Icono 'E777' -Tono 'Ambar' -AlAceptar { Start-Process shutdown.exe -ArgumentList '/r /t 5' -WindowStyle Hidden } }
        'diagnosticar' { Go-To 'Diag' }
        'hallazgo:*' { $d = $t.Substring(9); if ($d -eq 'INFORME') { Open-Archivo $script:UltimoHtml } elseif ($d -like 'ms-settings:*') { Start-Process $d } else { Go-To $d } }
        default { Go-To $t }
    }
})
$btnProteccion.Add_Click({ Go-To 'Seguridad' })

function Update-Inicio {
    $hist = @(Get-Historial -Max 10)
    $bxAdmin.Visibility = if (Test-Admin) { 'Collapsed' } else { 'Visible' }
    Update-Disco
    $lstUltimos.ItemsSource = @(Get-UltimasAcciones)
    Update-Sugerencia
    if (-not $hist.Count) {
        $bxVacio.Visibility = 'Visible'; $gdResumen.Visibility = 'Collapsed'
        $bxDiagVacio.Visibility = 'Visible'; $gdDiagRes.Visibility = 'Collapsed'
        $btnDiagInforme.IsEnabled = $false
        return
    }
    $bxVacio.Visibility = 'Collapsed'; $gdResumen.Visibility = 'Visible'
    $bxDiagVacio.Visibility = 'Collapsed'; $gdDiagRes.Visibility = 'Visible'

    $u = $hist[0]
    $total = [int]$u.Total
    $prios = @(Get-PriosVigentes $u)
    $cosas = if ($prios.Count -eq 0) { 'Nada para mejorar' } elseif ($prios.Count -eq 1) { '1 cosa para mejorar' } else { "$($prios.Count) cosas para mejorar" }
    $cuando = Format-FechaCorta "$($u.Fecha)"

    # Inicio
    Set-Arco $arcInicio $total 84 7
    if ($script:PuntajeMostrado -ne "$($u.Fecha)") { $script:PuntajeMostrado = "$($u.Fecha)"; Start-ContarPuntaje $total } else { $txtScore.Text = "$total" }
    $txtScoreTit.Text = Get-TituloPuntaje $total
    $txtScoreSub.Text = "$cosas. Diagnóstico de $cuando."
    $cats = @($u.Categorias | Where-Object { $_ } | ForEach-Object {
        $pr = New-Proporcion ([int]$_.Valor)
        [pscustomobject]@{ Nombre = "$($_.Nombre)"; Valor = [int]$_.Valor; Color = (ColorValorApp ([int]$_.Valor)); Lleno = $pr[0]; Vacio = $pr[1] }
    })
    $lstCats.ItemsSource = $cats
    $todo = @($prios | Where-Object { "$($_.Componente)" -ne $script:SugComp } | Select-Object -First 4 | ForEach-Object { New-Hallazgo $_ })
    $lstTodo.ItemsSource = $todo
    $txtTodoVacio.Visibility = if ($todo.Count) { 'Collapsed' } else { 'Visible' }
    $lstHist.ItemsSource = @($hist | Select-Object -Skip 1 -First 3 | ForEach-Object {
        [pscustomobject]@{ Titulo = "$($_.Total) de 100 · $($_.Estado)"; Fecha = (Format-FechaCorta "$($_.Fecha)"); Html = "$($_.Html)"; Color = (ColorValorApp ([int]$_.Total)) }
    })
    $txtHistVacio.Visibility = if ($hist.Count -gt 1) { 'Collapsed' } else { 'Visible' }
    Show-Evolucion @($hist | Select-Object -First 8)
    Update-Cambios $hist


    # Diagnóstico
    $txtDiagScore.Text = "$total"
    Set-Arco $arcDiag $total 92 7
    $txtDiagTit.Text = Get-TituloPuntaje $total
    $txtDiagDelta.Text = if ($hist.Count -gt 1) {
        $dif = $total - [int]$hist[1].Total
        if ($dif -gt 0) { "$dif $(if ($dif -eq 1) { 'punto' } else { 'puntos' }) más que el anterior" } elseif ($dif -lt 0) { "$(-$dif) $(if ($dif -eq -1) { 'punto' } else { 'puntos' }) menos que el anterior" } else { 'Igual que el anterior' }
    } else { "Diagnóstico de $cuando" }
    $hb = @($hist | Select-Object -First 6)
    [array]::Reverse($hb)
    $ultimo = $hb.Count - 1
    $barras = New-Object System.Collections.Generic.List[object]
    $i = 0
    foreach ($h in $hb) {
        $t = [int]$h.Total
        $fe = "$($h.Fecha)"
        $col = ColorValorApp $t
        $barras.Add([pscustomobject]@{
            Puntos = "$t"
            Color = $col
            Fondo = $(if ($i -eq $ultimo) { FondoDeColor $col } else { $Pal.GRAYT })
            Etiqueta = $(if ($fe.Length -ge 16) { $fe.Substring(8, 2) + '/' + $fe.Substring(5, 2) + ' ' + $fe.Substring(11, 5) } elseif ($fe.Length -ge 10) { $fe.Substring(8, 2) + '/' + $fe.Substring(5, 2) } else { '' })
        })
        $i++
    }
    $lstHistBar.ItemsSource = $barras.ToArray()
    $lstHistBar.Visibility = if ($barras.Count -ge 2) { 'Visible' } else { 'Collapsed' }
    $iconoCat = @{ Hardware = 'E770'; Windows = 'E713'; Seguridad = 'EA18'; Rendimiento = 'EC4A' }
    $lstDiagCats.ItemsSource = @($cats | ForEach-Object {
        $tono = FondoDeColor $_.Color
        [pscustomobject]@{ Nombre = $_.Nombre; Valor = $_.Valor; Color = $_.Color; Lleno = $_.Lleno; Vacio = $_.Vacio; Tinta = $_.Color; Fondo = $tono; Icono = (Glifo $(if ($iconoCat.ContainsKey($_.Nombre)) { $iconoCat[$_.Nombre] } else { 'E946' })) }
    })
    $lstDiag.ItemsSource = @($prios | ForEach-Object { New-Hallazgo $_ })
    $txtDiagCuenta.Text = "$cosas · diagnóstico de $cuando"

    $script:UltimoHtml = "$($u.Html)"
    $script:UltimoTxt  = "$($u.Txt)"
    $btnDiagInforme.IsEnabled = [bool]$script:UltimoHtml
    if (-not $script:Trabajo) { $txtIniciar.Text = 'Diagnosticar de nuevo' }
}

# --- Diagnóstico en segundo plano ----------------------------------------
$script:Sync = $null
$script:Trabajo = $null
$Timer = New-Object System.Windows.Threading.DispatcherTimer
$Timer.Interval = [TimeSpan]::FromMilliseconds(250)

function Start-Diagnostico {
    if ($script:TrabajoMod) { Show-Dialogo -Titulo 'Esperá a que termine' -Texto 'Hay una sección trabajando. Cuando termine, vas a poder empezar el diagnóstico.' -Si 'Entendido' -No '' -Icono 'E916'; return }
    if ($script:Trabajo) { return }
    $btnIniciar.IsEnabled = $false; $txtIniciar.Text = 'Diagnosticando...'
    $rbNormal.IsEnabled = $false; $rbCompleto.IsEnabled = $false; $chkAnon.IsEnabled = $false
    $bxProgreso.Visibility = 'Visible'; $bxFin.Visibility = 'Collapsed'
    $txtLog.Clear(); Set-Barra $cDiagA $cDiagB 0; $txtPaso.Text = 'Preparando...'; $txtDiagTiempo.Text = ''

    $script:Sync = [hashtable]::Synchronized(@{
        Log = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
        Paso = 0; Total = 17; Estado = 'Preparando'
        Resultado = $null; Archivos = $null; Error = $null; Terminado = $false
    })
    $iss = [initialsessionstate]::CreateDefault()
    $iss.ExecutionPolicy = 'Bypass'
    $rs = [runspacefactory]::CreateRunspace($iss)
    $rs.ApartmentState = 'STA'
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($Ruta, $Completo, $Anon, $Sync)
        # Los números que muestra el módulo, como se escriben acá (370,1 GB). Los datos guardados usan la invariante.
        try { [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo('es-AR') } catch {}
        try { & $Ruta -Completo:$Completo -Anonimizar:$Anon -Sync $Sync | Out-Null }
        catch { $Sync.Error = '{0} | {1} | {2}' -f $_.Exception.Message, ("$($_.InvocationInfo.PositionMessage)" -replace '\s+', ' '), ($_.ScriptStackTrace -replace '\s+', ' ') }
        finally { $Sync.Terminado = $true }
    })
    [void]$ps.AddArgument((Join-Path $AppDir 'modules\Diagnostico.ps1'))
    [void]$ps.AddArgument([bool]$rbCompleto.IsChecked)
    [void]$ps.AddArgument([bool]$chkAnon.IsChecked)
    [void]$ps.AddArgument($script:Sync)
    $script:Trabajo = @{ PS = $ps; RS = $rs; H = $ps.BeginInvoke(); Inicio = Get-Date }
    Write-TallerLog 'App' ('Diagnóstico iniciado (modo {0})' -f $(if ($rbCompleto.IsChecked) { 'completo' } else { 'normal' }))
    $Timer.Start()
}

function Complete-Diagnostico {
    try { [void]$script:Trabajo.PS.EndInvoke($script:Trabajo.H) } catch {}
    try { $script:Trabajo.PS.Dispose(); $script:Trabajo.RS.Close() } catch {}
    $script:Trabajo = $null
    $btnIniciar.IsEnabled = $true; $txtIniciar.Text = 'Diagnosticar de nuevo'
    $rbNormal.IsEnabled = $true; $rbCompleto.IsEnabled = $true; $chkAnon.IsEnabled = $true
    $bxProgreso.Visibility = 'Collapsed'
    $s = $script:Sync
    if ($s.Archivos) {
        $p = $s.Resultado.Puntaje
        $bdFinIco.Background = Pincel $Pal.OKT; $txtFinIco.Foreground = Pincel $Pal.OK; $txtFinIco.Text = Glifo 'E73E'
        $txtFin.Text = "Listo: $($p.Total) de 100"
        $txtFinSub.Text = "$($p.Veredicto)"
        $script:UltimoHtml = $s.Archivos.Html
        $script:UltimoTxt  = $s.Archivos.Txt
        $wpFin.Visibility = 'Visible'
        if (-not $Win.IsActive) { Show-Aviso -Titulo "Diagnóstico terminado: $($p.Total)/100" -Texto "$($p.Estado). $($p.Veredicto)" -Abrir $s.Archivos.Html }
    } else {
        $bdFinIco.Background = Pincel $Pal.BADT; $txtFinIco.Foreground = Pincel $Pal.BAD; $txtFinIco.Text = Glifo 'E7BA'
        $txtFin.Text = 'El diagnóstico no pudo terminar'
        $txtFinSub.Text = "Detalle: $($s.Error)`nEl registro completo está en Acerca de (arriba a la derecha) > Ver registro de acciones."
        $wpFin.Visibility = 'Collapsed'
        Write-TallerLog 'App' "Diagnóstico con error: $($s.Error)"
    }
    $bxFin.Visibility = 'Visible'
    Update-Inicio
}

$Timer.Add_Tick({
    $s = $script:Sync
    if (-not $s) { return }
    $linea = $null
    $sb = New-Object System.Text.StringBuilder
    while ($s.Log.TryDequeue([ref]$linea)) { [void]$sb.AppendLine($linea) }
    if ($sb.Length) { $txtLog.AppendText($sb.ToString()); $txtLog.ScrollToEnd() }
    Set-Barra $cDiagA $cDiagB ([math]::Min(99, 100 * $s.Paso / [math]::Max(1, $s.Total)))
    $seg = [int]((Get-Date) - $script:Trabajo.Inicio).TotalSeconds
    $txtPaso.Text = '{0} · paso {1} de {2}' -f $s.Estado, $s.Paso, $s.Total
    $txtDiagTiempo.Text = '{0}:{1:00}' -f [math]::Floor($seg / 60), ($seg % 60)
    if ($s.Terminado) { $Timer.Stop(); Complete-Diagnostico }
})

# --- Módulos (analizar / elegir / aplicar) -----------------------------------
$script:ModActual = ''
$script:ModFase = ''
$script:ModEstado = ''
$script:TrabajoMod = $null
$script:SyncMod = $null
$script:ModItems = @()
$script:AnchoOk = $true
$TimerMod = New-Object System.Windows.Threading.DispatcherTimer
$TimerMod.Interval = [TimeSpan]::FromMilliseconds(250)

# Qué se ve en la página del módulo: inicio (sin analizar), lista, trabajando o fin
function Set-ModEstado { param([string]$E)
    $script:ModEstado = $E
    $bxModInicio.Visibility = if ($E -eq 'inicio') { 'Visible' } else { 'Collapsed' }
    # En la pantalla de inicio del módulo ya está "Analizar ahora": el botón de arriba aparece después
    $btnModAnalizar.Visibility = if ($E -eq 'inicio') { 'Collapsed' } else { 'Visible' }
    $hay = @($script:ModItems).Count -gt 0
    $bxModResumen.Visibility = if ($E -eq 'lista' -and -not $script:ModTablero -and -not $script:ModTiles -and -not $script:ModEspacio) { 'Visible' } else { 'Collapsed' }
    if ($E -ne 'lista') { $bxEspacio.Visibility = 'Collapsed'; $script:ModEspacio = $false }
    $lstTablero.Visibility = if ($E -eq 'lista' -and $script:ModTablero) { 'Visible' } else { 'Collapsed' }
    $bxModTiles.Visibility = if ($E -eq 'lista' -and $script:ModTiles) { 'Visible' } else { 'Collapsed' }
    $bxModLista.Visibility = if ($E -eq 'lista' -and $hay -and -not $script:ModTiles) { 'Visible' } else { 'Collapsed' }
    $bxModProg.Visibility = if ($E -eq 'trabajando') { 'Visible' } else { 'Collapsed' }
    $bxModFin.Visibility = if ($E -eq 'fin') { 'Visible' } else { 'Collapsed' }
    $btnModLog.Visibility = if ($E -eq 'trabajando' -or $E -eq 'fin') { 'Visible' } else { 'Collapsed' }
    if ($E -ne 'trabajando' -and $E -ne 'fin') { $txtModLog.Visibility = 'Collapsed'; $txtModLogBtn.Text = 'Ver detalle técnico' }
    if ($E -ne 'lista') { $bxModPie.Visibility = 'Collapsed' }
    Update-Detalle
}

function Show-Modulo { param([string]$Clave)
    if ($Clave -ne $script:ModActual) {
        $script:ModActual = $Clave
        $txtModTit.Text = $ModInfo[$Clave].T
        $txtModSub.Text = if ($ModSub.ContainsKey($Clave)) { $ModSub[$Clave] } else { '' }
        $txtModDesc.Text = if ($ModCorto.ContainsKey($Clave)) { $ModCorto[$Clave] } else { $ModInfo[$Clave].D }
        $txtModIniIco.Text = if ($NavIcono.ContainsKey($Clave)) { Glifo $NavIcono[$Clave] } else { Glifo 'E946' }
        $txtDetNota.Text = if ($ModNota.ContainsKey($Clave)) { $ModNota[$Clave] } else { 'Nada se aplica hasta que toques el botón de abajo.' }
        $txtModAnalizar.Text = 'Analizar'
        $lstModRevisa.ItemsSource = @(if ($ModRevisa.ContainsKey($Clave)) { foreach ($r in $ModRevisa[$Clave]) { [pscustomobject]@{ Ico = (Glifo $r[0]); T = $r[1] } } })
        $txtModDura.Text = if ($ModDura.ContainsKey($Clave)) { $ModDura[$Clave] } else { '' }
        $txtModRevisaEtq.Visibility = if ($ModRevisa.ContainsKey($Clave)) { 'Visible' } else { 'Collapsed' }
        $btnModTodos.Visibility = if ($Clave -in 'Desinstalar', 'Asistente') { 'Collapsed' } else { 'Visible' }
        $lstMod.ItemsSource = $null
        $script:ModItems = @()
        $script:ModFase = ''
        $script:ModTablero = $false; $script:ModTiles = $false
        $bxModFiltro.Visibility = 'Collapsed'
        Set-ModEstado 'inicio'
    }
    $pgModulo.Visibility = 'Visible'
    if ($script:ModEstado -eq 'inicio') { $txtModUltima.Text = Get-UltimaVez $Clave }
    if (($Clave -eq 'Asistente' -or $Clave -eq 'Espacio') -and -not $script:TrabajoMod -and $script:ModEstado -eq 'inicio') { Start-Modulo 'Analizar' }
}

# ---------- Qué ocupa el disco: barra, tarjetas y pestañas ----------
# Una fila de datos por disco revisado (la manda el módulo como info:espd|prefijo|nombre|total=..;libre=..;...)
function Get-EspDiscos {
    $lista = New-Object System.Collections.Generic.List[object]
    foreach ($i in @($script:ModItems | Where-Object { "$($_.Id)" -like 'info:espd|*' })) {
        $p = "$($i.Id)".Split('|')
        if ($p.Count -lt 4) { continue }
        $o = [ordered]@{ Pre = $p[1]; Nombre = $p[2]; total = 0.0; libre = 0.0; sobra = 0.0; tuyo = 0.0; juegos = 0.0; windows = 0.0 }
        foreach ($kv in $p[3].Split(';')) {
            $k, $v = $kv.Split('=', 2); $n = 0.0
            if ($k -and [double]::TryParse("$v", [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$n)) { $o[$k] = [double]$n }
        }
        $lista.Add([pscustomobject]$o)
    }
    $lista.ToArray()
}
function New-EspBarra { param($D)
    [double]$sob = $D.sobra; [double]$tu = $D.tuyo; [double]$jue = $D.juegos; [double]$tot = $D.total; [double]$lib = $D.libre
    [double]$winN = [math]::Max([double]0, [double]$D.windows - $sob)       # los restos suelen estar dentro de "programas": no se cuentan dos veces
    [double]$otros = [math]::Max([double]0, $tot - $sob - $tu - $jue - $winN)
    $lleno = ($lib -gt 0 -and ($lib / ($tot + $lib)) -lt 0.10)
    $fila = New-Object System.Windows.Controls.StackPanel
    $fila.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $cab = New-Object System.Windows.Controls.Grid
    $t1 = New-Object System.Windows.Controls.TextBlock
    $t1.Text = if ($lleno) { "$($D.Nombre) · casi lleno" } else { "$($D.Nombre)" }
    $t1.FontWeight = [System.Windows.FontWeights]::SemiBold; $t1.FontSize = 13.5
    $t1.Foreground = Pincel $(if ($lleno) { $Pal.BAD } else { $Pal.INK })
    $t2 = New-Object System.Windows.Controls.TextBlock
    $t2.Text = if ($lib -gt 0) { "$(Format-Bytes $lib) libres de $(Format-Bytes ($tot + $lib))" } else { "$(Format-Bytes $tot) revisados" }
    $t2.FontSize = 12; $t2.Foreground = Pincel $Pal.MUTE; $t2.HorizontalAlignment = 'Right'; $t2.VerticalAlignment = 'Center'
    [void]$cab.Children.Add($t1); [void]$cab.Children.Add($t2)
    $bd = New-Object System.Windows.Controls.Border
    $bd.Height = 12; $bd.Margin = New-Object System.Windows.Thickness(0, 6, 0, 0); $bd.Background = Pincel '#E8EBF0'; $bd.CornerRadius = New-Object System.Windows.CornerRadius(6)
    $g = New-Object System.Windows.Controls.Grid
    $col = 0
    foreach ($seg in @(@($sob, '#0C8A6A'), @($tu, '#D98A1C'), @($jue, '#8A96AD'), @($winN, '#4A5568'), @($otros, '#C3CAD5'), @($lib, 'Transparent'))) {
        if ([double]$seg[0] -le 0) { continue }
        $cd = New-Object System.Windows.Controls.ColumnDefinition
        $cd.Width = New-Object System.Windows.GridLength([double]$seg[0], [System.Windows.GridUnitType]::Star)
        $g.ColumnDefinitions.Add($cd)
        $b = New-Object System.Windows.Controls.Border
        $b.Background = Pincel $(if ($lleno -and $seg[1] -eq 'Transparent') { $Pal.BADT } else { $seg[1] })
        [System.Windows.Controls.Grid]::SetColumn($b, $col); $col++
        [void]$g.Children.Add($b)
    }
    $bd.Child = $g
    $bd.Add_SizeChanged({ param($sender, $e)
        try { $sender.Clip = New-Object System.Windows.Media.RectangleGeometry((New-Object System.Windows.Rect(0, 0, $sender.ActualWidth, $sender.ActualHeight)), 6, 6) } catch {}
    })
    [void]$fila.Children.Add($cab); [void]$fila.Children.Add($bd)
    $fila
}
function Show-EspacioPanel {
    $script:EspDiscosDatos = @(Get-EspDiscos)
    $script:ModEspacio = ($script:ModActual -eq 'Espacio' -and $script:EspDiscosDatos.Count -gt 0)
    $bxEspacio.Visibility = if ($script:ModEspacio) { 'Visible' } else { 'Collapsed' }
    if (-not $script:ModEspacio) { return }
    # Botones para elegir disco (solo si se revisó más de uno)
    $wpEspDiscos.Children.Clear()
    $varios = $script:EspDiscosDatos.Count -gt 1
    $wpEspDiscos.Visibility = if ($varios) { 'Visible' } else { 'Collapsed' }
    if ($varios) {
        $ops = New-Object System.Collections.Generic.List[object]
        $ops.Add(@('todos', 'Todos'))
        foreach ($d in $script:EspDiscosDatos) { $ops.Add(@($d.Pre, ("$($d.Nombre)" -split ' ')[0])) }
        foreach ($op in $ops) {
            $b = New-Object System.Windows.Controls.Button
            $b.Style = $Win.FindResource('BtnSm'); $b.Content = $op[1]; $b.Tag = $op[0]; $b.Margin = New-Object System.Windows.Thickness(0, 0, 6, 0)
            $b.Add_Click({ Set-EspDisco "$($this.Tag)" })
            [void]$wpEspDiscos.Children.Add($b)
        }
    }
    Set-EspDisco 'todos'
}
function Set-EspDisco { param([string]$Disco)
    $script:EspDisco = $Disco
    foreach ($b in $wpEspDiscos.Children) {
        $sel = ("$($b.Tag)" -eq $Disco)
        $b.FontWeight = if ($sel) { [System.Windows.FontWeights]::Bold } else { [System.Windows.FontWeights]::Normal }
        $b.BorderBrush = Pincel $(if ($sel) { $Pal.ACC } else { $Pal.LINE })
        $b.Foreground = Pincel $(if ($sel) { $Pal.ACC } else { $Pal.INK })
    }
    $ver = @($script:EspDiscosDatos | Where-Object { $Disco -eq 'todos' -or $_.Pre -eq $Disco })
    # Una barra por disco
    $spEspBarras.Children.Clear()
    foreach ($d in $ver) { [void]$spEspBarras.Children.Add((New-EspBarra $d)) }
    # Tarjetas: totales de lo que se está viendo
    [double]$sob = 0; [double]$tu = 0; [double]$jue = 0; [double]$wn = 0
    foreach ($d in $ver) { $sob += [double]$d.sobra; $tu += [double]$d.tuyo; $jue += [double]$d.juegos; $wn += [double]$d.windows }
    $txtEspSobra.Text = Format-Bytes $sob; $txtEspTuyo.Text = Format-Bytes $tu; $txtEspJuegos.Text = Format-Bytes $jue; $txtEspWindows.Text = Format-Bytes $wn
    $primera = 'detalle'
    foreach ($t in 'sobra', 'tuyo', 'juegos') { if (@($script:ModItems | Where-Object { Test-EspTab $_ $t }).Count) { $primera = $t; break } }
    Set-EspTab $(if ($script:EspTab -and @($script:ModItems | Where-Object { Test-EspTab $_ $script:EspTab }).Count) { $script:EspTab } else { $primera })
}
function Test-EspTab { param($o, [string]$Tab)
    $g = "$($o.Grupo)"
    if ($g -eq '_esp') { return $false }
    if ($script:EspDisco -and $script:EspDisco -ne 'todos' -and -not $g.StartsWith($script:EspDisco)) { return $false }
    switch ($Tab) {
        'sobra'   { return $g.Contains('Se puede borrar') }
        'tuyo'    { return $g.Contains('Revisalo vos') }
        'juegos'  { return $g.Contains('Juegos instalados') }
        default   { return $g.Contains('Más detalle') }
    }
}
function Set-EspTab { param([string]$Tab)
    $script:EspTab = $Tab
    $lstMod.Items.Filter = [Predicate[object]]{ param($o) try { Test-EspTab $o $script:EspTab } catch { $true } }
    $colores = @{ sobra = '#0C8A6A'; tuyo = '#D98A1C'; juegos = '#8A96AD'; detalle = '#4A5568' }
    foreach ($par in @(@('sobra', $bdEspSobra), @('tuyo', $bdEspTuyo), @('juegos', $bdEspJuegos), @('detalle', $bdEspWindows))) {
        $sel = ($par[0] -eq $Tab)
        $par[1].BorderBrush = Pincel $(if ($sel) { $colores[$par[0]] } else { $Pal.LINE })
        $par[1].BorderThickness = New-Object System.Windows.Thickness($(if ($sel) { 2 } else { 1 }))
        $par[1].Background = Pincel $(if ($sel) { '#FFFFFF' } else { $Pal.SUR })
    }
    $txtEspTab.Text = switch ($Tab) {
        'sobra'   { 'Restos de programas que ya no tenés, temporales e instaladores que quedaron. Marcá lo que quieras y tocá Borrar: va a la papelera, carpeta incluida.' }
        'tuyo'    { 'Es tuyo: solo vos sabés qué sirve. Lo que tiene casilla se puede borrar desde acá (va a la papelera); lo demás, abrilo y decidí.' }
        'juegos'  { 'Para no perder partidas guardadas, los juegos se desinstalan desde su launcher (Steam, Epic, Xbox...).' }
        default   { 'Lo que Windows necesita y el detalle completo: qué tipo de archivos ocupan más, carpetas principales y archivos más grandes.' }
    }
    if (-not @($script:ModItems | Where-Object { Test-EspTab $_ $Tab }).Count) { $txtEspTab.Text = 'No hay nada en esta parte.' }
}
foreach ($b in $btnEspSobra, $btnEspTuyo, $btnEspJuegos, $btnEspWindows) { $b.Add_Click({ Set-EspTab "$($this.Tag)" }) }

# Recalcula el resumen, el texto del botón y el pie cada vez que cambia una casilla
function Update-Seleccion {
    $eleg = @($script:ModItems | Where-Object { $_.VerCheck -eq 'Visible' -and ($script:VerOcultos -or -not $_.Oculto) })
    $marc = @($eleg | Where-Object { $_.Marcado })
    $n = $marc.Count
    $bytes = 0.0
    foreach ($i in $marc) { $bytes += ConvertTo-Bytes $i.Tamano }
    $script:ModBytes = $bytes; $script:ModMarcados = $n

    $txtModSel.Text = if ($eleg.Count) { "$n de $($eleg.Count) marcados" } else { '' }
    $btnModAplicar.IsEnabled = ($n -gt 0)
    $bxModPie.Visibility = if ($script:ModEstado -eq 'lista' -and $eleg.Count) { 'Visible' } else { 'Collapsed' }

    $totales = @($script:ModItems | Where-Object { $_.Id -like 'info:total:*' })
    if ($script:ModActual -eq 'Espacio' -and $totales.Count) {
        $b = 0.0; foreach ($i in $totales) { $b += ConvertTo-Bytes $i.Tamano }
        $txtModResLbl.Text = 'Ocupado en lo que revisaste'; $txtModResNum.Text = Format-Bytes $b
        $txtModResSub.Text = 'Tocá cada cosa para ver qué es y abrila para decidir vos.'
    } elseif (-not @($script:ModItems).Count) {
        $txtModResLbl.Text = 'Resultado'; $txtModResNum.Text = 'Todo en orden'; $txtModResSub.Text = 'No hay nada para aplicar.'
    } elseif (-not $eleg.Count) {
        $txtModResLbl.Text = 'Resultado'; $txtModResNum.Text = 'Solo para leer'; $txtModResSub.Text = 'No hay nada para aplicar: revisá la lista de abajo.'
    } elseif ($script:ModEspacio) {
        $txtModResLbl.Text = 'Para borrar'; $txtModResNum.Text = Format-Bytes $bytes; $txtModResSub.Text = ''
        $txtModAplicar.Text = if ($n) { "Borrar $(Format-Bytes $bytes)" } else { 'Borrar lo marcado' }
    } elseif ($script:ModFase -eq 'Elegir' -and $script:ModActual -eq 'Espacio') {
        $txtModResLbl.Text = 'Elegidos'; $txtModResNum.Text = "$n"; $txtModResSub.Text = 'Un disco entero tarda de 1 a 5 minutos.'
        $txtModAplicar.Text = 'Revisar lo marcado'
    } elseif ($script:ModFase -eq 'Elegir') {
        $txtModResLbl.Text = 'Elegidos'; $txtModResNum.Text = "$n"; $txtModResSub.Text = "de $($eleg.Count). Después vas a ver qué se hace con cada uno."
        $txtModAplicar.Text = 'Revisar lo marcado'
    } elseif ($script:ModActual -eq 'Limpiar') {
        $txtModResLbl.Text = 'Podés liberar'; $txtModResNum.Text = Format-Bytes $bytes
        try {
            $d = New-Object System.IO.DriveInfo ($env:SystemDrive.TrimEnd(':'))
            $txtModResSub.Text = "Disco C: $(Format-Bytes $d.AvailableFreeSpace) libres → $(Format-Bytes ($d.AvailableFreeSpace + $bytes))"
        } catch { $txtModResSub.Text = '' }
        $txtModAplicar.Text = if ($n) { "Limpiar $(Format-Bytes $bytes)" } else { 'Limpiar' }
    } elseif ($script:ModActual -eq 'Actualizar') {
        $seg = @($marc | Where-Object { $_.Grupo -match '(?i)segur|soporte' }).Count
        $txtModResLbl.Text = 'Para actualizar'; $txtModResNum.Text = "$n"
        $txtModResSub.Text = if ($seg) { "$seg con fallas de seguridad o sin soporte" } else { "de $($eleg.Count) encontrados" }
        $txtModAplicar.Text = if ($n -eq 1) { 'Actualizar 1' } else { "Actualizar $n" }
    } else {
        $txtModResLbl.Text = if ($ModResumen.ContainsKey($script:ModActual)) { $ModResumen[$script:ModActual] } else { 'Marcados para aplicar' }
        $txtModResNum.Text = "$n"
        $txtModResSub.Text = if ($bytes -gt 0) { "de $($eleg.Count) · $(Format-Bytes $bytes)" } elseif ($script:ModActual -eq 'Ficha') { "de $($eleg.Count) secciones" } else { "de $($eleg.Count) que se pueden aplicar" }
        $verbo = if ($ModVerbo.ContainsKey($script:ModActual)) { $ModVerbo[$script:ModActual] } else { 'Aplicar' }
        $txtModAplicar.Text = if ($script:ModActual -in $ModSinConfirmar) { $verbo } else { "$verbo ($n)" }
    }
    Update-Detalle
}

# Panel derecho con el elemento elegido de la lista
function Update-Detalle {
    $ver = ($script:ModEstado -eq 'lista') -and (@($script:ModItems).Count -gt 0) -and $script:AnchoOk -and -not $script:ModTiles
    $bxModDet.Visibility = if ($ver) { 'Visible' } else { 'Collapsed' }
    if (-not $ver) { return }
    $it = $lstMod.SelectedItem
    if (-not $it) {
        $spDetVacio.Visibility = 'Visible'; $spDet.Visibility = 'Collapsed'
        $vis = @($script:ModItems | Where-Object { $script:VerOcultos -or -not $_.Oculto })
        $nAp = @($vis | Where-Object { $_.VerCheck -eq 'Visible' }).Count
        $nMa = @($vis | Where-Object { $_.VerCheck -eq 'Visible' -and $_.Marcado }).Count
        $nLe = $vis.Count - $nAp
        $partes = @(); if ($nAp) { $partes += "$nMa de $nAp marcados para aplicar" }; if ($nLe) { $partes += "$nLe para leer" }
        $txtDetVacioSub.Text = "Tocá un elemento de la lista para ver qué es y qué pasa si lo aplicás.`n`nEn esta lista: $($partes -join ' y ')."
        return
    }
    $spDetVacio.Visibility = 'Collapsed'; $spDet.Visibility = 'Visible'
    $txtDetIco.Text = $it.Icono
    $txtDetIco.Foreground = Pincel $it.Tinta
    $bdDetIco.Background = Pincel $it.Fondo
    $txtDetTit.Text = $it.Titulo
    $txtDetGrupo.Text = if ($it.Tamano) { "$($it.Grupo) · $($it.Tamano)" } else { $it.Grupo }
    $txtDetDet.Text = if ($it.Detalle) { $it.Detalle } else { 'Sin más detalle.' }
    if ($it.VerCheck -ne 'Visible') { $txtDetEstado.Text = 'Para leer'; $txtDetEstado.Foreground = Pincel $Pal.MUTE; $bdDetEstado.Background = Pincel $Pal.GRAYT }
    elseif ($it.Marcado) { $txtDetEstado.Text = 'Se va a aplicar'; $txtDetEstado.Foreground = Pincel $Pal.OK; $bdDetEstado.Background = Pincel $Pal.OKT }
    else { $txtDetEstado.Text = 'No se toca'; $txtDetEstado.Foreground = Pincel $Pal.MUTE; $bdDetEstado.Background = Pincel $Pal.GRAYT }
    $btnDetAbrir.Visibility = if ($it.Url) { 'Visible' } else { 'Collapsed' }
    $btnDetAbrir.Tag = $it.Url
}

function Set-ModFin { param([string]$Tipo, [string]$Titulo, [string]$Texto, [bool]$Reinicio = $false)
    switch ($Tipo) {
        'ok'     { $bdModFinIco.Background = Pincel $Pal.OKT; $txtModFinIco.Foreground = Pincel $Pal.OK; $txtModFinIco.Text = Glifo 'E73E' }
        'cancel' { $bdModFinIco.Background = Pincel $Pal.GRAYT; $txtModFinIco.Foreground = Pincel $Pal.MUTE; $txtModFinIco.Text = Glifo 'E711' }
        'aviso'  { $bdModFinIco.Background = Pincel $Pal.WARNT; $txtModFinIco.Foreground = Pincel $Pal.WARN; $txtModFinIco.Text = Glifo 'E7BA' }
        default  { $bdModFinIco.Background = Pincel $Pal.BADT; $txtModFinIco.Foreground = Pincel $Pal.BAD; $txtModFinIco.Text = Glifo 'E7BA' }
    }
    $txtModFin.Text = $Titulo
    $txtModFinSub.Text = $Texto + $(if ($Reinicio) { "`n`nHace falta reiniciar la PC para terminar." } else { '' })
    $btnModReiniciar.Visibility = if ($Reinicio) { 'Visible' } else { 'Collapsed' }
    Set-ModEstado 'fin'
}

function Start-Modulo { param([string]$Modo, [string[]]$Ids = @(), [string[]]$Desmarcados = @())
    if ($script:Trabajo) { Show-Dialogo -Titulo 'Esperá a que termine el diagnóstico' -Texto 'Cuando termine, vas a poder seguir.' -Si 'Entendido' -No '' -Icono 'E916'; return }
    if ($script:TrabajoMod) { return }
    $btnModAnalizar.IsEnabled = $false; $btnModAplicar.IsEnabled = $false
    $enCurso = @{ Espacio = 'Borrando'; Historial = 'Deshaciendo'; Ficha = 'Generando la ficha'; Desinstalar = 'Desinstalando'; Limpiar = 'Limpiando'; Actualizar = 'Actualizando'; Optimizar = 'Optimizando'; Seguridad = 'Arreglando'; Reparar = 'Reparando'; Drivers = 'Instalando drivers'; Mantenimiento = 'Haciendo el mantenimiento' }
    $txtModProgTit.Text = if ($Modo -eq 'Ejecutar') { if ($enCurso.ContainsKey($script:ModActual)) { $enCurso[$script:ModActual] } else { 'Aplicando lo marcado' } } elseif (@($Ids).Count) { 'Preparando la revisión' } else { 'Analizando' }
    $txtModLog.Clear(); Set-Barra $cModA $cModB 0; $txtModPaso.Text = 'Preparando...'; $txtModTiempo.Text = ''
    Set-ModEstado 'trabajando'
    $script:SyncMod = [hashtable]::Synchronized(@{
        Log = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
        Paso = 0; Total = 1; Estado = 'Preparando'; Modo = $Modo
        Items = $null; Resumen = $null; Error = $null; Terminado = $false; Cancelado = $false; PidExterno = 0; Fase = ''; DirElevado = ''
    })
    # Aplicar siempre pide permisos (salvo la ficha); algunas revisiones también, porque Windows solo se las muestra a un administrador
    $elevar = -not (Test-Admin) -and (($Modo -eq 'Ejecutar' -and $script:ModActual -ne 'Ficha') -or ($Modo -eq 'Analizar' -and $script:ModActual -in 'Reparar', 'Seguridad', 'Mantenimiento', 'Rendimiento'))
    if ($elevar) { $txtModPaso.Text = 'Windows te va a pedir permiso de administrador...' }
    $btnModCancelar.IsEnabled = $true
    $iss = [initialsessionstate]::CreateDefault()
    $iss.ExecutionPolicy = 'Bypass'
    $rs = [runspacefactory]::CreateRunspace($iss)
    $rs.ApartmentState = 'STA'
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($Ruta, $Modo, $Ids, $Desm, $Sync, $Elevar, $Ayudante)
        try { [Threading.Thread]::CurrentThread.CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo('es-AR') } catch {}
        if ($Elevar) {
            # Lo corre core\Elevado.ps1 con permisos; acá solo se pasa su progreso a la ventana
            $utf8 = New-Object System.Text.UTF8Encoding($false)
            $dir = Join-Path $env:TEMP ('mckay_' + [guid]::NewGuid().ToString('N').Substring(0, 12))
            try {
                New-Item -ItemType Directory -Path $dir -Force | Out-Null
                [IO.File]::WriteAllText((Join-Path $dir 'pedido.json'), (ConvertTo-Json @{ Ruta = $Ruta; Modo = $Modo; Ids = @($Ids); Desmarcados = @($Desm) } -Depth 3), $utf8)
                $Sync.DirElevado = $dir
                try { $p = Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -PassThru -ErrorAction Stop -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File `"$Ayudante`" -Dir `"$dir`"" }
                catch { $Sync.Error = 'PERMISO_NEGADO'; return }
                $Sync.Log.Enqueue('   Trabajando con permisos de administrador.')
                $log = Join-Path $dir 'log.txt'; $pos = 0L; $resto = ''
                $leer = {
                    if (-not (Test-Path $log)) { return }
                    try {
                        $fs = New-Object IO.FileStream($log, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
                        try {
                            if ($fs.Length -gt $pos) {
                                [void]$fs.Seek($pos, 'Begin'); $buf = New-Object byte[] ($fs.Length - $pos); $n = $fs.Read($buf, 0, $buf.Length); $pos = $pos + $n
                                $txt = $resto + $utf8.GetString($buf, 0, $n)
                                $partes = $txt -split "`r?`n"; $resto = $partes[-1]
                                if ($partes.Count -gt 1) { foreach ($l in $partes[0..($partes.Count - 2)]) { $Sync.Log.Enqueue($l) } }
                            }
                        } finally { $fs.Dispose() }
                    } catch {}
                }
                while (-not (Test-Path (Join-Path $dir 'fin'))) {
                    if ($Sync.Cancelado -and -not (Test-Path (Join-Path $dir 'cancelar'))) { [IO.File]::WriteAllText((Join-Path $dir 'cancelar'), '1') }
                    . $leer
                    try { $e = Get-Content (Join-Path $dir 'estado.json') -Raw -ErrorAction Stop | ConvertFrom-Json; $Sync.Paso = [int]$e.Paso; $Sync.Total = [int]$e.Total; $Sync.Estado = "$($e.Estado)" } catch {}
                    $vivo = $true; try { $vivo = -not $p.HasExited } catch {}
                    if (-not $vivo) { Start-Sleep -Milliseconds 800; if (-not (Test-Path (Join-Path $dir 'fin'))) { $Sync.Error = 'El proceso con permisos se cerró antes de terminar.'; break } }
                    Start-Sleep -Milliseconds 350
                }
                . $leer
                if ($resto) { $Sync.Log.Enqueue($resto) }
                $r = $null; try { $r = Get-Content (Join-Path $dir 'resultado.json') -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json } catch {}
                if ($r) {
                    if ($r.Error -and -not $Sync.Error) { $Sync.Error = "$($r.Error)" }
                    if ($r.Resumen) { $Sync.Resumen = [pscustomobject]@{ Titulo = "$($r.Resumen.Titulo)"; Texto = "$($r.Resumen.Texto)"; Reinicio = [bool]$r.Resumen.Reinicio; Avisos = @($r.Resumen.Avisos | Where-Object { $_ }) } }
                    if ($r.Items) { $Sync.Items = @($r.Items | Where-Object { $_ }) }
                    if ($r.Fase) { $Sync.Fase = "$($r.Fase)" }
                }
            } finally {
                Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
                $Sync.Terminado = $true
            }
            return
        }
        try { & $Ruta -Modo $Modo -Ids $Ids -Desmarcados $Desm -Sync $Sync | Out-Null }
        catch { $Sync.Error = '{0} | {1}' -f $_.Exception.Message, ("$($_.InvocationInfo.PositionMessage)" -replace '\s+', ' ') }
        finally { $Sync.Terminado = $true }
    })
    [void]$ps.AddArgument((Join-Path $AppDir ('modules\' + $ModInfo[$script:ModActual].S)))
    [void]$ps.AddArgument($Modo)
    [void]$ps.AddArgument([string[]]@($Ids))
    [void]$ps.AddArgument([string[]]@($Desmarcados))
    [void]$ps.AddArgument($script:SyncMod)
    [void]$ps.AddArgument([bool]$elevar)
    [void]$ps.AddArgument((Join-Path $AppDir 'core\Elevado.ps1'))
    $script:TrabajoMod = @{ PS = $ps; RS = $rs; H = $ps.BeginInvoke(); Inicio = Get-Date }
    Write-TallerLog $script:ModActual ("{0} iniciado ({1})" -f $Modo, (Plural @($Ids).Count 'ítem' 'ítems'))
    $TimerMod.Start()
}

function Complete-Modulo {
    try { [void]$script:TrabajoMod.PS.EndInvoke($script:TrabajoMod.H) } catch {}
    try { $script:TrabajoMod.PS.Dispose(); $script:TrabajoMod.RS.Close() } catch {}
    $script:TrabajoMod = $null
    $btnModAnalizar.IsEnabled = $true
    $s = $script:SyncMod
    Set-Barra $cModA $cModB 100
    if ($s.Cancelado) {
        Set-ModFin 'cancel' 'Cancelado' 'Se detuvo a pedido tuyo. Lo que ya se había hecho queda hecho (está en el detalle técnico); lo que faltaba no se tocó.'
        Write-TallerLog $script:ModActual 'Cancelado por el usuario'
        return
    }
    if ("$($s.Error)" -eq 'PERMISO_NEGADO') {
        Set-ModFin 'cancel' 'No se dio el permiso' 'Windows pidió permiso de administrador y se canceló, así que no se hizo nada. Cuando quieras, volvé a tocar el botón.'
        Write-TallerLog $script:ModActual 'Permiso de administrador cancelado'
        return
    }
    if ($s.Error) {
        if (-not (Test-Admin) -and "$($s.Error)" -match '(?i)requires elevation|requiere elevaci|access is denied|acceso denegado|administrator|administrador') {
            Set-ModFin 'error' 'Esto necesita permisos de administrador' 'McKay System está abierto sin permisos, y esta parte los necesita para funcionar. Andá a Inicio y tocá "Abrir con permisos" (Windows te va a preguntar si dejás que haga cambios: decí que sí).'
        } else {
            Set-ModFin 'error' 'Algo salió mal' "Detalle: $($s.Error)"
        }
        Write-TallerLog $script:ModActual "ERROR: $($s.Error)"
        return
    }
    if ($s.Modo -eq 'Analizar') {
        # Agrupar respetando el orden en que el módulo mandó los grupos
        $ordenGrupos = New-Object System.Collections.Generic.List[string]
        foreach ($i in @($s.Items)) { if (-not $ordenGrupos.Contains("$($i.Grupo)")) { $ordenGrupos.Add("$($i.Grupo)") } }
        $todosItems = @($s.Items)
        $ordenados = New-Object System.Collections.Generic.List[object]
        foreach ($og in $ordenGrupos) { foreach ($i in $todosItems) { if ("$($i.Grupo)" -eq $og) { $ordenados.Add($i) } } }
        $lista = New-Object System.Collections.Generic.List[object]
        foreach ($i in $ordenados) {
            $it = New-Object TallerPC.Item
            $it.Id = "$($i.Id)"; $it.Grupo = "$($i.Grupo)"; $it.Titulo = "$($i.Titulo)"; $it.Detalle = "$($i.Detalle)"; $it.Tamano = "$($i.Tamano)"; $it.Url = "$($i.Url)"
            $esLink = [bool]$it.Url
            $esInfo = $it.Id -like 'info:*'
            $it.VerBoton = if ($esLink) { 'Visible' } else { 'Collapsed' }
            $it.TextoBoton = if ($it.Url -like 'taller:*' -and $NavTitulo.ContainsKey($it.Url.Substring(7))) { "Ir a $($NavTitulo[$it.Url.Substring(7)])" } else { 'Abrir' }
            $esBorrable = $it.Id -like 'del:*'       # Qué ocupa el disco: tiene casilla y también botón Abrir
            $it.VerCheck = if ($esInfo -or ($esLink -and -not $esBorrable)) { 'Hidden' } else { 'Visible' }
            $it.Marcado = [bool]$i.Marcado -and -not $esInfo -and ($esBorrable -or -not $esLink)
            $est = Get-EstiloGrupo $it.Grupo $script:ModActual
            $it.Icono = $est[0]; $it.Tinta = $est[1][0]; $it.Fondo = $est[1][1]
            # Cada síntoma de "¿Qué le pasa a mi PC?" con su propio ícono
            # Resultados de "¿Qué le pasa a mi PC?": el grupo lleva el ícono de su síntoma
            if ($script:ModActual -eq 'Asistente' -and $it.Id -notlike 'sintoma:*' -and $script:GrupoSintoma.ContainsKey($it.Grupo)) {
                $is = $IconosSintoma[$script:GrupoSintoma[$it.Grupo]]
                $it.Icono = Glifo $is[0]; $it.Tinta = $Tonos[$is[1]][0]; $it.Fondo = $Tonos[$is[1]][1]
            }
            if ($it.Id -like 'sintoma:*' -and $IconosSintoma.ContainsKey($it.Id.Substring(8))) {
                $script:GrupoSintoma[$it.Titulo] = $it.Id.Substring(8)
                $is = $IconosSintoma[$it.Id.Substring(8)]
                $it.Icono = Glifo $is[0]; $it.Tinta = $Tonos[$is[1]][0]; $it.Fondo = $Tonos[$is[1]][1]
            }
            # Ícono real del programa y claves para ordenar
            if ($i.Imagen) { $img = Get-IconoPrograma "$($i.Imagen)"; if ($img) { $it.Imagen = $img; $it.Icono = ''; $it.Fondo = 'Transparent' } }
            $it.OrdenTam = ConvertTo-Bytes $it.Tamano
            $it.OrdenFecha = if ($i.Fecha) { [long]$i.Fecha } else { 0 }
            $it.Oculto = [bool]$i.Oculto
            $lista.Add($it)
        }
        # Mediciones como tablero (Internet y red, Rendimiento)
        $script:ModTablero = $false
        $lstTablero.ItemsSource = $null
        if ($Tableros.ContainsKey($script:ModActual)) {
            $tab = $Tableros[$script:ModActual]
            $tarjetas = New-Object System.Collections.Generic.List[object]
            foreach ($k in $tab.Keys) {
                $m = $lista | Where-Object { $_.Id -eq $k } | Select-Object -First 1
                if (-not $m -or -not $m.Tamano) { continue }
                $sub = ''; $col = $Pal.MUTE
                if ($m.Detalle -match '(\d+\s*%\s*(mejor|peor)[^.]*anterior)') { $sub = $matches[1]; $col = if ($matches[2] -eq 'mejor') { $Pal.OK } else { $Pal.BAD } }
                elseif ($m.Detalle -match '(?i)(igual que la vez anterior)') { $sub = $matches[1] }
                elseif ($m.Titulo -match '([\d.,]+) % perdidos') { if ($matches[1] -match '^0([.,]0+)?$') { $sub = 'Sin paquetes perdidos'; $col = $Pal.OK } else { $sub = "$($matches[1]) % de paquetes perdidos"; $col = $Pal.WARN } }
                elseif ($k -in 'info:cpu1', 'info:disco') { $sub = (($m.Detalle -split '(?<=\.)\s')[0]).TrimEnd('.'); if ($sub.Length -gt 60) { $sub = $sub.Substring(0, 57) + '...' } }
                else { $sub = 'Primera medición: la próxima se compara' }
                $tarjetas.Add([pscustomobject]@{ Ico = (Glifo $tab[$k][0]); Etiqueta = $tab[$k][1]; Valor = $m.Tamano; Sub = $sub; Color = $col; Det = "$($m.Titulo). $($m.Detalle)" })
                [void]$lista.Remove($m)
            }
            if ($tarjetas.Count) { $lstTablero.ItemsSource = $tarjetas.ToArray(); $script:ModTablero = $true }
        }
        $script:ModItems = $lista.ToArray()
        $lstMod.ItemsSource = $script:ModItems
        $lstMod.Items.Filter = $null
        $lstMod.Items.SortDescriptions.Clear()
        $lstMod.Items.GroupDescriptions.Clear()
        $lstMod.Items.GroupDescriptions.Add((New-Object System.Windows.Data.PropertyGroupDescription 'Grupo'))
        # Asistente: los síntomas se eligen con tarjetas grandes
        $script:ModTiles = ($script:ModActual -eq 'Asistente' -and "$($s.Fase)" -eq 'Elegir' -and @($script:ModItems | Where-Object { $_.Id -like 'sintoma:*' }).Count)
        $lstTiles.ItemsSource = if ($script:ModTiles) { @($script:ModItems | Where-Object { $_.Id -like 'sintoma:*' }) } else { $null }
        $script:EspTab = ''; $script:EspDisco = 'todos'
        Show-EspacioPanel
        # Buscador y orden para listas de programas
        $conFiltro = ($script:ModActual -eq 'Desinstalar' -and "$($s.Fase)" -eq 'Elegir')
        $bxModFiltro.Visibility = if ($conFiltro) { 'Visible' } else { 'Collapsed' }
        if ($conFiltro) {
            # Texto de búsqueda sin acentos, calculado una sola vez por programa
            foreach ($it in $script:ModItems) { $it.Busca = (Get-SinAcentos "$($it.Titulo) $($it.Detalle)").ToLower() }
            $script:Orden = 'az'; $script:Tipo = 'todos'; $script:VerOcultos = $false; $txtModFiltro.Text = ''; Update-FiltroOrden
        }
        $script:ModFase = "$($s.Fase)"
        $txtModAnalizar.Text = if ($s.Fase -eq 'Elegir') { 'Empezar de nuevo' } else { 'Analizar de nuevo' }
        $txtModAplicar.Text = 'Aplicar lo marcado'
        Set-ModEstado 'lista'
        Update-Seleccion
        if ($script:ModActual -eq 'Limpiar') { Set-Badge 'Limpiar' $(if ($script:ModBytes -gt 0) { Format-Bytes $script:ModBytes } else { '' }) }
        if ($script:ModActual -eq 'Actualizar') { Set-Badge 'Actualizar' $(if ($script:ModMarcados -gt 0) { "$($script:ModMarcados)" } else { '' }) }
    } else {
        $r = $s.Resumen
        $tit = if ($r) { "$($r.Titulo)" } else { 'Terminado' }
        $txt = if ($r) { "$($r.Texto)" } else { '' }
        $avisosFin = @(); if ($r -and $r.Avisos) { $avisosFin = @($r.Avisos) }
        if ($avisosFin.Count) {
            # Algo no se pudo: se dice en el título, con ícono amarillo, y se lista qué y por qué
            $tit = "$tit, pero $(if ($avisosFin.Count -eq 1) { '1 cosa no se pudo hacer' } else { "$($avisosFin.Count) cosas no se pudieron hacer" })"
            $txt = ("No se pudo:`n" + (($avisosFin | ForEach-Object { "  • $_" }) -join "`n") + "`n`n" + $txt).Trim()
            Set-ModFin 'aviso' $tit $txt ([bool]$r.Reinicio)
        } else {
            Set-ModFin 'ok' $tit $txt ([bool]($r -and $r.Reinicio))
        }
        if ($script:ModActual -eq 'Limpiar') { Set-Badge 'Limpiar' '' }
        if ($script:ModActual -eq 'Actualizar') { Set-Badge 'Actualizar' '' }
        if (-not $Win.IsActive -and $r) { Show-Aviso -Titulo "McKay System: $tit" -Texto (($txt -split "`n")[0]) }
    }
}

$TimerMod.Add_Tick({
    $s = $script:SyncMod
    if (-not $s) { return }
    $linea = $null
    $sb = New-Object System.Text.StringBuilder
    while ($s.Log.TryDequeue([ref]$linea)) { [void]$sb.AppendLine($linea) }
    if ($sb.Length) { $txtModLog.AppendText($sb.ToString()); $txtModLog.ScrollToEnd() }
    Set-Barra $cModA $cModB ([math]::Min(99, 100 * $s.Paso / [math]::Max(1, $s.Total)))
    $seg = [int]((Get-Date) - $script:TrabajoMod.Inicio).TotalSeconds
    $txtModPaso.Text = '{0} · paso {1} de {2}' -f $s.Estado, $s.Paso, $s.Total
    $txtModTiempo.Text = 'Lleva {0}:{1:00}. Podés seguir usando la PC: te avisamos cuando termine.' -f [math]::Floor($seg / 60), ($seg % 60)
    if ($s.Terminado) { $TimerMod.Stop(); Complete-Modulo }
})

$btnModCancelar.Add_Click({
    if (-not $script:TrabajoMod) { return }
    Show-Dialogo -Titulo '¿Cancelar?' -Texto 'Lo que ya se hizo queda hecho; el paso que está corriendo se corta.' -Si 'Sí, cancelar' -No 'Seguir' -Icono 'E711' -Tono 'Ambar' -AlAceptar { Stop-ModuloActual }
})
function Stop-ModuloActual {
    if (-not $script:TrabajoMod) { return }
    $btnModCancelar.IsEnabled = $false
    $txtModPaso.Text = 'Cancelando...'
    $script:SyncMod.Cancelado = $true
    if ($script:SyncMod.DirElevado) { return }       # el ayudante con permisos ve el pedido y corta solo
    $idExt = [int]$script:SyncMod.PidExterno
    if ($idExt) { Stop-Process -Id $idExt -Force -ErrorAction SilentlyContinue }
    try { [void]$script:TrabajoMod.PS.BeginStop($null, $null) } catch {}
}
$btnModAnalizar.Add_Click({ Start-Modulo 'Analizar' })
$btnModEmpezar.Add_Click({ Start-Modulo 'Analizar' })
$btnModOtra.Add_Click({ Start-Modulo 'Analizar' })
$btnModInicio.Add_Click({ Go-To 'Inicio' })
$btnModDiag.Add_Click({ Go-To 'Diag' })
$script:EnLote = $false
$btnModTodos.Add_Click({ $script:EnLote = $true; foreach ($i in $script:ModItems) { if ($i.VerCheck -eq 'Visible') { $i.Marcado = $true } }; $script:EnLote = $false; Update-Seleccion })
$btnModNinguno.Add_Click({ $script:EnLote = $true; foreach ($i in $script:ModItems) { $i.Marcado = $false }; $script:EnLote = $false; Update-Seleccion })
$btnModLog.Add_Click({
    if ($txtModLog.Visibility -eq 'Visible') { $txtModLog.Visibility = 'Collapsed'; $txtModLogBtn.Text = 'Ver detalle técnico' }
    else { $txtModLog.Visibility = 'Visible'; $txtModLogBtn.Text = 'Ocultar detalle técnico'; $txtModLog.ScrollToEnd() }
})
$btnModAplicar.Add_Click({
    if ($script:ModFase -eq 'Elegir') {
        $ele = @($script:ModItems | Where-Object { $_.Marcado } | ForEach-Object { $_.Id })
        if ($ele.Count) { Start-Modulo 'Analizar' $ele }
        return
    }
    $sel = @($script:ModItems | Where-Object { $_.VerCheck -eq 'Visible' -and $_.Marcado })
    $des = @($script:ModItems | Where-Object { $_.VerCheck -eq 'Visible' -and -not $_.Marcado })
    if (-not $sel.Count) { return }
    $script:DlgDatos = @(@($sel | ForEach-Object { $_.Id }), @($des | ForEach-Object { $_.Id }))
    if ($script:ModActual -in $ModSinConfirmar) { Start-Modulo 'Ejecutar' $script:DlgDatos[0] $script:DlgDatos[1]; return }
    $lista = @($sel | Select-Object -First 12 | ForEach-Object { $_.Titulo })
    if ($sel.Count -gt 12) { $lista += "y $($sel.Count - 12) más" }
    $verbo = if ($ModVerbo.ContainsKey($script:ModActual)) { $ModVerbo[$script:ModActual] } else { 'Aplicar' }
    Show-Dialogo -Titulo "¿$verbo esto? ($($sel.Count))" -Texto 'Todo queda anotado en el registro de acciones.' -Lista $lista -Si $verbo -No 'Cancelar' -Icono 'E73E' -Tono 'Verde' -AlAceptar { Start-Modulo 'Ejecutar' $script:DlgDatos[0] $script:DlgDatos[1] }
})
$btnModReiniciar.Add_Click({
    Show-Dialogo -Titulo '¿Reiniciar la PC ahora?' -Texto 'Guardá lo que tengas abierto antes: se cierra todo.' -Si 'Reiniciar' -No 'Ahora no' -Icono 'E7E8' -Tono 'Ambar' -AlAceptar { Write-TallerLog 'App' 'Reinicio pedido por el usuario'; Restart-Computer -Force }
})
# Las casillas también se pueden cambiar sin clic (teclado, lectores de pantalla): el resumen se actualiza igual
$cambioCasilla = [System.Windows.RoutedEventHandler]{ param($s, $e) if ($e.OriginalSource -is [System.Windows.Controls.CheckBox] -and -not $script:EnLote) { Update-Seleccion } }
$lstMod.AddHandler([System.Windows.Controls.Primitives.ToggleButton]::CheckedEvent, $cambioCasilla)
$lstMod.AddHandler([System.Windows.Controls.Primitives.ToggleButton]::UncheckedEvent, $cambioCasilla)
$lstMod.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler]{
    param($s, $e)
    $src = $e.OriginalSource
    if ($src -is [System.Windows.Controls.CheckBox]) { Update-Seleccion; return }
    Open-Destino "$($src.Tag)"
})
$lstMod.Add_SelectionChanged({ Update-Detalle })
$btnDetAbrir.Add_Click({ Open-Destino "$($btnDetAbrir.Tag)" })
$btnDlgSi.Add_Click({ Close-Dialogo; $a = $script:DlgAccion; $script:DlgAccion = $null; if ($a) { & $a } })
$btnDlgNo.Add_Click({ Close-Dialogo; $script:DlgAccion = $null })
$Win.Add_PreviewKeyDown({
    param($s, $e)
    if ($ovDlg.Visibility -ne 'Visible') { return }
    if ($e.Key -eq 'Escape') { $e.Handled = $true; if ($btnDlgNo.Visibility -eq 'Visible') { $btnDlgNo.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) } else { Close-Dialogo } }
})
# Buscador y orden
$txtModFiltro.Add_TextChanged({ Update-FiltroOrden })
foreach ($b in $btnOrdAz, $btnOrdTam, $btnOrdNuevo, $btnOrdViejo) { $b.Add_Click({ param($s) $script:Orden = "$($s.Tag)"; Update-FiltroOrden }) }
foreach ($b in $btnTipoTodos, $btnTipoProg, $btnTipoStore) { $b.Add_Click({ param($s) $script:Tipo = "$($s.Tag)"; Update-FiltroOrden }) }
$btnVerOcultos.Add_Click({
    if ($script:VerOcultos) {
        # Al esconderlos, se desmarcan: que no quede nada elegido que no se ve
        $script:EnLote = $true; foreach ($i in $script:ModItems) { if ($i.Oculto) { $i.Marcado = $false } }; $script:EnLote = $false
        $script:VerOcultos = $false; Update-FiltroOrden; Update-Seleccion; return
    }
    Show-Dialogo -Titulo '¿Mostrar los ocultos?' -Texto 'Son partes que Windows no muestra porque las usan otros programas o el propio Windows: componentes internos, drivers, Visual C++, .NET y paneles del hardware. Si quitás uno que hace falta, puede dejar de andar otro programa, el sonido, la pantalla o el touchpad. Aparecen marcados como OCULTO y sus restos vienen sin marcar.' -Si 'Mostrarlos' -No 'Cancelar' -Icono 'E7BA' -Tono 'Ambar' -AlAceptar { $script:VerOcultos = $true; Update-FiltroOrden; Update-Seleccion }
})
# Tarjetas del asistente: al tocar una, se actualiza el resumen
$cambioTarjeta = [System.Windows.RoutedEventHandler]{ Update-Seleccion }
$lstTiles.AddHandler([System.Windows.Controls.Primitives.ToggleButton]::CheckedEvent, $cambioTarjeta)
$lstTiles.AddHandler([System.Windows.Controls.Primitives.ToggleButton]::UncheckedEvent, $cambioTarjeta)

# --- Buscador de la barra de arriba ---------------------------------------------
function Get-SinAcentos { param([string]$T)
    $n = $T.ToLower().Normalize([Text.NormalizationForm]::FormD)
    -join ($n.ToCharArray() | Where-Object { [Globalization.CharUnicodeInfo]::GetUnicodeCategory($_) -ne [Globalization.UnicodeCategory]::NonSpacingMark })
}
$Busqueda = New-Object System.Collections.Generic.List[object]
foreach ($m in $Menu) {
    if (-not $m.K) { continue }
    $sub = if ($ModSub.ContainsKey($m.K)) { $ModSub[$m.K] } elseif ($m.K -eq 'Diag') { 'Puntaje de salud y qué hacer primero.' } else { 'Resumen de tu PC.' }
    $Busqueda.Add([pscustomobject]@{ Clave = $m.K; Titulo = $m.T; Sub = $sub; Icono = (Glifo $m.I); Texto = (Get-SinAcentos ($m.T + ' ' + $Claves[$m.K])) })
}
$Busqueda.Add([pscustomobject]@{ Clave = 'Acerca'; Titulo = 'Acerca de McKay System'; Sub = 'Versión, actualizaciones, tus datos, registro y licencias.'; Icono = (Glifo 'E946'); Texto = 'ajustes acerca de version actualizar mckay system taller pc registro datos configuracion licencias creditos' })

function Update-Busqueda {
    $q = Get-SinAcentos $txtBuscar.Text.Trim()
    $txtBuscarPh.Visibility = if ($txtBuscar.Text) { 'Collapsed' } else { 'Visible' }
    if (-not $q) { $popBuscar.IsOpen = $false; return }
    $palabras = @($q -split '\s+' | Where-Object { $_.Length -ge 2 })
    $res = @($Busqueda | ForEach-Object {
        $p = 0
        foreach ($w in $palabras) { if ($_.Texto.Contains($w)) { $p++ } }
        if ((Get-SinAcentos $_.Titulo).StartsWith($q)) { $p += 3 }
        if ($p) { [pscustomobject]@{ P = $p; I = $_ } }
    } | Sort-Object P -Descending | Select-Object -First 6 | ForEach-Object { $_.I })
    if (-not $res.Count) {
        $res = @([pscustomobject]@{ Clave = 'Asistente'; Titulo = '¿Qué le pasa a mi PC?'; Sub = 'No encontramos eso: contale el problema al asistente.'; Icono = (Glifo 'E897'); Texto = '' })
    }
    $lstBuscar.ItemsSource = $res
    $lstBuscar.SelectedIndex = 0
    $popBuscar.IsOpen = $true
}
function Invoke-Busqueda { param($Item)
    if (-not $Item) { return }
    $popBuscar.IsOpen = $false
    $txtBuscar.Text = ''
    [System.Windows.Input.Keyboard]::ClearFocus()
    Go-To $Item.Clave
}
$txtBuscar.Add_TextChanged({ Update-Busqueda })
$txtBuscar.Add_PreviewKeyDown({
    param($s, $e)
    $k = "$($e.Key)"
    if ($k -eq 'Down' -and $popBuscar.IsOpen) { $lstBuscar.SelectedIndex = [math]::Min($lstBuscar.SelectedIndex + 1, $lstBuscar.Items.Count - 1); $e.Handled = $true }
    elseif ($k -eq 'Up' -and $popBuscar.IsOpen) { $lstBuscar.SelectedIndex = [math]::Max($lstBuscar.SelectedIndex - 1, 0); $e.Handled = $true }
    elseif ($k -eq 'Return' -or $k -eq 'Enter') { if ($popBuscar.IsOpen) { Invoke-Busqueda $lstBuscar.SelectedItem }; $e.Handled = $true }
    elseif ($k -eq 'Escape') { $popBuscar.IsOpen = $false; $txtBuscar.Text = ''; [System.Windows.Input.Keyboard]::ClearFocus(); $e.Handled = $true }
})
$lstBuscar.Add_PreviewMouseLeftButtonUp({
    param($s, $e)
    $d = $e.OriginalSource
    while ($d -and -not ($d -is [System.Windows.Controls.ListBoxItem])) { $d = [System.Windows.Media.VisualTreeHelper]::GetParent($d) }
    if ($d) { Invoke-Busqueda $d.DataContext }
})
$Win.Add_PreviewKeyDown({
    param($s, $e)
    $ctrl = ([System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control) -ne 0
    if ($ctrl -and "$($e.Key)" -eq 'K') { [void]$txtBuscar.Focus(); $txtBuscar.SelectAll(); $e.Handled = $true }
})

# --- Barra de título -----------------------------------------------------------
$btnMin.Add_Click({ $Win.WindowState = 'Minimized' })
$btnMax.Add_Click({ $Win.WindowState = if ($Win.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' } })
$btnCerrar.Add_Click({ $Win.Close() })
$btnAcerca.Add_Click({ Show-Pagina 'Acerca' })
$Win.Add_StateChanged({
    # Maximizada, Windows deja unos píxeles fuera de la pantalla: se compensan con un margen
    if ($Win.WindowState -eq 'Maximized') { $raiz.Margin = New-Object System.Windows.Thickness(7); $txtMaxIco.Text = Glifo 'E923'; $btnMax.ToolTip = 'Restaurar' }
    else { $raiz.Margin = New-Object System.Windows.Thickness(0); $txtMaxIco.Text = Glifo 'E922'; $btnMax.ToolTip = 'Maximizar' }
})
$Win.Add_SizeChanged({
    $ok = $Win.ActualWidth -ge 1100
    if ($ok -ne $script:AnchoOk) { $script:AnchoOk = $ok; Update-Detalle }
})

# --- Eventos de las páginas ------------------------------------------------------
foreach ($m in $Menu) { if ($m.K) { $Win.FindName("nav$($m.K)").Add_Checked({ Show-Pagina $this.Tag }) } }
$btnEquipo.Add_Click({ Go-To 'Ficha' })

$btnAnalizarVacio.Add_Click({ Go-To 'Diag'; Start-Diagnostico })
$btnMantener.Add_Click({
    Go-To 'Mantenimiento'
    if ($script:ModActual -eq 'Mantenimiento' -and -not $script:TrabajoMod -and $script:ModEstado -eq 'inicio') { Start-Modulo 'Analizar' }
})
$btnDiscoLimpiar.Add_Click({ Go-To 'Limpiar' })

$btnIniciar.Add_Click({ Start-Diagnostico })
$btnDiagInforme.Add_Click({ Open-Archivo $script:UltimoHtml })
$btnVerInforme.Add_Click({ Open-Archivo $script:UltimoHtml })
$btnCarpeta.Add_Click({ Start-Process explorer.exe (Join-Path $TallerDatos 'informes') })
$btnCopiarIA.Add_Click({
    try {
        [System.Windows.Clipboard]::SetText([IO.File]::ReadAllText($script:UltimoTxt))
        $btnCopiarIA.Content = 'Copiado: pegalo en Claude o ChatGPT'
    } catch { Show-Error "No se pudo copiar el informe: $($_.Exception.Message)" }
})
$btnDiagLog.Add_Click({
    if ($txtLog.Visibility -eq 'Visible') { $txtLog.Visibility = 'Collapsed'; $txtDiagLogBtn.Text = 'Ver detalle técnico' }
    else { $txtLog.Visibility = 'Visible'; $txtDiagLogBtn.Text = 'Ocultar detalle técnico'; $txtLog.ScrollToEnd() }
})
$btnManual.Add_Click({
    $ruta = Join-Path $AppDir 'modules\PruebasManuales.ps1'
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$ruta`""
})

# Botones dentro de las listas (un solo manejador por lista)
$manejarHallazgo = [System.Windows.RoutedEventHandler]{
    param($s, $e)
    $dest = "$($e.OriginalSource.Tag)"
    if (-not $dest) { return }
    if ($dest -eq 'INFORME') { Open-Archivo $script:UltimoHtml } elseif ($dest -like 'ms-settings:*') { Start-Process $dest } else { Go-To $dest }
}
$lstTodo.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, $manejarHallazgo)
$lstDiag.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, $manejarHallazgo)
$lstHist.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler]{
    param($s, $e)
    Open-Archivo "$($e.OriginalSource.Tag)"
})

# Acerca de
$txtVersion.Text = "Versión $TallerVersion · Windows 10 y 11 · código abierto"
$txtDatos.Text = "Los informes, el historial y el registro de acciones se guardan solo en esta PC, en $TallerDatos."
$btnDatos.Add_Click({ Start-Process explorer.exe $TallerDatos })
$btnLogs.Add_Click({ Start-Process explorer.exe (Join-Path $TallerDatos 'logs') })
$btnGitHub.Add_Click({ Start-Process "https://github.com/$TallerRepo" })
$btnWeb.Add_Click({ Start-Process $TallerWeb })
$btnLicencias.Add_Click({ $l = Join-Path $AppDir 'licencias'; if (Test-Path $l) { Start-Process explorer.exe $l } else { Start-Process "https://github.com/$TallerRepo/tree/main/app/licencias" } })
$btnBCU.Add_Click({ Start-Process 'https://github.com/Klocman/Bulk-Crap-Uninstaller' })
# Última versión publicada (las releases se prueban en GitHub antes de salir); si no hay, la del repositorio
function Get-VersionPublicada {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    try { return "$((Invoke-RestMethod "https://api.github.com/repos/$TallerRepo/releases/latest" -UseBasicParsing -TimeoutSec 10).tag_name)".Trim().TrimStart('v') }
    catch { return "$(Invoke-RestMethod "https://raw.githubusercontent.com/$TallerRepo/main/app/version.txt" -UseBasicParsing -TimeoutSec 10)".Trim() }
}
# Volver a la versión anterior (la guarda el instalador en TallerPC\app.anterior)
$script:DirAnterior = Join-Path $TallerDatos 'app.anterior'
$script:VerAnterior = ''
try {
    if ($AppDir.TrimEnd('\') -ieq (Join-Path $TallerDatos 'app') -and (Test-Path (Join-Path $script:DirAnterior 'TallerPC.ps1'))) {
        $script:VerAnterior = "$(Get-Content (Join-Path $script:DirAnterior 'version.txt') -Raw -ErrorAction Stop)".Trim()
    }
} catch {}
if ($script:VerAnterior -and $script:VerAnterior -ne $TallerVersion) { $btnVolverVer.Content = "Volver a la $($script:VerAnterior)"; $btnVolverVer.Visibility = 'Visible' }
$btnVolverVer.Add_Click({
    Show-Dialogo -Titulo "¿Volver a la versión $($script:VerAnterior)?" -Texto 'McKay System se cierra, cambia a la versión anterior y se vuelve a abrir. Tus informes, historial y respaldos no se tocan. Después podés volver a actualizar cuando quieras.' -Si 'Volver' -No 'Cancelar' -Icono 'E7A7' -Tono 'Ambar' -AlAceptar {
        $scr = Join-Path $env:TEMP 'McKay-volver.ps1'
        $txt = @'
param([int]$Proceso, [string]$Base)
try { Wait-Process -Id $Proceso -Timeout 30 -ErrorAction SilentlyContinue } catch {}
Start-Sleep -Milliseconds 500
$app = Join-Path $Base 'app'
Remove-Item (Join-Path $Base 'app.cambio') -Recurse -Force -ErrorAction SilentlyContinue
Rename-Item $app 'app.cambio' -ErrorAction Stop
Rename-Item (Join-Path $Base 'app.anterior') 'app' -ErrorAction Stop
Rename-Item (Join-Path $Base 'app.cambio') 'app.anterior'
Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File `"$app\TallerPC.ps1`""
'@
        [IO.File]::WriteAllText($scr, $txt, (New-Object System.Text.UTF8Encoding($true)))
        Write-TallerLog 'App' "Volver a la versión $($script:VerAnterior)"
        Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$scr`" -Proceso $PID -Base `"$TallerDatos`""
        $script:CerrarYa = $true
        $Win.Close()
    }
})

$btnBuscarAct.Add_Click({
    $txtAct.Text = 'Consultando GitHub...'
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $rem = Get-VersionPublicada
        if ([version]$rem -gt [version]$TallerVersion) {
            $txtAct.Text = "Hay una versión nueva: $rem (tenés la $TallerVersion)."
            $btnInstalarAct.Visibility = 'Visible'
        } else { $txtAct.Text = "Tenés la última versión ($TallerVersion)." }
    } catch { $txtAct.Text = 'No se pudo consultar GitHub. ¿Hay conexión a internet?' }
})
function Restart-ConPermisos {
    try {
        Start-Process powershell.exe -Verb RunAs -ErrorAction Stop -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File `"$PSCommandPath`""
        $Win.Close()
    } catch {}   # dijo que no: sigue abierta como está
}
$btnReabrirAdmin.Add_Click({ Restart-ConPermisos })

function Start-Actualizacion {
    $cmd = "irm https://raw.githubusercontent.com/$TallerRepo/main/run.ps1 | iex"
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command `"$cmd`""
    $Win.Close()
}
$btnInstalarAct.Add_Click({ Start-Actualizacion })
$btnNuevaVerAct.Add_Click({ Start-Actualizacion })
$btnNuevaVerLuego.Add_Click({ $bxNuevaVer.Visibility = 'Collapsed' })

# Al abrir, se fija en GitHub si hay una versión nueva (de fondo: la ventana no espera).
# Si la hay, muestra un aviso en Inicio; nunca actualiza sin que toques "Actualizar".
function Start-ChequeoVersion {
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript({
        param($Repo)
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        try { "$((Invoke-RestMethod "https://api.github.com/repos/$Repo/releases/latest" -UseBasicParsing -TimeoutSec 10).tag_name)".Trim().TrimStart('v') }
        catch { try { "$(Invoke-RestMethod "https://raw.githubusercontent.com/$Repo/main/app/version.txt" -UseBasicParsing -TimeoutSec 10)".Trim() } catch { '' } }
    }).AddArgument($TallerRepo)
    $script:ChequeoVer = [pscustomobject]@{ PS = $ps; H = $ps.BeginInvoke(); Inicio = Get-Date }
    $script:TimerVer = New-Object System.Windows.Threading.DispatcherTimer
    $script:TimerVer.Interval = [TimeSpan]::FromMilliseconds(700)
    $script:TimerVer.Add_Tick({
        $c = $script:ChequeoVer
        if (-not $c.H.IsCompleted) {
            if (((Get-Date) - $c.Inicio).TotalSeconds -gt 30) { $script:TimerVer.Stop(); try { $c.PS.Stop(); $c.PS.Dispose() } catch {} }
            return
        }
        $script:TimerVer.Stop()
        $rem = ''
        try { $rem = "$(@($c.PS.EndInvoke($c.H)) | Select-Object -Last 1)".Trim() } catch {}
        try { $c.PS.Dispose() } catch {}
        $vNueva = $null; $vActual = $null
        if (-not [version]::TryParse($rem, [ref]$vNueva) -or -not [version]::TryParse($TallerVersion, [ref]$vActual)) { return }
        if ($vNueva -gt $vActual) {
            $txtNuevaVer.Text = "Hay una versión nueva de McKay System: la $rem (tenés la $TallerVersion). Se instala en menos de un minuto y no se pierde nada."
            $bxNuevaVer.Visibility = 'Visible'
            $txtAct.Text = "Hay una versión nueva: $rem (tenés la $TallerVersion)."
            $btnInstalarAct.Visibility = 'Visible'
            Write-TallerLog 'App' "Versión nueva disponible: $rem"
        }
    })
    $script:TimerVer.Start()
}

$Win.Add_Activated({ if ($pgDiag.Visibility -eq 'Visible') { Update-Manual } })
$script:CerrarYa = $false
$Win.Add_Closing({
    param($s, $e)
    if ($script:CerrarYa) { return }
    if ($script:TrabajoMod -or $script:Trabajo) {
        $e.Cancel = $true
        $que = if ($script:TrabajoMod) { "$($ModInfo[$script:ModActual].T) todavía está trabajando" } else { 'El diagnóstico todavía está corriendo' }
        Show-Dialogo -Titulo "¿Cerrar igual?" -Texto "$que. Cerrar a la mitad puede dejar algo sin terminar." -Si 'Cerrar igual' -No 'Esperar' -Icono 'E7BA' -Tono 'Ambar' -AlAceptar {
            $script:CerrarYa = $true
            try { if ($script:TrabajoMod) { [void]$script:TrabajoMod.PS.BeginStop($null, $null) } } catch {}
            try { if ($script:Trabajo) { [void]$script:Trabajo.PS.BeginStop($null, $null) } } catch {}
            $Win.Close()
        }
    }
})

# Que la ventana entre siempre en la pantalla (en notebooks con zoom de Windows al 125-150 %
# el alto útil puede ser de unos 670 px)
$area = [System.Windows.SystemParameters]::WorkArea
$Win.MinWidth  = [math]::Min($Win.MinWidth,  $area.Width - 16)
$Win.MinHeight = [math]::Min($Win.MinHeight, $area.Height - 16)
$Win.Width  = [math]::Min($Win.Width,  $area.Width - 24)
$Win.Height = [math]::Min($Win.Height, $area.Height - 24)
$Win.WindowStartupLocation = 'Manual'
$Win.Left = $area.Left + [math]::Max(0, ($area.Width - $Win.Width) / 2)
$Win.Top  = $area.Top + [math]::Max(0, ($area.Height - $Win.Height) / 2)
$script:AnchoOk = $Win.Width -ge 1100

# Ícono de la ventana y de la barra de tareas, y el logo de la barra de título y de Acerca
try {
    $ico = Join-Path $AppDir 'TallerPC.ico'
    if (Test-Path $ico) { $Win.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object System.Uri($ico)), [System.Windows.Media.Imaging.BitmapCreateOptions]::None, [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad) }
} catch {}
try {
    $lg = Join-Path $AppDir 'logo.png'
    if (Test-Path $lg) {
        $bmpLogo = New-Object System.Windows.Media.Imaging.BitmapImage
        $bmpLogo.BeginInit(); $bmpLogo.UriSource = New-Object System.Uri($lg); $bmpLogo.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad; $bmpLogo.EndInit(); $bmpLogo.Freeze()
        $imgLogoBarra.Source = $bmpLogo
        if ($imgLogoAcerca) { $imgLogoAcerca.Source = $bmpLogo }
    }
} catch {}

$Win.Add_ContentRendered({ Close-Splash; Send-VentanaLista; Start-Vivo; if (-not $Prueba) { Show-Novedades } })
$Win.Add_Closed({ $script:Vivo.Fin = $true; try { $script:VivoTimer.Stop() } catch {} })

$Win.Add_SourceInitialized({
    # Esquinas redondeadas de Windows 11 (en Windows 10 no hace nada)
    try { $h = (New-Object System.Windows.Interop.WindowInteropHelper($Win)).Handle; $v = 2; [void][TallerPC.Dwm]::DwmSetWindowAttribute($h, 33, [ref]$v, 4) } catch {}
})

# --- Arranque ----------------------------------------------------------------
try {
    $cs = Get-CimInstance Win32_ComputerSystem
    # Tarjeta del equipo: el modelo (lo que la gente reconoce) y debajo Windows y la RAM
    $pcModelo = (("{0} {1}" -f $cs.Manufacturer, $cs.Model).Trim() -replace '(?i)^(System manufacturer|To be filled by O\.E\.M\.)\s*', '' -replace '(?i)\s+(Inc\.?|Corporation|Co\.,? Ltd\.?)(?=\s)', '' -replace '(?i)^(System Product Name|To be filled by O\.E\.M\.)$', '').Trim()
    $txtPcNombre.Text = if ($pcModelo) { $pcModelo } else { 'Esta PC' }
    $pcOs = $null; try { $pcOs = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop } catch {}
    $pcWin = if ($pcOs) { ("$($pcOs.Caption)" -replace '(?i)^Microsoft\s+', '' -replace '(?i)\s+(Home|Pro|Education|Enterprise|Single Language|N|for Workstations|IoT|LTSC|S)\b.*$', '').Trim() } else { 'Windows' }
    $pcRam = [math]::Round([double]$cs.TotalPhysicalMemory / 1GB)
    $txtPcModelo.Text = if ($pcRam -gt 0) { "$pcWin · $pcRam GB RAM" } else { $pcWin }
    $btnEquipo.ToolTip = "Nombre de la PC: $env:COMPUTERNAME. Tocá para ver la ficha técnica."
    if (@(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue).Count) { $txtPcIco.Text = Glifo 'E7F8' }
} catch { $txtPcNombre.Text = 'Esta PC'; $txtPcModelo.Text = "$env:COMPUTERNAME" }
$nombre = ''
try {
    $cu = Get-CimInstance Win32_UserAccount -Filter "Name='$($env:USERNAME)' AND LocalAccount=True" -ErrorAction Stop | Select-Object -First 1
    if ($cu.FullName) { $nombre = ("$($cu.FullName)".Trim() -split '\s+')[0] }
} catch {}
if (-not $nombre) { $nombre = "$env:USERNAME"; if ($nombre.Length) { $nombre = $nombre.Substring(0, 1).ToUpper() + $nombre.Substring(1) } }
$hora = (Get-Date).Hour
$saludo = if ($hora -lt 6) { 'Buenas noches' } elseif ($hora -lt 13) { 'Buen día' } elseif ($hora -lt 20) { 'Buenas tardes' } else { 'Buenas noches' }
$script:NombreWindows = $nombre
$script:Saludo = $saludo
$ajNom = "$((Get-AjustesApp).Nombre)".Trim()
$txtSaludo.Text = "$saludo, $(if ($ajNom) { $ajNom } else { $nombre })"
$fh = (Get-Date).ToString("dddd d 'de' MMMM", $Es)
$txtFechaHoy.Text = $fh.Substring(0, 1).ToUpper() + $fh.Substring(1)

if (-not $TallerPortatil) { Remove-TareaVieja }
Set-Splash 'Leyendo tu último diagnóstico...' 75
Update-Inicio
Set-Splash 'Listo' 100
Update-Manual
$aj = Get-AjustesApp
switch ("$($aj.Abrir)") { 'Diag' { $navDiag.IsChecked = $true } 'Asistente' { $navAsistente.IsChecked = $true } default { $navInicio.IsChecked = $true } }
# Ajustes: cargar y guardar solos
$txtAjNombre.Text = "$($aj.Nombre)"
$chkAjAvisos.IsChecked = [bool]$aj.Avisos
switch ("$($aj.Abrir)") { 'Diag' { $rbAbrirDiag.IsChecked = $true } 'Asistente' { $rbAbrirAsis.IsChecked = $true } default { $rbAbrirInicio.IsChecked = $true } }
function Save-AjustesDesdeVentana {
    $a = Get-AjustesApp
    $a.Nombre = "$($txtAjNombre.Text)".Trim()
    $a.Avisos = [bool]$chkAjAvisos.IsChecked
    $a.Abrir = if ($rbAbrirDiag.IsChecked) { 'Diag' } elseif ($rbAbrirAsis.IsChecked) { 'Asistente' } else { 'Inicio' }
    Save-AjustesApp $a
    $txtSaludo.Text = "$($script:Saludo), $(if ($a.Nombre) { $a.Nombre } else { $script:NombreWindows })"
    $txtAjGuardado.Text = 'Guardado.'
}
$txtAjNombre.Add_LostFocus({ Save-AjustesDesdeVentana })
$txtAjNombre.Add_KeyDown({ param($s, $e) if ("$($e.Key)" -eq 'Return') { Save-AjustesDesdeVentana } })
foreach ($c in $chkAjAvisos, $rbAbrirInicio, $rbAbrirDiag, $rbAbrirAsis) { $c.Add_Click({ Save-AjustesDesdeVentana }) }
# Qué hay de nuevo: una vez, después de actualizar
function Show-Novedades {
    $a = Get-AjustesApp
    if ("$($a.UltimaVersionVista)" -eq $TallerVersion) { return }
    $primera = -not "$($a.UltimaVersionVista)"
    $a.UltimaVersionVista = $TallerVersion; Save-AjustesApp $a
    if ($primera) { return }      # recién instalada: no hay nada "nuevo" que contar
    try {
        $nov = @(Get-Content (Join-Path $AppDir 'novedades.json') -Raw -Encoding UTF8 | ConvertFrom-Json | ForEach-Object { $_ }) | Where-Object { $_.Version -eq $TallerVersion } | Select-Object -First 1
        if ($nov) { Show-Dialogo -Titulo "Qué hay de nuevo en la $TallerVersion" -Lista @($nov.Cambios) -Si 'Entendido' -No '' -Icono 'E789' -Tono 'Verde' }
    } catch {}
}
Write-TallerLog 'App' "McKay System $TallerVersion abierto (admin: $(Test-Admin))"
if (-not $Prueba) { try { Start-ChequeoVersion } catch {} }

if ($Prueba) {
    # ---------- Prueba automática de la interfaz (sin mostrar la ventana) ----------
    # Ejecuta cada pantalla con datos de ejemplo y busca errores de programación:
    # conversiones imposibles, métodos mal llamados, parámetros mal pasados.
    $fallas = New-Object System.Collections.Generic.List[string]
    $avisos = New-Object System.Collections.Generic.List[string]
    function Probar { param([string]$Nombre, [scriptblock]$Paso)
        $Error.Clear()
        try { & $Paso } catch { $Error.Insert(0, $_) }
        foreach ($e in @($Error)) {
            $ex = $e.Exception; if (-not $ex) { continue }
            $donde = if ($e.InvocationInfo) { " (línea $($e.InvocationInfo.ScriptLineNumber): $("$($e.InvocationInfo.Line)".Trim()))" } else { '' }
            $grave = $ex -is [System.Management.Automation.MethodException] -or $ex -is [System.Management.Automation.PSInvalidCastException] -or
                     $ex -is [System.Management.Automation.ParameterBindingException] -or $ex -is [System.Management.Automation.ArgumentTransformationMetadataException] -or
                     $ex -is [System.Management.Automation.CommandNotFoundException] -or $ex.Message -match 'Cannot convert|cannot be found on this object|Unable to find type'
            if ($grave) { $fallas.Add("$Nombre`: $($ex.Message)$donde") } else { $avisos.Add("$Nombre`: $($ex.Message)$donde") }
        }
    }
    $ejemploHist = @(
        [pscustomobject]@{ Fecha = (Get-Date).ToString('yyyy-MM-dd HH:mm'); Total = 69; Estado = 'Regular'; Html = ''; Categorias = @([pscustomobject]@{ Nombre = 'Hardware'; Valor = 55 }, [pscustomobject]@{ Nombre = 'Windows'; Valor = 84 }); Prioridades = @([pscustomobject]@{ Componente = 'Errores de hardware'; Nivel = 'REVISAR'; Detalle = 'x'; Modulo = '' }) },
        [pscustomobject]@{ Fecha = (Get-Date).AddDays(-1).ToString('yyyy-MM-dd HH:mm'); Total = 80; Estado = 'Bueno'; Html = ''; Categorias = @([pscustomobject]@{ Nombre = 'Hardware'; Valor = 71 }, [pscustomobject]@{ Nombre = 'Windows'; Valor = 60 }); Prioridades = @([pscustomobject]@{ Componente = 'Batería'; Nivel = 'FALLA'; Detalle = 'x'; Modulo = '' }) }
    )
    Probar 'Inicio' { Show-Pagina 'Inicio'; Update-Inicio; Update-Sugerencia; Show-Evolucion $ejemploHist; Update-Cambios $ejemploHist; $lstUltimos.ItemsSource = @(Get-UltimasAcciones) }
    Probar 'Ahora mismo' {
        $script:Vivo.Cpu = 37; $script:Vivo.RamTotal = 8GB; $script:Vivo.RamUsada = 5.1GB; $script:Vivo.Baja = 2400000.0; $script:Vivo.Sube = 300000.0; $script:Vivo.Arranque = (Get-Date).AddDays(-8)
        $script:Vivo.Top = @([pscustomobject]@{ Nombre = 'Google Chrome'; Ram = 1.8GB; Cpu = 12.0 }, [pscustomobject]@{ Nombre = 'Explorador'; Ram = 250MB; Cpu = 0.0 })
        $script:Vivo.Prot = [pscustomobject]@{ Rt = $true; Edad = 5; OtroAV = ''; Firewall = $false; Reinicio = $true }
        $script:Vivo.Disco = [pscustomobject]@{ Salud = 'Healthy'; Tipo = 'SSD'; Bus = 'NVMe'; Desgaste = 3; Temp = 41 }
        $script:Vivo.ProtVer = 7
        Show-Pagina 'Inicio'; Update-Vivo
    }
    foreach ($m in $Menu) { if ($m.K -and $m.K -notin 'Inicio', 'Asistente', 'Espacio') { $k = $m.K; Probar "Pantalla $k" { Show-Pagina $k } } }
    Probar 'Qué ocupa el disco' {
        $script:ModActual = 'Espacio'
        $lista = foreach ($d in @(
            @('info:espd|C: · |C: Windows|total=62577382689;libre=397321000000;sobra=25000000000;tuyo=22000000000;juegos=9000000000;windows=18000000000', '_esp', ''),
            @('info:espd|D: · |D: Datos|total=900000000000;libre=50000000000;sobra=0;tuyo=700000000000;juegos=100000000000;windows=0', '_esp', ''),
            @('del:papelera|C:\Users\x\AppData\Local\Viejo', 'C: · Se puede borrar', '12,0 GB'),
            @('del:vaciar|C:\Users\x\Videos\Captures', 'C: · Revisalo vos · Videos y grabaciones', '3,1 GB'),
            @('info:9', 'D: · Juegos instalados', '9,0 GB'),
            @('info:10', 'D: · Más detalle · Archivos más grandes', '1,0 GB'))) {
            $it = New-Object TallerPC.Item; $it.Id = $d[0]; $it.Grupo = $d[1]; $it.Titulo = 'x'; $it.Tamano = $d[2]; $it.VerCheck = 'Visible'; $it
        }
        $script:ModItems = @($lista); $lstMod.ItemsSource = $script:ModItems
        Show-EspacioPanel; Set-EspDisco 'D: · '; Set-EspTab 'tuyo'; Set-EspDisco 'todos'; Update-Seleccion
    }
    foreach ($a in $avisos) { Write-Host "::warning::$a" }
    foreach ($f in $fallas) { Write-Host "::error::$f" }
    Write-Host ("Interfaz: {0} fallas, {1} avisos" -f $fallas.Count, $avisos.Count)
    exit $(if ($fallas.Count) { 1 } else { 0 })
}

$app = New-Object System.Windows.Application
$app.ShutdownMode = 'OnMainWindowClose'
try { [void]$app.Run($Win) } catch { Show-Error $_.Exception.Message }
