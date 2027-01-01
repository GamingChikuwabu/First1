import java.util.Properties
import java.util.zip.ZipFile
import com.android.build.api.artifact.SingleArtifact

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

dependencies { testImplementation("junit:junit:4.13.2") }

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
        create("production") {
            dimension = "distribution"
            manifestPlaceholders["appName"] = "first1"
        }
        create("acceptance") {
            dimension = "distribution"
            applicationIdSuffix = ".acceptance"
            manifestPlaceholders["appName"] = "first1 (Acceptance)"
        }
        create("development") {
            dimension = "distribution"
            applicationIdSuffix = ".development"
            manifestPlaceholders["appName"] = "first1 (Dev)"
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

androidComponents.beforeVariants(
    androidComponents.selector().withFlavor("distribution" to "development").withBuildType("release")
) { it.enable = false }

fun Exec.validateCatalog(vararg arguments: String) {
    workingDir(rootProject.projectDir.parentFile)
    val properties = Properties().apply {
        rootProject.file("local.properties").inputStream().use { load(it) }
    }
    val executable = if (System.getProperty("os.name").startsWith("Windows")) "dart.exe" else "dart"
    commandLine(
        "${properties.getProperty("flutter.sdk")}/bin/cache/dart-sdk/bin/$executable",
        "tool/validate_catalog.dart", *arguments
    )
}

val catalogFile = rootProject.file("../assets/catalog.json")
val verifiedCatalog = objects.property(ByteArray::class.java)
val verifyCatalog by tasks.registering(Exec::class) {
    validateCatalog("verify", providers.environmentVariable("PREVIOUS_CATALOG_REVISION").orElse("").get())
    doLast { verifiedCatalog.set(catalogFile.readBytes()) }
}
val verifyDevelopmentCatalog by tasks.registering(Exec::class) {
    validateCatalog("verify-dev")
}

tasks.configureEach {
    when (name) {
        "compileFlutterBuildProductionRelease", "compileFlutterBuildAcceptanceRelease" ->
            dependsOn(verifyCatalog)
        "compileFlutterBuildDevelopmentDebug", "compileFlutterBuildDevelopmentProfile" ->
            dependsOn(verifyDevelopmentCatalog)
    }
}

fun checkCatalog(file: File, prefix: String, expected: ByteArray) {
    val forbidden = listOf("assets/development/", "private/catalog/", "test/fixtures/")
    ZipFile(file).use { archive ->
        val assets = archive.entries().asSequence().filter { entry ->
            check(forbidden.none { entry.name.contains(it) }) {
                "Forbidden path in ${file.name}: ${entry.name}"
            }
            !entry.isDirectory && entry.name.startsWith(prefix)
        }.toList()
        val catalog = assets.singleOrNull()
        check(catalog != null && catalog.name == "${prefix}catalog.json") {
            "Expected only catalog.json under $prefix in ${file.name}, found $assets"
        }
        check(archive.getInputStream(catalog).use { it.readBytes() }.contentEquals(expected)) {
            "Packaged catalog differs from verified asset in ${file.name}"
        }
    }
}

androidComponents.onVariants(androidComponents.selector().withBuildType("release")) { variant ->
    val bundle = variant.artifacts.get(SingleArtifact.BUNDLE)
    val apkDirectory = variant.artifacts.get(SingleArtifact.APK)
    val loader = variant.artifacts.getBuiltArtifactsLoader()
    val suffix = variant.name.replaceFirstChar { it.uppercase() }
    tasks.matching { it.name == "bundle$suffix" }.configureEach {
        doLast {
            checkCatalog(bundle.get().asFile, "base/assets/flutter_assets/assets/", verifiedCatalog.get())
        }
    }
    tasks.matching { it.name == "assemble$suffix" }.configureEach {
        doLast {
            val apks = loader.load(apkDirectory.get())?.elements.orEmpty().map { File(it.outputFile) }
            check(apks.isNotEmpty()) { "No APK produced for $suffix" }
            apks.forEach { apk ->
                check(apk.isFile && apk.extension == "apk") { "Missing APK: $apk" }
                checkCatalog(apk, "assets/flutter_assets/assets/", verifiedCatalog.get())
            }
        }
    }
}
