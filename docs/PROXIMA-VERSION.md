# Próxima versión (3.6.0): preparada y sin publicar

**Para la IA que lea esto:** todo el código de la 3.6.0 ya está escrito y probado en la rama `proxima-version` del repositorio `juancelularmotog-hash/McKay-System`. **No hay que programar nada nuevo para publicarla.** Leé también `docs/McKay-System-Documento-de-traspaso.md` (sobre todo las secciones 3 y 13) antes de tocar algo.

Juan escribe en español rioplatense (con "vos") y desde el celular. Respondele corto y claro.

## Qué trae la 3.6.0

1. **Reportar un problema.**
   - Está en Acerca de y en la pantalla de error de cada sección.
   - La persona escribe qué pasó y ve todo lo que se envía. El reporte se guarda en su Escritorio y se abre su correo dirigido a **mckaysystem.soporte@gmail.com**. Si no tiene un programa de correo, ofrece abrir Gmail en el navegador.
   - Se ocultan el nombre de usuario, el nombre de la PC y los correos.
   - Archivos: `app/core/Reporte.ps1`, la ventana `ovRep` y sus botones en `app/McKaySystem.ps1`.
2. **Secciones que trabajan en segundo plano.**
   - Mientras una sección trabaja, el menú la marca con "en curso". Si la persona está en otra página cuando termina, aparece un aviso con "Ver el resultado".
   - El registro anota los cambios de página, quién canceló, en qué paso y cuánto tardó.
   - Es para encontrar el error de "Qué ocupa el disco se canceló al ir a Inicio y volver". **La causa todavía no se encontró**: el código no cancela al cambiar de página. Hace falta el registro de la PC de Juan (`%LOCALAPPDATA%\McKaySystem\logs\AAAA-MM.log`) o un reporte enviado con la 3.6.0.
3. **Actualizar no mentía a propósito, pero mentía.**
   - Causa 1: el análisis usaba `winget upgrade --include-unknown`, pero la actualización no. Los programas de versión desconocida devolvían "no hay actualización aplicable" (código -1978335189) y eso se contaba como éxito.
   - Causa 2: winget a veces devuelve 0 sin actualizar nada.
   - Arreglo:
     - La actualización usa `--include-unknown`.
     - Después de cada programa se vuelve a consultar winget (`Test-SigueDesactualizado`). Si sigue desactualizado, cuenta como "no se pudo", con un motivo en palabras simples (`Get-MotivoWinget`): estaba abierto, hay que actualizarlo desde el propio programa, se instaló con otro tipo de instalador, etc.
     - Los que no se pudieron se guardan en `config.NoSeActualiza` y en el próximo análisis vienen sin marcar, con el motivo.
     - El título final ya no dice "Todo actualizado" si algo falló.
   - Archivos: `app/modules/Actualizar.ps1` y `Get-WingetActualizaciones -Id` en `app/core/Tareas.ps1`.
4. **Saludo con el nombre correcto.**
   - Usa el nombre de la cuenta de Windows: el de la cuenta local o, con cuenta de Microsoft, el que muestra la pantalla de inicio de sesión.
   - Si el nombre es genérico ("Usuario", "Admin", la marca de la PC), saluda sin nombre.
   - Tocando el saludo se abre Ajustes para cambiarlo. Un guion (`-`) en Ajustes hace que no use nombre.
   - Archivo: `Get-NombreWindows` y `Get-TextoSaludo` en `app/McKaySystem.ps1`.
5. **Política de privacidad (`privacidad.html`):** suma "Si reportás un problema" y el correo de soporte. **Novedades** en `app/novedades.json`. **Versión:** `app/version.txt` y `$McKayVersion` en `app/core/Common.ps1` ya dicen 3.6.0.

## Cuándo publicarla

Recién cuando **Microsoft Store haya aprobado la 3.5.1**: no hay que mandar un paquete nuevo mientras certifican el anterior. Esperar a que Juan diga "actualizalo".

## Cómo publicarla (cuando Juan diga "actualizalo")

Con acceso al repositorio (por ejemplo, Claude Code):

```bash
git clone https://github.com/juancelularmotog-hash/McKay-System
cd McKay-System
git fetch origin proxima-version
git checkout main
git merge --no-ff origin/proxima-version -m "McKay System 3.6.0"
git push origin main
```

Si la fecha real de publicación no es la que figura en `app/novedades.json` (2026-12-15), cambiala antes del push. La de `privacidad.html` también.

Al subir a `main` con `app/version.txt` cambiado, GitHub Actions (`publicar.yml`) hace todo solo:

1. Corre las pruebas.
2. Arma el exe, el zip y el `.msix` para la Store.
3. Crea el release `v3.6.0`.

Revisá que el flujo "Publicar" termine en verde en la pestaña Actions.

**Sin acceso al repositorio** (por ejemplo, desde un chat común), Juan lo puede hacer desde el navegador:

1. Entrar a https://github.com/juancelularmotog-hash/McKay-System/compare/main...proxima-version
2. Tocar **Create pull request** y después **Create pull request** de nuevo.
3. Tocar **Merge pull request** y después **Confirm merge**.

Eso equivale al merge de arriba y dispara la publicación.

## Después de publicar: Microsoft Store

1. En https://github.com/juancelularmotog-hash/McKay-System/releases/latest, bajar `McKay-System-para-Store.msix`.
2. En Partner Center, abrir la app McKay System y tocar **Actualizar** (o crear un envío nuevo). En **Paquetes**, quitar el `.msix` viejo y subir el nuevo.
3. En **Descripción de la Store** → **Novedades de esta versión**, pegar los cambios de la 3.6.0 que están en `app/novedades.json`, resumidos.
4. En **Propiedades** → **Información de contacto de soporte**, poner `mckaysystem.soporte@gmail.com`.
5. Las respuestas del resto de la ficha y la justificación de `runFullTrust` ya quedan guardadas del envío anterior. Si las piden de nuevo, están en `store/FICHA-TIENDA.md`.
6. Tocar **Enviar a la Store**.

## Si algo falla

- **Las pruebas fallan:** en Actions → Pruebas → el error dice archivo y línea. Un error común en PowerShell es escribir `"$Variable:"` dentro de un texto: hay que usar `"${Variable}:"`.
- **Para probar la rama sin publicar:** Actions → Pruebas → Run workflow → elegir la rama `proxima-version`.
- **Reglas del proyecto que no se negocian:** están en la sección 3 del documento de traspaso. Entre otras: Limpiar nunca toca archivos personales, nada de funciones programadas, el arte siempre es original y el copyright dice "© 2026 Juan".
