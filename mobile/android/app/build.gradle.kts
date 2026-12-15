plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.grinomusic.grinobeats"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.grinomusic.grinobeats"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // The application ID is public configuration. Release values may be
        // overridden in CI without putting credentials in the repository.
        // The release build must never silently fall back to Google's sample
        // app ID. The production ID is public configuration; keep it here as
        // a safe fallback when a local release build has no CI environment.
        manifestPlaceholders["ADMOB_APP_ID"] = System.getenv("GRINOBEATS_ADMOB_APP_ID")
            ?: "ca-app-pub-6208745110537063~3563818325"
    }


    signingConfigs {
        create("release") {
            val location = System.getenv("GRINO_KEYSTORE")
            if (!location.isNullOrEmpty()) {
                storeFile = file(location)
                storePassword = System.getenv("GRINO_STORE_PASSWORD")
                keyAlias = System.getenv("GRINO_KEY_ALIAS")
                keyPassword = System.getenv("GRINO_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("release")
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

if (gradle.startParameter.taskNames.any { it.contains("Release", ignoreCase = true) } && System.getenv("GRINO_KEYSTORE").isNullOrEmpty()) {
    throw GradleException("Set GRINO_KEYSTORE, GRINO_STORE_PASSWORD, GRINO_KEY_ALIAS and GRINO_KEY_PASSWORD to sign release builds.")
}
