# Taller PC

Kit de diagnóstico y mantenimiento para Windows 10 y 11, con ventana estilo Windows 11.
Analiza la PC, le pone un **puntaje de salud de 0 a 100** y te dice qué hacer primero, sin necesidad de subir nada a una IA.

**Página:** https://juancelularmotog-hash.github.io/taller-pc/

## Instalar

Pegá esto en PowerShell (clic derecho en Inicio > Terminal):

```powershell
irm https://raw.githubusercontent.com/juancelularmotog-hash/taller-pc/main/run.ps1 | iex
```

Descarga la última versión en `%LOCALAPPDATA%\TallerPC\app`, crea el acceso "Taller PC" en el menú Inicio y abre la app.

Sin comando: descargá el ZIP del repositorio, descomprimilo y abrí `app\Iniciar TallerPC.bat`.

## Qué hay en la versión 1.5

| Módulo | Estado | Qué hace |
|---|---|---|
| Diagnóstico | Disponible | Hardware, discos (SMART), batería, RAM, drivers, eventos de 90 días, programas, restos y seguridad. Solo lee. |
| Puntaje e informe | Disponible | Puntaje por categoría, "qué hacer primero", informe HTML, TXT para IA e historial por equipo. |
| Pruebas manuales | Disponible | Parlantes, micrófono, cámara, pantalla, teclado, touchpad, cargador y USB. |
| Actualizar | Disponible | Programas con winget (incluye Visual C++, .NET y Java) y firmas de Defender. Recuerda lo que desmarcás. No toca Windows Update (eso ya lo hace Windows). |
| Limpiar | Disponible | Solo Windows, drivers y programas: temporales, registros viejos, volcados, drivers viejos sin uso (con respaldo), restos de instaladores de NVIDIA/AMD, cachés de shaders y navegadores, restos de programas desinstalados. **Candado:** nunca toca Escritorio, Documentos, Descargas, Imágenes, Videos, Música ni OneDrive. |
| Reparar Windows | Disponible | Punto de restauración, DISM, SFC, chkdsk, Windows Update, red y Tienda. Marca solo lo que hace falta. |
| Drivers | Disponible | Respaldo de todos los drivers, drivers de Windows Update, dispositivos con problemas y links al fabricante. |
| Rendimiento | Disponible | Prueba de velocidad (procesador, RAM y disco) con historial, plan de energía, TRIM, optimización de discos, RAM sin XMP/DOCP y temperatura. |
| Seguridad | Disponible | Defender, firewall, Control de cuentas, SmartScreen, exclusiones, proxy, hosts, programas sin firma y extensiones de navegadores. Análisis rápido o completo. |
| Optimizar | Disponible | Programas de inicio, publicidad y sugerencias de Windows, efectos visuales y modo juego. Todo se puede deshacer. |
| Instalar apps | Disponible | Catálogo de programas populares que se instalan solos con winget; detecta los que ya tenés. |
| Respaldo | Disponible | Programas, drivers, redes Wi-Fi y carpetas a un disco externo, con Restaurar.ps1 para dejar todo igual. |

**Ayuda**

- **¿Qué le pasa a mi PC?:** asistente por síntomas (anda lenta, internet, sonido, calor, cuelgues, pantallazo azul, arranque lento, espacio, batería). Hace los chequeos de ese problema, explica qué encontró (incluye el significado de los códigos de pantallazo azul más comunes) y propone arreglos propios y de los otros módulos.
- **Internet y red:** velocidad (servidores de Cloudflare, 4 conexiones), ping, pérdida de paquetes y variación hasta el router y hasta internet, señal/banda/canal del Wi-Fi, redes vecinas en tu canal y prueba de DNS (actual vs. Cloudflare, Google y Quad9) con cambio y vuelta atrás. Guarda el historial.

**Herramientas**

- **Mantenimiento completo:** analiza Seguridad, Limpiar, Actualizar, Drivers, Reparar y Optimizar juntos, deja marcado solo lo recomendado y lo aplica en orden.
- **Mantenimiento automático:** tarea semanal (domingos 20 h) que actualiza las firmas de Defender, borra temporales viejos, hace el diagnóstico y avisa con una notificación. Se activa y desactiva desde *Acerca de*.
- **Ficha técnica:** página imprimible con el hardware, la salud de los discos, el historial de capacidad de la batería y la licencia de Windows.
- **Llevar en un pendrive:** copia portátil; los informes de cada PC quedan en el pendrive (`TallerPC\datos\<equipo>`).
- **Avisos de Windows** cuando termina una tarea larga y la app está en segundo plano.

Todos los módulos de mantenimiento funcionan en dos pasos: **Analizar** (no cambia nada) y **Aplicar lo marcado** (con confirmación y registro).

## Cómo funciona el puntaje

Cada hallazgo resta según su gravedad (FALLA 30, REVISAR 12, MEJORA 4). Por categoría el puntaje es `100 · e^(-penalización/70)`, así muchos detalles chicos no pesan como una falla grave. El total pondera Hardware 30 %, Windows 25 %, Seguridad 25 % y Rendimiento 20 %. Con alguna FALLA el total no pasa de 69.

## Estructura

```
run.ps1                     instalador de una línea
index.html                  página (GitHub Pages)
app/
  TallerPC.ps1              la app (WPF)
  Iniciar TallerPC.bat      abrir la app desde el ZIP
  Diagnostico en consola.bat
  core/Common.ps1           rutas, historial, registro
  modules/Diagnostico.ps1   motor del diagnóstico (también corre solo en consola)
  modules/Puntaje.ps1       puntaje de salud
  modules/Informe.ps1       informe HTML, TXT e historial
  modules/PruebasManuales.ps1
  modules/Actualizar.ps1 · Limpiar.ps1 · Reparar.ps1 · Drivers.ps1
  modules/Rendimiento.ps1 · Seguridad.ps1 · Optimizar.ps1 · Apps.ps1 · Respaldo.ps1
  modules/Mantenimiento.ps1 · Automatico.ps1 · Ficha.ps1 · Portatil.ps1
  modules/Asistente.ps1 · Red.ps1
  core/Avisos.ps1           notificaciones y tarea semanal
  core/Tareas.ps1           motor común de los módulos (analizar / aplicar)
```

Datos (solo en tu PC): `%LOCALAPPDATA%\TallerPC\` → `informes`, `historial`, `manual`, `logs`, `respaldos`.

## Seguridad

- Los módulos de análisis no cambian nada.
- Todo el código está a la vista en este repositorio.
- Verificá un archivo con `Get-FileHash .\archivo.ps1 -Algorithm SHA256`.

Licencia MIT.
