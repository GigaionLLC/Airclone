plugins { id("com.android.dynamic-feature") }

android {
    namespace = "com.gigaionllc.engineprobe.engine1735"
    compileSdk = 36
    defaultConfig { minSdk = 26 }
    packaging {
        jniLibs {
            useLegacyPackaging = true
            keepDebugSymbols += "**/librclone_v1735.so"
        }
    }
}

dependencies { implementation(project(":base")) }
