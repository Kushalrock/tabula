package site.agrkushal.tabula

import android.content.Intent
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * FlutterFragmentActivity (not FlutterActivity) because the local_auth plugin needs a
 * FragmentActivity for the biometric prompt.
 */
class MainActivity : FlutterFragmentActivity() {
    private var native: NativeChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        native = NativeChannel(this, flutterEngine.dartExecutor.binaryMessenger).also {
            it.setLaunchAction(takeAction(intent))
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val action = takeAction(intent) ?: return
        native?.sendAction(action)
    }

    /**
     * Reads and removes the `tabula_action` extra so it is handled once. A sync link
     * (https://…/s#…, tabula://s#…) becomes the action `link:<url>`.
     */
    private fun takeAction(intent: Intent?): String? {
        if (intent?.action == Intent.ACTION_VIEW && intent.dataString != null) {
            val url = intent.dataString!!
            intent.data = null
            return "link:$url"
        }
        val action = intent?.getStringExtra(Launch.EXTRA_ACTION) ?: return null
        intent.removeExtra(Launch.EXTRA_ACTION)
        return action
    }

    @Deprecated("Deprecated in Java")
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        native?.onPermissionResult(requestCode)
    }

    override fun onPause() {
        // Never keep acting as a card or reading tags from the background.
        native?.stopNfc()
        super.onPause()
    }

    override fun onDestroy() {
        native?.dispose()
        native = null
        super.onDestroy()
    }
}
