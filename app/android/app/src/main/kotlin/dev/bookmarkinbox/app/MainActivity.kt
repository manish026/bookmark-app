package dev.bookmarkinbox.app

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Shares that arrived before Dart asked for them (cold start) or before a listener attached,
    // in arrival order.
    private val shares = ShareQueue()
    private var launchIntentQueued = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (!launchIntentQueued) {
            launchIntentQueued = true
            shareUrlFrom(intent)?.let(shares::add)
        }

        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialShare" -> result.success(shares.takeInitial())
                else -> result.notImplemented()
            }
        }
        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    if (events != null) shares.attach { url -> events.success(url) }
                }

                override fun onCancel(arguments: Any?) {
                    shares.detach()
                }
            },
        )
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        shareUrlFrom(intent)?.let(shares::add)
    }

    private fun shareUrlFrom(intent: Intent?): String? {
        if (intent == null || intent.action != Intent.ACTION_SEND) return null
        // Re-launch from recents replays the old intent; do not deliver it twice.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        return ShareIntentParser.extractUrl(
            intent.getStringExtra(Intent.EXTRA_TEXT),
            intent.getStringExtra(Intent.EXTRA_SUBJECT),
        )
    }

    private companion object {
        const val METHOD_CHANNEL = "dev.bookmarkinbox.app/share"
        const val EVENT_CHANNEL = "dev.bookmarkinbox.app/share/events"
    }
}
