// Ekspor tampilan Scan AR sebagai library Android untuk aplikasi Flutter AgroLens (paket flutter_embed_unity).
//
// Dari Unity Editor : menu AgroLens -> Ekspor ke Flutter (Android)
// Dari baris perintah:
//   Unity.exe -batchmode -buildTarget Android -projectPath <proyek>
//             -executeMethod AgroLens.AR.EditorTools.AgroExport.ExportFromCommandLine
//             -exportPath <agrolens_v1>/android/unityLibrary -quit
//
// Pengaturan disamakan dengan aplikasi Flutter: minSdk 26, IL2CPP, ARMv7 + ARM64, OpenGL ES 3,
// dan ARCore "opsional" (aplikasi tetap bisa dipasang di HP tanpa ARCore).
using System.IO;
using UnityEditor;
using UnityEditor.Build;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.Rendering;

namespace AgroLens.AR.EditorTools
{
    public static class AgroExport
    {
        const string ArCoreSettingsPath = "Assets/XR/Settings/AR Core Settings.asset";

        /// <summary>Pengaturan Player dan build yang dibutuhkan flutter_embed_unity serta aplikasi AgroLens.</summary>
        public static void ConfigureForFlutter()
        {
            PlayerSettings.SetScriptingBackend(NamedBuildTarget.Android, ScriptingImplementation.IL2CPP);
            PlayerSettings.Android.targetArchitectures = AndroidArchitecture.ARMv7 | AndroidArchitecture.ARM64;
            PlayerSettings.Android.minSdkVersion = AndroidSdkVersions.AndroidApiLevel26; // sama dengan minSdk aplikasi Flutter
            PlayerSettings.SetUseDefaultGraphicsAPIs(BuildTarget.Android, false);
            PlayerSettings.SetGraphicsAPIs(BuildTarget.Android, new[] { GraphicsDeviceType.OpenGLES3 }); // ARCore (AR Foundation 5)
            PlayerSettings.SetIl2CppCodeGeneration(NamedBuildTarget.Android, Il2CppCodeGeneration.OptimizeSpeed);
            PlayerSettings.SetIl2CppCompilerConfiguration(BuildTargetGroup.Android, Il2CppCompilerConfiguration.Release);
            EditorUserBuildSettings.exportAsGoogleAndroidProject = true;
            EditorUserBuildSettings.development = false;
            EditorUserBuildSettings.allowDebugging = false;
            // Ukuran: buang kode C# dan modul engine yang tidak dipakai (link.xml menjaga jembatan Flutter).
            PlayerSettings.SetManagedStrippingLevel(NamedBuildTarget.Android, ManagedStrippingLevel.Medium);
            PlayerSettings.stripEngineCode = true;
            MakeArCoreOptional();
            LightenRenderPipelines();
        }

        /// <summary>
        /// Beban GPU lebih ringan untuk HP kelas menengah (tampilan Scan AR hanya kamera + UI + label):
        /// tanpa MSAA, HDR, bayangan, depth/opaque texture. Berlaku untuk semua aset URP di proyek.
        /// </summary>
        static void LightenRenderPipelines()
        {
            foreach (var guid in AssetDatabase.FindAssets("t:UniversalRenderPipelineAsset"))
            {
                var asset = AssetDatabase.LoadMainAssetAtPath(AssetDatabase.GUIDToAssetPath(guid));
                if (asset == null) continue;
                var so = new SerializedObject(asset);
                SetValue(so, "m_MSAA", 1);
                SetValue(so, "m_SupportsHDR", 0);
                SetValue(so, "m_RequireDepthTexture", 0);
                SetValue(so, "m_RequireOpaqueTexture", 0);
                SetValue(so, "m_MainLightShadowsSupported", 0);
                SetValue(so, "m_AdditionalLightShadowsSupported", 0);
                SetValue(so, "m_SoftShadowsSupported", 0);
                if (so.ApplyModifiedPropertiesWithoutUndo()) EditorUtility.SetDirty(asset);
            }
        }

        static void SetValue(SerializedObject so, string name, int value)
        {
            var p = so.FindProperty(name);
            if (p == null) return;
            if (p.propertyType == SerializedPropertyType.Boolean) p.boolValue = value != 0;
            else if (p.propertyType == SerializedPropertyType.Integer || p.propertyType == SerializedPropertyType.Enum) p.intValue = value;
        }

        /// <summary>
        /// ARCore "Optional" dan Depth "Optional", sama dengan manifest aplikasi Flutter
        /// (com.google.ar.core = optional). Bila "Required", manifest gabungan bentrok.
        /// </summary>
        static void MakeArCoreOptional()
        {
            if (!File.Exists(ArCoreSettingsPath)) return;
            var text = File.ReadAllText(ArCoreSettingsPath);
            var updated = text.Replace("m_Requirement: 0", "m_Requirement: 1").Replace("m_Depth: 0", "m_Depth: 1");
            if (updated == text) return;
            File.WriteAllText(ArCoreSettingsPath, updated);
            AssetDatabase.ImportAsset(ArCoreSettingsPath, ImportAssetOptions.ForceUpdate);
        }

        static void EnsureScene()
        {
            if (File.Exists(AgroSceneBuilder.ScenePath))
            {
                EditorBuildSettings.scenes = new[] { new EditorBuildSettingsScene(AgroSceneBuilder.ScenePath, true) };
                return;
            }
            AgroSceneBuilder.Build();
        }

        [MenuItem("AgroLens/Ekspor ke Flutter (Android)")]
        static void ExportFromMenu()
        {
            if (EditorUserBuildSettings.activeBuildTarget != BuildTarget.Android)
            {
                EditorUtility.DisplayDialog("AgroLens", "Ganti platform ke Android dulu: File -> Build Settings -> Android -> Switch Platform.", "OK");
                return;
            }
            if (!EditorSceneManager.SaveCurrentModifiedScenesIfUserWantsTo()) return;
            ConfigureForFlutter();
            EnsureScene();
            AssetDatabase.SaveAssets();
            EditorApplication.ExecuteMenuItem("Flutter Embed/Export project to flutter app (Android)");
            var dir = EditorUserBuildSettings.GetBuildLocation(BuildTarget.Android);
            if (!string.IsNullOrEmpty(dir) && Path.GetFileName(dir.TrimEnd('/', '\\')) == "unityLibrary" && File.Exists(Path.Combine(dir, "build.gradle")))
                PatchForAgroLens(dir);
        }

        public static void ExportFromCommandLine()
        {
            ConfigureForFlutter();
            EnsureScene();
            AssetDatabase.SaveAssets();
            // Catatan: dalam batchmode pengekspor flutter_embed_unity memanggil EditorApplication.Exit(0)
            // setelah ekspor berhasil, sehingga baris di bawah tidak sempat berjalan. Jalankan
            // PatchFromCommandLine sebagai langkah kedua (lihat docs/UNITY_SCAN_AR.md).
            ProjectExporterBatchmode.ExportProject();
            PatchForAgroLens(ProjectExporterBatchmode.GetExportPath());
            Debug.Log("[AgroLens] ekspor Android selesai");
        }

        /// <summary>Hanya merapikan hasil ekspor yang sudah ada (tanpa ekspor ulang).</summary>
        public static void PatchFromCommandLine() => PatchForAgroLens(ProjectExporterBatchmode.GetExportPath());

        // ------------------------------------------------------------------ penyesuaian hasil ekspor

        /// <summary>
        /// Menyesuaikan android/unityLibrary dengan aplikasi AgroLens:
        /// - build.gradle ditulis ulang untuk Android Gradle Plugin 9 dan Gradle 9 (exec, lintOptions,
        ///   aaptOptions, dan packagingOptions lama sudah tidak tersedia di versi itu);
        /// - IL2CPP dikompilasi dengan NDK bawaan Unity (r23b), karena NDK aplikasi Flutter lebih baru;
        /// - arcore_client.aar tidak dipakai: aplikasi sudah memakai com.google.ar:core (Maven) untuk Scan AR
        ///   native, sehingga kelas ARCore tidak dobel;
        /// - -ignorewarnings dibuang dari proguard-unity.txt (tidak boleh di aturan consumer AGP 9);
        /// - package manifest unityandroidpermissions.aar diganti agar tidak bentrok dengan library ARCore;
        /// - Unity tidak memaksa layar penuh (bilah status tetap seperti halaman Flutter lain).
        /// </summary>
        public static void PatchForAgroLens(string exportPath)
        {
            if (string.IsNullOrEmpty(exportPath) || !Directory.Exists(exportPath))
            {
                Debug.LogWarning("[AgroLens] folder unityLibrary tidak ditemukan: " + exportPath);
                return;
            }
            var gradle = Path.Combine(exportPath, "build.gradle");
            var old = File.Exists(gradle) ? File.ReadAllText(gradle) : "";
            var sdk = Match(old, @"compileSdk(?:Version)?\s+(\d+)", "36");
            var min = Match(old, @"minSdk(?:Version)?\s+(\d+)", "26");
            var ndk = Path.Combine(EditorApplication.applicationContentsPath, "PlaybackEngines", "AndroidPlayer", "NDK").Replace('\\', '/');
            File.WriteAllText(gradle, UnityLibraryGradle.Replace("@SDK@", sdk).Replace("@MIN@", min).Replace("@NDK@", ndk));

            var xr = Path.Combine(exportPath, "xrmanifest.androidlib", "build.gradle");
            if (File.Exists(xr)) File.WriteAllText(xr, XrManifestGradle.Replace("@SDK@", sdk).Replace("@MIN@", min));

            var manifest = Path.Combine(exportPath, "src", "main", "AndroidManifest.xml");
            if (File.Exists(manifest))
                File.WriteAllText(manifest, File.ReadAllText(manifest).Replace(
                    "android:name=\"unity.launch-fullscreen\" android:value=\"True\"",
                    "android:name=\"unity.launch-fullscreen\" android:value=\"False\""));

            // AGP 9 menolak opsi global -ignorewarnings di aturan ProGuard consumer.
            var proguard = Path.Combine(exportPath, "proguard-unity.txt");
            if (File.Exists(proguard))
                File.WriteAllLines(proguard, System.Linq.Enumerable.ToArray(System.Linq.Enumerable.Where(
                    File.ReadAllLines(proguard), l => l.Trim() != "-ignorewarnings")));

            // unityandroidpermissions.aar (plugin ARCore Unity) memakai package "com.google.ar.core", sama dengan
            // library ARCore aplikasi -> "Namespace 'com.google.ar.core' is used in multiple modules". AAR ini tidak
            // punya resource, jadi package-nya aman diganti.
            RenameAarPackage(Path.Combine(exportPath, "libs", "unityandroidpermissions.aar"), "com.google.ar.core", "com.unity3d.plugin.permissions");

            foreach (var d in Directory.GetDirectories(exportPath, "*_BurstDebugInformation_DoNotShip"))
                Directory.Delete(d, true);
            Debug.Log("[AgroLens] unityLibrary disesuaikan untuk aplikasi AgroLens (AGP 9, NDK Unity untuk IL2CPP, ARCore dari aplikasi)");
        }

        /// <summary>Menulis ulang AAR dengan package manifest baru (salinan baru; entri __MACOSX dibuang).</summary>
        static void RenameAarPackage(string aar, string from, string to)
        {
            if (!File.Exists(aar)) return;
            var tmp = aar + ".tmp";
            var changed = false;
            using (var src = System.IO.Compression.ZipFile.OpenRead(aar))
            using (var dst = System.IO.Compression.ZipFile.Open(tmp, System.IO.Compression.ZipArchiveMode.Create))
            {
                foreach (var e in src.Entries)
                {
                    if (e.FullName.StartsWith("__MACOSX/")) { changed = true; continue; }
                    var outEntry = dst.CreateEntry(e.FullName);
                    if (e.FullName.EndsWith("/")) continue; // folder
                    using var input = e.Open();
                    using var output = outEntry.Open();
                    if (e.FullName == "AndroidManifest.xml" || e.FullName == "aapt/AndroidManifest.xml")
                    {
                        string text;
                        using (var r = new StreamReader(input)) text = r.ReadToEnd();
                        var updated = text.Replace("package=\"" + from + "\"", "package=\"" + to + "\"");
                        changed |= updated != text;
                        using var w = new StreamWriter(output);
                        w.Write(updated);
                    }
                    else
                    {
                        input.CopyTo(output);
                    }
                }
            }
            if (changed)
            {
                File.Delete(aar);
                File.Move(tmp, aar);
            }
            else
            {
                File.Delete(tmp);
            }
        }

        static string Match(string text, string pattern, string fallback)
        {
            var m = System.Text.RegularExpressions.Regex.Match(text, pattern);
            return m.Success ? m.Groups[1].Value : fallback;
        }

        const string UnityLibraryGradle = @"// Ditulis ulang oleh AgroExport (unity/Agrolens_AR_PTC/Assets/AgroLens/Editor/AgroExport.cs)
// agar cocok dengan Android Gradle Plugin 9 / Gradle 9 pada aplikasi Flutter AgroLens.
// Jangan diedit manual: ekspor ulang dari Unity (menu AgroLens -> Ekspor ke Flutter (Android)).
apply plugin: 'com.android.library'

dependencies {
    implementation fileTree(dir: 'libs', include: ['*.jar'])
    // arcore_client.aar sengaja tidak dipakai: aplikasi sudah memakai com.google.ar:core dari Maven.
    implementation(name: 'ARPresto', ext: 'aar')
    implementation(name: 'UnityARCore', ext: 'aar')
    implementation(name: 'unityandroidpermissions', ext: 'aar')
    implementation project('xrmanifest.androidlib')
}

android {
    namespace 'com.unity3d.player'
    compileSdk @SDK@

    compileOptions {
        sourceCompatibility JavaVersion.VERSION_11
        targetCompatibility JavaVersion.VERSION_11
    }

    defaultConfig {
        minSdk @MIN@
        ndk {
            abiFilters 'armeabi-v7a', 'arm64-v8a'
        }
        consumerProguardFiles 'proguard-unity.txt'
    }

    lint {
        abortOnError false
    }

    androidResources {
        noCompress += ['.unity3d', '.ress', '.resource', '.obb', '.bundle', '.unityexp'] + (project.findProperty('unityStreamingAssets') ?: '').toString().tokenize(', ')
        ignoreAssetsPattern = '!.svn:!.git:!.ds_store:!*.scc:!CVS:!thumbs.db:!picasa.ini:!*~'
    }

    packaging {
        jniLibs {
            useLegacyPackaging true
        }
    }
}

// ---------------------------------------------------------------- IL2CPP -> libil2cpp.so
// NDK bawaan Unity 2022.3 (r23b). Bila tidak ada, dipakai NDK proyek Android.
def unityNdk = file('@NDK@').exists() ? '@NDK@' : android.ndkDirectory.toString()

def sdkDir() {
    def p = new Properties()
    def f = rootProject.file('local.properties')
    if (f.exists()) f.withInputStream { p.load(it) }
    return p.getProperty('sdk.dir') ?: System.getenv('ANDROID_SDK_ROOT') ?: System.getenv('ANDROID_HOME') ?: ''
}

def buildIl2Cpp(String workingDir, String ndk, String configuration, String architecture, String abi) {
    def isWin = System.getProperty('os.name').toLowerCase().contains('windows')
    def cmd = [workingDir + '/src/main/Il2CppOutputProject/IL2CPP/build/deploy/il2cpp' + (isWin ? '.exe' : ''),
        '--compile-cpp',
        '--platform=Android',
        '--architecture=' + architecture,
        '--outputpath=' + workingDir + '/src/main/jniLibs/' + abi + '/libil2cpp.so',
        '--baselib-directory=' + workingDir + '/src/main/jniStaticLibs/' + abi,
        '--configuration=' + configuration,
        '--dotnetprofile=unityaot-linux',
        '--profiler-report',
        '--profiler-output-file=' + workingDir + '/build/il2cpp_' + abi + '_' + configuration + '/il2cpp_conv.traceevents',
        '--print-command-line',
        '--data-folder=' + workingDir + '/src/main/Il2CppOutputProject/Source/il2cppOutput/data',
        '--generatedcppdir=' + workingDir + '/src/main/Il2CppOutputProject/Source/il2cppOutput',
        '--cachedirectory=' + workingDir + '/build/il2cpp_' + abi + '_' + configuration + '/il2cpp_cache',
        '--tool-chain-path=' + ndk]
    def pb = new ProcessBuilder(cmd).directory(new File(workingDir)).redirectErrorStream(true)
    pb.environment().put('ANDROID_SDK_ROOT', sdkDir())
    def proc = pb.start()
    proc.inputStream.eachLine { println it }
    if (proc.waitFor() != 0) throw new GradleException('IL2CPP gagal untuk ' + abi)
    new File(workingDir + '/src/main/jniLibs/' + abi + '/libil2cpp.sym.so').delete()
    def dbg = new File(workingDir + '/src/main/jniLibs/' + abi + '/libil2cpp.dbg.so')
    if (dbg.exists()) {
        def to = new File(workingDir + '/symbols/' + abi + '/libil2cpp.so')
        to.parentFile.mkdirs()
        to.delete()
        dbg.renameTo(to)
    }
}

def il2cppTask = tasks.register('BuildIl2CppTask') {
    def dir = projectDir.toString().replace('\\', '/')
    def ndk = unityNdk.replace('\\', '/')
    // Mengikuti --target-platform dari Flutter (mis. android-arm64) agar build uji lebih cepat.
    // Tanpa opsi itu, kedua arsitektur dikompilasi.
    def tp = (findProperty('target-platform') ?: '').toString().tokenize(',')
    def abis = []
    if (tp.isEmpty() || tp.contains('android-arm')) abis << ['armv7', 'armeabi-v7a']
    if (tp.isEmpty() || tp.contains('android-arm64')) abis << ['arm64', 'arm64-v8a']
    if (abis.isEmpty()) abis = [['armv7', 'armeabi-v7a'], ['arm64', 'arm64-v8a']]
    inputs.dir('src/main/Il2CppOutputProject/Source/il2cppOutput')
    outputs.files(abis.collect { 'src/main/jniLibs/' + it[1] + '/libil2cpp.so' })
    doLast {
        abis.each { buildIl2Cpp(dir, ndk, 'Release', it[0], it[1]) }
    }
}

afterEvaluate {
    ['mergeDebugJniLibFolders', 'mergeProfileJniLibFolders', 'mergeReleaseJniLibFolders'].each { n ->
        def t = tasks.findByName(n)
        if (t != null) t.dependsOn il2cppTask
    }
}
";

        const string XrManifestGradle = @"// Ditulis ulang oleh AgroExport agar cocok dengan Android Gradle Plugin 9.
apply plugin: 'com.android.library'

dependencies {
    implementation fileTree(dir: 'bin', include: ['*.jar'])
    implementation fileTree(dir: 'libs', include: ['*.jar'])
}

android {
    namespace 'com.UnityTechnologies.XR.Manifest'
    compileSdk @SDK@
    sourceSets {
        main {
            manifest.srcFile 'AndroidManifest.xml'
            res.srcDirs = ['res']
            assets.srcDirs = ['assets']
            jniLibs.srcDirs = ['libs']
        }
    }
    defaultConfig {
        minSdk @MIN@
    }
    lint {
        abortOnError false
    }
}
";
    }
}
