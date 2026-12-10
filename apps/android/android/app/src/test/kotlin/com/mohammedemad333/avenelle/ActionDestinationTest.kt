package com.mohammedemad333.avenelle

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class ActionDestinationTest {
    @Test fun explicitHttpsDestinationPreservesPathAndQuery() {
        val target = "https://example.org/path?q=value"
        assertEquals(target, checkedHttps(target).toASCIIString())
    }

    @Test fun rejectsUnsupportedOrAmbiguousDestinations() {
        for (target in listOf(
            "intent://example.org", "https://user@example.org", "https://example.org:80",
            "https://example.org\\target", "https://example.org/\n",
        )) {
            assertThrows(IllegalArgumentException::class.java) { checkedHttps(target) }
        }
    }
}
