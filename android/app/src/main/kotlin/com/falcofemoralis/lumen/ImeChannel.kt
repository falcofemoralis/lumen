package com.falcofemoralis.lumen

import android.os.Build
import android.view.View
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsAnimationCompat
import androidx.core.view.WindowInsetsCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Tells Dart when the on-screen keyboard is shown or hidden (`lumen/ime`, method
 * `visibility` with a bool).
 *
 * TV keyboards float over the app and report no size, so Flutter's view insets never
 * change and Dart cannot tell that Back closed the keyboard. Their visibility is still
 * tracked by the system on Android 11+, which is what this reads. Older versions send
 * nothing; Dart has a fallback for them (see TvTextField).
 *
 * `isShown` answers what it is right now, null when that is not known.
 */
object ImeChannel {
  fun register(messenger: BinaryMessenger, root: View) {
    val channel = MethodChannel(messenger, "lumen/ime")
    val isKnown = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R

    fun isShown(): Boolean? =
      if (isKnown) ViewCompat.getRootWindowInsets(root)?.isVisible(WindowInsetsCompat.Type.ime()) else null

    channel.setMethodCallHandler { call, result ->
      if (call.method == "isShown") result.success(isShown()) else result.notImplemented()
    }
    if (!isKnown) return
    var visible: Boolean? = null

    fun report() {
      val now = isShown() ?: return
      if (now == visible) return
      visible = now
      channel.invokeMethod("visibility", now)
    }

    // Continue on subtree: the Flutter view below keeps getting its own callbacks.
    ViewCompat.setWindowInsetsAnimationCallback(
      root,
      object : WindowInsetsAnimationCompat.Callback(DISPATCH_MODE_CONTINUE_ON_SUBTREE) {
        override fun onProgress(
          insets: WindowInsetsCompat,
          runningAnimations: MutableList<WindowInsetsAnimationCompat>,
        ): WindowInsetsCompat = insets

        override fun onEnd(animation: WindowInsetsAnimationCompat) {
          if (animation.typeMask and WindowInsetsCompat.Type.ime() != 0) report()
        }
      },
    )
  }
}
