// One older rclone engine as a Play on-demand module. Only the Google Play
// bundle has these (AIRCLONE_PLAY_BUNDLE=true, see ../settings.gradle.kts);
// the APKs carry every engine inside them instead. The module is named after
// the engine's series, so an installed one stays installed across app updates
// for as long as the app offers that series.
plugins {
    id("com.android.dynamic-feature")
}

val series = project.name.removePrefix("engine")

android {
    namespace = "app.airclone.airclone.engine$series"
    compileSdk = 36

    defaultConfig {
        minSdk = 26
    }

    // The base has Flutter's "profile" build type, so a module needs it too.
    buildTypes {
        create("profile")
    }

    sourceSets.getByName("main") {
        manifest.srcFile(rootProject.file("engine_module/AndroidManifest.xml"))
        jniLibs.srcDir(rootProject.file("engines/$series"))
    }

    packaging.jniLibs {
        useLegacyPackaging = true
        keepDebugSymbols += "**/librclone_*.so"
    }
}

dependencies {
    implementation(project(":app"))
}
