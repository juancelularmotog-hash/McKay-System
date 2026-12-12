<img src="logo.png" width="88" alt="">

# McKay System

Kit de diagnóstico y mantenimiento para Windows 10 y 11, con ventana estilo Windows 11.
Analiza la PC, le pone un **puntaje de salud de 0 a 100** y te dice qué hacer primero, sin necesidad de subir nada a una IA.

**Página:** https://juancelularmotog-hash.github.io/McKay-System/

![Inicio de McKay System con el color Dédalo](capturas/colores-dedalo.webp)

## Instalar

Pegá esto en PowerShell (clic derecho en Inicio > Terminal):

```powershell
irm https://raw.githubusercontent.com/juancelularmotog-hash/McKay-System/main/run.ps1 | iex
```

No hace falta abrirlo como administrador: la app pide permisos recién cuando aplicás algo que los necesita.

Descarga la última versión publicada (verificada con su huella SHA256) en `%LOCALAPPDATA%\McKaySystem\app`, crea el acceso "McKay System" (con su ícono) en el menú Inicio y en el Escritorio, la registra en Configuración > Aplicaciones (desde ahí se desinstala) y abre la app.

Sin comando: descargá [McKay-System.exe](https://github.com/juancelularmotog-hash/McKay-System/releases/latest/download/McKay-System.exe) y abrilo: se instala solo. Para usarla portátil, el [ZIP](https://github.com/juancelularmotog-hash/McKay-System/releases/latest/download/McKay-System.zip) trae `app\McKay System.exe`.

## Qué hace

Colores: **Dédalo** (el de fábrica, gris acero de nave con luces de consola azules), **Oscuro** y **Claro**, en Acerca de › Ajustes. Las novedades de cada versión están en [`app/novedades.json`](app/novedades.json) y en [Releases](https://github.com/juancelularmotog-hash/McKay-System/releases).

| Sección | Estado | Qué hace |
|---|---|---|
| Diagnóstico | Disponible | Hardware, discos (SMART), batería, RAM, drivers, eventos de 90 días, programas, restos y seguridad. Solo lee. |
| Puntaje e informe | Disponible | Puntaje por categoría, "qué hacer primero", informe HTML, TXT para IA e historial por equipo. |
| Pruebas manuales | Disponible | Parlantes, micrófono, cámara, pantalla, teclado, touchpad, cargador y USB. |
| Actualizar | Disponible | Programas con fallas de seguridad conocidas o sin soporte, componentes que un programa pidió y faltan (Visual C++, .NET, WebView2; nada se instala por las dudas), versiones nuevas con winget, firmas de Defender y volver a la versión anterior. No toca Windows Update (eso ya lo hace Windows). |
| Limpiar | Disponible | Solo Windows, drivers y programas: temporales, registros viejos, volcados, drivers viejos sin uso (con respaldo), restos de instaladores de NVIDIA/AMD, cachés de shaders, navegadores y apps instaladas (Discord, Teams, Steam, Battle.net, EA, Ubisoft, Riot, Xbox, caché de medios de Adobe...), límite de espacio para puntos de restauración, restos de programas desinstalados (carpetas grandes que quedaron, como C:\Autodesk o .AnyLogicPLE, van a la papelera) y accesos directos rotos del menú Inicio. **Candado:** nunca toca Escritorio, Documentos, Descargas, Imágenes, Videos, Música ni OneDrive. |
| Reparar Windows | Disponible | Punto de restauración, DISM, SFC, chkdsk, Windows Update, red y Tienda. Marca solo lo que hace falta. |
| Drivers | Disponible | Respaldo de todos los drivers, drivers de Windows Update, dispositivos con problemas y links al fabricante. |
| Rendimiento | Disponible | Prueba de velocidad (procesador, RAM y disco) con historial, plan de energía, TRIM, optimización de discos, RAM sin XMP/DOCP y la placa de video. |
| Seguridad | Disponible | No hace análisis de virus (eso es Windows Defender): revisa lo que Defender no muestra. Amenazas que encontró y sus rastros; programas de acceso remoto (AnyDesk, TeamViewer...), Asistencia y escritorio remoto, cuentas de administrador extra; carpetas compartidas, SMBv1, Wi-Fi privado, DNS cambiado, reglas de firewall raras; tareas, servicios e inicio sospechosos, cambios de registro típicos de virus; navegador secuestrado, macros de Office, proxy, hosts, exclusiones y extensiones; protecciones de Windows (programas no deseados, ransomware, LSA, integridad de memoria, parches). Guarda copia antes de cambiar. |
| Qué ocupa el disco | Disponible | Elegís discos y te dice qué hacer con lo que pesa, en palabras simples: arriba un resumen ("podés liberar X sin perder nada"), después "Sobra" (restos de programas que ya no tenés, temporales, instaladores que quedaron), "Revisalo vos" (videos, descargas, grabaciones, copias), "Juegos" y "No tocar" (Windows lo necesita). Al final, el detalle técnico. Lo seguro se puede borrar desde ahí mismo y va a la papelera. |
| Optimizar | Disponible | Lo que demora el arranque según Windows, programas de inicio, tareas programadas que arrancan solas (y las de datos de uso de Windows), actualizadores de fondo a manual, apps que siguen activas cerradas, apps preinstaladas, funciones de IA (Copilot, Recall, Paint, Bloc de notas), Edge de fondo, publicidad, privacidad básica y efectos visuales. Todo se puede deshacer; después de reiniciar muestra el antes y después. |
| Desinstalar a fondo | Disponible | Programas, apps de la Microsoft Store, juegos de Steam y programas sin desinstalador (portables o instalaciones perdidas); con un botón aparte, también los componentes ocultos. Cierra el programa si está abierto, usa su desinstalador (en silencio cuando se puede) y después busca sus restos con el puntaje de confianza de [Bulk Crap Uninstaller](https://github.com/Klocman/Bulk-Crap-Uninstaller): carpetas, registro, arranque, tareas, servicios y accesos directos. Todo va a una carpeta de respaldo, no se borra directo. |

**Ayuda**

- **¿Qué le pasa a mi PC?:** asistente por síntomas (anda lenta, internet, sonido, calor, cuelgues, pantallazo azul, arranque lento, espacio, batería). Hace los chequeos de ese problema, explica qué encontró (incluye el significado de los códigos de pantallazo azul más comunes) y propone arreglos propios y de los otros módulos.
- **Internet y red:** velocidad (servidores de Cloudflare, 4 conexiones), ping, pérdida de paquetes y variación hasta el router y hasta internet, señal/banda/canal del Wi-Fi, redes vecinas en tu canal y prueba de DNS (actual vs. Cloudflare, Google y Quad9) con cambio y vuelta atrás. Guarda el historial.

**Herramientas**

- **Mantenimiento completo:** analiza Seguridad, Limpiar, Actualizar, Drivers, Reparar y Optimizar juntos, deja marcado solo lo recomendado y lo aplica en orden.
- **Historial de cambios:** todo lo que cambió la app (Optimizar, actualizaciones, restos de desinstalados, lo que quitaron Limpiar y Seguridad, drivers respaldados) en una lista, con su opción para volver atrás. Todo viene desmarcado.
- **Ficha técnica:** página imprimible con el hardware, la salud de los discos, el historial de capacidad de la batería y la licencia de Windows.
- **Avisos de Windows** cuando termina una tarea larga y la app está en segundo plano.

Todos los módulos de mantenimiento funcionan en dos pasos: **Analizar** (no cambia nada) y **Aplicar lo marcado** (con confirmación y registro).

## Cómo funciona el puntaje

Cada hallazgo resta según su gravedad (FALLA 30, REVISAR 12, MEJORA 4). Por categoría el puntaje es `100 · e^(-penalización/70)`, así muchos detalles chicos no pesan como una falla grave. El total pondera Hardware 30 %, Windows 25 %, Seguridad 25 % y Rendimiento 20 %. Con alguna FALLA el total no pasa de 69.

## Estructura

```
run.ps1                     instalador de una línea
index.html                  página (GitHub Pages)
app/
  McKaySystem.ps1              la app (WPF)
  McKaySystem.ico              ícono de la app y de los accesos directos
  logo.png                  logo (pantalla de carga, barra de título y Acerca de)
  licencias\                Licencia Orión 1.0 y avisos de terceros (Apache 2.0)
  ui\                       partes de la ventana (Inicio, Qué ocupa el disco, versión, prueba automática)
  ..\store\               paquete y ficha para Microsoft Store (FICHA-TIENDA.md, identidad.json, ArmarMsix.ps1)
  core\Elevado.ps1          ayudante que corre una sección con permisos de administrador
  novedades.json            lo que cambió en cada versión (pantalla "Qué hay de nuevo")
  McKay System.exe              abre la app sin consola; suelto, la instala (se arma desde lanzador\McKaySystem.cs)
  Iniciar McKay System.bat      abrir la app desde el código del repositorio (en la versión publicada lo reemplaza el .exe)
  Diagnostico en consola.bat
  core/Common.ps1           rutas, historial, registro
  modules/Diagnostico.ps1   motor del diagnóstico (también corre solo en consola)
  modules/Puntaje.ps1       puntaje de salud
  modules/Informe.ps1       informe HTML, TXT e historial
  modules/PruebasManuales.ps1
  modules/Actualizar.ps1 · Limpiar.ps1 · Reparar.ps1 · Drivers.ps1
  modules/Rendimiento.ps1 · Seguridad.ps1 · Optimizar.ps1
  modules/Mantenimiento.ps1 · Desinstalar.ps1 · Espacio.ps1 · Ficha.ps1
  modules/Asistente.ps1 · Red.ps1
  core/Avisos.ps1           notificaciones al terminar tareas largas
  core/Tareas.ps1           motor común de los módulos (analizar / aplicar)
  core/Escaner.cs           recorre el disco rápido para Qué ocupa el disco
  core/BuscaRestos.cs       busca restos de un programa con puntaje de confianza (adaptado de Bulk Crap Uninstaller, Apache 2.0)
  core/Desinstalar.ps1      desinstalador (Configuración > Aplicaciones > McKay System)
  core/Restos.ps1           detecta carpetas de programas que ya desinstalaste (Limpiar y Qué ocupa el disco)
```

Datos (solo en tu PC): `%LOCALAPPDATA%\McKaySystem\` → `informes`, `historial`, `manual`, `logs`, `respaldos`.

## Seguridad

- Los módulos de análisis no cambian nada.
- Todo el código está a la vista en este repositorio (para revisarlo, no para modificarlo: ver la licencia).
- Verificá un archivo con `Get-FileHash .\archivo.ps1 -Algorithm SHA256`.

## Créditos y licencias

© 2026 Juan. Todos los derechos reservados. McKay System lo creó Juan, con la asistencia de Claude (Anthropic).

Windows y Microsoft Store son marcas de Microsoft. McKay System no está afiliado a Microsoft.

Se distribuye con la **Licencia Orión 1.0** (ver `LICENSE`): se puede usar gratis y leer el código, pero no se puede modificar, reutilizar ni redistribuir modificado sin autorización escrita de Juan. Las versiones hasta la 3.0.0 salieron con licencia MIT.
La búsqueda de restos de **Desinstalar a fondo** (`app/core/BuscaRestos.cs`) está adaptada de
[Bulk Crap Uninstaller](https://github.com/Klocman/Bulk-Crap-Uninstaller), de Marcin Szeniak, con licencia Apache 2.0.
Los avisos y el texto de esa licencia están en `app/licencias/`.

## Cómo se publica una versión

1. Cada cambio que se sube a `main` corre las pruebas automáticas en una PC con Windows y PowerShell 5.1 (`ci/Probar.ps1`): sintaxis de todos los scripts, el código C#, la interfaz con datos de ejemplo (`McKaySystem.ps1 -Prueba`) y cada sección en modo Analizar.
2. Para publicar: subir a `main` el número nuevo en `app/version.txt` (y en `$McKayVersion`) junto con `app/novedades.json`. GitHub vuelve a probar todo y, si pasa, crea la etiqueta `vX.Y.Z` y publica `McKay-System.zip` con su huella SHA256.
3. El instalador y el aviso de actualización usan siempre la última versión publicada. La versión anterior queda guardada para volver desde Acerca de.
