package dev.bookmarkinbox.bookmark_app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ShareIntentParserTest {
    @Test
    fun urlEmbeddedInSentence() {
        assertEquals(
            "https://x.com/a/status/1",
            ShareIntentParser.extractUrl("Check this out https://x.com/a/status/1 via @x"),
        )
    }

    @Test
    fun bareUrl() {
        assertEquals("https://example.com/p?a=1&b=2#f", ShareIntentParser.extractUrl("https://example.com/p?a=1&b=2#f"))
    }

    @Test
    fun redditShareText() {
        assertEquals(
            "https://www.reddit.com/r/androiddev/comments/abc123/title/?utm_source=share",
            ShareIntentParser.extractUrl(
                "Interesting post\nhttps://www.reddit.com/r/androiddev/comments/abc123/title/?utm_source=share\n",
            ),
        )
    }

    @Test
    fun instagramShareText() {
        assertEquals(
            "https://www.instagram.com/p/XyZ/?igsh=abc",
            ShareIntentParser.extractUrl("https://www.instagram.com/p/XyZ/?igsh=abc"),
        )
    }

    @Test
    fun firstOfSeveralUrls() {
        assertEquals("http://a.com", ShareIntentParser.extractUrl("http://a.com and https://b.com"))
    }

    @Test
    fun trailingPunctuationStripped() {
        assertEquals("https://a.com/x", ShareIntentParser.extractUrl("see (https://a.com/x)."))
    }

    @Test
    fun noUrl() {
        assertNull(ShareIntentParser.extractUrl("just some text"))
        assertNull(ShareIntentParser.extractUrl(null))
        assertNull(ShareIntentParser.extractUrl("   "))
        assertNull(ShareIntentParser.extractUrl("ftp://a.com/file mailto:a@b.c"))
    }

    @Test
    fun fallsBackToSubject() {
        assertEquals("https://a.com/s", ShareIntentParser.extractUrl("no link", "https://a.com/s"))
    }

    @Test
    fun uppercaseScheme() {
        assertEquals("HTTPS://A.COM/x", ShareIntentParser.extractUrl("go HTTPS://A.COM/x"))
    }
}
