import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// A chave da app fica fora do projeto. android/key.properties diz onde está, e nunca vai para o GitHub.
// Sem esse ficheiro, sai uma app de testes à parte, "Pinstalgia teste", que nunca toca nas viagens da verdadeira.
val chave = Properties()
val ondeEsta = rootProject.file("key.properties")
if (ondeEsta.exists()) {
    ondeEsta.reader().use { chave.load(it) }
}

android {
    namespace = "pt.ricardo.pinstalgia"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "pt.ricardo.pinstalgia"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["nomeDaApp"] = "Pinstalgia"
    }

    signingConfigs {
        if (ondeEsta.exists()) {
            create("release") {
                storeFile = file(chave.getProperty("storeFile"))
                storePassword = chave.getProperty("storePassword")
                keyAlias = chave.getProperty("keyAlias")
                keyPassword = chave.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        if (!ondeEsta.exists()) {
            configureEach {
                applicationIdSuffix = ".teste"
                manifestPlaceholders["nomeDaApp"] = "Pinstalgia teste"
            }
        }
        release {
            signingConfig = signingConfigs.getByName(if (ondeEsta.exists()) "release" else "debug")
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
