pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode = RepositoriesMode.FAIL_ON_PROJECT_REPOS
    repositories {
        google()
        // hyper_native is not on Maven Central yet.
        exclusiveContent {
            forRepository { maven("__MAVEN__") }
            filter { includeModule("io.github.mtwichel", "hyper-native") }
        }
        mavenCentral()
    }
}

rootProject.name = "__SLUG__"
include(":app")
