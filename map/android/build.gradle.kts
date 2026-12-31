plugins {
    alias(libs.plugins.android.library)
    alias(libs.plugins.kotlin.compose)
    `maven-publish`
}

// The group is one that Maven Central accepts from this GitHub account.
group = "io.github.mtwichel"
version = providers.gradleProperty("hyper.version").get()

android {
    namespace = "dev.hypernative.map"
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    defaultConfig { minSdk = 26 }
    testOptions { unitTests.isIncludeAndroidResources = true }
    publishing { singleVariant("release") { withSourcesJar() } }
}

dependencies {
    api(project(":hyper"))
    implementation(libs.mapcompose)
    testImplementation(libs.junit)
    testImplementation(libs.robolectric)
    testImplementation(libs.compose.ui.test)
    testImplementation(libs.compose.ui.test.manifest)
}

publishing {
    publications {
        register<MavenPublication>("release") {
            artifactId = "hyper-native-map"
            afterEvaluate { from(components["release"]) }
            pom {
                name = "hyper_native_map"
                description = "A map with pins for the Android client of hyper_native"
                url = "https://github.com/mtwichel/hyper_native"
                licenses {
                    license {
                        name = "MIT"
                        url = "https://opensource.org/license/mit"
                    }
                }
            }
        }
    }
    // A folder that any web server can offer as a Maven repository.
    repositories {
        maven {
            name = "Dist"
            url = uri(rootDir.resolve("../dist/maven"))
        }
    }
}
