package com.falcofemoralis.lumen

/**
 * Android TV has stubs in the place of the apps it comes without (a browser, a file picker):
 * they take the intent, show "no app can do this" and close. Starting one is no use, so it
 * must not count as an app. The package is `com.android.tv.frameworkpackagestubs` or, on many
 * real TVs, `com.google.android.tv.frameworkpackagestubs`.
 */
object SystemStubs {
  fun isStub(packageName: String): Boolean = packageName.endsWith(".frameworkpackagestubs")
}
