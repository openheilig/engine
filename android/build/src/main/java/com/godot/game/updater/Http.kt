package com.godot.game.updater

import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/**
 * Updater HTTP: system TLS only, the fixed User-Agent on every request, no redirects
 * (including same-origin), no cookies or credentials, bounded bodies.
 * The standard flow restarts downloads from zero; no Range requests.
 */
internal object Http {
	const val ORIGIN = "https://apk.rlinev.ru"
	const val USER_AGENT = "ApkUpdate/1.0 (Android)"
	private const val MAX_METADATA_BYTES = 128 * 1024
	private const val MAX_APK_BYTES = 536_870_912L

	private fun open(path: String): HttpURLConnection {
		val connection = URL(ORIGIN + path).openConnection() as HttpURLConnection
		connection.connectTimeout = 15000
		connection.readTimeout = 60000
		connection.instanceFollowRedirects = false
		connection.setRequestProperty("User-Agent", USER_AGENT)
		// Transparent gzip clears Content-Length and yields decompressed bytes;
		// the transfer must hash exactly the stored artifact bytes.
		connection.setRequestProperty("Accept-Encoding", "identity")
		return connection
	}

	/** Fails closed on any encoding the server applied despite the identity request. */
	private fun requireIdentity(connection: HttpURLConnection) {
		val encoding = connection.contentEncoding
		if (encoding != null && !encoding.equals("identity", ignoreCase = true))
			throw IOException("compressed responses are not acceptable")
	}

	/** Bounded latest-metadata fetch. Throws HttpException for any non-200 response. */
	fun fetchLatest(appId: String, query: String): String {
		val connection = open("/v1/apps/$appId/latest?$query")
		try {
			val code = connection.responseCode
			if (code != 200) {
				// 3xx is a rejected redirect; 404/409/etc. are surfaced as safe check failures.
				throw HttpException(code, "metadata request failed (HTTP $code)")
			}
			requireIdentity(connection)
			// Hard-bounded read; an oversized metadata body is rejected without buffering it.
			connection.inputStream.use { input ->
				val head = ByteArray(MAX_METADATA_BYTES + 1)
				var total = 0
				while (total <= MAX_METADATA_BYTES) {
					val n = input.read(head, total, head.size - total)
					if (n < 0) return String(head, 0, total, Charsets.UTF_8)
					total += n
				}
				throw IOException("metadata response too large")
			}
		} finally {
			connection.disconnect()
		}
	}

	/**
	 * Full immutable APK download with streaming SHA-256 and byte enforcement.
	 * Requires a fresh 200; rejects unexpected 206, wrong Content-Length and encodings.
	 */
	fun downloadApk(
		release: Release,
		destination: File,
		onProgress: (Long) -> Unit,
		isCancelled: () -> Boolean,
	) {
		val connection = open(release.apkPath)
		try {
			if (connection.responseCode != 200)
				throw IOException("download failed (HTTP ${connection.responseCode})")
			requireIdentity(connection)
			val contentLength = connection.contentLengthLong
			if (contentLength >= 0 && contentLength != release.size)
				throw IOException("download size does not match metadata")
			val digest = MessageDigest.getInstance("SHA-256")
			destination.outputStream().use { output ->
				val input = connection.inputStream
				val buffer = ByteArray(64 * 1024)
				var total = 0L
				while (true) {
					if (isCancelled()) throw IOException("cancelled")
					val n = input.read(buffer)
					if (n < 0) break
					total += n
					if (total > release.size || total > MAX_APK_BYTES)
						throw IOException("download exceeds metadata size")
					digest.update(buffer, 0, n)
					output.write(buffer, 0, n)
					onProgress(total)
				}
				if (total != release.size) throw IOException("download ended early")
				if (!digest.digest().joinToString("") { "%02x".format(it) }.equals(release.sha256))
					throw IOException("download checksum mismatch")
				output.flush()
				output.fd.sync()
			}
		} finally {
			connection.disconnect()
		}
	}
}
