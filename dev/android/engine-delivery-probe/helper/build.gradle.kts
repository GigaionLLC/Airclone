plugins { id("com.android.application") }

android {
    namespace = "com.gigaionllc.engineprobe.helper"
    compileSdk = 36
    defaultConfig {
        applicationId = "com.gigaionllc.engineprobe.helper"
        minSdk = 26
        targetSdk = 36
        versionCode = 1
        versionName = "1"
    }
    packaging {
        jniLibs {
            useLegacyPackaging = true
            keepDebugSymbols += "**/librclone_v1735.so"
        }
    }
}
