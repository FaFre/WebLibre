package eu.weblibre.flutter_mozilla_components.api

import eu.weblibre.flutter_mozilla_components.GlobalComponents
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoFetchApi
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoFetchCookiePolicy
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoFetchMethod
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoFetchRedircet
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoFetchRequest
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoFetchResponse
import eu.weblibre.flutter_mozilla_components.pigeons.GeckoHeader
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import mozilla.components.concept.fetch.MutableHeaders
import mozilla.components.concept.fetch.Request
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.TimeUnit

class GeckoFetchApiImpl : GeckoFetchApi {
    private val components by lazy {
        requireNotNull(GlobalComponents.components) { "Components not initialized" }
    }

    // On the IO dispatcher: Pigeon calls this on the main thread, and the
    // client's fetch blocks until the whole response is read.
    override suspend fun fetch(request: GeckoFetchRequest): GeckoFetchResponse =
        withContext(Dispatchers.IO) { fetchBlocking(request) }

    private fun fetchBlocking(request: GeckoFetchRequest): GeckoFetchResponse {
        val headers = MutableHeaders()
        for (header in request.headers) {
            headers.append(header.key, header.value)
        }

        val fetchRequest = Request(
            url = request.url,
            method = when (request.method) {
                GeckoFetchMethod.GET -> Request.Method.GET
                GeckoFetchMethod.HEAD -> Request.Method.HEAD
                GeckoFetchMethod.POST -> Request.Method.POST
                GeckoFetchMethod.PUT -> Request.Method.PUT
                GeckoFetchMethod.DELETE -> Request.Method.DELETE
                GeckoFetchMethod.CONNECT -> Request.Method.CONNECT
                GeckoFetchMethod.OPTIONS -> Request.Method.OPTIONS
                GeckoFetchMethod.TRACE -> Request.Method.TRACE
            },
            headers = headers,
            connectTimeout = if (request.connectTimeoutMillis != null) Pair(
                request.connectTimeoutMillis,
                TimeUnit.MILLISECONDS
            ) else null,
            readTimeout = if (request.readTimeoutMillis != null) Pair(
                request.readTimeoutMillis,
                TimeUnit.MILLISECONDS
            ) else null,
            body = if (request.body != null) Request.Body.fromString(request.body) else null,
            redirect = when (request.redirect) {
                GeckoFetchRedircet.FOLLOW -> Request.Redirect.FOLLOW
                GeckoFetchRedircet.MANUAL -> Request.Redirect.MANUAL
            },
            cookiePolicy = when (request.cookiePolicy) {
                GeckoFetchCookiePolicy.INCLUDE -> Request.CookiePolicy.INCLUDE
                GeckoFetchCookiePolicy.OMIT -> Request.CookiePolicy.OMIT
            },
            useCaches = request.useCaches,
            private = request.private,
            useOhttp = request.useOhttp,
            referrerUrl = request.referrerUrl,
            conservative = request.conservative
        )

        return components.core.client.fetch(fetchRequest).use { response ->
            GeckoFetchResponse(
                url = response.url,
                status = response.status.toLong(),
                body = response.body.useStream { stream ->
                    stream.readAtMost(request.maxBodyBytes?.toInt())
                },
                headers = response.headers.map { GeckoHeader(it.name, it.value) },
            )
        }
    }
}

/**
 * Reads the whole stream, or throws once it passes [maxBytes]: a body over the
 * caller's limit is never read whole into memory.
 */
internal fun InputStream.readAtMost(maxBytes: Int?): ByteArray {
    if (maxBytes == null) return readBytes()

    val out = ByteArrayOutputStream()
    val buffer = ByteArray(8 * 1024)
    while (true) {
        val read = read(buffer)
        if (read < 0) break
        if (out.size() + read > maxBytes) {
            throw IOException("Response body is larger than $maxBytes bytes")
        }
        out.write(buffer, 0, read)
    }
    return out.toByteArray()
}
