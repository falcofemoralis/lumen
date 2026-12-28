plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.falcofemoralis.lumen"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Of the React Native app this one replaces: installs over it and keeps its data.
        applicationId = "com.falcofemoralis.lumen"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // From pubspec.yaml, the same for every ABI (see gradle.properties).
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // searchable.xml cannot use a manifest placeholder; must match TvSearchProvider's.
        resValue("string", "search_authority", "$applicationId.search")
    }

    buildFeatures {
        resValues = true
    }

    buildTypes {
        release {
            // For trying it out. What is published gets the real key from
            // `npm run sign` (scripts/sign.mjs).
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

// The player. Playback was first matched to react-native-video 7, which builds with 1.11.0.
val media3Version = "1.11.2"

dependencies {
    implementation("androidx.media3:media3-exoplayer:$media3Version")
    implementation("androidx.media3:media3-exoplayer-hls:$media3Version")
    implementation("androidx.media3:media3-ui:$media3Version")
    implementation("androidx.media3:media3-session:$media3Version")
    // The home screen channels of Android TV.
    implementation("androidx.tvprovider:tvprovider:1.0.0")
}
