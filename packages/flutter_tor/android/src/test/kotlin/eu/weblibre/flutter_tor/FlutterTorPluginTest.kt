package eu.weblibre.flutter_tor

import android.app.Application
import android.content.ComponentName
import android.os.Looper
import java.time.Duration
import kotlin.test.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class FlutterTorPluginTest {
    private val app: Application = RuntimeEnvironment.getApplication()

    /** As attached to an engine, without the Pigeon APIs, which need the native Tor library. */
    private val plugin = FlutterTorPlugin().also { plugin ->
        mapOf("context" to app, "logStreamHandler" to LogStreamHandler()).forEach { (name, value) ->
            FlutterTorPlugin::class.java.getDeclaredField(name).apply { isAccessible = true }.set(plugin, value)
        }
    }

    /** Robolectric lists a bind here too; only a start names the action. */
    private fun foregroundStarts() = generateSequence { shadowOf(app).nextStartedService }
        .filter { it.action == TorService.ACTION_START }
        .toList()

    /**
     * Stopping Tor stops the service, which disconnects the plugin. It started
     * the service again then: Tor stayed off, but its notification came back
     * and kept the app's process in the foreground.
     */
    @Test
    fun `stopping Tor does not bring its foreground service back`() {
        plugin.bindTorService(createIfNeeded = false)
        val connection = shadowOf(app).boundServiceConnections.single()

        connection.onServiceDisconnected(ComponentName(app, TorService::class.java))
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(1))

        assertEquals(emptyList(), foregroundStarts(), "nothing asked for Tor again")
        // Still waiting for the service, so a start from elsewhere is picked up.
        assertEquals(2, shadowOf(app).boundServiceConnections.size)
    }
}
