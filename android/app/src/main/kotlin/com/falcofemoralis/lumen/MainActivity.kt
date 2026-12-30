package com.falcofemoralis.lumen

import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.os.Build
import android.os.Bundle
import android.view.WindowManager.LayoutParams
import androidx.media3.common.util.UnstableApi
import com.falcofemoralis.lumen.downloads.DownloadsChannel
import com.falcofemoralis.lumen.player.PlayerChannel
import com.falcofemoralis.lumen.tv.TvChannelsChannel
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.android.TransparencyMode
import io.flutter.embedding.engine.FlutterEngine

@UnstableApi
class MainActivity : FlutterActivity() {
  private var player: PlayerChannel? = null
  private var speech: SpeechChannel? = null
  private var network: NetworkChannel? = null
  private var downloads: DownloadsChannel? = null
  private var launch: LaunchChannel? = null
  private var tvChannels: TvChannelsChannel? = null
  private var install: InstallChannel? = null
  private var documents: DocumentsChannel? = null
  private var detachBackground: (() -> Unit)? = null

  /**
   * Flutter draws into a transparent SurfaceView that sits on top of the window, so the
   * player's own SurfaceView (added under the Flutter view, see LumenPlayer) shows through
   * wherever the player screen paints nothing. Every other screen paints an opaque
   * background, so nothing changes for them.
   *
   * The render mode is set explicitly: FlutterActivity would pick a TextureView for a
   * transparent background, which composites every frame through the GPU.
   */
  override fun getBackgroundMode(): BackgroundMode = BackgroundMode.transparent

  override fun getRenderMode(): RenderMode = RenderMode.surface

  override fun getTransparencyMode(): TransparencyMode = TransparencyMode.transparent

  override fun getFlutterEngineFlags(): List<String> = super.getFlutterEngineFlags() + Renderer.engineFlags(this)

  override fun onFlutterUiDisplayed() {
    super.onFlutterUiDisplayed()
    Renderer.onFirstFrame(this)
  }

  override fun onCreate(savedInstanceState: Bundle?) {
    Renderer.onStarting(this)
    super.onCreate(savedInstanceState)
    // FlutterActivity clears the window background for a transparent mode; black instead,
    // so the window itself is opaque (nothing of the launcher can show through).
    window.setBackgroundDrawable(ColorDrawable(Color.BLACK))
    drawUnderCutout()
  }

  /**
   * Android 15 does this by itself. Before it, a window held sideways or without the status
   * bar ends at the camera, with a black strip beside the video.
   */
  private fun drawUnderCutout() {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return
    window.attributes = window.attributes.apply {
      layoutInDisplayCutoutMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
        LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
      } else {
        LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
      }
    }
  }

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    val messenger = flutterEngine.dartExecutor.binaryMessenger
    WebCookiesChannel.register(messenger, applicationContext)
    player = PlayerChannel.register(messenger, this)
    speech = SpeechChannel.register(messenger, this)
    ToastChannel.register(messenger, applicationContext)
    ImeChannel.register(messenger, window.decorView)
    LinkChannel.register(messenger, this)
    network = NetworkChannel.register(messenger, applicationContext)
    downloads = DownloadsChannel.register(messenger, this)
    launch = LaunchChannel.register(messenger, this)
    tvChannels = TvChannelsChannel.register(messenger, applicationContext, this)
    install = InstallChannel.register(messenger, this)
    documents = DocumentsChannel.register(messenger, this)
    Renderer.register(messenger, this)
    detachBackground = BackgroundDart.attach(messenger)
  }

  override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    launch?.onNewIntent(intent)
  }

  override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
    if (speech?.onActivityResult(requestCode, resultCode, data) == true) return
    if (tvChannels?.onActivityResult(requestCode, resultCode) == true) return
    if (install?.onActivityResult(requestCode) == true) return
    if (downloads?.onActivityResult(requestCode) == true) return
    if (documents?.onActivityResult(requestCode, resultCode, data) == true) return
    super.onActivityResult(requestCode, resultCode, data)
  }

  override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
    if (downloads?.onRequestPermissionsResult(requestCode) == true) return
    if (speech?.onRequestPermissionsResult(requestCode, grantResults) == true) return
    super.onRequestPermissionsResult(requestCode, permissions, grantResults)
  }

  override fun onStop() {
    super.onStop()
    Renderer.onSettled(this)
    documents?.onStop()
    speech?.onStop()
  }

  override fun onDestroy() {
    player?.dispose()
    player = null
    speech?.dispose()
    speech = null
    network?.dispose()
    network = null
    downloads?.dispose()
    downloads = null
    launch?.dispose()
    launch = null
    documents?.dispose()
    documents = null
    detachBackground?.invoke()
    detachBackground = null
    super.onDestroy()
  }
}
