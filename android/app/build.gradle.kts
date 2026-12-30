import java.util.Properties
import java.util.zip.ZipFile
import com.android.build.api.artifact.SingleArtifact

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.first1"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.first1"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildFeatures { buildConfig = true }
    flavorDimensions += "distribution"
    productFlavors {
        create("production") { dimension = "distribution" }
        create("acceptance") {
            dimension = "distribution"
            applicationIdSuffix = ".acceptance"
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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

// Validate the exact asset before Flutter packages it into a release.
val verifyCatalog by tasks.registering(Exec::class) {
    workingDir(rootProject.projectDir.parentFile)
    val properties = Properties().apply {
        rootProject.file("local.properties").inputStream().use { load(it) }
    }
    val executable = if (System.getProperty("os.name").startsWith("Windows")) "dart.exe" else "dart"
    commandLine(
        "${properties.getProperty("flutter.sdk")}/bin/cache/dart-sdk/bin/$executable",
        "tool/validate_catalog.dart", "verify", providers.environmentVariable("PREVIOUS_CATALOG_REVISION").orElse("").get()
    )
}
tasks.matching { it.name.startsWith("compileFlutterBuild") && it.name.endsWith("Release") }
    .configureEach { dependsOn(verifyCatalog) }

androidComponents.onVariants(androidComponents.selector().withBuildType("release")) { variant ->
    val bundle = variant.artifacts.get(SingleArtifact.BUNDLE)
    val bundleTask = "bundle" + variant.name.replaceFirstChar { it.uppercase() }
    tasks.matching { it.name == bundleTask }.configureEach {
        doLast {
            ZipFile(bundle.get().asFile).use { archive ->
                val entry = archive.getEntry("base/assets/flutter_assets/assets/catalog.json")
                    ?: error("Catalog missing from release bundle")
                val packaged = archive.getInputStream(entry).use { it.readBytes() }
                check(packaged.contentEquals(rootProject.file("../assets/catalog.json").readBytes())) {
                    "Packaged catalog differs from verified asset"
                }
            }
        }
    }
}
