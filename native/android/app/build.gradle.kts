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

// Store of this build (CI sets HOKM_STORE from the `store` input; default Bazaar).
val myketStore = System.getenv("HOKM_STORE") == "myket"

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
            // R8 (AGP 8.3) cannot read the Kotlin 2.2 metadata that myket_iap and
            // the newer kotlin-stdlib carry, so release is not minified. The APK is
            // larger and unobfuscated; revisit when AGP is upgraded.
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

android {
    // The store-update implementation is per store: src/bazaar (BazaarUpdater
    // SDK) or src/myket (none). Only the matching one is compiled in.
    sourceSets {
        getByName("main") {
            java.srcDir(if (myketStore) "src/myket/kotlin" else "src/bazaar/kotlin")
        }
    }
}

afterEvaluate {
    // Kotlin sources of the store-specific StoreUpdate (see src/bazaar, src/myket).
    kotlin.sourceSets.getByName("main").kotlin.srcDir(
        if (myketStore) "src/myket/kotlin" else "src/bazaar/kotlin"
    )
}

dependencies {
    // Cafe Bazaar in-app updater: com.github.cafebazaar:bazaarUpdater. A thin
    // AIDL client for the installed Bazaar app (no network code of its own, no
    // extra permissions), used by src/bazaar StoreUpdate. Its <queries> entry
    // for com.farsitel.bazaar merges into the manifest. Bazaar builds only:
    // the Myket APK must not carry it.
    if (!myketStore) {
        implementation("com.github.cafebazaar:bazaarUpdater:1.2.1")
    }
}

flutter {
    source = "../.."
}

// Each store build ships only its own billing SDK. Cafe Bazaar's poolakey and
// Myket's billing both bundle the same Google billing AIDL
// (com.android.vending.billing.IInAppBillingService), which dex merging rejects,
// and a store build should not carry the other market's SDK at all. Excluded
// from this module's runtime classpaths only (the plugins still compile).
val otherBillingSdk = if (myketStore) {
    Pair("com.github.cafebazaar.Poolakey", "poolakey")
} else {
    Pair("ir.myket", "billing")
}
configurations.matching { it.name.endsWith("RuntimeClasspath") }.configureEach {
    exclude(group = otherBillingSdk.first, module = otherBillingSdk.second)
}
