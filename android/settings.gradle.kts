pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.1.1" apply false
    // START: FlutterFire Configuration
    id("com.google.gms.google-services") version("4.3.15") apply false
    // END: FlutterFire Configuration
    id("org.jetbrains.kotlin.android") version "2.4.0" apply false
}

include(":app")

// Tampilan Scan AR Unity: hasil ekspor unity/Agrolens_AR_PTC (menu AgroLens -> Ekspor ke Flutter (Android)).
// Bila folder ini belum ada, aplikasi tetap bisa dibuild; tombol Deteksi menampilkan pesan bahwa Scan AR belum ikut.
if (file("unityLibrary/build.gradle").exists()) {
    include(":unityLibrary")
    include(":unityLibrary:xrmanifest.androidlib")
}
