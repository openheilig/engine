package com.godot.game.updater

import android.app.UiModeManager
import android.content.Context
import android.content.res.Configuration
import android.os.Build
import android.util.Log

/**
 * One bounded metadata-check path shared by the manual action and the opt-in worker.
 * Builds the ordered device spec and validates + freezes the selected release.
 */
internal object Checks {
	private const val TAG = "OpenHeiligUpdater"

	class Outcome(val phase: String, val message: String, val release: Release?) {
		companion object {
			fun none(phase: String, message: String) = Outcome(phase, message, null)
		}
	}

	/** Ordered standalone-APK device query: platform, formats, sdk, abis. */
	fun deviceQuery(context: Context): String {
		val uiMode = context.getSystemService(UiModeManager::class.java).currentModeType
		val platform = when {
			uiMode == Configuration.UI_MODE_TYPE_TELEVISION -> "tv"
			context.resources.configuration.smallestScreenWidthDp >= 600 -> "tablet"
			else -> "phone"
		}
		val abis = Build.SUPPORTED_ABIS.distinct().joinToString(",")
		return "platform=$platform&formats=apk&sdk=${Build.VERSION.SDK_INT}&abis=$abis"
	}

	/** Preference-guarded metadata fetch; never downloads and never mutates UI on its own. */
	fun perform(context: Context, manual: Boolean, installedVersion: Long): Outcome {
		val appId = context.packageName
		if (!Releases.validAppId(appId)) return Outcome.none("failed", "unexpected application identity")
		return try {
			val json = Http.fetchLatest(appId, deviceQuery(context))
			val release = Releases.parse(json, appId, installedVersion, Build.VERSION.SDK_INT)
			Outcome("available", "Version ${release.versionName} is available.", release)
		} catch (e: HttpException) {
			when (e.code) {
				404 -> Outcome.none("norelease", "No published update is available.")
				403 -> Outcome.none("failed", "Update service rejected this app's configuration.")
				409 -> Outcome.none("failed", "The update service could not select a build for this device.")
				else -> Outcome.none("failed", "Update check failed (HTTP ${e.code}).")
			}
		} catch (e: IllegalArgumentException) {
			Log.w(TAG, "rejected update metadata: ${e.message}")
			if (e.message == "not newer than the installed version")
				Outcome.none("uptodate", "OpenHeilig is up to date.")
			else if (e.message?.startsWith("requires Android API") == true)
				Outcome.none("incompatible", e.message ?: "incompatible update")
			else Outcome.none("failed", "The update service returned invalid information.")
		} catch (e: Exception) {
			Log.w(TAG, "update check failed", e)
			Outcome.none("failed", "Update check failed. Try again later.")
		}
	}

	/** Ordered device language tags used for plain-text note selection. */
	fun localeTags(context: Context): List<String> {
		val tags = ArrayList<String>(2)
		if (Build.VERSION.SDK_INT >= 24) {
			val locales = context.resources.configuration.locales
			for (i in 0 until locales.size()) tags.add(locales.get(i).toLanguageTag())
		} else {
			tags.add(context.resources.configuration.locale.toLanguageTag())
		}
		return tags
	}
}
