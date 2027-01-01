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
        mavenCentral()
    }
}

rootProject.name = "hyper_native"

include(":hyper", ":map", ":coffee")
project(":map").projectDir = file("../map/android")
project(":coffee").projectDir = file("../examples/coffee/android")
