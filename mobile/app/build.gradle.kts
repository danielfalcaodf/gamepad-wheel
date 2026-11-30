plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

android {
    namespace = "io.github.danielfalcaodf.gamepadwheel"
    compileSdk = 37

    defaultConfig {
        applicationId = "io.github.danielfalcaodf.gamepadwheel"
        minSdk = 26
        targetSdk = 37
        versionCode = 1
        versionName = "0.1.0"
    }

    buildFeatures {
        compose = true
    }

    lint {
        warningsAsErrors = true
        // lifecycle-runtime ships lint checks built for another lint version; not ours to fix.
        disable += "ObsoleteLintCustomCheck"
        // "A newer version is available" turns into an error with warningsAsErrors, so CI
        // would break whenever Gradle, AGP or a library ships a release. Bump versions on purpose instead.
        disable += setOf("AndroidGradlePluginVersion", "GradleDependency", "NewerVersionAvailable")
    }
}

dependencies {
    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.compose.material3)
    implementation(libs.androidx.compose.ui.tooling.preview)
    implementation(libs.androidx.activity.compose)
    debugImplementation(libs.androidx.compose.ui.tooling)
    testImplementation(libs.junit)
}

// TokensTest compares Tokens.kt with this file, so a change to it must rerun the tests.
tasks.withType<Test>().configureEach {
    inputs.file(rootProject.file("../docs/design/tokens.json"))
}
