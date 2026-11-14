package dev.bookmarkinbox.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ShareQueueTest {
    @Test
    fun secondShareDoesNotOverwriteTheFirst() {
        val queue = ShareQueue()
        queue.add("https://a.example")
        queue.add("https://b.example")

        assertEquals("https://a.example", queue.takeInitial())
        val delivered = mutableListOf<String>()
        queue.attach { delivered.add(it) }

        assertEquals(listOf("https://b.example"), delivered)
        assertNull(queue.takeInitial())
    }

    @Test
    fun remainingSharesAreDeliveredInOrderOnceListening() {
        val queue = ShareQueue()
        listOf("1", "2", "3", "4").forEach(queue::add)
        assertEquals("1", queue.takeInitial())

        val delivered = mutableListOf<String>()
        queue.attach { delivered.add(it) }

        assertEquals(listOf("2", "3", "4"), delivered)
    }

    @Test
    fun listenerBeforeInitialTakeStillGetsEverythingExactlyOnce() {
        val queue = ShareQueue()
        queue.add("1")
        queue.add("2")
        val delivered = mutableListOf<String>()
        queue.attach { delivered.add(it) }

        assertEquals(listOf("1", "2"), delivered)
        assertNull(queue.takeInitial())
    }

    @Test
    fun sharesWhileListeningGoStraightThrough() {
        val queue = ShareQueue()
        val delivered = mutableListOf<String>()
        queue.attach { delivered.add(it) }
        queue.add("live")

        assertEquals(listOf("live"), delivered)
        assertNull(queue.takeInitial())
    }

    @Test
    fun sharesAfterDetachWaitAgainInOrder() {
        val queue = ShareQueue()
        val delivered = mutableListOf<String>()
        queue.attach { delivered.add(it) }
        queue.detach()
        queue.add("x")
        queue.add("y")
        assertEquals(emptyList<String>(), delivered)

        queue.attach { delivered.add(it) }
        assertEquals(listOf("x", "y"), delivered)
    }

    @Test
    fun emptyQueueHasNoInitialShare() {
        assertNull(ShareQueue().takeInitial())
    }
}
