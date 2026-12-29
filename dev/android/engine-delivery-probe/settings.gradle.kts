pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
}
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories { google(); mavenCentral() }
}
plugins {
    id("com.android.application") version "8.11.1" apply false
    id("com.android.dynamic-feature") version "8.11.1" apply false
}
rootProject.name = "engine-delivery-probe"
include(":base", ":engine1735", ":helper", ":baseline")
