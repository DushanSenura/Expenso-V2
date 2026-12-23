import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: create android/key.properties (git-ignored) with
// storeFile, storePassword, keyAlias, keyPassword. Without it a release build
// is refused: a release must never be signed with the debug key.
val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

android {
    namespace = "com.novacoretechs.expenso_v2"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Required by flutter_local_notifications (java.time on older Android).
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.novacoretechs.expenso_v2"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keyProps.containsKey("storeFile")) {
            create("release") {
                storeFile = rootProject.file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // No debug-key fallback; see the guard below.
            signingConfig = signingConfigs.findByName("release")
        }
    }
}

// Fail early, with a clear message, when a release artifact is requested
// without a release keystore (instead of silently signing with the debug key).
gradle.taskGraph.whenReady {
    val wantsRelease = allTasks.any {
        it.project == project &&
            (it.name.contains("Release") && (it.name.startsWith("assemble") ||
                it.name.startsWith("bundle") || it.name.startsWith("package")))
    }
    if (wantsRelease && !keyProps.containsKey("storeFile")) {
        throw GradleException(
            "Release signing is not configured. Create android/key.properties " +
                "(storeFile, storePassword, keyAlias, keyPassword) pointing at your " +
                "release keystore. See docs/RELEASE.md. Debug-key release builds are refused."
        )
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
}
