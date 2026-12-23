plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Only tagged production builds require the stable release key. Ordinary CI and
// local builds without credentials continue to use Android's debug signing key.
val previewPackageSuffix = System.getenv("VELLUM_PREVIEW_PACKAGE_SUFFIX").orEmpty()
// Preview builds coexist with the production app and every older preview.
// The namespace and platform channel names stay unchanged.
require(previewPackageSuffix.isEmpty() || Regex("preview\\.v[0-9]+_[0-9]+_[0-9]+").matches(previewPackageSuffix)) {
    "Invalid Vellum preview package suffix."
}
val releaseSigningRequired = System.getenv("VELLUM_REQUIRE_RELEASE_SIGNING") == "true"
val releaseSigningVariables = listOf(
    "VELLUM_KEYSTORE_PATH",
    "VELLUM_KEYSTORE_PASSWORD",
    "VELLUM_KEY_ALIAS",
    "VELLUM_KEY_PASSWORD",
)
val releaseSigningValues = releaseSigningVariables.associateWith { System.getenv(it).orEmpty() }
val releaseSigningConfigured = releaseSigningValues.values.any { it.isNotBlank() }
require(previewPackageSuffix.isEmpty() || (!releaseSigningRequired && !releaseSigningConfigured)) {
    "Do not use the production signing key for a preview build."
}
if (releaseSigningRequired || releaseSigningConfigured) {
    val missing = releaseSigningVariables.filter { releaseSigningValues.getValue(it).isBlank() }
    require(missing.isEmpty()) { "Vellum release signing is missing: ${missing.joinToString()}" }
    require(file(releaseSigningValues.getValue("VELLUM_KEYSTORE_PATH")).isFile) {
        "Vellum release signing keystore file was not found."
    }
}

android {
    namespace = "dev.pavelvault.pavel_vault"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "dev.pavelvault.pavel_vault" +
            (if (previewPackageSuffix.isEmpty()) "" else ".$previewPackageSuffix")
        manifestPlaceholders["vellumAppLabel"] =
            if (previewPackageSuffix.isEmpty()) "Vellum"
            else "Vellum Preview " + previewPackageSuffix.removePrefix("preview.v").replace('_', '.')
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseSigningConfigured) {
            create("production") {
                storeFile = file(releaseSigningValues.getValue("VELLUM_KEYSTORE_PATH"))
                storePassword = releaseSigningValues.getValue("VELLUM_KEYSTORE_PASSWORD")
                keyAlias = releaseSigningValues.getValue("VELLUM_KEY_ALIAS")
                keyPassword = releaseSigningValues.getValue("VELLUM_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(
                if (releaseSigningConfigured) "production" else "debug",
            )
        }
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    // On-device QR decoding. The camera is opened only after an explicit scan action.
    implementation("com.journeyapps:zxing-android-embedded:4.3.0")
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
