import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing with the Google Play upload key. Never commit the keystore or its passwords.
// Either put them in flutter_app/android/key.properties (git-ignored):
//   storeFile=/full/path/to/upload-keystore.jks
//   storePassword=...
//   keyAlias=upload
//   keyPassword=...
// or set SF_UPLOAD_STORE_FILE, SF_UPLOAD_STORE_PASSWORD, SF_UPLOAD_KEY_ALIAS and
// SF_UPLOAD_KEY_PASSWORD (CI does this from repository secrets).
// Without either, release builds are signed with the debug key: fine for testing on a
// phone, but Google Play refuses that bundle. Steps: play-store/RELEASE.md.
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
fun signingValue(prop: String, env: String): String? =
    System.getenv(env)?.takeIf { it.isNotBlank() } ?: keyProps.getProperty(prop)?.takeIf { it.isNotBlank() }
val uploadStoreFile: String? = signingValue("storeFile", "SF_UPLOAD_STORE_FILE")
val hasUploadKey = uploadStoreFile != null && file(uploadStoreFile).exists()
if (!hasUploadKey) {
    logger.warn("Smart Farming: no upload key found, so the release build is signed with the DEBUG key (Google Play will refuse it).")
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
        // Registered in Firebase. It becomes permanent once the first build is uploaded to Google Play.
        applicationId = "com.aissmsioit.b18.smartfarming"
        // Google Play needs targetSdk 36 (Android 16) or higher since 31 Aug 2026.
        // CI fails the build if Flutter's default drops below that (play-store/check_bundle.sh).
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // From pubspec.yaml "version: name+code". Raise the code for every Play upload.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // Native symbols for Play Console crash reports (Flutter engine, LiteRT).
        ndk { debugSymbolLevel = "SYMBOL_TABLE" }
    }

    androidResources {
        // The app speaks English, Hindi and Marathi; drop other languages' strings from libraries.
        localeFilters += listOf("en", "hi", "mr")
    }

    signingConfigs {
        if (hasUploadKey) {
            create("upload") {
                storeFile = file(uploadStoreFile!!)
                storePassword = signingValue("storePassword", "SF_UPLOAD_STORE_PASSWORD")
                keyAlias = signingValue("keyAlias", "SF_UPLOAD_KEY_ALIAS")
                keyPassword = signingValue("keyPassword", "SF_UPLOAD_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (hasUploadKey) "upload" else "debug")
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
