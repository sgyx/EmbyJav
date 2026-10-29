// EmbyJav 的 Quest 试验播放器：独立的安卓工程，不和 Flutter 客户端（client/android）编在一起。
// 原因：Meta Spatial SDK 的示例用 AGP 8 + Kotlin 2.1，客户端是 AGP 9.1 + Kotlin 2.4，合在一个工程里很可能编不过
// （docs/client/quest_players.md「推荐路线 ① 怎么接」）。版本照抄官方 MediaPlayerSample（Spatial SDK 0.14.0）。
pluginManagement {
  repositories {
    mavenCentral()
    google()
    gradlePluginPortal()
  }
}

dependencyResolutionManagement {
  repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
  repositories {
    mavenCentral()
    google()
  }
}

rootProject.name = "EmbyJavVrPlayer"

include(":app")
