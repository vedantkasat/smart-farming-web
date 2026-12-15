import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing with the app's release key. Every APK we hand out must carry the same
// key, or phones refuse to install the update; if the key is lost, people have to
// uninstall and reinstall. Never commit the keystore or its passwords.
// Either put them in flutter_app/android/key.properties (git-ignored):
//   storeFile=/full/path/to/release-keystore.jks
//   storePassword=...
//   keyAlias=release
//   keyPassword=...
// or set SF_RELEASE_STORE_FILE, SF_RELEASE_STORE_PASSWORD, SF_RELEASE_KEY_ALIAS and
// SF_RELEASE_KEY_PASSWORD (CI does this from repository secrets).
// Without either, release builds are signed with the debug key: fine for testing on a
// phone, not for a published release. Steps: play-store/RELEASE.md.
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
fun signingValue(prop: String, env: String): String? =
    System.getenv(env)?.takeIf { it.isNotBlank() } ?: keyProps.getProperty(prop)?.takeIf { it.isNotBlank() }
val releaseStoreFile: String? = signingValue("storeFile", "SF_RELEASE_STORE_FILE")
val hasReleaseKey = releaseStoreFile != null && file(releaseStoreFile).exists()
if (!hasReleaseKey) {
    logger.warn("Smart Farming: no release key found, so the release build is signed with the DEBUG key (only for testing).")
}

android {
    namespace = "com.aissmsioit.b18.smartfarming"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Registered in Firebase. Changing it later makes a different app on the phone (and on Play, if we go there).
        applicationId = "com.aissmsioit.b18.smartfarming"
        // Android 16. Google Play needs targetSdk 36 or higher since 31 Aug 2026, and newer
        // targets get the newer privacy defaults. CI checks it (play-store/check_bundle.sh).
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // From pubspec.yaml "version: name+code". Raise both for every release (play-store/RELEASE.md).
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Native symbols for crash reports (Flutter engine, LiteRT).
        ndk { debugSymbolLevel = "SYMBOL_TABLE" }
    }

    androidResources {
        // The app speaks English, Hindi and Marathi; drop other languages' strings from libraries.
        localeFilters += listOf("en", "hi", "mr")
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = file(releaseStoreFile!!)
                storePassword = signingValue("storePassword", "SF_RELEASE_STORE_PASSWORD")
                keyAlias = signingValue("keyAlias", "SF_RELEASE_KEY_ALIAS")
                keyPassword = signingValue("keyPassword", "SF_RELEASE_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (hasReleaseKey) "release" else "debug")
            // R8: shrink, optimise and obfuscate the Java/Kotlin side, and drop unused resources.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }

    packaging {
        jniLibs {
            // The app runs the leaf model on the CPU (4 threads) and never creates a GPU
            // delegate, so the LiteRT GPU library (pulled in by tflite_flutter) is dead weight.
            excludes += "**/libtensorflowlite_gpu_jni.so"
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
