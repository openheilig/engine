package com.godot.game.updater

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import org.json.JSONObject
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Durable updater state machine behind the native bridge. One owned operation at a
 * time; durable session state is separated from one-time effects; stale completions
 * are fenced so a disabled or cancelled updater cannot reappear or launch anything.
 */
internal class Controller(private val context: Context, private val host: Host) {
	interface Host {
		fun startActivity(intent: Intent)
		fun requestAlertPermission()
		fun runOnUi(action: () -> Unit)
		fun postConfirmationAlert(confirmation: Intent)
	}

	@Volatile var phase = "idle"
	@Volatile var message = "App updates are on."
	@Volatile var versionName = ""
	@Volatile var notes = ""
	@Volatile var sizeBytes = 0L
	@Volatile var downloadedBytes = 0L
	@Volatile var release: Release? = null
	@Volatile var validatedFile: File? = null

	/** Actual Godot main-activity resume state, driven by onMainResume/onMainPause. */
	@Volatile private var activityResumed = false

	/** Confirmation deferred while the activity was not resumed; also in the tray notification. */
	@Volatile private var deferredConfirmation: Intent? = null

	private val checkingCancelled = AtomicBoolean(false)
	private val executor: ExecutorService = Executors.newSingleThreadExecutor()
	private var checking: Future<*>? = null
	private val prefs get() = Hub.prefs(context)

	val enabled: Boolean get() = prefs.getBoolean("enabled", true)

	/** JSON snapshot consumed by the existing settings UI; presentation only. */
	fun snapshot(): String = synchronized(this) {
		JSONObject()
			.put("enabled", enabled)
			.put("automaticChecks", prefs.getBoolean("automaticChecks", false))
			.put("notifications", prefs.getBoolean("notifications", false))
			.put("phase", phase)
			.put("message", message)
			.put("versionName", versionName)
			.put("notes", notes)
			.put("sizeBytes", sizeBytes)
			.put("downloadedBytes", downloadedBytes)
			.toString()
	}

	fun setPreference(key: String, on: Boolean) {
		when (key) {
			"updates.enabled" -> {
				synchronized(this) { prefs.edit().putBoolean("enabled", on).apply() }
				if (on) {
					// Re-enabling opts the user into nothing; it never resumes stale work.
					Alerts.schedulePeriodicCheck(context)
					reset("idle", "App updates are on.")
				} else {
					Alerts.cancelPeriodicCheck(context)
					Alerts.cancelAvailableAlert(context)
					cancelOwnedWork()
				}
			}
			"updates.automaticChecks" -> {
				prefs.edit().putBoolean("automaticChecks", on).apply()
				if (on) Alerts.schedulePeriodicCheck(context) else Alerts.cancelPeriodicCheck(context)
			}
			"updates.notifications" -> {
				prefs.edit().putBoolean("notifications", on).apply()
				if (on) {
					Alerts.ensureAvailableChannel(context)
					// The explicit alert opt-in is the only place permission is requested.
					host.runOnUi { host.requestAlertPermission() }
				} else {
					Alerts.cancelAvailableAlert(context)
				}
			}
		}
	}
	/** Master off: cancel owned checking and precommit work; committed installs are only reconciled. */
	private fun cancelOwnedWork() {
		checkingCancelled.set(true)
		checking?.cancel(true)
		try {
			context.startService(
				Intent(context, UpdaterService::class.java).setAction(UpdaterService.ACTION_CANCEL))
		} catch (e: Exception) {
			// The service is not running; owned precommit work ends with the state reset below.
		}
		reset("idle", "App updates are disabled.")
	}

	/** Manual check; available while enabled and idle. Reoffers a dismissed version. */
	fun check() {
		val allowed: Boolean = synchronized(this) {
			val idle = phase in setOf("idle", "available", "uptodate", "norelease", "incompatible", "failed", "cancelled", "installed")
			if (!enabled || !idle) false
			else { phase = "checking"; message = "Checking for updates…"; true }
		}
		if (!allowed) return
		checkingCancelled.set(false)
		val future = executor.submit { runCheck(manual = true) }
		checking = future
	}

	private fun runCheck(manual: Boolean) {
		val installed = ApkValidator.installedVersion(context, context.packageName)
		val outcome = Checks.perform(context, manual, installed)
		if (checkingCancelled.get()) return
		synchronized(this) {
			if (checkingCancelled.get() || !enabled || phase != "checking") return
			prefs.edit().putString("lastCheck", outcome.message).apply()
			val found = outcome.release
			if (found == null) {
				phase = outcome.phase
				message = outcome.message
			} else {
				offer(found)
			}
		}
	}

	/** Worker result: offers in the foreground path only, respecting per-version dismissal. */
	fun onWorkerOffer(found: Release, tags: List<String>) {
		synchronized(this) {
			if (!enabled || phase != "idle") return
			if (prefs.getLong("dismissedVersion", -1) == found.versionCode) return
			offer(found)
		}
	}

	private fun offer(found: Release) {
		release = found
		validatedFile = null
		versionName = found.versionName
		notes = Releases.selectNotes(found, tags())
		sizeBytes = found.size
		downloadedBytes = 0
		phase = "available"
		message = "Version ${found.versionName} is available."
	}

	private fun tags(): List<String> = Checks.localeTags(context)

	/** Selecting Download alone authorizes a transfer; discovering never does. */
	fun download() {
		val allowed: Boolean = synchronized(this) {
			if (!enabled || phase != "available" || release == null) false
			else {
				val raw = JSONObject()
					.put("applicationId", context.packageName)
					.put("versionCode", release!!.versionCode)
					.put("versionName", release!!.versionName)
					.put("minSdk", release!!.minSdk)
					.put("packageType", "apk")
					.put("releaseNotes", release!!.releaseNotes)
					.put("size", release!!.size)
					.put("sha256", release!!.sha256)
					.put("apkPath", release!!.apkPath)
					.put("releaseNotesByLocale", JSONObject(release!!.releaseNotesByLocale))
					.toString()
				prefs.edit().putString("pendingRelease", raw).apply()
				phase = "downloading"
				downloadedBytes = 0
				true
			}
		}
		if (allowed) UpdaterService.download(context)
	}

	fun later() {
		synchronized(this) {
			if (phase != "available" || release == null) return
			prefs.edit().putLong("dismissedVersion", release!!.versionCode).apply()
			Alerts.cancelAvailableAlert(context)
			release = null
			phase = "idle"
			message = "Version ${versionName} was dismissed. Manual checks can reoffer it."
		}
	}

	/** Cooperative cancellation; only owned uncommitted work is abandoned. */
	fun cancel() {
		when (synchronized(this) { phase }) {
			"checking" -> {
				checkingCancelled.set(true)
				checking?.cancel(true)
				synchronized(this) {
					if (phase == "checking") {
						phase = "cancelled"
						message = "The update check was cancelled."
					}
				}
			}
			"available" -> synchronized(this) {
				release = null
				phase = "idle"
				message = "The update offer was dismissed."
			}
			"downloading" -> {
				try {
					context.startService(
						Intent(context, UpdaterService::class.java).setAction(UpdaterService.ACTION_CANCEL))
				} catch (e: Exception) {
					onTransferCancelled()
				}
			}
			// ready: drop the retained file and offer; nothing is committed yet.
			"ready" -> abandonReady()
		}
	}

	private fun abandonReady() {
		synchronized(this) {
			val path = prefs.getString("validatedPath", null)
			if (path != null) File(path).delete()
			prefs.edit().remove("pendingRelease").remove("validatedPath").apply()
			validatedFile = null
			release = null
			phase = "cancelled"
			message = "The update was cancelled."
		}
	}

	/** Explicit Install; may route through the native install-source Settings first. */
	fun install() {
		val allowed: Boolean = synchronized(this) {
			!stagingCommit && enabled && phase == "ready" && validatedFile != null
		}
		if (!allowed) return
		if (Build.VERSION.SDK_INT >= 26 && !context.packageManager.canRequestPackageInstalls()) {
			prefs.edit().putBoolean("installAccessRequested", true).apply()
			openInstallAccessSettings()
			return
		}
		prefs.edit().putBoolean("installAccessRequested", false).apply()
		stagingCommit = true
		UpdaterService.install(context)
	}

	@Volatile
	private var stagingCommit = false

	private fun openInstallAccessSettings() {
		synchronized(this) {
			message = "Allow installs from this source, then tap Install."
		}
		if (Build.VERSION.SDK_INT >= 26) {
			val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
				Uri.parse("package:" + context.packageName))
				.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
			host.startActivity(intent)
		}
		// shortcut: pre-26 devices use the platform's own legacy unknown-sources flow
		// at install time; there is no per-app settings page to open there.
	}

	fun openInstallSettings() {
		if (!enabled) return
		openInstallAccessSettings()
	}

	fun openNotificationSettings() {
		if (!enabled) return
		val intent = if (Build.VERSION.SDK_INT >= 26)
			Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
				.putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
				.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
		else
			Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
				Uri.parse("package:" + context.packageName)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
		host.startActivity(intent)
	}

	// --- Transfer/install callbacks (service and receiver threads) ---

	fun onTransferProgress(bytes: Long) {
		synchronized(this) {
			if (phase == "downloading") downloadedBytes = bytes
		}
	}

	fun onValidated(file: File) {
		synchronized(this) {
			// A worker completion after cancel/disable must not resurrect as ready.
			if (!enabled || phase != "downloading") {
				file.delete()
				return
			}
			validatedFile = file
			prefs.edit().putString("validatedPath", file.absolutePath).apply()
			downloadedBytes = sizeBytes
			phase = "ready"
			message = "Ready to install."
		}
	}

	fun onTransferCancelled() {
		synchronized(this) {
			// A committed installer is reconciled by the receiver, never rolled back here.
			if (phase == "installing") return
			stagingCommit = false
			prefs.edit().remove("pendingRelease").remove("validatedPath").apply()
			validatedFile = null
			release = null
			phase = "cancelled"
			message = "The update transfer was cancelled."
		}
	}

	fun onFailed(reason: String?) {
		synchronized(this) {
			stagingCommit = false
			clearDeferredConfirmation()
			phase = "failed"
			message = reason ?: "The update failed."
		}
	}

	fun onStaged() {
		synchronized(this) {
			phase = "installing"
			message = "Waiting for Android confirmation…"
		}
	}

	/**
	 * The system's confirmation intent for the committed session. Foreground-only
	 * launch while resumed; otherwise a durable, session-bound handoff via the
	 * tray notification (which survives process death) plus consumption on resume.
	 */
	fun onInstallerConfirmation(confirmation: Intent) {
		if (!confirmationAllowed()) return
		if (activityResumed) {
			launchConfirmation(confirmation)
		} else {
			deferredConfirmation = confirmation
			host.postConfirmationAlert(confirmation)
		}
	}

	/** Every gate must hold at the moment the confirmation activity actually launches. */
	private fun confirmationAllowed(): Boolean {
		if (!enabled || phase != "installing") return false
		// The session that produced this confirmation must still be the live one.
		if (prefs.getInt("sessionId", -1) < 0) return false
		return true
	}

	private fun launchConfirmation(confirmation: Intent) {
		host.runOnUi {
			if (!confirmationAllowed()) return@runOnUi
			deferredConfirmation = null
			Alerts.cancelConfirmationAlert(context)
			host.startActivity(confirmation)
		}
	}

	fun onInstalled() {
		synchronized(this) {
			stagingCommit = false
			clearDeferredConfirmation()
			validatedFile?.delete()
			validatedFile = null
			release = null
			phase = "installed"
			message = "OpenHeilig was updated."
		}
	}

	fun onInstallAborted() {
		synchronized(this) {
			stagingCommit = false
			clearDeferredConfirmation()
			validatedFile?.delete()
			validatedFile = null
			prefs.edit().remove("pendingRelease").remove("validatedPath").apply()
			release = null
			phase = "cancelled"
			message = "Installation was cancelled in Android's installer."
		}
	}

	private fun clearDeferredConfirmation() {
		deferredConfirmation = null
		Alerts.cancelConfirmationAlert(context)
	}

	/** Recheck on Settings return: truthful message, no Settings loop, no auto-resume. */
	fun onHostResume() {
		activityResumed = true
		// Foreground-only consumption of a confirmation deferred while backgrounded.
		val confirmation = deferredConfirmation
		if (confirmation != null) {
			if (confirmationAllowed()) launchConfirmation(confirmation)
			else if (phase != "installing") clearDeferredConfirmation()
		}
		if (Build.VERSION.SDK_INT < 26) return
		synchronized(this) {
			if (phase != "ready") return
			val access = context.packageManager.canRequestPackageInstalls()
			message = if (access) "Install access granted. Tap Install to continue."
			else "Allow installs from this source to install the update."
		}
	}

	fun onHostPause() {
		activityResumed = false
	}

	/** Startup reconciliation after restart or app replacement. */
	fun reconcileStartup() {
		executor.submit {
			val installed = ApkValidator.installedVersion(context, context.packageName)
			val sessionVersion = prefs.getLong("sessionVersion", -1)
			if (sessionVersion > 0 && installed >= sessionVersion) {
				prefs.edit().remove("sessionId").remove("sessionVersion")
					.remove("pendingRelease").remove("validatedPath").remove("dismissedVersion").apply()
				synchronized(this) {
					phase = "installed"
					message = "OpenHeilig was updated to the installed version."
				}
				return@submit
			}
			val raw = prefs.getString("pendingRelease", null)
			if (raw != null) {
				try {
					val found = Releases.parse(raw, context.packageName, installed, Build.VERSION.SDK_INT)
					val path = prefs.getString("validatedPath", null)
					if (path != null && ApkValidator.fileHashMatches(File(path), found)) {
						synchronized(this) {
							offerResume(found, File(path))
						}
					} else {
						cleanRetained()
					}
				} catch (e: Exception) {
					cleanRetained()
				}
			}
			if (sessionVersion > 0 && installed < sessionVersion) {
				val sessionInfo = context.packageManager.packageInstaller
					.getSessionInfo(prefs.getInt("sessionId", -1))
				if (sessionInfo == null) {
					prefs.edit().remove("sessionId").remove("sessionVersion").apply()
					synchronized(this) {
						stagingCommit = false
						release = null
						validatedFile = null
						phase = "failed"
						message = "The update did not complete. Check again to retry."
					}
				} else {
					synchronized(this) {
						phase = "installing"
						message = "Waiting for Android confirmation…"
					}
				}
			}
		}
	}

	private fun offerResume(found: Release, file: File) {
		release = found
		validatedFile = file
		versionName = found.versionName
		notes = Releases.selectNotes(found, tags())
		sizeBytes = found.size
		downloadedBytes = found.size
		phase = "ready"
		message = "Ready to install."
	}

	private fun cleanRetained() {
		val path = prefs.getString("validatedPath", null)
		if (path != null) File(path).delete()
		prefs.edit().remove("pendingRelease").remove("validatedPath").apply()
		synchronized(this) {
			validatedFile = null
			release = null
		}
	}

	private fun reset(newPhase: String, newMessage: String) {
		synchronized(this) {
			stagingCommit = false
			if (phase == "installing") return // a committed installer is reconciled, not cancelled
			phase = newPhase
			message = newMessage
		}
	}
}
