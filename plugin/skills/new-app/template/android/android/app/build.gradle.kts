import java.net.URI

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

android {
    namespace = "__ID__"
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    defaultConfig {
        applicationId = "__ID__"
        minSdk = 26
        targetSdk = 37
        versionCode = 1
        versionName = "1.0"
        // run.sh can change it.
        val server = providers.gradleProperty("server").getOrElse("http://localhost:__PORT__/")
        buildConfigField("String", "SERVER", "\"$server\"")
        // For links to the server, in the manifest.
        val link = URI(server)
        manifestPlaceholders += mapOf("linkScheme" to link.scheme, "linkHost" to link.host)
    }
    buildFeatures { buildConfig = true }
}

dependencies {
    implementation(libs.hyper.native)
    implementation(libs.activity.compose)
}
