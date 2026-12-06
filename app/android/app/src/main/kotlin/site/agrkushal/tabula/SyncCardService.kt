package site.agrkushal.tabula

import android.nfc.cardemulation.HostApduService
import android.os.Bundle

/**
 * Tap to sync, sending side: while the sync sheet is on "Send", this phone acts as an NFC card
 * (Host Card Emulation) holding one payload. The reading phone selects [AID] and reads it in chunks.
 *
 * Protocol (ISO 7816-4 style):
 *  - SELECT `00 A4 04 00 <len> <AID>` → 4-byte big-endian payload length + `90 00`.
 *  - READ `00 B0 <offset hi> <offset lo> <le>` → up to [CHUNK] bytes from offset + `90 00`.
 *  - Nothing to send, or unknown command → `6A 82` / `6D 00`.
 */
class SyncCardService : HostApduService() {
    override fun processCommandApdu(apdu: ByteArray, extras: Bundle?): ByteArray {
        val data = payload ?: return NOT_FOUND
        if (apdu.size >= 4 && apdu[0] == 0x00.toByte() && apdu[1] == 0xA4.toByte()) {
            val n = data.size
            return byteArrayOf((n shr 24).toByte(), (n shr 16).toByte(), (n shr 8).toByte(), n.toByte()) + OK
        }
        if (apdu.size >= 4 && apdu[0] == 0x00.toByte() && apdu[1] == 0xB0.toByte()) {
            val offset = ((apdu[2].toInt() and 0xFF) shl 8) or (apdu[3].toInt() and 0xFF)
            if (offset > data.size) return NOT_FOUND
            val le = if (apdu.size >= 5) (apdu[4].toInt() and 0xFF).let { if (it == 0) 256 else it } else CHUNK
            val end = minOf(data.size, offset + minOf(le, CHUNK))
            return data.copyOfRange(offset, end) + OK
        }
        return UNKNOWN
    }

    override fun onDeactivated(reason: Int) {}

    companion object {
        /** "F0" + "TABULA" in ASCII: a proprietary AID, declared in res/xml/apduservice.xml. */
        val AID: ByteArray = byteArrayOf(0xF0.toByte(), 0x54, 0x41, 0x42, 0x55, 0x4C, 0x41)
        const val CHUNK = 240
        private val OK = byteArrayOf(0x90.toByte(), 0x00)
        private val NOT_FOUND = byteArrayOf(0x6A, 0x82.toByte())
        private val UNKNOWN = byteArrayOf(0x6D, 0x00)

        /** What this phone hands out when read; null = not sending. Max 65,535 bytes (2-byte offsets). */
        @Volatile
        var payload: ByteArray? = null
    }
}
