#requires -version 5.1
<#
    TALLER PC - aplicación principal
    --------------------------------
    Ventana con estilo Windows 11 que reúne todos los módulos.
    Se abre con "Iniciar TallerPC.bat" o con el comando de instalación:
        irm https://raw.githubusercontent.com/juancelularmotog-hash/taller-pc/main/run.ps1 | iex
#>
param([switch]$SinElevar)

$AppDir = $PSScriptRoot
. (Join-Path $AppDir 'core\Common.ps1')
. (Join-Path $AppDir 'core\Avisos.ps1')

# --- Permisos de administrador y modo STA (WPF lo necesita) -------------
if (-not (Test-Admin) -and -not $SinElevar) {
    try {
        Start-Process powershell.exe -Verb RunAs -ErrorAction Stop -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File `"$PSCommandPath`""
        exit
    } catch { $SinElevar = $true }   # dijo que no: seguimos con permisos limitados
}
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Sta -WindowStyle Hidden -File `"$PSCommandPath`" -SinElevar"
    exit
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
try { Add-Type -Namespace TallerPC -Name Dwm -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(System.IntPtr hwnd, int attr, ref int val, int size);' } catch {}

function Show-Error { param([string]$Texto)
    Write-TallerLog 'App' "ERROR: $Texto"
    [System.Windows.MessageBox]::Show($Texto, 'Taller PC', 'OK', 'Error') | Out-Null
}

# --- Tema (claro u oscuro según Windows) --------------------------------
$Claro = $true
try { $Claro = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).AppsUseLightTheme -ne 0 } catch {}
$Pal = if ($Claro) {
    @{ BG = '#F3F3F3'; SRF = '#FFFFFF'; SRF2 = '#F9F9F9'; INK = '#1A1A1A'; MUTE = '#5C5C5C'; LINE = '#E5E5E5'; HOV = '#EAEAEA'; ACC = '#005FB8'; ACCFG = '#FFFFFF'; OK = '#0F7B0F'; WARN = '#9D5D00'; BAD = '#C42B1C'; INFO = '#6B6B6B' }
} else {
    @{ BG = '#202020'; SRF = '#2D2D2D'; SRF2 = '#272727'; INK = '#F2F2F2'; MUTE = '#B5B5B5'; LINE = '#3A3A3A'; HOV = '#333333'; ACC = '#60CDFF'; ACCFG = '#002642'; OK = '#6CCB5F'; WARN = '#FCE100'; BAD = '#FF99A4'; INFO = '#9A9A9A' }
}
$ColorNivelApp = @{ FALLA = $Pal.BAD; REVISAR = $Pal.WARN; MEJORA = $Pal.ACC; INFO = $Pal.INFO; OK = $Pal.OK }
function ColorValorApp { param([int]$v) if ($v -ge 85) { $Pal.OK } elseif ($v -ge 60) { $Pal.WARN } else { $Pal.BAD } }

# --- Menú lateral ---------------------------------------------------------
$Menu = @(
    @{ G = 'Analizar' }
    @{ K = 'Inicio';      I = 'E80F'; T = 'Inicio' }
    @{ K = 'Mantenimiento'; I = 'E945'; T = 'Mantenimiento completo' }
    @{ K = 'Asistente';   I = 'E897'; T = '¿Qué le pasa a mi PC?' }
    @{ K = 'Diag';        I = 'E95E'; T = 'Diagnóstico' }
    @{ K = 'Rendimiento'; I = 'EC4A'; T = 'Rendimiento' }
    @{ K = 'Seguridad';   I = 'EA18'; T = 'Seguridad' }
    @{ K = 'Red';         I = 'E701'; T = 'Internet y red' }
    @{ G = 'Mantener' }
    @{ K = 'Actualizar';  I = 'E895'; T = 'Actualizar' }
    @{ K = 'Limpiar';     I = 'E74D'; T = 'Limpiar' }
    @{ K = 'Optimizar';   I = 'E713'; T = 'Optimizar' }
    @{ G = 'Reparar' }
    @{ K = 'Reparar';     I = 'E90F'; T = 'Reparar Windows' }
    @{ K = 'Drivers';     I = 'EC7A'; T = 'Drivers' }
    @{ G = 'Equipo nuevo' }
    @{ K = 'Apps';        I = 'E719'; T = 'Instalar apps' }
    @{ K = 'Respaldo';    I = 'E74E'; T = 'Respaldo' }
    @{ G = 'Herramientas' }
    @{ K = 'Ficha';       I = 'E8A5'; T = 'Ficha técnica' }
    @{ K = 'Portatil';    I = 'E88E'; T = 'Llevar en pendrive' }
)

$Pronto = @{
    Rendimiento = @('Rendimiento', 'Mide la velocidad real del procesador, la RAM y los discos, y encuentra lo que frena la PC.', @('Prueba rápida de procesador, RAM y disco con resultado comparable entre equipos', 'Detecta RAM sin perfil XMP/DOCP, discos sin TRIM y planes de energía limitados', 'Tiempo de arranque y qué programas lo demoran', 'Temperaturas con un sensor opcional'))
    Seguridad   = @('Seguridad', 'Revisa a fondo todo lo que puede comprometer el equipo.', @('Estado de Defender, firewall y Control de cuentas', 'Exclusiones del antivirus, proxy y archivo hosts', 'Programas sin firma que arrancan solos', 'Análisis completo con Defender desde la app'))
    Actualizar  = @('Actualizar todo', 'Pone al día programas y Windows en un solo paso, incluidos los Visual C++ y .NET.', @('Programas con winget: elegís cuáles y podés excluir algunos', 'Windows Update con progreso real', 'Apps de la Tienda y firmas de Defender', 'Lista de lo que se va a instalar antes de empezar'))
    Limpiar     = @('Limpiar', 'Libera espacio sin tocar tus archivos y quita los restos de programas desinstalados.', @('Muestra cuánto libera cada categoría antes de borrar', 'Temporales, caché de Windows Update, papelera y Windows.old', 'Restos en inicio, servicios y tareas programadas', 'Buscador de archivos gigantes olvidados'))
    Optimizar   = @('Optimizar', 'Ajustes que hacen la PC más ágil, todos con botón de deshacer.', @('Programas de inicio ordenados por impacto', 'Plan de energía, modo juego y efectos visuales', 'Servicios innecesarios de fabricantes', 'Registro de cada cambio para volver atrás'))
    Reparar     = @('Reparar Windows', 'Escalera de reparación que se detiene cuando el problema se resuelve.', @('Punto de restauración antes de empezar', 'DISM /RestoreHealth y sfc /scannow', 'chkdsk, reinicio de red y de Windows Update', 'Resumen de qué se reparó'))
    Drivers     = @('Drivers', 'Encuentra los drivers que faltan o están viejos y te lleva al lugar correcto.', @('Respaldo de todos los drivers antes de tocar nada', 'Drivers disponibles en Windows Update', 'Link directo a la página de tu placa o notebook', 'BIOS: versión instalada contra la del fabricante'))
    Apps        = @('Instalar apps', 'Para una PC nueva o recién formateada: marcás y se instalan solas.', @('Lista de programas populares (Chrome, 7-Zip, VLC, Discord, Steam...)', 'Instalación silenciosa con winget', 'Perfiles guardados para repetir en otra PC'))
    Respaldo    = @('Respaldo y migración', 'Guarda lo necesario para dejar otra PC igual en minutos.', @('Lista de programas instalados para reinstalarlos', 'Drivers, redes Wi-Fi y configuración', 'Copia de tus carpetas a un disco externo'))
}

$ModInfo = @{
    Actualizar = @{ T = 'Actualizar programas'; S = 'Actualizar.ps1'; D = 'Busca versiones nuevas de tus programas con winget (incluidos Visual C++, .NET y Java) y actualiza las firmas de Defender. Elegís qué actualizar y lo que desmarcás queda recordado. Windows Update no se toca: de eso ya se encarga Windows. Antes de instalar se crea un punto de restauración.' }
    Limpiar    = @{ T = 'Limpiar'; S = 'Limpiar.ps1'; D = 'Solo cosas de Windows, de drivers y de programas: temporales, registros viejos, volcados de errores, drivers viejos que ya no se usan, restos de instaladores de NVIDIA y AMD, cachés y restos de programas desinstalados. Tus archivos (Escritorio, Documentos, Descargas, Imágenes, Videos, Música y OneDrive) tienen un candado: nunca se tocan.' }
    Reparar    = @{ T = 'Reparar Windows'; S = 'Reparar.ps1'; D = 'Herramientas oficiales de Windows en orden: punto de restauración, DISM, SFC, revisión de disco, Windows Update, red y Tienda. El análisis marca solo lo que hace falta.' }
    Mantenimiento = @{ T = 'Mantenimiento completo'; S = 'Mantenimiento.ps1'; D = 'Analiza Seguridad, Limpiar, Actualizar, Drivers, Reparar Windows y Optimizar juntos (3 a 5 minutos) y te deja marcado solo lo recomendado. Revisás la lista, tocás Aplicar y se hace todo en orden, con punto de restauración antes de actualizar.' }
    Asistente  = @{ T = '¿Qué le pasa a mi PC?'; S = 'Asistente.ps1'; D = 'Marcá lo que le pasa a la PC. El asistente hace solo los chequeos de ese problema, te explica lo que encontró y te propone arreglos, de lo más simple a lo más profundo.' }
    Red        = @{ T = 'Internet y red'; S = 'Red.ps1'; D = 'Mide la velocidad, la estabilidad y la señal del Wi-Fi, compara servidores DNS y revisa si tu canal está saturado. Tarda 1 a 2 minutos; no uses internet mientras mide. Guarda cada medición para comparar.' }
    Ficha      = @{ T = 'Ficha técnica'; S = 'Ficha.ps1'; D = 'Una página para imprimir o mandar con todo el equipo: procesador, RAM, discos con su salud y horas de uso, batería con su historial de capacidad, licencia de Windows y el último puntaje. Ideal para vender o comprar una PC usada.' }
    Portatil   = @{ T = 'Llevar en un pendrive'; S = 'Portatil.ps1'; D = 'Copia Taller PC a un pendrive para revisar las PCs de amigos o familia sin instalar nada. Los informes de cada equipo quedan en el pendrive, en una carpeta por PC.' }
    Rendimiento = @{ T = 'Rendimiento'; S = 'Rendimiento.ps1'; D = 'Prueba de velocidad del procesador, la memoria y el disco, comparada con valores típicos y con tus mediciones anteriores. Además busca lo que frena la PC. Tarda alrededor de un minuto; conviene tener el cargador enchufado y no usar la PC mientras mide.' }
    Seguridad  = @{ T = 'Seguridad'; S = 'Seguridad.ps1'; D = 'Defender, firewall, Control de cuentas, exclusiones del antivirus, cambios sospechosos (proxy, archivo hosts, programas sin firma) y extensiones de los navegadores. Solo se marca lo que conviene corregir.' }
    Optimizar  = @{ T = 'Optimizar'; S = 'Optimizar.ps1'; D = 'Programas que arrancan con Windows, publicidad y sugerencias de Windows, efectos visuales y modo juego. Cada cambio queda anotado y se puede deshacer desde acá mismo.' }
    Apps       = @{ T = 'Instalar apps'; S = 'Apps.ps1'; D = 'Para una PC nueva o recién formateada: marcás los programas y se instalan solos desde sus fuentes oficiales, sin barras ni publicidad.' }
    Respaldo   = @{ T = 'Respaldo y migración'; S = 'Respaldo.ps1'; D = 'Guarda la lista de programas, los drivers, tus redes Wi-Fi y tus carpetas en un disco externo, con un archivo Restaurar.ps1 que deja todo como estaba en esta PC o en otra.' }
    Drivers    = @{ T = 'Drivers'; S = 'Drivers.ps1'; D = 'Dispositivos con problemas, drivers nuevos de Windows Update y links a la web de tu fabricante y de tu placa de video. Antes de instalar respalda todos tus drivers.' }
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
        public string VerGrupo { get; set; }
        public string VerCheck { get; set; }
        public string VerBoton { get; set; }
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

$navXaml = foreach ($m in $Menu) {
    if ($m.G) { "<TextBlock Text=`"$($m.G)`" Foreground=`"{{MUTE}}`" FontSize=`"12`" Margin=`"12,14,0,4`"/>" ; continue }
    $tag = if ($m.P) { '<TextBlock Text="Pronto" Foreground="{{MUTE}}" FontSize="11" Margin="8,1,0,0" VerticalAlignment="Center"/>' } else { '' }
    "<RadioButton x:Name=`"nav$($m.K)`" Tag=`"$($m.K)`" Style=`"{StaticResource Nav}`" GroupName=`"nav`"><StackPanel Orientation=`"Horizontal`"><TextBlock Style=`"{StaticResource Ico}`" Text=`"&#x$($m.I);`"/><TextBlock Text=`"$($m.T)`" Margin=`"14,0,0,0`" VerticalAlignment=`"Center`"/>$tag</StackPanel></RadioButton>"
}

# --- Ventana (XAML) -------------------------------------------------------
$Xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Taller PC" Width="1140" Height="760" MinWidth="940" MinHeight="620"
        WindowStartupLocation="CenterScreen" Background="{{BG}}" Foreground="{{INK}}"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="14" UseLayoutRounding="True">
  <Window.Resources>
    <Style x:Key="Ico" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="16"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style x:Key="H1" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe UI Variable Display, Segoe UI"/>
      <Setter Property="FontSize" Value="28"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
    </Style>
    <Style x:Key="H2" TargetType="TextBlock">
      <Setter Property="FontSize" Value="17"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Margin" Value="0,0,0,10"/>
    </Style>
    <Style x:Key="Mute" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{{MUTE}}"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="{{SRF}}"/>
      <Setter Property="BorderBrush" Value="{{LINE}}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="8"/>
      <Setter Property="Padding" Value="20"/>
      <Setter Property="Margin" Value="0,0,0,16"/>
    </Style>
    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Foreground" Value="{{INK}}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="bd" Background="Transparent" CornerRadius="5" Height="38" Margin="0,1">
              <Grid>
                <Border x:Name="ind" Width="3" Height="16" CornerRadius="1.5" Background="{{ACC}}" HorizontalAlignment="Left" Visibility="Collapsed"/>
                <ContentPresenter Margin="12,0,8,0" VerticalAlignment="Center"/>
              </Grid>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="Background" Value="{{HOV}}"/></Trigger>
              <Trigger Property="IsChecked" Value="True"><Setter TargetName="bd" Property="Background" Value="{{SRF}}"/><Setter TargetName="ind" Property="Visibility" Value="Visible"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Background" Value="{{SRF}}"/>
      <Setter Property="Foreground" Value="{{INK}}"/>
      <Setter Property="BorderBrush" Value="{{LINE}}"/>
      <Setter Property="Padding" Value="16,8"/>
      <Setter Property="Margin" Value="0,0,8,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="4" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="Opacity" Value="0.86"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="bd" Property="Opacity" Value="0.72"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="bd" Property="Opacity" Value="0.45"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="BtnAcc" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Background" Value="{{ACC}}"/>
      <Setter Property="Foreground" Value="{{ACCFG}}"/>
      <Setter Property="BorderBrush" Value="{{ACC}}"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
    </Style>
    <Style TargetType="ProgressBar">
      <Setter Property="Height" Value="6"/>
      <Setter Property="Foreground" Value="{{ACC}}"/>
      <Setter Property="Background" Value="{{LINE}}"/>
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
    <Style TargetType="RadioButton"><Setter Property="Foreground" Value="{{INK}}"/><Setter Property="Margin" Value="0,4"/></Style>
    <Style TargetType="CheckBox"><Setter Property="Foreground" Value="{{INK}}"/><Setter Property="Margin" Value="0,4"/></Style>
  </Window.Resources>

  <Grid>
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="236"/>
      <ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>

    <!-- Menú lateral -->
    <DockPanel Grid.Column="0" Margin="8,10,8,10">
      <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="12,6,0,6">
        <Border Width="28" Height="28" CornerRadius="6" Background="{{ACC}}">
          <Path Data="M8,19 L13,14 L8,9 M15,19 L21,19" Stroke="{{ACCFG}}" StrokeThickness="2.4" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Margin="-1,-1,0,0"/>
        </Border>
        <TextBlock Text="Taller PC" FontSize="18" FontWeight="SemiBold" Margin="12,0,0,0" VerticalAlignment="Center" FontFamily="Segoe UI Variable Display, Segoe UI"/>
      </StackPanel>
      <RadioButton x:Name="navAcerca" Tag="Acerca" DockPanel.Dock="Bottom" Style="{StaticResource Nav}" GroupName="nav">
        <StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource Ico}" Text="&#xE946;"/><TextBlock Text="Acerca de" Margin="14,0,0,0" VerticalAlignment="Center"/></StackPanel>
      </RadioButton>
      <ScrollViewer VerticalScrollBarVisibility="Auto">
        <StackPanel>{{NAV}}</StackPanel>
      </ScrollViewer>
    </DockPanel>

    <!-- Contenido -->
    <Border Grid.Column="1" Background="{{SRF2}}" CornerRadius="8,0,0,0" BorderBrush="{{LINE}}" BorderThickness="1,1,0,0">
      <Grid>

        <!-- INICIO -->
        <ScrollViewer x:Name="pgInicio" VerticalScrollBarVisibility="Auto">
          <StackPanel Margin="32,28,32,24">
            <TextBlock Text="Resumen del equipo" Style="{StaticResource H1}"/>
            <TextBlock x:Name="txtEquipo" Style="{StaticResource Mute}" Margin="0,4,0,8"/>
            <TextBlock x:Name="txtAdmin" Foreground="{{WARN}}" TextWrapping="Wrap" Margin="0,0,0,12" Visibility="Collapsed" Text="Taller PC está abierto sin permisos de administrador: el diagnóstico va a leer menos datos. Cerralo y abrilo de nuevo aceptando el permiso."/>

            <Border x:Name="bxVacio" Style="{StaticResource Card}" Padding="28">
              <StackPanel>
                <TextBlock Text="Todavía no analizaste esta PC" Style="{StaticResource H2}" FontSize="20"/>
                <TextBlock Style="{StaticResource Mute}" Text="El diagnóstico revisa el hardware, Windows, los drivers, los discos y la seguridad, y te da un puntaje de salud con lo que conviene hacer primero. Solo lee: no cambia nada." Margin="0,0,0,18"/>
                <Button x:Name="btnAnalizarVacio" Style="{StaticResource BtnAcc}" Content="Hacer el primer diagnóstico" HorizontalAlignment="Left"/>
              </StackPanel>
            </Border>

            <Grid x:Name="gdResumen" Visibility="Collapsed">
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="300"/>
                <ColumnDefinition Width="16"/>
                <ColumnDefinition Width="*"/>
              </Grid.ColumnDefinitions>
              <Border Grid.Column="0" Style="{StaticResource Card}">
                <StackPanel>
                  <Grid Width="160" Height="160" HorizontalAlignment="Center">
                    <Ellipse Stroke="{{LINE}}" StrokeThickness="12"/>
                    <Path x:Name="arcScore" StrokeThickness="12" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                    <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center">
                      <TextBlock x:Name="txtScore" FontSize="46" FontWeight="SemiBold" HorizontalAlignment="Center" FontFamily="Segoe UI Variable Display, Segoe UI"/>
                      <TextBlock x:Name="txtEstado" Foreground="{{MUTE}}" HorizontalAlignment="Center"/>
                    </StackPanel>
                  </Grid>
                  <TextBlock x:Name="txtFecha" Style="{StaticResource Mute}" HorizontalAlignment="Center" TextAlignment="Center" Margin="0,10,0,14" FontSize="13"/>
                  <ItemsControl x:Name="lstCats">
                    <ItemsControl.ItemTemplate>
                      <DataTemplate>
                        <Grid Margin="0,5">
                          <Grid.ColumnDefinitions><ColumnDefinition Width="96"/><ColumnDefinition Width="*"/><ColumnDefinition Width="34"/></Grid.ColumnDefinitions>
                          <TextBlock Text="{Binding Nombre}" FontSize="13"/>
                          <ProgressBar Grid.Column="1" Value="{Binding Valor}" Foreground="{Binding Color}" VerticalAlignment="Center"/>
                          <TextBlock Grid.Column="2" Text="{Binding Valor}" FontSize="13" FontWeight="SemiBold" HorizontalAlignment="Right"/>
                        </Grid>
                      </DataTemplate>
                    </ItemsControl.ItemTemplate>
                  </ItemsControl>
                </StackPanel>
              </Border>
              <Border Grid.Column="2" Style="{StaticResource Card}">
                <StackPanel>
                  <TextBlock Text="Para hacer ahora" Style="{StaticResource H2}"/>
                  <TextBlock x:Name="txtTodoVacio" Style="{StaticResource Mute}" Visibility="Collapsed" Text="Nada urgente: la PC está en orden."/>
                  <ItemsControl x:Name="lstTodo">
                    <ItemsControl.ItemTemplate>
                      <DataTemplate>
                        <Border BorderBrush="{{LINE}}" BorderThickness="0,0,0,1" Padding="0,10">
                          <Grid>
                            <Grid.ColumnDefinitions><ColumnDefinition Width="22"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Ellipse Width="10" Height="10" Fill="{Binding Color}" VerticalAlignment="Top" Margin="0,5,0,0" HorizontalAlignment="Left"/>
                            <StackPanel Grid.Column="1" Margin="0,0,12,0">
                              <TextBlock Text="{Binding Componente}" FontWeight="SemiBold" TextWrapping="Wrap"/>
                              <TextBlock Text="{Binding Detalle}" Foreground="{{MUTE}}" TextWrapping="Wrap" FontSize="13"/>
                              <TextBlock Text="{Binding Accion}" TextWrapping="Wrap" FontSize="13" Margin="0,2,0,0"/>
                            </StackPanel>
                            <Button Grid.Column="2" Style="{StaticResource Btn}" Content="{Binding Boton}" Tag="{Binding Destino}" VerticalAlignment="Top" Padding="12,5" Margin="0" FontSize="13"/>
                          </Grid>
                        </Border>
                      </DataTemplate>
                    </ItemsControl.ItemTemplate>
                  </ItemsControl>
                </StackPanel>
              </Border>
            </Grid>

            <StackPanel x:Name="spAcciones" Orientation="Horizontal" Margin="0,0,0,16" Visibility="Collapsed">
              <Button x:Name="btnMantener" Style="{StaticResource BtnAcc}" Content="Mantenimiento completo en un clic"/>
              <Button x:Name="btnAyuda" Style="{StaticResource Btn}" Content="¿Qué le pasa a mi PC?"/>
              <Button x:Name="btnAnalizar" Style="{StaticResource Btn}" Content="Analizar de nuevo"/>
              <Button x:Name="btnAbrirUltimo" Style="{StaticResource Btn}" Content="Abrir el último informe"/>
            </StackPanel>

            <Border x:Name="bxHist" Style="{StaticResource Card}" Visibility="Collapsed">
              <StackPanel>
                <TextBlock Text="Historial de este equipo" Style="{StaticResource H2}"/>
                <ItemsControl x:Name="lstHist">
                  <ItemsControl.ItemTemplate>
                    <DataTemplate>
                      <Border BorderBrush="{{LINE}}" BorderThickness="0,0,0,1" Padding="0,8">
                        <Grid>
                          <Grid.ColumnDefinitions><ColumnDefinition Width="150"/><ColumnDefinition Width="60"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                          <TextBlock Text="{Binding Fecha}" VerticalAlignment="Center"/>
                          <TextBlock Grid.Column="1" Text="{Binding Total}" FontWeight="SemiBold" Foreground="{Binding Color}" VerticalAlignment="Center"/>
                          <TextBlock Grid.Column="2" Text="{Binding Estado}" Foreground="{{MUTE}}" VerticalAlignment="Center"/>
                          <Button Grid.Column="3" Style="{StaticResource Btn}" Content="Ver informe" Tag="{Binding Html}" Padding="12,4" Margin="0" FontSize="13"/>
                        </Grid>
                      </Border>
                    </DataTemplate>
                  </ItemsControl.ItemTemplate>
                </ItemsControl>
              </StackPanel>
            </Border>
          </StackPanel>
        </ScrollViewer>

        <!-- DIAGNÓSTICO -->
        <ScrollViewer x:Name="pgDiag" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
          <StackPanel Margin="32,28,32,24">
            <TextBlock Text="Diagnóstico" Style="{StaticResource H1}"/>
            <TextBlock Style="{StaticResource Mute}" Margin="0,4,0,18" Text="Revisa hardware, Windows, drivers, discos, batería, seguridad y los problemas de los últimos 90 días. Solo lee: no instala, no borra y no cambia nada."/>
            <Border Style="{StaticResource Card}">
              <StackPanel>
                <TextBlock Text="Modo" Style="{StaticResource H2}"/>
                <RadioButton x:Name="rbNormal" GroupName="modo" IsChecked="True" Content="Normal: 5 a 8 minutos"/>
                <RadioButton x:Name="rbCompleto" GroupName="modo" Content="Completo: 15 a 25 minutos (además verifica los archivos de Windows con SFC)"/>
                <CheckBox x:Name="chkAnon" IsChecked="True" Margin="0,12,0,4" Content="Ocultar datos personales en el informe (usuario, nombre del equipo, números de serie)"/>
                <Border Height="1" Background="{{LINE}}" Margin="0,14"/>
                <TextBlock Text="Pruebas manuales" Style="{StaticResource H2}"/>
                <TextBlock x:Name="txtManual" Style="{StaticResource Mute}" Margin="0,0,0,10"/>
                <Button x:Name="btnManual" Style="{StaticResource Btn}" Content="Hacer pruebas manuales" HorizontalAlignment="Left"/>
              </StackPanel>
            </Border>
            <StackPanel Orientation="Horizontal" Margin="0,0,0,16">
              <Button x:Name="btnIniciar" Style="{StaticResource BtnAcc}" Content="Iniciar diagnóstico" Padding="22,10"/>
            </StackPanel>
            <Border x:Name="bxProgreso" Style="{StaticResource Card}" Visibility="Collapsed">
              <StackPanel>
                <TextBlock x:Name="txtPaso" FontWeight="SemiBold" Margin="0,0,0,10"/>
                <ProgressBar x:Name="pbDiag"/>
                <TextBox x:Name="txtLog" Margin="0,14,0,0" Height="280" IsReadOnly="True" FontFamily="Cascadia Mono, Consolas" FontSize="12"
                         Background="{{SRF2}}" Foreground="{{INK}}" BorderBrush="{{LINE}}" Padding="8"
                         VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" TextWrapping="NoWrap"/>
              </StackPanel>
            </Border>
            <Border x:Name="bxFin" Style="{StaticResource Card}" Visibility="Collapsed">
              <StackPanel>
                <TextBlock x:Name="txtFin" FontSize="22" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>
                <TextBlock x:Name="txtFinSub" Style="{StaticResource Mute}" Margin="0,4,0,16"/>
                <WrapPanel x:Name="wpFin">
                  <Button x:Name="btnVerInforme" Style="{StaticResource BtnAcc}" Content="Ver informe" Margin="0,0,8,8"/>
                  <Button x:Name="btnVerResumen" Style="{StaticResource Btn}" Content="Ver resumen" Margin="0,0,8,8"/>
                  <Button x:Name="btnCopiarIA" Style="{StaticResource Btn}" Content="Copiar para una IA" Margin="0,0,8,8"/>
                  <Button x:Name="btnCarpeta" Style="{StaticResource Btn}" Content="Abrir carpeta de informes" Margin="0,0,8,8"/>
                </WrapPanel>
              </StackPanel>
            </Border>
          </StackPanel>
        </ScrollViewer>

        <!-- MÓDULO (Actualizar, Limpiar, Reparar, Drivers) -->
        <ScrollViewer x:Name="pgModulo" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
          <StackPanel Margin="32,28,32,24">
            <TextBlock x:Name="txtModTit" Style="{StaticResource H1}"/>
            <TextBlock x:Name="txtModDesc" Style="{StaticResource Mute}" Margin="0,4,0,18"/>
            <WrapPanel Margin="0,0,0,16">
              <Button x:Name="btnModAnalizar" Style="{StaticResource BtnAcc}" Content="Analizar" Padding="22,10" Margin="0,0,8,8"/>
              <Button x:Name="btnModAplicar" Style="{StaticResource BtnAcc}" Content="Aplicar lo marcado" Padding="22,10" Margin="0,0,8,8" Visibility="Collapsed"/>
              <TextBlock x:Name="txtModSel" Style="{StaticResource Mute}" VerticalAlignment="Center" Margin="8,0,0,8"/>
            </WrapPanel>
            <Border x:Name="bxModLista" Style="{StaticResource Card}" Visibility="Collapsed">
              <StackPanel>
                <WrapPanel>
                  <Button x:Name="btnModTodos" Style="{StaticResource Btn}" Content="Marcar todo" Padding="10,4" FontSize="13" Margin="0,0,8,4"/>
                  <Button x:Name="btnModNinguno" Style="{StaticResource Btn}" Content="Desmarcar todo" Padding="10,4" FontSize="13" Margin="0,0,8,4"/>
                </WrapPanel>
                <ItemsControl x:Name="lstMod">
                  <ItemsControl.ItemTemplate>
                    <DataTemplate>
                      <StackPanel>
                        <TextBlock Text="{Binding Grupo}" Visibility="{Binding VerGrupo}" FontWeight="SemiBold" Foreground="{{MUTE}}" FontSize="13" Margin="0,16,0,2"/>
                        <Border BorderBrush="{{LINE}}" BorderThickness="0,0,0,1" Padding="0,9">
                          <Grid>
                            <Grid.ColumnDefinitions><ColumnDefinition Width="30"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <CheckBox IsChecked="{Binding Marcado, Mode=TwoWay}" Visibility="{Binding VerCheck}" VerticalAlignment="Top" Margin="0,2,0,0"/>
                            <StackPanel Grid.Column="1">
                              <TextBlock Text="{Binding Titulo}" FontWeight="SemiBold" TextWrapping="Wrap"/>
                              <TextBlock Text="{Binding Detalle}" Foreground="{{MUTE}}" TextWrapping="Wrap" FontSize="13"/>
                            </StackPanel>
                            <TextBlock Grid.Column="2" Text="{Binding Tamano}" Foreground="{{MUTE}}" Margin="12,0,8,0" VerticalAlignment="Top"/>
                            <Button Grid.Column="3" Style="{StaticResource Btn}" Content="Abrir" Tag="{Binding Url}" Visibility="{Binding VerBoton}" Padding="12,4" Margin="0" FontSize="13" VerticalAlignment="Top"/>
                          </Grid>
                        </Border>
                      </StackPanel>
                    </DataTemplate>
                  </ItemsControl.ItemTemplate>
                </ItemsControl>
              </StackPanel>
            </Border>
            <Border x:Name="bxModProg" Style="{StaticResource Card}" Visibility="Collapsed">
              <StackPanel>
                <Grid Margin="0,0,0,10">
                  <TextBlock x:Name="txtModPaso" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,110,0" TextWrapping="Wrap"/>
                  <Button x:Name="btnModCancelar" Style="{StaticResource Btn}" Content="Cancelar" HorizontalAlignment="Right" Padding="14,4" Margin="0" FontSize="13"/>
                </Grid>
                <ProgressBar x:Name="pbMod"/>
                <TextBox x:Name="txtModLog" Margin="0,14,0,0" Height="240" IsReadOnly="True" FontFamily="Cascadia Mono, Consolas" FontSize="12"
                         Background="{{SRF2}}" Foreground="{{INK}}" BorderBrush="{{LINE}}" Padding="8"
                         VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" TextWrapping="NoWrap"/>
              </StackPanel>
            </Border>
            <Border x:Name="bxModFin" Style="{StaticResource Card}" Visibility="Collapsed">
              <StackPanel>
                <TextBlock x:Name="txtModFin" FontSize="22" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI"/>
                <TextBlock x:Name="txtModFinSub" Style="{StaticResource Mute}" Margin="0,6,0,16"/>
                <WrapPanel>
                  <Button x:Name="btnModReiniciar" Style="{StaticResource BtnAcc}" Content="Reiniciar ahora" Margin="0,0,8,8" Visibility="Collapsed"/>
                  <Button x:Name="btnModOtra" Style="{StaticResource Btn}" Content="Analizar de nuevo" Margin="0,0,8,8"/>
                  <Button x:Name="btnModDiag" Style="{StaticResource Btn}" Content="Correr el diagnóstico para comparar" Margin="0,0,8,8"/>
                </WrapPanel>
              </StackPanel>
            </Border>
          </StackPanel>
        </ScrollViewer>

        <!-- MÓDULOS QUE LLEGAN EN LA PRÓXIMA ETAPA -->
        <ScrollViewer x:Name="pgPronto" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
          <StackPanel Margin="32,28,32,24">
            <TextBlock x:Name="txtProntoTit" Style="{StaticResource H1}"/>
            <TextBlock x:Name="txtProntoDesc" Style="{StaticResource Mute}" Margin="0,4,0,18" FontSize="15"/>
            <Border Style="{StaticResource Card}">
              <StackPanel>
                <Border Background="{{HOV}}" CornerRadius="4" Padding="10,4" HorizontalAlignment="Left" Margin="0,0,0,14">
                  <TextBlock Text="Llega en la próxima versión" FontSize="12" FontWeight="SemiBold"/>
                </Border>
                <TextBlock Text="Qué va a hacer" Style="{StaticResource H2}"/>
                <ItemsControl x:Name="lstPronto">
                  <ItemsControl.ItemTemplate>
                    <DataTemplate>
                      <StackPanel Orientation="Horizontal" Margin="0,4">
                        <TextBlock Style="{StaticResource Ico}" Text="&#xE73E;" Foreground="{{ACC}}" FontSize="13" Margin="0,0,10,0"/>
                        <TextBlock Text="{Binding}" TextWrapping="Wrap"/>
                      </StackPanel>
                    </DataTemplate>
                  </ItemsControl.ItemTemplate>
                </ItemsControl>
                <TextBlock Style="{StaticResource Mute}" Margin="0,16,0,0" Text="Cuando salga, Taller PC te avisa desde Acerca de &gt; Buscar actualizaciones."/>
              </StackPanel>
            </Border>
          </StackPanel>
        </ScrollViewer>

        <!-- ACERCA DE -->
        <ScrollViewer x:Name="pgAcerca" VerticalScrollBarVisibility="Auto" Visibility="Collapsed">
          <StackPanel Margin="32,28,32,24">
            <TextBlock Text="Acerca de Taller PC" Style="{StaticResource H1}"/>
            <TextBlock x:Name="txtVersion" Style="{StaticResource Mute}" Margin="0,4,0,18"/>
            <Border Style="{StaticResource Card}">
              <StackPanel>
                <TextBlock Text="Actualizaciones" Style="{StaticResource H2}"/>
                <TextBlock x:Name="txtAct" Style="{StaticResource Mute}" Margin="0,0,0,12" Text="Taller PC se descarga siempre desde GitHub. Podés ver si hay una versión nueva."/>
                <WrapPanel>
                  <Button x:Name="btnBuscarAct" Style="{StaticResource BtnAcc}" Content="Buscar actualizaciones" Margin="0,0,8,8"/>
                  <Button x:Name="btnInstalarAct" Style="{StaticResource Btn}" Content="Actualizar ahora" Visibility="Collapsed" Margin="0,0,8,8"/>
                </WrapPanel>
              </StackPanel>
            </Border>
            <Border x:Name="bxAuto" Style="{StaticResource Card}">
              <StackPanel>
                <TextBlock Text="Mantenimiento automático" Style="{StaticResource H2}"/>
                <TextBlock x:Name="txtAuto" Style="{StaticResource Mute}" Margin="0,0,0,12"/>
                <WrapPanel>
                  <Button x:Name="btnAutoOn" Style="{StaticResource BtnAcc}" Content="Activar los domingos a las 20 h" Margin="0,0,8,8"/>
                  <Button x:Name="btnAutoOff" Style="{StaticResource Btn}" Content="Desactivar" Margin="0,0,8,8"/>
                  <Button x:Name="btnAutoYa" Style="{StaticResource Btn}" Content="Correrlo ahora" Margin="0,0,8,8"/>
                </WrapPanel>
              </StackPanel>
            </Border>
            <Border Style="{StaticResource Card}">
              <StackPanel>
                <TextBlock Text="Tus datos" Style="{StaticResource H2}"/>
                <TextBlock x:Name="txtDatos" Style="{StaticResource Mute}" Margin="0,0,0,12"/>
                <WrapPanel>
                  <Button x:Name="btnDatos" Style="{StaticResource Btn}" Content="Abrir carpeta de datos" Margin="0,0,8,8"/>
                  <Button x:Name="btnLogs" Style="{StaticResource Btn}" Content="Ver registro de acciones" Margin="0,0,8,8"/>
                </WrapPanel>
              </StackPanel>
            </Border>
            <Border Style="{StaticResource Card}">
              <StackPanel>
                <TextBlock Text="Código abierto" Style="{StaticResource H2}"/>
                <TextBlock Style="{StaticResource Mute}" Margin="0,0,0,12" Text="Todo el código está en GitHub: cualquiera puede leer qué hace cada módulo."/>
                <WrapPanel>
                  <Button x:Name="btnGitHub" Style="{StaticResource Btn}" Content="Ver en GitHub" Margin="0,0,8,8"/>
                  <Button x:Name="btnWeb" Style="{StaticResource Btn}" Content="Página de Taller PC" Margin="0,0,8,8"/>
                </WrapPanel>
              </StackPanel>
            </Border>
          </StackPanel>
        </ScrollViewer>

      </Grid>
    </Border>
  </Grid>
</Window>
'@

try {
    $Xaml = $Xaml.Replace('{{NAV}}', ($navXaml -join "`n"))
    foreach ($k in $Pal.Keys) { $Xaml = $Xaml.Replace("{{$k}}", $Pal[$k]) }
    $Win = [Windows.Markup.XamlReader]::Parse($Xaml)
} catch { Show-Error "No se pudo crear la ventana: $($_.Exception.Message)"; exit 1 }

# Referencias a los controles con nombre
$nombres = ([regex]::Matches($Xaml, 'x:Name="([^"]+)"') | ForEach-Object { $_.Groups[1].Value }) | Select-Object -Unique
foreach ($n in $nombres) { Set-Variable -Name $n -Value $Win.FindName($n) -Scope Script }

$Brush = New-Object System.Windows.Media.BrushConverter
$Inv   = [Globalization.CultureInfo]::InvariantCulture

# --- Utilidades de la interfaz -------------------------------------------
function Set-Arco { param([int]$Valor)
    $a  = [math]::Min([math]::Max($Valor, 0.5), 99.9) / 100 * 2 * [math]::PI
    $r  = 74; $c = 80
    $x1 = $c + $r * [math]::Sin($a); $y1 = $c - $r * [math]::Cos($a)
    $gr = if ($a -gt [math]::PI) { 1 } else { 0 }
    $d  = [string]::Format($Inv, 'M {0},{1} A {2},{2} 0 {3} 1 {4:0.##},{5:0.##}', $c, ($c - $r), $r, $gr, $x1, $y1)
    $arcScore.Data   = [System.Windows.Media.Geometry]::Parse($d)
    $arcScore.Stroke = $Brush.ConvertFromString((ColorValorApp $Valor))
}

function Open-Archivo { param([string]$Ruta)
    if ($Ruta -and (Test-Path $Ruta)) { Start-Process $Ruta } else { Show-Error "No se encontró el archivo:`n$Ruta" }
}

function Show-Pagina { param([string]$Clave)
    if ($script:TrabajoMod -and $ModInfo.ContainsKey($Clave) -and $Clave -ne $script:ModActual) {
        [System.Windows.MessageBox]::Show("Esperá a que termine $($ModInfo[$script:ModActual].T) antes de abrir otro módulo.", 'Taller PC') | Out-Null
        $Win.FindName("nav$($script:ModActual)").IsChecked = $true
        return
    }
    foreach ($p in $pgInicio, $pgDiag, $pgPronto, $pgAcerca, $pgModulo) { $p.Visibility = 'Collapsed' }
    if ($ModInfo.ContainsKey($Clave)) { Show-Modulo $Clave; return }
    switch ($Clave) {
        'Inicio' { $pgInicio.Visibility = 'Visible' }
        'Diag'   { $pgDiag.Visibility = 'Visible'; Update-Manual }
        'Acerca' { $pgAcerca.Visibility = 'Visible' }
        default {
            $info = $Pronto[$Clave]
            if ($info) { $txtProntoTit.Text = $info[0]; $txtProntoDesc.Text = $info[1]; $lstPronto.ItemsSource = @($info[2]) }
            $pgPronto.Visibility = 'Visible'
        }
    }
}

function Go-To { param([string]$Clave)
    $rb = $Win.FindName("nav$Clave")
    if ($rb) { $rb.IsChecked = $true } else { Show-Pagina $Clave }
}

function Update-Manual {
    $m = Get-PruebasManuales
    $txtManual.Text = if ($m) { "Hechas el $($m.Fecha): el próximo diagnóstico las incluye." }
                      else { 'Parlantes, micrófono, cámara, pantalla, teclado, touchpad, cargador y USB. Necesitan que mires o escuches; se abren en una ventana aparte y el diagnóstico las suma al informe.' }
}

function Update-Inicio {
    $hist = @(Get-Historial -Max 10)
    $txtAdmin.Visibility = if (Test-Admin) { 'Collapsed' } else { 'Visible' }
    if (-not $hist.Count) {
        $bxVacio.Visibility = 'Visible'
        foreach ($c in $gdResumen, $spAcciones, $bxHist) { $c.Visibility = 'Collapsed' }
        return
    }
    $bxVacio.Visibility = 'Collapsed'
    foreach ($c in $gdResumen, $spAcciones, $bxHist) { $c.Visibility = 'Visible' }

    $u = $hist[0]
    $txtScore.Text  = "$($u.Total)"
    $txtEstado.Text = "$($u.Estado)"
    Set-Arco ([int]$u.Total)
    $delta = ''
    if ($hist.Count -gt 1) {
        $d = [int]$u.Total - [int]$hist[1].Total
        $delta = if ($d -gt 0) { "`n$d puntos más que el anterior" } elseif ($d -lt 0) { "`n$(-$d) puntos menos que el anterior" } else { "`nIgual que el anterior" }
    }
    $txtFecha.Text = "Último análisis: $($u.Fecha)$delta"

    $lstCats.ItemsSource = @($u.Categorias | ForEach-Object { [pscustomobject]@{ Nombre = $_.Nombre; Valor = [int]$_.Valor; Color = (ColorValorApp $_.Valor) } })

    $todo = @($u.Prioridades | Select-Object -First 6 | ForEach-Object {
        [pscustomobject]@{
            Componente = $_.Componente
            Detalle    = $_.Detalle
            Accion     = $(if ($_.Accion) { "Qué hacer: $($_.Accion)" } else { '' })
            Color      = $ColorNivelApp["$($_.Nivel)"]
            Boton      = $(if ($_.Modulo) { "Ir a $($_.Modulo)" } else { 'Ver informe' })
            Destino    = $(if ($_.Modulo) { "$($_.Modulo)" } else { 'INFORME' })
        }
    })
    $lstTodo.ItemsSource = $todo
    $txtTodoVacio.Visibility = if ($todo.Count) { 'Collapsed' } else { 'Visible' }

    $script:UltimoHtml = "$($u.Html)"
    $script:UltimoTxt  = "$($u.Txt)"
    $lstHist.ItemsSource = @($hist | ForEach-Object { [pscustomobject]@{ Fecha = $_.Fecha; Total = $_.Total; Estado = "$($_.Estado). $($_.Veredicto)"; Html = $_.Html; Color = (ColorValorApp $_.Total) } })
}

# --- Diagnóstico en segundo plano ----------------------------------------
$script:Sync = $null
$script:Trabajo = $null
$Timer = New-Object System.Windows.Threading.DispatcherTimer
$Timer.Interval = [TimeSpan]::FromMilliseconds(250)

function Start-Diagnostico {
    if ($script:TrabajoMod) { [System.Windows.MessageBox]::Show('Esperá a que termine el módulo que está trabajando.', 'Taller PC') | Out-Null; return }
    $btnIniciar.IsEnabled = $false
    $rbNormal.IsEnabled = $false; $rbCompleto.IsEnabled = $false; $chkAnon.IsEnabled = $false
    $bxProgreso.Visibility = 'Visible'; $bxFin.Visibility = 'Collapsed'
    $txtLog.Clear(); $pbDiag.Value = 0; $txtPaso.Text = 'Preparando...'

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
    $btnIniciar.IsEnabled = $true
    $rbNormal.IsEnabled = $true; $rbCompleto.IsEnabled = $true; $chkAnon.IsEnabled = $true
    $s = $script:Sync
    if ($s.Archivos) {
        $p = $s.Resultado.Puntaje
        $pbDiag.Value = 100
        $txtPaso.Text = 'Terminado'
        $txtFin.Text = "Puntaje de salud: $($p.Total)/100 ($($p.Estado))"
        $txtFinSub.Text = "$($p.Veredicto)`nFallas: $($p.Cuenta.FALLA)   Para revisar: $($p.Cuenta.REVISAR)   Mejoras: $($p.Cuenta.MEJORA)"
        $script:UltimoHtml = $s.Archivos.Html
        $script:UltimoTxt  = $s.Archivos.Txt
        $wpFin.Visibility = 'Visible'
        if (-not $Win.IsActive) { Show-Aviso -Titulo "Diagnóstico terminado: $($p.Total)/100" -Texto "$($p.Estado). $($p.Veredicto)" -Abrir $s.Archivos.Html }
    } else {
        $txtFin.Text = 'El diagnóstico no pudo terminar'
        $txtFinSub.Text = "Detalle: $($s.Error)`nRevisá el registro en Acerca de > Ver registro de acciones."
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
    $pbDiag.Value = [math]::Min(99, 100 * $s.Paso / [math]::Max(1, $s.Total))
    $seg = [int]((Get-Date) - $script:Trabajo.Inicio).TotalSeconds
    $txtPaso.Text = '{0}   ·   paso {1} de {2}   ·   {3}:{4:00}' -f $s.Estado, $s.Paso, $s.Total, [math]::Floor($seg / 60), ($seg % 60)
    if ($s.Terminado) { $Timer.Stop(); Complete-Diagnostico }
})

# --- Módulos de mantenimiento (analizar / aplicar) -------------------------
$script:ModActual = ''
$script:ModFase = ''
$script:TrabajoMod = $null
$script:SyncMod = $null
$script:ModItems = @()
$TimerMod = New-Object System.Windows.Threading.DispatcherTimer
$TimerMod.Interval = [TimeSpan]::FromMilliseconds(250)

function Show-Modulo { param([string]$Clave)
    if ($Clave -ne $script:ModActual) {
        $script:ModActual = $Clave
        $txtModTit.Text = $ModInfo[$Clave].T
        $txtModDesc.Text = $ModInfo[$Clave].D
        foreach ($c in $bxModLista, $bxModProg, $bxModFin, $btnModAplicar) { $c.Visibility = 'Collapsed' }
        $txtModSel.Text = ''
        $btnModAnalizar.Content = 'Analizar'
        $lstMod.ItemsSource = $null
        $script:ModItems = @()
        $script:ModFase = ''
    }
    $pgModulo.Visibility = 'Visible'
    if ($Clave -eq 'Asistente' -and -not $script:TrabajoMod -and -not @($script:ModItems).Count) { Start-Modulo 'Analizar' }
}

function Update-Seleccion {
    $elegibles = @($script:ModItems | Where-Object { $_.VerCheck -eq 'Visible' })
    $n = @($elegibles | Where-Object { $_.Marcado }).Count
    $txtModSel.Text = if ($elegibles.Count) { "$n de $($elegibles.Count) marcados" } else { 'No hay nada para aplicar: todo en orden.' }
    $btnModAplicar.IsEnabled = ($n -gt 0)
    $btnModAplicar.Visibility = if ($elegibles.Count) { 'Visible' } else { 'Collapsed' }
}

function Start-Modulo { param([string]$Modo, [string[]]$Ids = @(), [string[]]$Desmarcados = @())
    if ($script:Trabajo) { [System.Windows.MessageBox]::Show('Esperá a que termine el diagnóstico.', 'Taller PC') | Out-Null; return }
    $btnModAnalizar.IsEnabled = $false; $btnModAplicar.IsEnabled = $false
    $btnModTodos.IsEnabled = $false; $btnModNinguno.IsEnabled = $false; $lstMod.IsEnabled = $false
    $bxModProg.Visibility = 'Visible'; $bxModFin.Visibility = 'Collapsed'
    if ($Modo -eq 'Analizar') { $bxModLista.Visibility = 'Collapsed'; $btnModAplicar.Visibility = 'Collapsed'; $txtModSel.Text = '' }
    $txtModLog.Clear(); $pbMod.Value = 0; $txtModPaso.Text = 'Preparando...'
    $script:SyncMod = [hashtable]::Synchronized(@{
        Log = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
        Paso = 0; Total = 1; Estado = 'Preparando'; Modo = $Modo
        Items = $null; Resumen = $null; Error = $null; Terminado = $false; Cancelado = $false; PidExterno = 0; Fase = ''
    })
    $btnModCancelar.IsEnabled = $true; $btnModCancelar.Visibility = 'Visible'
    $iss = [initialsessionstate]::CreateDefault()
    $iss.ExecutionPolicy = 'Bypass'
    $rs = [runspacefactory]::CreateRunspace($iss)
    $rs.ApartmentState = 'STA'
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript({
        param($Ruta, $Modo, $Ids, $Desm, $Sync)
        try { & $Ruta -Modo $Modo -Ids $Ids -Desmarcados $Desm -Sync $Sync | Out-Null }
        catch { $Sync.Error = '{0} | {1}' -f $_.Exception.Message, ("$($_.InvocationInfo.PositionMessage)" -replace '\s+', ' ') }
        finally { $Sync.Terminado = $true }
    })
    [void]$ps.AddArgument((Join-Path $AppDir ('modules\' + $ModInfo[$script:ModActual].S)))
    [void]$ps.AddArgument($Modo)
    [void]$ps.AddArgument([string[]]@($Ids))
    [void]$ps.AddArgument([string[]]@($Desmarcados))
    [void]$ps.AddArgument($script:SyncMod)
    $script:TrabajoMod = @{ PS = $ps; RS = $rs; H = $ps.BeginInvoke(); Inicio = Get-Date }
    Write-TallerLog $script:ModActual ("{0} iniciado ({1} ítem(s))" -f $Modo, @($Ids).Count)
    $TimerMod.Start()
}

function Complete-Modulo {
    try { [void]$script:TrabajoMod.PS.EndInvoke($script:TrabajoMod.H) } catch {}
    try { $script:TrabajoMod.PS.Dispose(); $script:TrabajoMod.RS.Close() } catch {}
    $script:TrabajoMod = $null
    $btnModAnalizar.IsEnabled = $true; $btnModTodos.IsEnabled = $true; $btnModNinguno.IsEnabled = $true; $lstMod.IsEnabled = $true
    $s = $script:SyncMod
    $pbMod.Value = 100
    $btnModCancelar.Visibility = 'Collapsed'
    if ($s.Cancelado) {
        $txtModPaso.Text = 'Cancelado'
        $txtModFin.Text = 'Cancelado'
        $txtModFinSub.Text = 'Se detuvo a pedido tuyo. Lo que ya se había hecho queda hecho (está en el registro de abajo); lo que faltaba no se tocó.'
        $btnModReiniciar.Visibility = 'Collapsed'
        $bxModFin.Visibility = 'Visible'
        Write-TallerLog $script:ModActual 'Cancelado por el usuario'
        return
    }
    if ($s.Error) {
        $txtModPaso.Text = 'Terminó con un error'
        $txtModFin.Text = 'Algo salió mal'
        $txtModFinSub.Text = "Detalle: $($s.Error)"
        $btnModReiniciar.Visibility = 'Collapsed'
        $bxModFin.Visibility = 'Visible'
        Write-TallerLog $script:ModActual "ERROR: $($s.Error)"
        return
    }
    if ($s.Modo -eq 'Analizar') {
        $txtModPaso.Text = 'Análisis terminado'
        $bxModProg.Visibility = 'Collapsed'
        $grupo = $null
        $ordenGrupos = New-Object System.Collections.Generic.List[string]
        foreach ($i in @($s.Items)) { if (-not $ordenGrupos.Contains("$($i.Grupo)")) { $ordenGrupos.Add("$($i.Grupo)") } }
        $todosItems = @($s.Items)
        $ordenados = @(foreach ($og in $ordenGrupos) { foreach ($i in $todosItems) { if ("$($i.Grupo)" -eq $og) { $i } } })   # Sort-Object -Stable no existe en PowerShell 5.1
        $script:ModItems = @(foreach ($i in $ordenados) {
            $it = New-Object TallerPC.Item
            $it.Id = "$($i.Id)"; $it.Grupo = "$($i.Grupo)"; $it.Titulo = "$($i.Titulo)"; $it.Detalle = "$($i.Detalle)"; $it.Tamano = "$($i.Tamano)"; $it.Url = "$($i.Url)"
            $it.VerGrupo = if ($it.Grupo -ne $grupo) { 'Visible' } else { 'Collapsed' }
            $grupo = $it.Grupo
            $esLink = [bool]$it.Url
            $esInfo = $it.Id -like 'info:*'
            $it.VerBoton = if ($esLink) { 'Visible' } else { 'Collapsed' }
            $it.VerCheck = if ($esLink -or $esInfo) { 'Hidden' } else { 'Visible' }
            $it.Marcado = [bool]$i.Marcado -and -not $esLink -and -not $esInfo
            $it
        })
        $lstMod.ItemsSource = $script:ModItems
        $bxModLista.Visibility = if ($script:ModItems.Count) { 'Visible' } else { 'Collapsed' }
        $btnModAnalizar.Content = if ($s.Fase -eq 'Elegir') { 'Empezar de nuevo' } else { 'Analizar de nuevo' }
        $script:ModFase = "$($s.Fase)"
        $btnModAplicar.Content = if ($s.Fase -eq 'Elegir') { 'Revisar lo marcado' } else { 'Aplicar lo marcado' }
        Update-Seleccion
    } else {
        $r = $s.Resumen
        $txtModPaso.Text = 'Terminado'
        $txtModFin.Text = if ($r) { $r.Titulo } else { 'Terminado' }
        $txtModFinSub.Text = if ($r) { $r.Texto + $(if ($r.Reinicio) { "`n`nHace falta reiniciar la PC para terminar." } else { '' }) } else { '' }
        $btnModReiniciar.Visibility = if ($r -and $r.Reinicio) { 'Visible' } else { 'Collapsed' }
        $bxModLista.Visibility = 'Collapsed'; $btnModAplicar.Visibility = 'Collapsed'; $txtModSel.Text = ''
        $bxModFin.Visibility = 'Visible'
        if (-not $Win.IsActive -and $r) { Show-Aviso -Titulo "Taller PC: $($r.Titulo)" -Texto (("$($r.Texto)" -split "`n")[0]) }
    }
}

$TimerMod.Add_Tick({
    $s = $script:SyncMod
    if (-not $s) { return }
    $linea = $null
    $sb = New-Object System.Text.StringBuilder
    while ($s.Log.TryDequeue([ref]$linea)) { [void]$sb.AppendLine($linea) }
    if ($sb.Length) { $txtModLog.AppendText($sb.ToString()); $txtModLog.ScrollToEnd() }
    $pbMod.Value = [math]::Min(99, 100 * $s.Paso / [math]::Max(1, $s.Total))
    $seg = [int]((Get-Date) - $script:TrabajoMod.Inicio).TotalSeconds
    $txtModPaso.Text = '{0}   ·   paso {1} de {2}   ·   {3}:{4:00}' -f $s.Estado, $s.Paso, $s.Total, [math]::Floor($seg / 60), ($seg % 60)
    if ($s.Terminado) { $TimerMod.Stop(); Complete-Modulo }
})

$btnModCancelar.Add_Click({
    if (-not $script:TrabajoMod) { return }
    $r = [System.Windows.MessageBox]::Show('¿Cancelar? Lo que ya se hizo queda hecho; el paso que está corriendo se corta.', 'Taller PC', 'YesNo', 'Question')
    if ($r -ne 'Yes') { return }
    $btnModCancelar.IsEnabled = $false
    $txtModPaso.Text = 'Cancelando...'
    $script:SyncMod.Cancelado = $true
    $idExt = [int]$script:SyncMod.PidExterno
    if ($idExt) { Stop-Process -Id $idExt -Force -ErrorAction SilentlyContinue }
    try { [void]$script:TrabajoMod.PS.BeginStop($null, $null) } catch {}
})
$btnModAnalizar.Add_Click({ Start-Modulo 'Analizar' })
$btnModOtra.Add_Click({ Start-Modulo 'Analizar' })
$btnModDiag.Add_Click({ Go-To 'Diag' })
$btnModTodos.Add_Click({ foreach ($i in $script:ModItems) { if ($i.VerCheck -eq 'Visible') { $i.Marcado = $true } }; Update-Seleccion })
$btnModNinguno.Add_Click({ foreach ($i in $script:ModItems) { $i.Marcado = $false }; Update-Seleccion })
$btnModAplicar.Add_Click({
    if ($script:ModFase -eq 'Elegir') {
        $ele = @($script:ModItems | Where-Object { $_.Marcado } | ForEach-Object { $_.Id })
        if ($ele.Count) { Start-Modulo 'Analizar' $ele }
        return
    }
    $sel = @($script:ModItems | Where-Object { $_.VerCheck -eq 'Visible' -and $_.Marcado })
    $des = @($script:ModItems | Where-Object { $_.VerCheck -eq 'Visible' -and -not $_.Marcado })
    if (-not $sel.Count) { return }
    $lista = ($sel | Select-Object -First 10 | ForEach-Object { "  • $($_.Titulo)" }) -join "`n"
    if ($sel.Count -gt 10) { $lista += "`n  • y $($sel.Count - 10) más" }
    $msg = "$($ModInfo[$script:ModActual].T): se va a aplicar esto ($($sel.Count)):`n`n$lista`n`nTodo queda en el registro de acciones. ¿Seguir?"
    $r = [System.Windows.MessageBox]::Show($msg, 'Taller PC', 'YesNo', 'Question')
    if ($r -ne 'Yes') { return }
    Start-Modulo 'Ejecutar' @($sel | ForEach-Object { $_.Id }) @($des | ForEach-Object { $_.Id })
})
$btnModReiniciar.Add_Click({
    $r = [System.Windows.MessageBox]::Show('Guardá lo que tengas abierto. ¿Reiniciar la PC ahora?', 'Taller PC', 'YesNo', 'Warning')
    if ($r -eq 'Yes') { Write-TallerLog 'App' 'Reinicio pedido por el usuario'; Restart-Computer -Force }
})
$lstMod.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler]{
    param($s, $e)
    $src = $e.OriginalSource
    if ($src -is [System.Windows.Controls.CheckBox]) { Update-Seleccion; return }
    $u = "$($src.Tag)"
    if (-not $u) { return }
    if ($u -like 'taller:*') { Go-To $u.Substring(7) }
    elseif ($u -match '^(https?|ms-[\w-]+|windowsdefender):') { Start-Process $u }
    elseif (Test-Path -LiteralPath $u) { Start-Process explorer.exe "/select,`"$u`"" }
})

# --- Eventos ---------------------------------------------------------------
foreach ($m in $Menu) { if ($m.K) { $Win.FindName("nav$($m.K)").Add_Checked({ Show-Pagina $this.Tag }) } }
$navAcerca.Add_Checked({ Show-Pagina 'Acerca'; Update-Auto })

$btnAnalizarVacio.Add_Click({ Go-To 'Diag' })
$btnAnalizar.Add_Click({ Go-To 'Diag' })
$btnAyuda.Add_Click({ Go-To 'Asistente' })
$btnMantener.Add_Click({
    Go-To 'Mantenimiento'
    if ($script:ModActual -eq 'Mantenimiento' -and -not $script:TrabajoMod -and -not $script:ModItems.Count) { Start-Modulo 'Analizar' }
})

function Update-Auto {
    if ($TallerPortatil) {
        $txtAuto.Text = 'No disponible en modo pendrive: en la PC de otro no conviene dejar tareas programadas.'
        foreach ($b in $btnAutoOn, $btnAutoOff, $btnAutoYa) { $b.IsEnabled = $false }
        return
    }
    $a = Get-MantenimientoAuto
    if ($a -and $a.Activa) {
        $ult = if ($a.Ultima -and $a.Ultima.Year -gt 2000) { $a.Ultima.ToString('dd/MM HH:mm') } else { 'todavía no corrió' }
        $txtAuto.Text = "Activado: los domingos a las 20 h (si la PC está apagada, corre apenas la prendas). Último: $ult. Actualiza las firmas de Defender, borra temporales viejos, hace el diagnóstico y te avisa con una notificación si algo necesita atención. Nunca instala ni cambia configuraciones."
        $btnAutoOn.Visibility = 'Collapsed'; $btnAutoOff.Visibility = 'Visible'; $btnAutoYa.Visibility = 'Visible'
    } else {
        $txtAuto.Text = 'Una vez por semana actualiza las firmas de Defender, borra temporales viejos, hace el diagnóstico y te avisa con una notificación si algo necesita atención. Nunca instala ni cambia configuraciones.'
        $btnAutoOn.Visibility = 'Visible'; $btnAutoOff.Visibility = 'Collapsed'; $btnAutoYa.Visibility = 'Collapsed'
    }
}
$btnAutoOn.Add_Click({ try { Enable-MantenimientoAuto -AppDir $AppDir; Update-Auto } catch { Show-Error "No se pudo programar: $($_.Exception.Message)" } })
$btnAutoOff.Add_Click({ Disable-MantenimientoAuto; Update-Auto })
$btnAutoYa.Add_Click({ Start-ScheduledTask -TaskName $NombreTareaAuto -ErrorAction SilentlyContinue; $txtAuto.Text = 'Corriendo en segundo plano: en unos minutos te llega la notificación con el resultado.' })
$btnAbrirUltimo.Add_Click({ Open-Archivo $script:UltimoHtml })
$btnIniciar.Add_Click({ Start-Diagnostico })
$btnVerInforme.Add_Click({ Open-Archivo $script:UltimoHtml })
$btnVerResumen.Add_Click({ Go-To 'Inicio' })
$btnCarpeta.Add_Click({ Start-Process explorer.exe (Join-Path $TallerDatos 'informes') })
$btnCopiarIA.Add_Click({
    try {
        [System.Windows.Clipboard]::SetText([IO.File]::ReadAllText($script:UltimoTxt))
        $btnCopiarIA.Content = 'Copiado: pegalo en Claude o ChatGPT'
    } catch { Show-Error "No se pudo copiar el informe: $($_.Exception.Message)" }
})
$btnManual.Add_Click({
    $ruta = Join-Path $AppDir 'modules\PruebasManuales.ps1'
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$ruta`""
})

# Botones dentro de las listas (un solo manejador por lista)
$lstTodo.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler]{
    param($s, $e)
    $dest = "$($e.OriginalSource.Tag)"
    if ($dest -eq 'INFORME') { Open-Archivo $script:UltimoHtml } else { Go-To $dest }
})
$lstHist.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler]{
    param($s, $e)
    Open-Archivo "$($e.OriginalSource.Tag)"
})

# Acerca de
$txtVersion.Text = "Versión $TallerVersion · Windows 10 y 11 · código abierto" + $(if ($TallerPortatil) { ' · modo pendrive' } else { '' })
$txtDatos.Text = "Los informes, el historial y el registro de acciones se guardan solo en esta PC, en $TallerDatos."
$btnDatos.Add_Click({ Start-Process explorer.exe $TallerDatos })
$btnLogs.Add_Click({ Start-Process explorer.exe (Join-Path $TallerDatos 'logs') })
$btnGitHub.Add_Click({ Start-Process "https://github.com/$TallerRepo" })
$btnWeb.Add_Click({ Start-Process $TallerWeb })
$btnBuscarAct.Add_Click({
    $txtAct.Text = 'Consultando GitHub...'
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $rem = "$(Invoke-RestMethod "https://raw.githubusercontent.com/$TallerRepo/main/app/version.txt" -UseBasicParsing -TimeoutSec 10)".Trim()
        if ([version]$rem -gt [version]$TallerVersion) {
            $txtAct.Text = "Hay una versión nueva: $rem (tenés la $TallerVersion)."
            $btnInstalarAct.Visibility = 'Visible'
        } else { $txtAct.Text = "Tenés la última versión ($TallerVersion)." }
    } catch { $txtAct.Text = 'No se pudo consultar GitHub. ¿Hay conexión a internet?' }
})
$btnInstalarAct.Add_Click({
    $cmd = "irm https://raw.githubusercontent.com/$TallerRepo/main/run.ps1 | iex"
    Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command `"$cmd`""
    $Win.Close()
})

$Win.Add_Activated({ if ($pgDiag.Visibility -eq 'Visible') { Update-Manual } })
$Win.Add_Closing({
    param($s, $e)
    if ($script:TrabajoMod) {
        $r = [System.Windows.MessageBox]::Show("$($ModInfo[$script:ModActual].T) todavía está trabajando. Cerrar a la mitad puede dejar algo sin terminar. ¿Cerrar igual?", 'Taller PC', 'YesNo', 'Warning')
        if ($r -ne 'Yes') { $e.Cancel = $true; return }
        try { $script:TrabajoMod.PS.Stop() } catch {}
    }
    if ($script:Trabajo) {
        $r = [System.Windows.MessageBox]::Show('El diagnóstico todavía está corriendo. ¿Cerrar igual?', 'Taller PC', 'YesNo', 'Question')
        if ($r -ne 'Yes') { $e.Cancel = $true; return }
        try { $script:Trabajo.PS.Stop() } catch {}
    }
})
$Win.Add_SourceInitialized({
    if (-not $Claro) {
        try { $h = (New-Object System.Windows.Interop.WindowInteropHelper($Win)).Handle; $v = 1; [void][TallerPC.Dwm]::DwmSetWindowAttribute($h, 20, [ref]$v, 4) } catch {}
    }
})

# --- Arranque ----------------------------------------------------------------
try {
    $cs  = Get-CimInstance Win32_ComputerSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $os  = Get-CimInstance Win32_OperatingSystem
    $txtEquipo.Text = '{0} {1}  ·  {2}  ·  {3} GB de RAM  ·  {4}' -f $cs.Manufacturer, $cs.Model, "$($cpu.Name)".Trim(), [math]::Round($cs.TotalPhysicalMemory / 1GB), $os.Caption
} catch {}
Update-Inicio
$navInicio.IsChecked = $true
Write-TallerLog 'App' "Taller PC $TallerVersion abierto (admin: $(Test-Admin))"

$app = New-Object System.Windows.Application
$app.ShutdownMode = 'OnMainWindowClose'
try { [void]$app.Run($Win) } catch { Show-Error $_.Exception.Message }
