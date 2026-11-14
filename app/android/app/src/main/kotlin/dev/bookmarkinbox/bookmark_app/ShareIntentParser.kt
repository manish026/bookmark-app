package dev.bookmarkinbox.bookmark_app

/** Pure parsing of shared text; no Android dependencies so it is JVM-testable. */
object ShareIntentParser {
    private val urlRegex = Regex("""https?://[^\s<>"]+""", RegexOption.IGNORE_CASE)
    private const val TRAILING = ".,;:!?)]}'’”"

    /** First http(s) URL in [text], falling back to [subject]; null if none. */
    fun extractUrl(text: String?, subject: String? = null): String? =
        firstUrl(text) ?: firstUrl(subject)

    private fun firstUrl(source: String?): String? {
        if (source.isNullOrBlank()) return null
        val match = urlRegex.find(source) ?: return null
        val url = match.value.trimEnd { it in TRAILING }
        return url.takeIf { it.length > "https://".length && !it.endsWith("://") }
    }
}
