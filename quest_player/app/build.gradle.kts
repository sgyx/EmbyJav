plugins {
  alias(libs.plugins.android.application)
  alias(libs.plugins.jetbrains.kotlin.android)
  alias(libs.plugins.jetbrains.kotlin.plugin.compose)
}

android {
  namespace = "com.localemby.vrplayer"
  compileSdk = 34

  defaultConfig {
    applicationId = "com.localemby.vrplayer"
    // Horizon OS 是 Android 14（API 34）；这个 App 只在 Quest 上用
    minSdk = 34
    targetSdk = 34
    versionCode = 1
    versionName = "0.1"
    // Quest 3 只有 arm64，其他架构的原生库不打进来（包从 80 MB 降下来）
    ndk { abiFilters += "arm64-v8a" }
  }

  buildTypes {
    release {
      isMinifyEnabled = false
      // 试验版：用调试签名，`adb install` 就能装。正式做时再接 _secrets 里的发布签名
      signingConfig = signingConfigs.getByName("debug")
    }
  }
  buildFeatures { compose = true }
  packaging { resources.excludes.add("META-INF/LICENSE") }
  compileOptions {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
  }
  kotlinOptions { jvmTarget = "17" }
  lint {
    abortOnError = false
    checkReleaseBuilds = false
  }
}

dependencies {
  implementation(libs.androidx.core.ktx)
  implementation(libs.meta.spatial.sdk.base)
  implementation(libs.meta.spatial.sdk.compose)
  implementation(libs.meta.spatial.sdk.toolkit)
  implementation(libs.meta.spatial.sdk.vr)
  implementation(libs.androidx.activity.compose)
  implementation(platform(libs.androidx.compose.bom))
  implementation(libs.androidx.ui)
  implementation(libs.androidx.compose.material)
  implementation(libs.media3.exoplayer)
}
