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
    // One APK for each kind of processor, as they would be offered for download.
    splits {
        abi {
            isEnable = true
            reset()
            include("arm64-v8a", "armeabi-v7a", "x86_64")
            isUniversalApk = false
        }
    }
    buildTypes {
        release { signingConfig = signingConfigs.getByName("debug") }
    }
    packaging {
        jniLibs {
            useLegacyPackaging = true
            keepDebugSymbols += "**/librclone_v1735.so"
        }
    }
}
