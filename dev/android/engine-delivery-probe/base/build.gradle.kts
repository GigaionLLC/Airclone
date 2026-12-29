plugins { id("com.android.application") }

android {
    namespace = "com.gigaionllc.engineprobe"
    compileSdk = 36
    defaultConfig {
        applicationId = "com.gigaionllc.engineprobe"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "1"
    }
    dynamicFeatures += setOf(":engine1735")
    packaging.jniLibs.useLegacyPackaging = true
    buildTypes {
        // Minified, to measure what the Play library adds to a release. Debug key.
        release {
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

dependencies {
    implementation("com.google.android.play:feature-delivery:2.1.0")
}
