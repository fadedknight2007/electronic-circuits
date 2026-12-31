import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.isFile) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

fun resolveSigningProperty(propKey: String, envKey: String): String? {
    val fromFile = keystoreProperties.getProperty(propKey)?.trim()
    if (!fromFile.isNullOrEmpty()) return fromFile
    val fromEnv = System.getenv(envKey)?.trim()
    if (!fromEnv.isNullOrEmpty()) return fromEnv
    return null
}

val releaseStoreFilePath = resolveSigningProperty("storeFile", "KEYSTORE_FILE")
val releaseStorePassword = resolveSigningProperty("storePassword", "KEYSTORE_PASSWORD")
val releaseKeyAlias = resolveSigningProperty("keyAlias", "KEY_ALIAS")
val releaseKeyPassword = resolveSigningProperty("keyPassword", "KEY_PASSWORD")

val missingReleaseSigningFields = buildList {
    if (releaseStoreFilePath == null) add("storeFile / KEYSTORE_FILE")
    if (releaseStorePassword == null) add("storePassword / KEYSTORE_PASSWORD")
    if (releaseKeyAlias == null) add("keyAlias / KEY_ALIAS")
    if (releaseKeyPassword == null) add("keyPassword / KEY_PASSWORD")
}

val releaseStoreFile = releaseStoreFilePath?.let { rootProject.file(it) }
val hasReleaseSigning = missingReleaseSigningFields.isEmpty() && releaseStoreFile?.isFile == true

android {
    namespace = "io.github.fadedknight2007.circuitapp"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.fadedknight2007.circuitapp"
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
        ndk {
            abiFilters += "arm64-v8a"
        }
    }

    packaging {
        jniLibs {
            // Flutter's Gradle plugin clears/replaces ndk.abiFilters when
            // --split-per-abi is off (FlutterPlugin.kt configureAbiWithoutSplits),
            // leaving prebuilt AAR libs for unused ABIs (~52.8 MiB bloat).
            excludes += listOf(
                "lib/armeabi-v7a/**",
                "lib/x86/**",
                "lib/x86_64/**",
            )
        }
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = releaseStoreFile
                storePassword = releaseStorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                null
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

gradle.taskGraph.whenReady {
    val requiresReleaseSigning = allTasks.any { task ->
        task.project == project && (
            task.name == "signReleaseBundle" ||
                (task.name.endsWith("Release") && (
                    task.name.startsWith("assemble") ||
                        task.name.startsWith("bundle") ||
                        task.name.startsWith("package") ||
                        task.name.startsWith("validateSigning") ||
                        task.name.startsWith("install")
                    ))
            )
    }
    if (requiresReleaseSigning && !hasReleaseSigning) {
        val reason = if (missingReleaseSigningFields.isNotEmpty()) {
            "Missing: ${missingReleaseSigningFields.joinToString(", ")}."
        } else {
            "Keystore file not found at '${releaseStoreFile?.path}'."
        }
        throw GradleException(
            "Release signing configuration is incomplete. $reason " +
                "Provide android/key.properties (storeFile, storePassword, keyAlias, keyPassword) " +
                "or set KEYSTORE_FILE, KEYSTORE_PASSWORD, KEY_ALIAS, and KEY_PASSWORD " +
                "(decoded from KEYSTORE_BASE64 in CI). Refusing to fall back to debug signing."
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
