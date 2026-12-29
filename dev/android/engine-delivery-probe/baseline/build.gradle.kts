plugins { id("com.android.application") }

android {
    namespace = "com.gigaionllc.engineprobe.baseline"
    compileSdk = 36
    defaultConfig {
        applicationId = "com.gigaionllc.engineprobe.baseline"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "1"
    }
    buildTypes {
        release {
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}
