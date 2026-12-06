package site.agrkushal.tabula

import android.content.Context
import android.net.Uri

/** Reads transaction-like messages from the SMS inbox. Caller must hold READ_SMS. */
object SmsReader {
    private const val MAX = 500

    fun read(context: Context, sinceMs: Long): List<Map<String, Any>> {
        val out = ArrayList<Map<String, Any>>()
        val cursor = context.contentResolver.query(
            Uri.parse("content://sms/inbox"),
            arrayOf("_id", "address", "body", "date"),
            "date > ?",
            arrayOf(sinceMs.toString()),
            "date DESC",
        ) ?: return out
        cursor.use { c ->
            val iId = c.getColumnIndexOrThrow("_id")
            val iAddr = c.getColumnIndexOrThrow("address")
            val iBody = c.getColumnIndexOrThrow("body")
            val iDate = c.getColumnIndexOrThrow("date")
            while (out.size < MAX && c.moveToNext()) {
                val body = c.getString(iBody) ?: continue
                if (!TxFilter.looksLikeTransaction(body)) continue
                out.add(
                    mapOf(
                        "id" to (c.getString(iId) ?: ""),
                        "address" to (c.getString(iAddr) ?: ""),
                        "body" to body,
                        "date" to c.getLong(iDate),
                    ),
                )
            }
        }
        out.reverse() // newest last
        return out
    }
}
