package site.agrkushal.tabula

/** Keeps only text that looks like a money movement; drops OTPs. */
object TxFilter {
    private val currencyAmount = Regex("""(?:Rs\.?|INR|₹)\s*\d""", RegexOption.IGNORE_CASE)
    private val bareAmount = Regex("""\d+(?:\.\d{1,2})?""")
    private val keyword = Regex(
        """\b(?:debited|credited|deposited|spent|sent|paid|received|refunded|reversed|withdrawn|transferred|txn|transaction)\b""",
        RegexOption.IGNORE_CASE,
    )
    private val otp = Regex("""\bOTP\b|one time password""", RegexOption.IGNORE_CASE)

    /** True when the text has a money-movement word and an amount, and is not an OTP. */
    fun looksLikeTransaction(text: String?): Boolean {
        if (text.isNullOrBlank()) return false
        if (otp.containsMatchIn(text)) return false
        if (!keyword.containsMatchIn(text)) return false
        return currencyAmount.containsMatchIn(text) || bareAmount.containsMatchIn(text)
    }
}
