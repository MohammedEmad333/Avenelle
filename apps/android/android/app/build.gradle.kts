import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.mohammedemad333.avenelle"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    // Release builds are signed with the key named in a properties file kept
    // outside the repository (storeFile, storePassword, keyAlias, keyPassword).
    // Set AVENELLE_SIGNING_PROPERTIES to its path; android/key.properties is the
    // ignored fallback. Without it a release build fails instead of falling back
    // to the debug key.
    val signingFile = System.getenv("AVENELLE_SIGNING_PROPERTIES")
        ?.let { file(it) } ?: rootProject.file("key.properties")
    val signing = Properties().apply {
        if (signingFile.isFile) signingFile.inputStream().use { load(it) }
    }
    signingConfigs {
        if (!signing.isEmpty) {
            create("release") {
                storeFile = file(signing.getProperty("storeFile"))
                storePassword = signing.getProperty("storePassword")
                keyAlias = signing.getProperty("keyAlias")
                keyPassword = signing.getProperty("keyPassword")
            }
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
        }
        // "Avenelle Test" installs beside the real app and never replaces it.
        getByName("profile") {
            applicationIdSuffix = ".test"
            versionNameSuffix = "-test"
            manifestPlaceholders["appLabel"] = "Avenelle Test"
        }
    }
    gradle.taskGraph.whenReady {
        val releasing = allTasks.any {
            it.project == project && it.name.contains("Release")
                && (it.name.startsWith("assemble") || it.name.startsWith("bundle"))
        }
        if (releasing && signing.isEmpty) {
            throw GradleException(
                "Release signing is not configured: set AVENELLE_SIGNING_PROPERTIES " +
                    "(see docs/operations/android-release.md)."
            )
        }
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.mohammedemad333.avenelle"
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
        manifestPlaceholders["appLabel"] = "Avenelle"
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
    testImplementation("junit:junit:4.13.2")
}
