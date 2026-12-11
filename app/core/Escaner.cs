// MCKAY SYSTEM - Escáner de espacio en disco (solo lee: no borra ni cambia nada)
// Recorre una unidad o carpeta y junta: tamaño por carpeta (hasta cierta profundidad),
// tamaño por tipo de archivo, los archivos más grandes y los grandes que no cambian
// hace mucho. Lo usa modules\Espacio.ps1.
using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;

namespace TallerPC
{
    public class ArchivoGrande
    {
        public string Ruta;
        public long Tam;
        public DateTime Fecha;
        public string Categoria;
    }

    public class CarpetaTam
    {
        public string Ruta;
        public long Tam;
    }

    // Resultado de medir una carpeta suelta (lo usa el detector de restos de programas)
    public class Medida
    {
        public long Tam;
        public long Archivos;
        public DateTime Ultima = DateTime.MinValue;   // archivo modificado más reciente
        public bool DatosPersonales;                  // tiene algo que parece partidas guardadas, perfiles o copias
        public bool Cortada;                          // se dejó de medir por ser enorme
    }

    public class Escaner
    {
        public int Profundidad = 6;            // hasta qué nivel se recuerda el tamaño de cada carpeta
        public int MaxGrandes = 40;            // cuántos archivos grandes se guardan
        public long MinGrande = 50L * 1024 * 1024;
        public long MinViejo = 300L * 1024 * 1024;
        public DateTime FechaVieja = DateTime.Now.AddYears(-1);
        public IDictionary Sync;               // hashtable de la app: Cancelado / Estado

        public long Total;
        public long Archivos;
        public long Carpetas;
        public long SinAcceso;
        public bool Cancelado;

        public Dictionary<string, long> TamCarpeta = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase);
        public Dictionary<string, long> TamCategoria = new Dictionary<string, long>();
        public Dictionary<string, long> CantCategoria = new Dictionary<string, long>();
        public List<ArchivoGrande> Grandes = new List<ArchivoGrande>();
        public List<ArchivoGrande> Viejos = new List<ArchivoGrande>();

        private string winDir = (Environment.GetEnvironmentVariable("windir") ?? "").TrimEnd('\\', '/');
        private string[] progDirs;
        private int raizProf;

        private static readonly HashSet<string> Videos = Ext(".mp4 .mkv .avi .mov .wmv .webm .flv .m4v .ts .mts .m2ts .3gp .mpg .mpeg");
        private static readonly HashSet<string> Imagenes = Ext(".jpg .jpeg .png .gif .bmp .heic .heif .webp .tif .tiff .psd .raw .cr2 .cr3 .nef .arw .dng .svg .ico");
        private static readonly HashSet<string> Audio = Ext(".mp3 .wav .flac .aac .m4a .ogg .wma .opus .aiff");
        private static readonly HashSet<string> Documentos = Ext(".pdf .doc .docx .xls .xlsx .xlsm .ppt .pptx .txt .rtf .odt .ods .odp .csv .epub .md .one .pst .ost");
        private static readonly HashSet<string> Instaladores = Ext(".zip .rar .7z .iso .exe .msi .msix .appx .cab .tar .gz .tgz .bz2 .xz .img .dmg .apk");
        private static readonly HashSet<string> Virtuales = Ext(".vhd .vhdx .vmdk .vdi .qcow2 .avhdx .wim .esd");

        private static HashSet<string> Ext(string lista)
        {
            return new HashSet<string>(lista.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries), StringComparer.OrdinalIgnoreCase);
        }

        public Escaner()
        {
            var l = new List<string>();
            foreach (var v in new[] { "ProgramFiles", "ProgramFiles(x86)", "ProgramW6432", "ProgramData" })
            {
                var p = Environment.GetEnvironmentVariable(v);
                if (!string.IsNullOrEmpty(p)) l.Add(p.TrimEnd('\\', '/'));
            }
            progDirs = l.ToArray();
        }

        private static bool Empieza(string ruta, string carpeta)
        {
            if (string.IsNullOrEmpty(carpeta)) return false;
            if (!ruta.StartsWith(carpeta, StringComparison.OrdinalIgnoreCase)) return false;
            return ruta.Length == carpeta.Length || ruta[carpeta.Length] == '\\' || ruta[carpeta.Length] == '/';
        }

        // Tipo de archivo, primero por dónde está y después por su extensión
        public string Categoria(string ruta, string ext)
        {
            if (Empieza(ruta, winDir)) return "Windows";
            string nombre = Path.GetFileName(ruta).ToLowerInvariant();
            if (nombre == "pagefile.sys" || nombre == "hiberfil.sys" || nombre == "swapfile.sys") return "Windows";
            string r = ruta.ToLowerInvariant().Replace('/', '\\');
            if (r.Contains("\\steamapps\\") || r.Contains("\\epic games\\") || r.Contains("\\riot games\\") || r.Contains("\\ea games\\")
                || r.Contains("\\ubisoft game launcher\\games\\") || r.Contains("\\gog galaxy\\games\\") || r.Contains("\\xboxgames\\")
                || r.Contains("\\battle.net\\") || r.Contains("\\rockstar games\\") || r.Contains("\\ea app\\games\\"))
                return "Juegos";
            if (Virtuales.Contains(ext)) return "Discos virtuales e imágenes de sistema";
            foreach (var p in progDirs) if (Empieza(ruta, p)) return "Programas";
            if (Videos.Contains(ext)) return "Videos";
            if (Imagenes.Contains(ext)) return "Imágenes";
            if (Audio.Contains(ext)) return "Música y audio";
            if (Documentos.Contains(ext)) return "Documentos";
            if (Instaladores.Contains(ext)) return "Instaladores y comprimidos";
            if (r.Contains("\\appdata\\")) return "Datos y caché de programas";
            return "Otros";
        }

        private bool DebeCortar()
        {
            if (Cancelado) return true;
            if (Sync != null)
            {
                object c = Sync["Cancelado"];
                if (c is bool && (bool)c) { Cancelado = true; return true; }
            }
            return false;
        }

        public void Escanear(string raiz)
        {
            var d = new DirectoryInfo(raiz);
            if (!d.Exists) return;
            raizProf = Nivel(d.FullName);
            Recorrer(d, 0);
            Grandes.Sort((a, b) => b.Tam.CompareTo(a.Tam));
            if (Grandes.Count > MaxGrandes) Grandes.RemoveRange(MaxGrandes, Grandes.Count - MaxGrandes);
            Viejos.Sort((a, b) => b.Tam.CompareTo(a.Tam));
            if (Viejos.Count > MaxGrandes) Viejos.RemoveRange(MaxGrandes, Viejos.Count - MaxGrandes);
        }

        private static int Nivel(string ruta)
        {
            int n = 0;
            foreach (char c in ruta.TrimEnd('\\', '/')) if (c == '\\' || c == '/') n++;
            return n;
        }

        private long Recorrer(DirectoryInfo d, int prof)
        {
            if (prof > 60 || DebeCortar()) return 0;
            FileSystemInfo[] items;
            try { items = d.GetFileSystemInfos(); }
            catch { SinAcceso++; return 0; }
            Carpetas++;
            long suma = 0;
            foreach (var fsi in items)
            {
                int atr = (int)fsi.Attributes;
                var f = fsi as FileInfo;
                if (f != null)
                {
                    // Archivos que están solo en la nube (OneDrive) no ocupan disco
                    if ((atr & 0x1000) != 0 || (atr & 0x400000) != 0 || (atr & 0x40000) != 0) continue;
                    long t;
                    try { t = f.Length; } catch { continue; }
                    suma += t;
                    Total += t;
                    Archivos++;
                    string ext = "";
                    try { ext = f.Extension; } catch { }
                    string cat = Categoria(f.FullName, ext);
                    long v;
                    TamCategoria[cat] = (TamCategoria.TryGetValue(cat, out v) ? v : 0) + t;
                    CantCategoria[cat] = (CantCategoria.TryGetValue(cat, out v) ? v : 0) + 1;
                    if (t >= MinGrande)
                    {
                        DateTime fe = DateTime.MinValue;
                        try { fe = f.LastWriteTime; } catch { }
                        var a = new ArchivoGrande { Ruta = f.FullName, Tam = t, Fecha = fe, Categoria = cat };
                        Grandes.Add(a);
                        if (Grandes.Count > MaxGrandes * 3)
                        {
                            Grandes.Sort((x, y) => y.Tam.CompareTo(x.Tam));
                            Grandes.RemoveRange(MaxGrandes, Grandes.Count - MaxGrandes);
                        }
                        if (t >= MinViejo && fe != DateTime.MinValue && fe < FechaVieja && cat != "Windows" && cat != "Programas" && cat != "Juegos")
                        {
                            Viejos.Add(a);
                            if (Viejos.Count > MaxGrandes * 3)
                            {
                                Viejos.Sort((x, y) => y.Tam.CompareTo(x.Tam));
                                Viejos.RemoveRange(MaxGrandes, Viejos.Count - MaxGrandes);
                            }
                        }
                    }
                    if (Archivos % 2000 == 0 && Sync != null)
                    {
                        string mostrar = d.FullName.Length > 70 ? "..." + d.FullName.Substring(d.FullName.Length - 67) : d.FullName;
                        Sync["Estado"] = "Revisando " + mostrar;
                        if (DebeCortar()) return suma;
                    }
                }
                else
                {
                    var sub = fsi as DirectoryInfo;
                    if (sub == null) continue;
                    // Enlaces (Application Data, Mis documentos, accesos simbólicos): no se siguen, así no se
                    // cuenta dos veces ni se da vueltas en círculo. Las carpetas de OneDrive sí se recorren.
                    if ((atr & (int)FileAttributes.ReparsePoint) != 0 && (atr & (0x80000 | 0x100000 | 0x400000)) == 0)
                        continue;
                    suma += Recorrer(sub, prof + 1);
                    if (Cancelado) return suma;
                }
            }
            if (prof <= Profundidad) TamCarpeta[d.FullName.TrimEnd('\\', '/')] = suma;
            return suma;
        }

        // Carpetas que están justo adentro de "carpeta", de mayor a menor
        public List<CarpetaTam> Hijos(string carpeta, int max)
        {
            string c = carpeta.TrimEnd('\\', '/');
            var res = new List<CarpetaTam>();
            foreach (var kv in TamCarpeta)
            {
                string padre = Path.GetDirectoryName(kv.Key);
                if (padre == null) continue;
                if (string.Equals(padre.TrimEnd('\\', '/'), c, StringComparison.OrdinalIgnoreCase))
                    res.Add(new CarpetaTam { Ruta = kv.Key, Tam = kv.Value });
            }
            res.Sort((a, b) => b.Tam.CompareTo(a.Tam));
            if (res.Count > max) res.RemoveRange(max, res.Count - max);
            return res;
        }

        // Carpetas guardadas cuyo nombre termina en alguno de los sufijos (ej. "\\steamapps\\common")
        public List<CarpetaTam> TerminanEn(string[] sufijos)
        {
            var res = new List<CarpetaTam>();
            foreach (var kv in TamCarpeta)
                foreach (var s in sufijos)
                    if (kv.Key.Replace('/', '\\').EndsWith(s, StringComparison.OrdinalIgnoreCase)) { res.Add(new CarpetaTam { Ruta = kv.Key, Tam = kv.Value }); break; }
            res.Sort((x, y) => y.Tam.CompareTo(x.Tam));
            return res;
        }

        // Carpetas que suelen tener datos de la persona (partidas, perfiles, copias): si aparecen, no se ofrece borrar
        private static readonly HashSet<string> NombresPersonales = new HashSet<string>(new[] {
            "saves", "save", "savegames", "savedata", "saved", "saved games", "savefiles", "profiles", "user data", "userdata",
            "backup", "backups", "mobilesync", "worlds", "screenshots", "projects", "proyectos", "documents", "my documents" },
            StringComparer.OrdinalIgnoreCase);

        // Mide una carpeta: tamaño, cantidad de archivos, el más reciente y si parece tener datos personales.
        // No sigue enlaces. Corta al llegar a maxArchivos para no tardar de más.
        public static Medida Medir(string ruta, long maxArchivos)
        {
            var m = new Medida();
            var pila = new Stack<DirectoryInfo>();
            try { pila.Push(new DirectoryInfo(ruta)); } catch { return m; }
            while (pila.Count > 0)
            {
                var d = pila.Pop();
                FileSystemInfo[] items;
                try { items = d.GetFileSystemInfos(); } catch { continue; }
                foreach (var fsi in items)
                {
                    int atr = (int)fsi.Attributes;
                    var f = fsi as FileInfo;
                    if (f != null)
                    {
                        if ((atr & 0x1000) != 0 || (atr & 0x400000) != 0 || (atr & 0x40000) != 0) continue;
                        try { m.Tam += f.Length; } catch { continue; }
                        m.Archivos++;
                        try { var fe = f.LastWriteTime; if (fe > m.Ultima && fe <= DateTime.Now.AddDays(1)) m.Ultima = fe; } catch { }
                        if (m.Archivos >= maxArchivos) { m.Cortada = true; return m; }
                    }
                    else
                    {
                        var sub = fsi as DirectoryInfo;
                        if (sub == null) continue;
                        if ((atr & (int)FileAttributes.ReparsePoint) != 0) continue;
                        if (NombresPersonales.Contains(sub.Name)) m.DatosPersonales = true;
                        pila.Push(sub);
                    }
                }
            }
            return m;
        }

        public long TamDe(string carpeta)
        {
            long v;
            return TamCarpeta.TryGetValue(carpeta.TrimEnd('\\', '/'), out v) ? v : -1;
        }

        // Carpetas donde realmente se junta el espacio: grandes y sin una sola subcarpeta que se lleve casi todo
        public List<CarpetaTam> Destacadas(long minimo, int max, int nivelMinimo)
        {
            var hijosMax = new Dictionary<string, long>(StringComparer.OrdinalIgnoreCase);
            foreach (var kv in TamCarpeta)
            {
                string padre = Path.GetDirectoryName(kv.Key);
                if (padre == null) continue;
                padre = padre.TrimEnd('\\', '/');
                long v;
                if (!hijosMax.TryGetValue(padre, out v) || kv.Value > v) hijosMax[padre] = kv.Value;
            }
            var res = new List<CarpetaTam>();
            foreach (var kv in TamCarpeta)
            {
                if (kv.Value < minimo) continue;
                if (Nivel(kv.Key) - raizProf < nivelMinimo) continue;
                if (Empieza(kv.Key, winDir)) continue;
                long mayorHijo;
                if (hijosMax.TryGetValue(kv.Key, out mayorHijo) && mayorHijo >= kv.Value * 0.7) continue;
                res.Add(new CarpetaTam { Ruta = kv.Key, Tam = kv.Value });
            }
            res.Sort((a, b) => b.Tam.CompareTo(a.Tam));
            if (res.Count > max) res.RemoveRange(max, res.Count - max);
            return res;
        }
    }
}
