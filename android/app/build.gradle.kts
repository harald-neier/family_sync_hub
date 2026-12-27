plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "at.familysynchub.family_sync_hub"
    compileSdk = maxOf(flutter.compileSdkVersion, 36)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "at.familysynchub.family_sync_hub"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = 36
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Only the Play build script provides these process-local values.
    // Debug builds retain their original Android debug signing config.
    // No password or keystore path is checked into source control.
    val uploadStore = System.getenv("FSH_UPLOAD_STORE")
    val uploadAlias = System.getenv("FSH_UPLOAD_ALIAS")
    val uploadStorePassword = System.getenv("FSH_UPLOAD_STORE_PASSWORD")
    val uploadKeyPassword = System.getenv("FSH_UPLOAD_KEY_PASSWORD")
    signingConfigs {
        create("play") {
            if (listOf(uploadStore, uploadAlias, uploadStorePassword, uploadKeyPassword).any { it != null }) {
                require(listOf(uploadStore, uploadAlias, uploadStorePassword, uploadKeyPassword).all { !it.isNullOrBlank() }) {
                    "Incomplete Family Sync Hub upload signing configuration."
                }
                storeFile = file(uploadStore!!)
                keyAlias = uploadAlias
                storePassword = uploadStorePassword
                keyPassword = uploadKeyPassword
            }
        }
    }

    buildTypes {
        release {
            // Deliberately never fall back to the debug key.
            // Use build_play.ps1 to produce and verify a signed AAB.
            signingConfig = signingConfigs.getByName("play")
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
