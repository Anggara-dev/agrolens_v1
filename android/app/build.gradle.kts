import java.io.FileInputStream
import java.util.Properties

// Kunci rilis dari android/key.properties (tidak di-commit, lihat android/.gitignore dan docs/rilis_android.md).
// Bila file itu belum ada, APK rilis tetap ditandatangani kunci debug seperti sebelumnya.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.kelompok404.agrolens"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications (notifikasi terjadwal) butuh core library desugaring.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.kelompok404.agrolens"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26  // AgroLens: tflite_flutter butuh Android 8.0 (API 26) ke atas
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Kunci rilis bila android/key.properties ada; kunci debug hanya untuk uji di HP sendiri
            // (APK berkunci debug tidak layak dibagikan atau diunggah ke Play Store).
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                logger.warn("AgroLens: android/key.properties tidak ada, APK rilis ditandatangani kunci DEBUG.")
                signingConfigs.getByName("debug")
            }
            // AgroLens: R8 dimatikan. R8 membuang class Kotlin/Java yang dipanggil plugin lewat JNI
            // (shared_preferences 2.5.x, tflite_flutter) sehingga aplikasi crash saat dibuka (NoSuchMethodError).
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Scan AR (FR-33..FR-35). AR bersifat opsional: HP tanpa ARCore tetap memakai Scan 2D.
    implementation("com.google.ar:core:1.45.0")
    // Tampilan Scan AR Unity (flutter_embed_unity), bila android/unityLibrary sudah diekspor dari Unity.
    if (rootProject.file("unityLibrary/build.gradle").exists()) implementation(project(":unityLibrary"))
}
