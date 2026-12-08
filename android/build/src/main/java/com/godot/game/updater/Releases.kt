package com.godot.game.updater

import org.json.JSONObject

/**
 * Frozen release metadata parsed from the server's `latest` response.
 * The server contract is OpenAPI 2.0.0 for org.openheilig.game; standalone APK only.
 */
internal class Release(
	val versionCode: Long,
	val versionName: String,
	val minSdk: Int,
	val size: Long,
	val sha256: String,
	val apkPath: String,
	val releaseNotes: String,
	val releaseNotesByLocale: Map<String, String>,
)

internal class HttpException(val code: Int, message: String) : Exception(message)

internal object Releases {
	private const val MAX_NOTES_BYTES = 12000
	private const val MAX_LOCALE_ENTRIES = 20
	private const val MAX_ARTIFACTS = 16
	private val SHA256 = Regex("^[0-9a-f]{64}$")
	private val LOCALE_KEY = Regex("^[A-Za-z]{2,8}(-[A-Za-z0-9]{1,8})*$")
	private val APP_ID = Regex("^[A-Za-z][A-Za-z0-9_]*(\\.[A-Za-z][A-Za-z0-9_]*)+$")

	fun expectedApkPath(appId: String, versionCode: Long) =
		"/v1/apps/$appId/releases/$versionCode/apk"

	/** Strict decode of the latest response; throws on any invalid known field. */
	fun parse(text: String, appId: String, installedVersion: Long, sdk: Int): Release {
		val o = JSONObject(text)
		if (o.getString("applicationId") != appId) throw IllegalArgumentException("server returned a different application")
		val versionCode = o.getLong("versionCode")
		if (versionCode < 1 || versionCode > 2_100_000_000L) throw IllegalArgumentException("invalid versionCode")
		if (versionCode <= installedVersion) throw IllegalArgumentException("not newer than the installed version")
		if (o.getString("packageType") != "apk") throw IllegalArgumentException("unsupported packageType")
		val versionName = o.getString("versionName")
		if (versionName.isEmpty() || versionName.toByteArray(Charsets.UTF_8).size > 100)
			throw IllegalArgumentException("invalid versionName")
		val minSdk = o.getInt("minSdk")
		if (minSdk < 1 || minSdk > 10000 || minSdk > sdk) throw IllegalArgumentException("requires Android API $minSdk")
		val size = o.getLong("size")
		if (size < 1 || size > 536_870_912L) throw IllegalArgumentException("invalid size")
		val sha256 = o.getString("sha256")
		if (!SHA256.matches(sha256)) throw IllegalArgumentException("invalid sha256")
		val apkPath = o.getString("apkPath")
		val bound = boundArtifactPath(o, appId, versionCode, size, sha256, minSdk)
		// Legacy servers name the unambiguous primary path; a server-selected variant
		// instead carries the artifact-scoped path bound to exactly one matching entry.
		if (apkPath != expectedApkPath(appId, versionCode) && apkPath != bound)
			throw IllegalArgumentException("unexpected apkPath")
		val notes = o.getString("releaseNotes")
		val map = o.optJSONObject("releaseNotesByLocale")?.let(::parseLocaleMap) ?: emptyMap()
		var notesBytes = notes.toByteArray(Charsets.UTF_8).size
		for (value in map.values) notesBytes += value.toByteArray(Charsets.UTF_8).size
		if (notesBytes > MAX_NOTES_BYTES) throw IllegalArgumentException("release notes too large")
		return Release(versionCode, versionName, minSdk, size, sha256, apkPath, notes, map)
	}

	/**
	 * Path of the single `artifacts` entry matching the selected size/hash/minSdk,
	 * or null when the server sent no artifacts list.
	 */
	private fun boundArtifactPath(
		o: JSONObject,
		appId: String,
		versionCode: Long,
		size: Long,
		sha256: String,
		minSdk: Int,
	): String? {
		if (!o.has("artifacts")) return null
		val array = o.getJSONArray("artifacts")
		if (array.length() < 1 || array.length() > MAX_ARTIFACTS)
			throw IllegalArgumentException("invalid artifacts")
		val matches = ArrayList<String>(1)
		for (i in 0 until array.length()) {
			val entry = array.getJSONObject(i)
			if (entry.getString("packageType") != "apk") continue
			val id = entry.getString("id")
			if (!SHA256.matches(id)) throw IllegalArgumentException("invalid artifact id")
			val entryPath = entry.getString("apkPath")
			if (!Regex("^/v1/apps/\\Q$appId\\E/releases/$versionCode(/artifacts/$id)?/apk$").matches(entryPath))
				throw IllegalArgumentException("artifact apkPath does not match the release")
			if (entry.getLong("size") != size || entry.getString("sha256") != sha256) continue
			if (entry.getInt("minSdk") != minSdk)
				throw IllegalArgumentException("artifact minSdk does not match the release")
			matches.add(entryPath)
		}
		if (matches.size != 1) throw IllegalArgumentException("the selected artifact is ambiguous")
		return matches[0]
	}

	private fun parseLocaleMap(o: JSONObject): Map<String, String> {
		if (o.length() > MAX_LOCALE_ENTRIES) throw IllegalArgumentException("too many note translations")
		val map = HashMap<String, String>(o.length())
		for (key in o.keys()) {
			if (key.toByteArray(Charsets.UTF_8).size > 63 || !LOCALE_KEY.matches(key))
				throw IllegalArgumentException("invalid note language tag")
			if (map.containsKey(key.lowercase())) throw IllegalArgumentException("duplicate note language tag")
			val value = o.opt(key)
			if (value !is String) throw IllegalArgumentException("note translation must be text")
			map[key.lowercase()] = value
		}
		return map
	}

	/**
	 * Plain-text notes for the ordered preference tags: complete tag case-insensitively,
	 * then its base language, then the unchanged fallback. Empty present text wins over
	 * fallback. The app has no explicit language setting, so callers pass device tags.
	 */
	fun selectNotes(release: Release, tags: List<String>): String {
		for (tag in tags) {
			val exact = release.releaseNotesByLocale[tag.lowercase()]
			if (exact != null) return exact
		}
		for (tag in tags) {
			val base = tag.substringBefore('-').lowercase()
			if (base.isNotEmpty() && base != tag.lowercase()) {
				val entry = release.releaseNotesByLocale[base]
				if (entry != null) return entry
			}
		}
		return release.releaseNotes
	}

	fun validAppId(appId: String) = appId.length <= 255 && APP_ID.matches(appId)
}
