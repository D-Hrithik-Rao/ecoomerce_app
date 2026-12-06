import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Per-business builds (tool/build_business) pass these as Gradle properties,
// e.g. ORG_GRADLE_PROJECT_appId=com.example.shop. Without them the app is
// built as the Babli store: com.hr.com, launcher name "Shopic App".
val appId = (project.findProperty("appId") as String?)?.takeIf { it.isNotBlank() } ?: "com.hr.com"
val appName = (project.findProperty("appName") as String?)?.takeIf { it.isNotBlank() } ?: "Shopic App"

// Release signing with the Play upload key from android/key.properties
// (ignored by git; keys storePassword, keyPassword, keyAlias, storeFile, see
// tool/build_business/README.md). Without the file, release builds are signed
// with the debug key as before, so test builds keep working.
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKey = keystorePropertiesFile.exists()
val keystoreProperties = Properties().apply {
    if (hasReleaseKey) FileInputStream(keystorePropertiesFile).use { load(it) }
}
fun keystoreValue(name: String): String =
    keystoreProperties.getProperty(name)?.takeIf { it.isNotBlank() }
        ?: throw GradleException("android/key.properties has no $name (see tool/build_business/README.md).")

android {
    namespace = "com.hr.com"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = appId
        manifestPlaceholders["appName"] = appName
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = file(keystoreValue("storeFile"))
                storePassword = keystoreValue("storePassword")
                keyAlias = keystoreValue("keyAlias")
                keyPassword = keystoreValue("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // The upload key when android/key.properties exists, otherwise the
            // debug key (so `flutter run --release` works without one).
            signingConfig = if (hasReleaseKey) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
            // Keep rules R8 needs for libraries that use reflection (see the file).
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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
