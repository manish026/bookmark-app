package dev.bookmarkinbox.app

/**
 * Shared URLs in arrival order. Shares that arrive before Dart is listening are kept (none is
 * overwritten); [takeInitial] hands out the oldest, and [attach] delivers whatever is left, in
 * order, then forwards later shares straight to the listener.
 */
class ShareQueue {
    private val waiting = ArrayDeque<String>()
    private var listener: ((String) -> Unit)? = null

    fun add(url: String) {
        val current = listener
        if (current == null) waiting.addLast(url) else current(url)
    }

    /** The oldest undelivered share, removed from the queue; null when there is none. */
    fun takeInitial(): String? = waiting.removeFirstOrNull()

    /** Starts forwarding shares to [onShare], first flushing the waiting ones in order. */
    fun attach(onShare: (String) -> Unit) {
        listener = onShare
        while (true) onShare(waiting.removeFirstOrNull() ?: break)
    }

    fun detach() {
        listener = null
    }
}
