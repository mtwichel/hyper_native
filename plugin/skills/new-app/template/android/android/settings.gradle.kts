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
            filter { includeGroup("io.github.mtwichel") }
        }
        mavenCentral()
    }
}

rootProject.name = "__SLUG__"
include(":app")
