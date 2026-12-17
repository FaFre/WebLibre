/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

package eu.weblibre.flutter_mozilla_components.components

import android.content.Context
import java.io.IOException
import kotlin.test.assertEquals
import kotlinx.coroutines.runBlocking
import mozilla.components.browser.icons.IconRequest
import mozilla.components.concept.fetch.Client
import mozilla.components.concept.fetch.MutableHeaders
import mozilla.components.concept.fetch.Request
import mozilla.components.concept.fetch.Response
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** Which tabs' storage, and so which proxy route, the app's own requests name. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [28])
class TabContextClientTest {
    private val sent = mutableListOf<Request>()
    private val recording = object : Client() {
        override fun fetch(request: Request): Response {
            sent += request
            throw IOException("No network in tests")
        }
    }

    private fun Client.send(request: Request) {
        runCatching { fetch(request) }
    }

    @Test
    fun `a request takes the storage the context names when it is sent`() {
        var context = TabContext("container-work", private = false)
        val client = TabContextClient(recording) { context }

        client.send(Request("https://example.org/a"))
        context = TabContext("container-work", private = true)
        client.send(Request("https://example.org/b"))
        context = TabContext.NORMAL
        client.send(Request("https://example.org/c", private = true))

        assertEquals(
            listOf("container-work" to false, "container-work" to true, null to false),
            sent.map { it.contextId to it.private },
        )
    }

    @Test
    fun `everything else of the request survives`() {
        val request = Request(
            "https://example.org/a",
            headers = MutableHeaders("Accept" to "image/*"),
            cookiePolicy = Request.CookiePolicy.OMIT,
            useCaches = false,
            referrerUrl = "https://example.org/",
            conservative = true,
        )

        TabContextClient(recording) { TabContext.NORMAL }.send(request)

        val actual = sent.single()
        assertEquals(request, actual)
        assertEquals("https://example.org/", actual.referrerUrl)
        assertEquals(true, actual.conservative)
    }

    // A normal tab's notification icon: AC omits cookies for a private request
    // only, and GeckoView 162 gives that the private tabs' proxy route.
    @Test
    fun `a site notification's icon is requested without cookies on the normal tabs' route`() {
        val context: Context = RuntimeEnvironment.getApplication()
        val icons = appBrowserIcons(context, TabContextClient(recording) { TabContext.NORMAL })

        runBlocking {
            icons.loadIcon(
                IconRequest(
                    url = "https://example.org",
                    resources = listOf(
                        IconRequest.Resource(
                            "https://example.org/icon.png",
                            IconRequest.Resource.Type.MANIFEST_ICON,
                        ),
                    ),
                    isPrivate = true,
                ),
            ).await()
        }

        val request = sent.single()
        assertEquals(false, request.private)
        assertEquals(Request.CookiePolicy.OMIT, request.cookiePolicy)
    }
}
