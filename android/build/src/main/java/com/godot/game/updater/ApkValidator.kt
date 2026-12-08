package com.godot.game.updater

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import java.io.File
import java.security.MessageDigest

/**
 * Bounded identity and signing preflight on the downloaded archive, plus the installed
 * version lookup. Android's installer remains the authoritative cryptographic verifier;
 * this never claims a successful installation.
 */
internal object ApkValidator {
	class Verdict(val ok: Boolean, val message: String)

	fun installedVersion(context: Context, appId: String): Long {
		val info = context.packageManager.getPackageInfo(appId, 0)
		return if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
	}

	fun validate(context: Context, file: File, release: Release, appId: String): Verdict {
		val flags = if (Build.VERSION.SDK_INT >= 28)
			PackageManager.GET_SIGNING_CERTIFICATES else @Suppress("DEPRECATION") PackageManager.GET_SIGNATURES
		val archive = context.packageManager.getPackageArchiveInfo(file.absolutePath, flags)
			?: return Verdict(false, "downloaded file is not a valid package")
		if (archive.packageName != appId) return Verdict(false, "downloaded package identity mismatch")
		val archiveVersion = if (Build.VERSION.SDK_INT >= 28) archive.longVersionCode
		else archive.versionCode.toLong() // pre-28 has no readable major field; server codes cannot use one anyway
		if (archiveVersion != release.versionCode) return Verdict(false, "downloaded package version mismatch")
		if (archive.versionName != release.versionName) return Verdict(false, "downloaded package version name mismatch")
		val minSdk = archive.applicationInfo?.minSdkVersion ?: -1
		if (minSdk != release.minSdk) return Verdict(false, "downloaded package SDK floor mismatch")
		if (installedVersion(context, appId) >= release.versionCode)
			return Verdict(false, "the installed version is no longer older")
		return if (signersCompatible(context, appId, archive)) Verdict(true, "")
		else Verdict(false, "downloaded package signing identity is not compatible with this installation")

		// shortcut: pre-28 multiple-signer lineage rotation cannot be expressed; the platform
		// verifier still rejects bad rotations, and the server forbids such publication formats.
	}

	@Suppress("DEPRECATION")
	private fun signersCompatible(context: Context, appId: String, archive: PackageInfo): Boolean {
		val installed = context.packageManager.getPackageInfo(appId,
			if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES)
		if (Build.VERSION.SDK_INT >= 28) {
			val installedSigning = installed.signingInfo ?: return false
			val archiveSigning = archive.signingInfo ?: return false
			if (installedSigning.hasMultipleSigners() || archiveSigning.hasMultipleSigners()) {
				// Exact equality of the complete nonempty current signer sets, order-independent.
				val a = installedSigning.apkContentsSigners ?: return false
				val b = archiveSigning.apkContentsSigners ?: return false
				if (a.isEmpty() || b.isEmpty() || a.size != b.size) return false
				return sameSet(a, b)
			}
			val installedCurrent = installedSigning.apkContentsSigners?.firstOrNull()?.toByteArray() ?: return false
			val archiveCurrent = archiveSigning.apkContentsSigners?.firstOrNull()?.toByteArray() ?: return false
			if (installedCurrent.contentEquals(archiveCurrent)) return true
			// Rotation: the installed current signer must appear in the candidate's forward
			// history strictly before the candidate's current signer.
			val history = archiveSigning.signingCertificateHistory ?: return false
			var sawInstalled = false
			for (i in history.indices) {
				val bytes = history[i].toByteArray()
				if (bytes.contentEquals(installedCurrent)) sawInstalled = true
				else if (sawInstalled && bytes.contentEquals(archiveCurrent)) return true
			}
			return false
		}
		// Pre-28: exact comparison of the complete exposed signature sets.
		val a = installed.signatures ?: return false
		val b = archive.signatures ?: return false
		if (a.isEmpty() || b.isEmpty() || a.size != b.size) return false
		return sameSet(a, b)
	}

	/** Order-independent exact equality of the complete encoded-certificate sets. */
	private fun sameSet(a: Array<android.content.pm.Signature>, b: Array<android.content.pm.Signature>): Boolean {
		if (a.isEmpty() || b.isEmpty() || a.size != b.size) return false
		val remaining = b.map { it.toByteArray() }.toMutableList()
		for (signature in a) {
			val bytes = signature.toByteArray()
			val index = remaining.indexOfFirst { it.contentEquals(bytes) }
			if (index < 0) return false
			remaining.removeAt(index)
		}
		return true
	}

	/** Rehash of a retained file reused after process death or a Settings round-trip. */
	fun fileHashMatches(file: File, release: Release): Boolean {
		val digest = MessageDigest.getInstance("SHA-256")
		file.inputStream().use { input ->
			val buffer = ByteArray(64 * 1024)
			while (true) {
				val n = input.read(buffer)
				if (n < 0) break
				digest.update(buffer, 0, n)
			}
		}
		return digest.digest().joinToString("") { "%02x".format(it) } == release.sha256
	}
}
