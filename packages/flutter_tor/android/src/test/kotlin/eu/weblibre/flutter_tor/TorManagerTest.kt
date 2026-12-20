package eu.weblibre.flutter_tor

import android.app.Application
import eu.weblibre.flutter_tor.generated.TorConfiguration
import eu.weblibre.flutter_tor.generated.TransportType as PigeonTransportType
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.PipedInputStream
import java.io.PipedOutputStream
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.concurrent.thread
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking
import net.freehaven.tor.control.TorControlConnection
import net.freehaven.tor.control.TorControlError
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/**
 * Tor once it is loaded: the native library cannot run here, so a [FakeTor] answers on the
 * control port instead.
 */
@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, sdk = [28])
class TorManagerTest {
    private val app: Application = RuntimeEnvironment.getApplication()
    private val tor = FakeTor()
    private val manager = TorManager(app, LogStreamHandler()).also {
        it.controlConnection = tor.connection
    }

    private fun config(exitCountry: String? = null) = TorConfiguration(
        transport = PigeonTransportType.NONE,
        bridgeLines = emptyList(),
        exitNodeCountries = exitCountry,
    )

    private fun awaitProgress(progress: Long) {
        val deadline = System.nanoTime() + 10_000_000_000
        while (manager.getStatus().bootstrapProgress != progress && System.nanoTime() < deadline) {
            Thread.sleep(20)
        }
        assertEquals(progress, manager.getStatus().bootstrapProgress)
    }

    /** Ending Tor inside the app's process crashed the app in about one stop of four. */
    @Test
    fun `stopping switches the network off and keeps Tor loaded`() = runBlocking {
        manager.start(config())

        manager.stop()

        assertEquals("1", tor.settings["DisableNetwork"])
        assertNotNull(manager.controlConnection, "Tor stays loaded")
        assertTrue(tor.commands.none { it.startsWith("SIGNAL SHUTDOWN") })
        val status = manager.getStatus()
        assertEquals(false, status.isRunning)
        assertEquals(0, status.bootstrapProgress)
        assertNull(status.socksPort)
    }

    /** Off and on is how a changed country or bridge is applied, so it must reach a kept Tor. */
    @Test
    fun `starting again sends the current settings before the network is on`() = runBlocking {
        manager.start(config(exitCountry = "de"))
        manager.stop()
        tor.commands.clear()

        val port = manager.start(config(exitCountry = "ch"))

        assertEquals(FakeTor.SOCKS_PORT, port)
        val sent = tor.commands.toList()
        val settings = sent.single { it.startsWith("+LOADCONF") }
        assertTrue("ExitNodes {CH}" in settings, settings)
        assertTrue("DisableNetwork 1" in settings, "the settings themselves must not switch it on")
        assertTrue(sent.indexOf(settings) < sent.indexOf("SETCONF DisableNetwork=\"0\""))
        assertNull(shadowOf(app).nextStartedService, "nothing is loaded a second time")
    }

    /**
     * Offline, Tor waits longer and longer between its attempts to download the relay list. Off
     * and on kept that schedule: half an hour without a network, then minutes without a try.
     */
    @Test
    fun `starting again tries at once, with the settings just sent`() = runBlocking {
        manager.start(config())
        manager.stop()
        tor.commands.clear()

        manager.start(config(exitCountry = "ch"))

        val sent = tor.commands.toList()
        val settings = sent.single { it.startsWith("+LOADCONF") }
        assertTrue("__ReloadTorrcOnSIGHUP 0" in settings, "else the reload brings back the first torrc")
        assertEquals(sent.indexOf(settings) + 1, sent.indexOf("SIGNAL RELOAD"))
        assertTrue(sent.indexOf("SIGNAL RELOAD") < sent.indexOf("SETCONF SocksPort=\"auto\""))
        assertTrue(sent.indexOf("SIGNAL RELOAD") < sent.indexOf("SETCONF DisableNetwork=\"0\""))
    }

    /** Tor falls asleep after ten minutes without use, and does not connect by itself then. */
    @Test
    fun `starting wakes a Tor that fell asleep while it was off`() = runBlocking {
        manager.start(config())

        assertTrue(tor.commands.indexOf("SIGNAL ACTIVE") > tor.commands.indexOf("SETCONF DisableNetwork=\"0\""))
    }

    /** Tor keeps the 100 % of the last time while it has no circuit yet. */
    @Test
    fun `is connected only once Tor has a circuit`() = runBlocking {
        tor.circuitEstablished = false
        manager.start(config())
        awaitProgress(99)

        tor.circuitEstablished = true
        awaitProgress(100)
    }

    @Test
    fun `settings Tor refuses leave its network off and can be tried again`() = runBlocking {
        tor.refused = "+LOADCONF"
        assertFailsWith<TorControlError> { manager.start(config()) }

        assertEquals(false, manager.getStatus().isRunning)
        assertEquals("1", tor.settings["DisableNetwork"])

        tor.refused = null
        assertEquals(FakeTor.SOCKS_PORT, manager.start(config()))
    }

    @Test
    fun `a start that fails with the network on switches it off again`() = runBlocking {
        tor.refused = "SIGNAL ACTIVE"

        assertFailsWith<TorControlError> { manager.start(config()) }

        assertNotNull(manager.controlConnection, "Tor stays loaded")
        assertEquals("1", tor.settings["DisableNetwork"])
        assertEquals(false, manager.getStatus().isRunning)
    }

    /** Only then is Tor ended: nothing else is sure to stop its traffic. */
    @Test
    fun `a Tor that does not take the command is let go`() = runBlocking {
        manager.start(config())
        // Nothing asks Tor anything any more: see hangUp.
        awaitProgress(100)
        tor.hangUp()

        manager.stop()

        assertNull(manager.controlConnection)
        assertEquals(false, manager.getStatus().isRunning)
    }
}

/** Answers the control port commands [TorManager] uses, and remembers them. */
private class FakeTor {
    val commands = CopyOnWriteArrayList<String>()
    val settings = mutableMapOf("DisableNetwork" to "1")

    @Volatile
    var circuitEstablished = true

    /** The command to answer with an error. */
    @Volatile
    var refused: String? = null

    private val toTor = PipedOutputStream()
    private val fromTor = PipedInputStream()
    private val replies = PipedOutputStream(fromTor)

    val connection = TorControlConnection(fromTor, toTor)
    private val connectionReader = connection.launchThread(true)

    init {
        val input = BufferedReader(InputStreamReader(PipedInputStream(toTor)))
        thread(isDaemon = true, name = "FakeTor") {
            while (true) {
                val line = input.readLine() ?: break
                val body = if (line.startsWith("+")) input.lineSequence().takeWhile { it != "." }.toList() else emptyList()
                commands += (listOf(line) + body).joinToString("\n")
                reply(line, body)
            }
        }
    }

    private fun reply(line: String, body: List<String>) {
        val text = when {
            refused?.let(line::startsWith) == true -> "552 Refused"
            line.startsWith("SETCONF ") -> {
                val (key, value) = line.removePrefix("SETCONF ").split("=", limit = 2)
                settings[key] = value.trim('"')
                "250 OK"
            }
            line.startsWith("+LOADCONF") -> {
                settings.clear()
                body.forEach { settings[it.substringBefore(' ')] = it.substringAfter(' ') }
                "250 OK"
            }
            line == "GETINFO net/listeners/socks" -> {
                val open = settings["DisableNetwork"] == "0"
                "250-net/listeners/socks=${if (open) "\"127.0.0.1:$SOCKS_PORT\"" else ""}\r\n250 OK"
            }
            line == "GETINFO status/bootstrap-phase" ->
                "250-status/bootstrap-phase=NOTICE BOOTSTRAP PROGRESS=100 TAG=done SUMMARY=\"Done\"\r\n250 OK"
            line == "GETINFO status/circuit-established" ->
                "250-status/circuit-established=${if (circuitEstablished) 1 else 0}\r\n250 OK"
            else -> "250 OK"
        }
        replies.write("$text\r\n".toByteArray())
        replies.flush()
    }

    /** Returns once [connection] has noticed: a command sent in between waits forever. */
    fun hangUp() {
        replies.close()
        connectionReader.join()
    }

    companion object {
        const val SOCKS_PORT = 43251
    }
}
