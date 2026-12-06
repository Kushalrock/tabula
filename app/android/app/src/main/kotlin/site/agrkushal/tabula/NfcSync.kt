package site.agrkushal.tabula

import android.app.Activity
import android.content.ComponentName
import android.nfc.NfcAdapter
import android.nfc.Tag
import android.nfc.cardemulation.CardEmulation
import android.nfc.tech.IsoDep
import android.os.Handler
import android.os.Looper
import java.io.ByteArrayOutputStream

/**
 * Tap to sync over NFC. Send: [SyncCardService] serves the payload (this phone is the card).
 * Receive: reader mode selects the Tabula AID on the other phone and reads the payload in chunks.
 */
class NfcSync(private val activity: Activity, private val onRead: (String?) -> Unit) {
    private val main = Handler(Looper.getMainLooper())
    private val adapter: NfcAdapter? get() = NfcAdapter.getDefaultAdapter(activity)
    private var reading = false

    /** "none" (no NFC chip), "off" (switched off in settings), "on". */
    fun status(): String {
        val a = adapter ?: return "none"
        if (!activity.packageManager.hasSystemFeature("android.hardware.nfc.hce")) return if (a.isEnabled) "readonly" else "off"
        return if (a.isEnabled) "on" else "off"
    }

    fun send(text: String): Boolean {
        val bytes = text.toByteArray(Charsets.UTF_8)
        if (bytes.size > 65535) return false
        stopReading()
        SyncCardService.payload = bytes
        try {
            CardEmulation.getInstance(adapter ?: return true)
                .setPreferredService(activity, ComponentName(activity, SyncCardService::class.java))
        } catch (_: Exception) {
        }
        return true
    }

    fun receive(): Boolean {
        val a = adapter ?: return false
        stopSending()
        reading = true
        a.enableReaderMode(
            activity,
            { tag -> readTag(tag) },
            NfcAdapter.FLAG_READER_NFC_A or NfcAdapter.FLAG_READER_NFC_B or NfcAdapter.FLAG_READER_SKIP_NDEF_CHECK or
                NfcAdapter.FLAG_READER_NO_PLATFORM_SOUNDS,
            null,
        )
        return true
    }

    fun stop() {
        stopSending()
        stopReading()
    }

    private fun stopSending() {
        SyncCardService.payload = null
        try {
            adapter?.let { CardEmulation.getInstance(it).unsetPreferredService(activity) }
        } catch (_: Exception) {
        }
    }

    private fun stopReading() {
        if (!reading) return
        reading = false
        try {
            adapter?.disableReaderMode(activity)
        } catch (_: Exception) {
        }
    }

    /** Runs on the NFC thread. */
    private fun readTag(tag: Tag) {
        val text = try {
            IsoDep.get(tag)?.use { dep ->
                dep.connect()
                dep.timeout = 3000
                val aid = SyncCardService.AID
                val select = byteArrayOf(0x00, 0xA4.toByte(), 0x04, 0x00, aid.size.toByte()) + aid + byteArrayOf(0x00)
                val head = dep.transceive(select)
                if (!ok(head) || head.size < 6) return@use null
                val total = ((head[0].toInt() and 0xFF) shl 24) or ((head[1].toInt() and 0xFF) shl 16) or
                    ((head[2].toInt() and 0xFF) shl 8) or (head[3].toInt() and 0xFF)
                if (total <= 0 || total > 65535) return@use null
                val out = ByteArrayOutputStream(total)
                while (out.size() < total) {
                    val off = out.size()
                    val le = minOf(SyncCardService.CHUNK, total - off)
                    val r = dep.transceive(byteArrayOf(0x00, 0xB0.toByte(), (off shr 8).toByte(), off.toByte(), le.toByte()))
                    if (!ok(r) || r.size <= 2) return@use null
                    out.write(r, 0, r.size - 2)
                }
                String(out.toByteArray(), Charsets.UTF_8)
            }
        } catch (_: Exception) {
            null
        }
        // Keep reading after a failed tap (phones slid apart); stop after a good one.
        if (text != null) main.post { stopReading() }
        main.post { onRead(text) }
    }

    private fun ok(r: ByteArray) = r.size >= 2 && r[r.size - 2] == 0x90.toByte() && r[r.size - 1] == 0x00.toByte()
}
