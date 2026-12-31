plugins {
    alias(libs.plugins.android.library)
    alias(libs.plugins.kotlin.compose)
    `maven-publish`
}

// The group is one that Maven Central accepts from this GitHub account.
group = "io.github.mtwichel"
version = providers.gradleProperty("hyper.version").get()

android {
    namespace = "dev.hypernative"
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    defaultConfig { minSdk = 26 }
    // Some tests draw the real views.
    testOptions { unitTests { isIncludeAndroidResources = true } }
    publishing { singleVariant("release") { withSourcesJar() } }
}

dependencies {
    api(libs.material3)
    implementation(libs.activity.compose)
    implementation(libs.lifecycle.viewmodel.compose)
    implementation(libs.material.icons.core)
    implementation(libs.navigation3.ui)
    testImplementation(libs.junit)
    // Android has its own, which unit tests on a computer lack.
    testImplementation(libs.json)
    testImplementation(libs.robolectric)
    testImplementation(libs.compose.ui.test)
    // The activity that those views are in. Not in what is published.
    debugImplementation(libs.compose.ui.test.manifest)
}

publishing {
    publications {
        register<MavenPublication>("release") {
            artifactId = "hyper-native"
            afterEvaluate { from(components["release"]) }
            pom {
                name = "hyper_native"
                description = "Server-driven native apps, in the style of htmx"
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
