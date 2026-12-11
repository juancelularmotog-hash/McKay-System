// MCKAY SYSTEM - Buscador de restos de un programa (solo lee: no borra ni cambia nada)
// Adaptado de Bulk Crap Uninstaller (BCU), Copyright (c) Marcin Szeniak, licencia Apache 2.0:
// https://github.com/Klocman/Bulk-Crap-Uninstaller
//   - UninstallTools/Junk/Confidence (puntaje de confianza)
//   - UninstallTools/Junk/Finders/Drive/CommonDriveJunkScanner.cs (carpetas)
//   - UninstallTools/Junk/Finders/Registry/SoftwareRegKeyScanner.cs (registro)
//   - KlocTools/Tools/Sift4.cs (comparación de nombres)
// Cambios respecto del original: traducido y reducido a C# 5 (sin LINQ) para que compile con el
// Add-Type de Windows PowerShell 5.1, motivos en castellano y reglas de exclusión propias.
// Detalle de licencias de terceros: app/licencias/AVISOS-DE-TERCEROS.md.
using System;
using System.Collections.Generic;
using System.IO;
using Microsoft.Win32;

namespace McKay
{
    public class ProgInfo
    {
        public string Nombre = "";
        public string Editor = "";
        public string Ubicacion = "";       // carpeta de instalación (puede estar vacía)
        public string Desinstalador = "";   // carpeta del desinstalador (puede estar vacía)
    }

    public class RestoHallado
    {
        public string Ruta;
        public bool Registro;
        public int Nivel;                   // profundidad dentro de la carpeta base (0 = directo adentro)
        public List<string> Motivos = new List<string>();
        public List<int> Valores = new List<int>();

        public void Sumar(string motivo, int valor)
        {
            for (int i = 0; i < Motivos.Count; i++)
                if (Motivos[i] == motivo && Valores[i] == valor) return;   // como BCU: no repetir el mismo motivo
            Motivos.Add(motivo); Valores.Add(valor);
        }
        public int Puntos { get { int t = 0; foreach (int v in Valores) t += v; return t; } }
        // Mismos cortes que BCU: <0 Malo, <2 Dudoso, <5 Bueno, resto Muy bueno
        public string Confianza
        {
            get
            {
                if (Valores.Count == 0) return "Desconocida";
                int p = Puntos;
                if (p < 0) return "Mala";
                if (p < 2) return "Dudosa";
                if (p < 5) return "Buena";
                return "MuyBuena";
            }
        }
        // El motivo que más resta (lo que BCU muestra como "peor motivo")
        public string PeorMotivo
        {
            get
            {
                int min = int.MaxValue; string m = "";
                for (int i = 0; i < Valores.Count; i++) if (Valores[i] < min && Motivos[i] != "") { min = Valores[i]; m = Motivos[i]; }
                return min < 0 ? m : "";
            }
        }
        public string MejorMotivo
        {
            get
            {
                int max = int.MinValue; string m = "";
                for (int i = 0; i < Valores.Count; i++) if (Valores[i] > max && Motivos[i] != "") { max = Valores[i]; m = Motivos[i]; }
                return m;
            }
        }
    }

    public static class BuscaRestos
    {
        // Motivos (en castellano, para mostrar)
        public const string M_NombreIgual = "El nombre coincide con el del programa";
        public const string M_NombreParecido = "El nombre se parece, pero no es igual";
        public const string M_EsElEditor = "Se llama como la empresa, no como el programa";
        public const string M_Editor = "Está dentro de la carpeta de su empresa";
        public const string M_Conocida = "Está suelta dentro de una carpeta de Windows";
        public const string M_Dudoso = "Tiene un nombre muy común";
        public const string M_Usada = "Otro programa instalado usa esta carpeta";
        public const string M_TodoSuyo = "Todo lo que tiene adentro es del programa";
        public const string M_Directo = "El programa dice que es suya";
        public const string M_OtroPrograma = "Otro programa instalado tiene un nombre parecido";

        static readonly string[] Dudosos = { "install", "settings", "config", "configuration", "users", "data" };
        static readonly string[] NombresSistema = {
            "Microsoft", "Microsoft Games", "Temp", "Programs", "Common", "Common Files", "Clients", "Downloads",
            "Desktop", "Internet Explorer", "Windows", "Windows NT", "Windows Photo Viewer", "Windows Mail",
            "Windows Defender", "Windows Media Player", "Uninstall Information", "Reference Assemblies",
            "InstallShield Installation Information", "Installer", "winsxs", "WindowsApps", "DirectX", "DirectXRedist",
            "Packages", "TallerPC", "McKaySystem"
        };
        static readonly string[] ClavesExcluidas = { "Microsoft", "Wow6432Node", "Windows", "Classes", "Clients", "RegisteredApplications", "Policies" };
        // Las de BCU más las comunes en otros países (solo se recortan como palabra completa)
        // Ayudas sin LINQ (el Add-Type de PowerShell 5.1 no siempre incluye System.Core)
        static bool Esta(string[] lista, string valor)
        {
            foreach (string x in lista) if (string.Equals(x, valor, StringComparison.InvariantCultureIgnoreCase)) return true;
            return false;
        }
        static bool Igual(string a, string b) { return string.Equals(a, b, StringComparison.OrdinalIgnoreCase); }

        static readonly string[] TerminacionesEditor = { "corp", "corporation", "limited", "inc", "incorporated",
            "ab", "gmbh", "llc", "ltd", "s.a", "sa", "srl", "s.r.l", "co", "company", "bv", "b.v", "oy", "a/s", "as", "pty", "plc", "ag", "kg", "sas", "s.l", "sl" };

        // Carpetas de Windows conocidas (AppData, Documentos, Program Files...). Las pasa PowerShell.
        public static string[] Conocidas = new string[0];
        public static string CarpetaWindows = @"C:\Windows";
        public static string CarpetaDescargas = "";

        // ---------- Nombres ----------
        static string RecortarFinal(string s, string[] finales)
        {
            if (string.IsNullOrEmpty(s)) return "";
            string r = s.Trim().Trim(',', '.', ' ');
            bool otra = true;
            while (otra)
            {
                otra = false;
                foreach (string f in finales)
                {
                    if (!r.EndsWith(f, StringComparison.InvariantCultureIgnoreCase)) continue;
                    int corte = r.Length - f.Length;
                    if (corte <= 0) return "";
                    r = r.Substring(0, corte).Trim().Trim(',', '.', ' ');
                    otra = true;
                    break;
                }
            }
            return r;
        }

        // "MiPrograma 1.2.3 (x64)" -> "MiPrograma" (StringTools.StripStringFromVersionNumber de BCU)
        public static string NombreLimpio(string entrada)
        {
            if (entrada == null) return "";
            string s = entrada;
            int antes;
            do
            {
                antes = s.Length;
                s = s.Trim();
                if (s.Length == 0) return "";
                if (s.EndsWith(")", StringComparison.Ordinal))
                {
                    int p = s.LastIndexOf('(');
                    if (p > 4) s = s.Substring(0, p).TrimEnd();
                }
                s = RecortarFinal(s, new[] { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", ".", ",", "-", "_" }).TrimEnd();
                if (s.EndsWith(" v", StringComparison.InvariantCultureIgnoreCase)) s = s.Substring(0, s.Length - 2);
                s = RecortarFinal(s, new[] { "Application", "Helper", " v", " CE" }).TrimEnd();
            } while (antes != s.Length);
            return s;
        }

        public static string EditorLimpio(string editor)
        {
            if (string.IsNullOrEmpty(editor)) return "";
            string r = editor.Replace("(R)", "").Trim().Trim(',', '.', ' ');
            bool otra = true;
            while (otra)
            {
                otra = false;
                foreach (string f in TerminacionesEditor)
                {
                    if (!r.EndsWith(f, StringComparison.InvariantCultureIgnoreCase)) continue;
                    int corte = r.Length - f.Length;
                    if (corte <= 0) continue;                          // no dejar el nombre vacío
                    char antes = r[corte - 1];
                    if (antes != ' ' && antes != ',' && antes != '.') continue;   // solo palabras completas
                    r = r.Substring(0, corte).Trim().Trim(',', '.', ' ');
                    otra = true;
                    break;
                }
            }
            return r;
        }

        // Distancia Sift4 "simplest" (cuántos caracteres no coinciden)
        public static int Distancia(string s1, string s2, int maxOffset)
        {
            int l1 = s1 == null ? 0 : s1.Length;
            int l2 = s2 == null ? 0 : s2.Length;
            if (l1 == 0) return l2;
            if (l2 == 0) return l1;
            int c1 = 0, c2 = 0, lcss = 0, localCs = 0;
            while (c1 < l1 && c2 < l2)
            {
                if (s1[c1] == s2[c2]) localCs++;
                else
                {
                    lcss += localCs;
                    localCs = 0;
                    if (c1 != c2) c1 = c2 = Math.Max(c1, c2);
                    for (int i = 0; i < maxOffset && (c1 + i < l1 && c2 + i < l2); i++)
                    {
                        if ((c1 + i < l1) && s1[c1 + i] == s2[c2]) { c1 += i - 1; c2--; break; }
                        if ((c2 + i < l2) && s1[c1] == s2[c2 + i]) { c1--; c2 += i - 1; break; }
                    }
                }
                c1++;
                c2++;
            }
            lcss += localCs;
            return Math.Max(l1, l2) - lcss;
        }

        // -1 si no coincide; 0 o 1 si coincide bien; 2 o más si se parece (MatchStringToProductName de BCU)
        public static int Coincidencia(ProgInfo p, string texto)
        {
            string producto = NombreLimpio(p.Nombre).ToLowerInvariant();
            string s = (texto ?? "").Replace('_', ' ').ToLowerInvariant().Trim();
            int menor = Math.Min(producto.Length, s.Length);
            if (menor <= 4) return -1;                      // nombres cortos no se comparan
            int r = Distancia(producto, s, 1);
            if (r <= 1) return r;
            string editor = EditorLimpio(p.Editor).ToLower();
            if (editor.Length > 4 && producto.Contains(editor))
            {
                string sinEditor = producto.Replace(editor, "").Trim();
                if (sinEditor.Length <= 4) return -1;
                int r2 = Distancia(sinEditor, s, 1);
                if (r2 <= 1) return r2;
            }
            if (s.Contains(producto) || producto.Contains(s)) return 2;
            if (r < menor / 3) return r;                    // corte: diferencia mayor a un tercio = no coincide
            return -1;
        }

        static bool SeLlamaComoElEditor(ProgInfo p, string nombre)
        {
            string editor = EditorLimpio(p.Editor).ToLowerInvariant();
            return !editor.Equals(NombreLimpio(p.Nombre).ToLowerInvariant()) && editor.Contains(nombre.ToLowerInvariant());
        }

        static bool EsConocida(string ruta)
        {
            if (string.IsNullOrEmpty(ruta)) return false;
            string r = ruta.TrimEnd('\\');
            foreach (string c in Conocidas) if (!string.IsNullOrEmpty(c) && string.Equals(c.TrimEnd('\\'), r, StringComparison.OrdinalIgnoreCase)) return true;
            return false;
        }

        // Puntaje por nombre (GenerateConfidence de BCU). Null si el nombre no tiene que ver.
        static List<KeyValuePair<string, int>> PuntajeNombre(ProgInfo p, string nombre, string padre, int nivel)
        {
            int c = Coincidencia(p, nombre);
            if (c < 0) return null;
            var l = new List<KeyValuePair<string, int>>();
            l.Add(c < 2 ? new KeyValuePair<string, int>(M_NombreIgual, 2) : new KeyValuePair<string, int>(M_NombreParecido, -2));
            l.Add(new KeyValuePair<string, int>("", 2 - Math.Abs(nivel) * 2));
            if (SeLlamaComoElEditor(p, nombre)) l.Add(new KeyValuePair<string, int>(M_EsElEditor, -2));
            if (nivel > 0 && padre != null)
            {
                string ed = EditorLimpio(p.Editor).ToLowerInvariant();
                string np = Path.GetFileName(padre.TrimEnd('\\')).Replace('_', ' ').ToLowerInvariant();
                if (np.Length > 0 && ed.Contains(np)) l.Add(new KeyValuePair<string, int>(M_Editor, 4));
            }
            if (EsConocida(padre)) l.Add(new KeyValuePair<string, int>(M_Conocida, -1));
            return l;
        }

        static bool EsCarpetaDeSistema(DirectoryInfo d)
        {
            try { if ((d.Attributes & FileAttributes.System) == FileAttributes.System) return true; } catch { return true; }
            if (d.FullName.StartsWith(CarpetaWindows, StringComparison.OrdinalIgnoreCase)) return true;
            if (!string.IsNullOrEmpty(CarpetaDescargas) && d.FullName.StartsWith(CarpetaDescargas, StringComparison.OrdinalIgnoreCase)) return true;
            foreach (string n in NombresSistema) if (n.Equals(d.Name, StringComparison.InvariantCultureIgnoreCase)) return true;
            return false;
        }

        // ¿Otro programa instalado vive dentro de esta carpeta?
        static bool UsadaPorOtro(string ruta, IEnumerable<string> otrasUbicaciones)
        {
            if (string.IsNullOrEmpty(ruta)) return false;
            string r = ruta.TrimEnd('\\') + "\\";
            foreach (string o in otrasUbicaciones)
            {
                if (string.IsNullOrEmpty(o)) continue;
                if ((o.TrimEnd('\\') + "\\").StartsWith(r, StringComparison.InvariantCultureIgnoreCase)) return true;
            }
            return false;
        }

        // Penalidad si otro programa tiene un nombre parecido (TestForSimilarNames de BCU)
        static void ProbarNombresParecidos(ProgInfo p, ProgInfo[] todos, List<KeyValuePair<RestoHallado, string>> creados)
        {
            if (creados.Count == 0) return;
            string este = NombreLimpio(p.Nombre);
            var otros = new List<string>();
            foreach (var x in todos)
            {
                if (x == p) continue;
                string n = NombreLimpio(x.Nombre);
                if (n.IndexOf(este, StringComparison.OrdinalIgnoreCase) < 0) otros.Add(n);
            }
            var dudosos = new List<RestoHallado>();
            foreach (var kv in creados)
                foreach (string o in otros)
                    if (o.IndexOf(kv.Value, StringComparison.OrdinalIgnoreCase) >= 0) { dudosos.Add(kv.Key); break; }
            if (creados.Count >= 2)
            {
                // Entre carpetas de nombre parecido (ej. "AppX" y "AppX Extended") solo la más parecida queda sin castigo
                var parecidos = new List<KeyValuePair<RestoHallado, string>>();
                foreach (var kv in creados)
                    if (kv.Value.IndexOf(este, StringComparison.OrdinalIgnoreCase) >= 0 || este.IndexOf(kv.Value, StringComparison.OrdinalIgnoreCase) >= 0) parecidos.Add(kv);
                parecidos.Sort((a, b) => Distancia(a.Value, este, 100).CompareTo(Distancia(b.Value, este, 100)));
                for (int i = 1; i < parecidos.Count; i++) if (!dudosos.Contains(parecidos[i].Key)) dudosos.Add(parecidos[i].Key);
            }
            foreach (var d in dudosos) d.Sumar(M_OtroPrograma, -2);
        }

        // ---------- Carpetas ----------
        public static List<RestoHallado> Carpetas(ProgInfo p, ProgInfo[] todos, string[] bases)
        {
            var otras = new List<string>();
            foreach (var o in todos) if (o != p && !string.IsNullOrEmpty(o.Ubicacion)) otras.Add(o.Ubicacion);
            var res = new List<RestoHallado>();

            // La carpeta de instalación declarada cuenta como conexión directa (InstallLocationScanner)
            foreach (string declarada in new[] { p.Ubicacion, p.Desinstalador })
            {
                if (string.IsNullOrEmpty(declarada)) continue;
                try
                {
                    var di = new DirectoryInfo(declarada);
                    if (!di.Exists || di.Parent == null || di.FullName.StartsWith(CarpetaWindows, StringComparison.OrdinalIgnoreCase)) continue;
                    bool esBase = false;
                    foreach (string b in bases) if (string.Equals(b.TrimEnd('\\'), di.FullName.TrimEnd('\\'), StringComparison.OrdinalIgnoreCase)) esBase = true;
                    if (esBase || EsConocida(di.FullName)) continue;
                    var r = new RestoHallado { Ruta = di.FullName.TrimEnd('\\'), Nivel = 0 };
                    r.Sumar(M_Directo, 4);
                    if (UsadaPorOtro(di.FullName, otras)) r.Sumar(M_Usada, -7);
                    res.Add(r);
                }
                catch { }
            }

            foreach (string b in bases)
            {
                if (string.IsNullOrEmpty(b)) continue;
                try { var db = new DirectoryInfo(b); if (db.Exists) res.AddRange(Recorrer(db, p, todos, otras, 0)); } catch { }
            }
            return Unir(res);
        }

        static List<RestoHallado> Recorrer(DirectoryInfo dir, ProgInfo p, ProgInfo[] todos, List<string> otras, int nivel)
        {
            var agregados = new List<KeyValuePair<RestoHallado, string>>();
            var resultado = new List<RestoHallado>();
            DirectoryInfo[] hijos;
            try { hijos = dir.GetDirectories(); } catch { return resultado; }
            foreach (var h in hijos)
            {
                if (EsCarpetaDeSistema(h)) continue;
                try { if ((h.Attributes & FileAttributes.ReparsePoint) != 0) continue; } catch { continue; }
                RestoHallado nuevo = null;
                if (!EsConocida(h.FullName))
                {
                    string nombre = Path.GetFileNameWithoutExtension(h.Name);
                    if (string.IsNullOrEmpty(nombre)) nombre = h.Name;
                    var pts = PuntajeNombre(p, nombre, dir.FullName, nivel);
                    bool algunoPositivo = false;
                    if (pts != null) foreach (var x in pts) if (x.Value > 0) algunoPositivo = true;
                    if (algunoPositivo)
                    {
                        if (Esta(Dudosos, nombre)) pts.Add(new KeyValuePair<string, int>(M_Dudoso, -3));
                        nuevo = new RestoHallado { Ruta = h.FullName.TrimEnd('\\'), Nivel = nivel };
                        foreach (var kv in pts) nuevo.Sumar(kv.Key, kv.Value);
                        if (UsadaPorOtro(h.FullName, otras)) nuevo.Sumar(M_Usada, -7);
                        agregados.Add(new KeyValuePair<RestoHallado, string>(nuevo, nombre));
                        resultado.Add(nuevo);
                    }
                }
                if (nivel > 1) continue;
                var debajo = Recorrer(h, p, todos, otras, nivel + 1);
                resultado.AddRange(debajo);
                if (nuevo != null)
                {
                    try
                    {
                        bool tieneArchivos = false;
                        foreach (var f in h.EnumerateFiles()) { tieneArchivos = true; break; }
                        if (!tieneArchivos)
                        {
                            bool todos2 = true;
                            foreach (var d in h.GetDirectories())
                            {
                                bool hallada = false;
                                foreach (var y in debajo) if (Igual(y.Ruta, d.FullName.TrimEnd('\\'))) { hallada = true; break; }
                                if (!hallada) { todos2 = false; break; }
                            }
                            if (todos2) nuevo.Sumar(M_TodoSuyo, 4);
                        }
                    }
                    catch { }
                }
            }
            ProbarNombresParecidos(p, todos, agregados);
            return resultado;
        }

        // Une repetidos sumando sus motivos (RemoveDuplicates de BCU)
        static List<RestoHallado> Unir(List<RestoHallado> entrada)
        {
            var salida = new List<RestoHallado>();
            var porRuta = new Dictionary<string, RestoHallado>(StringComparer.OrdinalIgnoreCase);
            foreach (var r in entrada)
            {
                string clave = r.Ruta.TrimEnd('\\');
                RestoHallado primero;
                if (!porRuta.TryGetValue(clave, out primero)) { porRuta[clave] = r; salida.Add(r); continue; }
                for (int i = 0; i < r.Motivos.Count; i++) primero.Sumar(r.Motivos[i], r.Valores[i]);
                primero.Nivel = Math.Min(primero.Nivel, r.Nivel);
            }
            return salida;
        }

        // ---------- Registro ----------
        static readonly string[] NombresValorCarpeta = { "InstallDir", "Install_Dir", "Install Directory", "InstDir", "ApplicationPath", "Install folder", "Last Stable Install Path", "TARGETDIR", "InstallPath", "InstallLocation", "Path", "Path64", "AppPath" };

        static bool AdentroDe(string carpeta, string ruta)
        {
            if (string.IsNullOrEmpty(carpeta) || string.IsNullOrEmpty(ruta) || carpeta.Length < 4) return false;
            string c = carpeta.TrimEnd('\\') + "\\";
            string r = ruta.Trim().Trim('"');
            return (r.TrimEnd('\\') + "\\").StartsWith(c, StringComparison.InvariantCultureIgnoreCase);
        }

        static bool ValorApuntaAlPrograma(RegistryKey k, ProgInfo p)
        {
            if (string.IsNullOrEmpty(p.Ubicacion)) return false;
            try
            {
                var nombres = k.GetValueNames();
                if (nombres.Length > 60) return false;
                foreach (string n in nombres)
                {
                    if (n.Length > 0 && !Esta(NombresValorCarpeta, n)) continue;
                    string v = k.GetValue(n) as string;
                    if (v != null && AdentroDe(p.Ubicacion, v)) return true;
                }
            }
            catch { }
            return false;
        }

        // Raíces que revisa BCU: HKLM y HKCU \SOFTWARE, sus versiones de 32 bits y las VirtualStore
        static readonly string[] RaicesLM = { @"SOFTWARE", @"SOFTWARE\Wow6432Node", @"SOFTWARE\Classes\VirtualStore\MACHINE\SOFTWARE" };
        static readonly string[] RaicesCU = { @"SOFTWARE", @"SOFTWARE\Wow6432Node", @"SOFTWARE\Classes\VirtualStore\MACHINE\SOFTWARE" };

        public static List<RestoHallado> Registro(ProgInfo p, ProgInfo[] todos)
        {
            var res = new List<RestoHallado>();
            foreach (var par in new[] { new KeyValuePair<RegistryKey, string[]>(Registry.LocalMachine, RaicesLM), new KeyValuePair<RegistryKey, string[]>(Registry.CurrentUser, RaicesCU) })
            {
                foreach (string raiz in par.Value)
                {
                    try
                    {
                        using (var k = par.Key.OpenSubKey(raiz, false))
                        {
                            if (k != null) res.AddRange(RecorrerRegistro(k, p, todos, -1));
                        }
                    }
                    catch { }
                }
            }
            // Las mismas claves en las otras raíces (ScanRelatedKeys de BCU)
            var extra = new List<RestoHallado>();
            foreach (var r in res)
            {
                string rel = Relativa(r.Ruta);
                if (rel == null) continue;
                foreach (string otra in TodasLasRaices())
                {
                    string completa = otra + "\\" + rel;
                    bool ya = false;
                    foreach (var x in res) if (Igual(x.Ruta, completa)) { ya = true; break; }
                    foreach (var x in extra) if (Igual(x.Ruta, completa)) { ya = true; break; }
                    if (ya) continue;
                    if (!Existe(completa)) continue;
                    var n = new RestoHallado { Ruta = completa, Registro = true, Nivel = r.Nivel };
                    for (int i = 0; i < r.Motivos.Count; i++) n.Sumar(r.Motivos[i], r.Valores[i]);
                    extra.Add(n);
                }
            }
            res.AddRange(extra);
            return Unir(res);
        }

        static IEnumerable<string> TodasLasRaices()
        {
            foreach (string r in RaicesLM) yield return @"HKEY_LOCAL_MACHINE\" + r;
            foreach (string r in RaicesCU) yield return @"HKEY_CURRENT_USER\" + r;
        }

        static string Relativa(string completa)
        {
            // Primero las raíces más largas para no confundir SOFTWARE con SOFTWARE\Wow6432Node
            var raices = new List<string>(TodasLasRaices());
            raices.Sort((a, b) => b.Length.CompareTo(a.Length));
            foreach (string raiz in raices)
                if (completa.StartsWith(raiz + "\\", StringComparison.OrdinalIgnoreCase)) return completa.Substring(raiz.Length + 1);
            return null;
        }

        public static bool Existe(string completa)
        {
            try
            {
                RegistryKey baseK = completa.StartsWith("HKEY_LOCAL_MACHINE\\", StringComparison.OrdinalIgnoreCase) ? Registry.LocalMachine : Registry.CurrentUser;
                string sub = completa.Substring(completa.IndexOf('\\') + 1);
                using (var k = baseK.OpenSubKey(sub, false)) return k != null;
            }
            catch { return false; }
        }

        static List<RestoHallado> RecorrerRegistro(RegistryKey k, ProgInfo p, ProgInfo[] todos, int nivel)
        {
            var agregados = new List<KeyValuePair<RestoHallado, string>>();
            var resultado = new List<RestoHallado>();
            try
            {
                if (nivel > -1)
                {
                    string nombre = k.Name.Substring(k.Name.LastIndexOf('\\') + 1);
                    string padre = k.Name.Substring(0, k.Name.LastIndexOf('\\'));
                    var pts = PuntajeNombre(p, nombre, padre, nivel) ?? new List<KeyValuePair<string, int>>();
                    // En el registro no hay "carpetas de Windows conocidas"
                    pts.RemoveAll(x => x.Key == M_Conocida);
                    if (ValorApuntaAlPrograma(k, p)) pts.Add(new KeyValuePair<string, int>(M_Directo, 4));
                    if (pts.Count > 0)
                    {
                        var n = new RestoHallado { Ruta = k.Name, Registro = true, Nivel = nivel };
                        foreach (var kv in pts) n.Sumar(kv.Key, kv.Value);
                        agregados.Add(new KeyValuePair<RestoHallado, string>(n, nombre));
                        resultado.Add(n);
                    }
                }
                if (nivel <= 1)
                {
                    foreach (string sub in k.GetSubKeyNames())
                    {
                        if (Esta(ClavesExcluidas, sub)) continue;
                        try
                        {
                            using (var sk = k.OpenSubKey(sub, false))
                            {
                                if (sk != null) resultado.AddRange(RecorrerRegistro(sk, p, todos, nivel + 1));
                            }
                        }
                        catch { }
                    }
                }
                ProbarNombresParecidos(p, todos, agregados);
            }
            catch { }
            return resultado;
        }
    }
}
