import java.io.FileInputStream
import java.util.Properties

// Stable signing: when android/keystore.properties exists (CI writes it from
// the KEYSTORE_* secrets), debug AND release builds are signed with the same
// permanent key, so updates install in place over previous versions.
// Without it, release falls back to the debug key (installable test builds).
val keystoreProperties = Properties()
val keystorePropsFile = rootProject.file("keystore.properties")
val hasReleaseKeystore = keystorePropsFile.exists()
if (hasReleaseKeystore) {
    keystoreProperties.load(FileInputStream(keystorePropsFile))
}

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle Plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "ir.hokmsara.game"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "ir.hokmsara.game"
        // Tapsell Plus app key lives in lib/core/ad_config.dart
        // (passed to TapsellPlus.initialize); no gradle placeholder.
        // You can update the following values to match your target actual values:
        // https://developer.android.com/studio/build/configure-app-module#set-default-config-values
        minSdk = 24 // cronet_http requires API 24+
        targetSdk = flutter.targetSdkVersion
        versionCode = System.getenv("VERSION_CODE")?.toIntOrNull() ?: flutter.versionCode
        versionName = System.getenv("VERSION_NAME") ?: flutter.versionName

        // Market billing placeholders (defaults to Myket; pass -Pmarket=bazaar for Café Bazaar)
        val market = (project.findProperty("market") as String?)?.lowercase() ?: "myket"
        val marketAppId = if (market == "bazaar") "com.farsitel.bazaar" else "ir.mservices.market"
        val marketBind = if (market == "bazaar") {
            "ir.cafebazaar.pardakht.InAppBillingService.BIND"
        } else {
            "ir.mservices.market.InAppBillingService.BIND"
        }
        val marketPerm = if (market == "bazaar") {
            "com.farsitel.bazaar.permission.PAY_THROUGH_BAZAAR"
        } else {
            "ir.mservices.market.BILLING"
        }
        manifestPlaceholders.putAll(
            mapOf(
                "marketApplicationId" to marketAppId,
                "marketBindAddress" to marketBind,
                "marketPermission" to marketPerm,
            )
        )
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

flutter {
    source = "../.."
}
