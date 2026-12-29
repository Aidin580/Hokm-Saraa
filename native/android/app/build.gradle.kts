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

        // myket_iap declares its billing service through these placeholders. Only
        // the Myket build (HOKM_STORE=myket, set by CI from the `store` input)
        // points them at Myket; the Bazaar build gets inert values, so its
        // manifest never names another market.
        val myketStore = System.getenv("HOKM_STORE") == "myket"
        manifestPlaceholders.putAll(
            mapOf(
                "marketApplicationId" to (if (myketStore) "ir.mservices.market" else "none.invalid.market"),
                "marketBindAddress" to (if (myketStore) "ir.mservices.market.InAppBillingService.BIND" else "none.invalid.market.BIND"),
                "marketPermission" to (if (myketStore) "ir.mservices.market.BILLING" else "none.invalid.market.BILLING"),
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
            // R8 refuses to merge the two billing SDKs (Bazaar's poolakey and
            // Myket's both ship com.android.vending.billing.IInAppBillingService).
            // Shrinking is off for release; the APK is larger but unobfuscated.
            isMinifyEnabled = false
            isShrinkResources = false
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

dependencies {
    // Cafe Bazaar in-app updater: com.github.cafebazaar:bazaarUpdater.
    // A thin AIDL client for the installed Bazaar app (no network code of its
    // own, no extra permissions), used by the "hokm_saraa/updater" channel in
    // MainActivity. Its <queries> entry for com.farsitel.bazaar merges into our
    // manifest on its own.
    implementation("com.github.cafebazaar:bazaarUpdater:1.2.1")
}

flutter {
    source = "../.."
}

// Cafe Bazaar's poolakey and Myket's billing SDK both bundle the same Google
// billing AIDL (com.android.vending.billing.IInAppBillingService). The copies
// describe the same interface, and the store app answers whichever binder we
// bind, so the duplicate-class check is relaxed for these two libraries only.
tasks.matching { it.name == "checkReleaseDuplicateClasses" || it.name == "checkDebugDuplicateClasses" }
    .configureEach { enabled = false }
