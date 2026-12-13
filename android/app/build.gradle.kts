import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// LOT 5 : signature release lue depuis key.properties (hors dépôt, gitignore).
// En l'absence du fichier (CI, développeurs), on retombe sur la clé debug
// pour que le build release ne casse jamais ; l'APK publié utilise toujours
// la vraie clé via key.properties sur la machine de release.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.montotem.app"
    // compileSdk 37 : requis par permission_handler_android 14.x (symboles API
    // 37) ; AGP 9 résout la plateforme android-37.0 publiée par le SDK.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Exigé par flutter_local_notifications (AAR metadata).
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        applicationId = "com.montotem.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    flavorDimensions += "app"
    productFlavors {
        create("client") {
            dimension = "app"
            applicationId = "bj.montotem.app"
            resValue("string", "app_name", "MonTotem")
            manifestPlaceholders["authScheme"] = "io.montotem.bj.client"
        }
        create("driver") {
            dimension = "app"
            applicationId = "bj.montotem.driver"
            resValue("string", "app_name", "MonTotem Driver")
            manifestPlaceholders["authScheme"] = "io.montotem.bj.driver"
        }
        create("pro") {
            dimension = "app"
            applicationId = "bj.montotem.pro"
            resValue("string", "app_name", "MonTotem Pro")
            manifestPlaceholders["authScheme"] = "io.montotem.bj.pro"
        }
    }

    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Durcissement release : R8 (minification + obfuscation) et
            // élagage des ressources inutilisées.
            // DSL Kotlin / AGP 9 : accesseurs isMinifyEnabled / isShrinkResources
            // (minifyEnabled/shrinkResources n'existent plus).
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            // Signature : vraie clé (key.properties, hors dépôt) si présente,
            // sinon clé debug pour que `flutter run --release` fonctionne.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
