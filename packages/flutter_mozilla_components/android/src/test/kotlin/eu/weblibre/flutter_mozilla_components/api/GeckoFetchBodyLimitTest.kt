package eu.weblibre.flutter_mozilla_components.api

import java.io.ByteArrayInputStream
import java.io.IOException
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import org.junit.Test

/** #739, step 3: a body over the caller's limit is never read whole. */
class GeckoFetchBodyLimitTest {
    private fun stream(size: Int) = ByteArrayInputStream(ByteArray(size) { it.toByte() })

    @Test
    fun aBodyUpToTheLimitIsReadWhole() {
        assertEquals(1024, stream(1024).readAtMost(1024).size)
        assertEquals(0, stream(0).readAtMost(1024).size)
    }

    @Test
    fun aLargerBodyFails() {
        assertFailsWith<IOException> { stream(1025).readAtMost(1024) }
        assertFailsWith<IOException> { stream(100_000).readAtMost(1024) }
    }

    @Test
    fun noLimitReadsAnySize() {
        assertEquals(100_000, stream(100_000).readAtMost(null).size)
    }
}
