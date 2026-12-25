package com.adnogpu.newclass.update

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import java.security.Signature
import java.security.cert.CertificateFactory

/** Trust metadata from mirrors only if signed by the installed app's signer.
 * The private key never leaves the release machine. */
internal object UpdateManifest {
    @Suppress("DEPRECATION")
    private fun signerBytes(context: Context): ByteArray? {
        val manager = context.packageManager
        val signatures = if (Build.VERSION.SDK_INT >= 28) {
            manager.getPackageInfo(context.packageName, PackageManager.GET_SIGNING_CERTIFICATES)
                .signingInfo?.apkContentsSigners
        } else {
            manager.getPackageInfo(context.packageName, PackageManager.GET_SIGNATURES).signatures
        }
        return signatures?.singleOrNull()?.toByteArray()
    }

    fun fingerprint(context: Context): String? = runCatching {
        java.security.MessageDigest.getInstance("SHA-256")
            .digest(signerBytes(context) ?: return null)
            .joinToString(":") { "%02X".format(it) }
    }.getOrNull()

    fun verify(context: Context, payload: ByteArray?, signature: ByteArray?): Boolean = runCatching {
        if (payload == null || signature == null || payload.size !in 1..700_000 || signature.size !in 128..1024) return false
        val signer = signerBytes(context) ?: return false
        val cert = CertificateFactory.getInstance("X.509").generateCertificate(signer.inputStream())
        Signature.getInstance("SHA256withRSA").run {
            initVerify(cert.publicKey)
            update(payload)
            verify(signature)
        }
    }.getOrDefault(false)
}
