plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "uz.dreamdev.dreampos"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "uz.dreamdev.dreampos"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        // 24 = Flutter 3.38 default; mobile_scanner needs 23, tesseract_ocr 16.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // tessdata (*.traineddata) are copied out of the APK on first use; keep
    // them uncompressed so the copy is a plain stream.
    androidResources {
        noCompress += "traineddata"
    }

    buildTypes {
        release {
            // Signed with this PC's debug keys for now. The real release key
            // is the owner decision РВ-10 (docs/MOBILE.md): a build signed with
            // another key cannot be installed over this one (sync, uninstall,
            // then install).
            signingConfig = signingConfigs.getByName("debug")
            // Real phones only: Tesseract, ML Kit and Flutter ship native libs
            // per ABI, x86_64 would add ~45 MB. Replaces the Flutter Gradle
            // plugin's default build-type filter (arm, arm64, x64); an x86_64
            // emulator build needs this block removed (docs/MOBILE.md).
            ndk {
                abiFilters.clear()
                abiFilters += listOf("arm64-v8a", "armeabi-v7a")
            }
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // FileProvider (invoice photo, AndroidManifest.xml) is used by our own
    // MainActivity code: declared explicitly instead of relying on the
    // transitive copy. Same version the graph already resolves (docs/MOBILE.md).
    implementation("androidx.core:core:1.17.0")
}
