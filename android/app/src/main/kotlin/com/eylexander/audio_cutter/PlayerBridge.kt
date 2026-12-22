package com.eylexander.audio_cutter

import android.content.ComponentName
import android.content.Context
import androidx.core.content.ContextCompat
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * Controls [PlaybackService] for the Flutter UI and reports its state as `{type: "player", ...}`
 * events: on every change, and a few times per second while playing so the position moves.
 */
class PlayerBridge(
    private val context: Context,
    private val scope: CoroutineScope,
    private val emit: (Map<String, Any?>) -> Unit,
) {
    private var future: ListenableFuture<MediaController>? = null
    private var controller: MediaController? = null
    private val pending = mutableListOf<(MediaController) -> Unit>()
    private var ticker: Job? = null

    private val listener = object : Player.Listener {
        override fun onEvents(player: Player, events: Player.Events) {
            emitState()
            updateTicker()
        }
    }

    fun connect() {
        PlaybackService.onTrackFailed = { emit(mapOf("type" to "playerError", "title" to it)) }
        val token = SessionToken(context, ComponentName(context, PlaybackService::class.java))
        val connecting = MediaController.Builder(context, token).buildAsync()
        future = connecting
        connecting.addListener({
            val c = runCatching { connecting.get() }.getOrNull() ?: return@addListener
            controller = c
            c.addListener(listener)
            pending.forEach { it(c) }
            pending.clear()
            emitState()
            updateTicker()
        }, ContextCompat.getMainExecutor(context))
    }

    fun release() {
        PlaybackService.onTrackFailed = null
        ticker?.cancel()
        controller?.removeListener(listener)
        controller = null
        future?.let { MediaController.releaseFuture(it) }
        future = null
    }

    private fun withController(block: (MediaController) -> Unit) {
        controller?.let(block) ?: pending.add(block)
    }

    /** Handles the `player*` methods. Returns false for anything else. */
    fun handle(call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "playerPlay" -> {
                val source = call.argument<String>("sourceId")
                val sourceName = call.argument<String>("sourceName")
                val items = call.argument<List<Map<String, Any?>>>("items").orEmpty()
                    .mapIndexed { i, track -> QueueItems.fromMap(track, i.toDouble(), source, sourceName) }
                val index = (call.argument<Int>("index") ?: 0).coerceIn(0, (items.size - 1).coerceAtLeast(0))
                val wanted = call.argument<Boolean>("shuffle")
                if (items.isNotEmpty()) withController {
                    val shuffle = wanted ?: it.shuffleModeEnabled
                    it.shuffleModeEnabled = shuffle
                    if (shuffle) {
                        it.setMediaItems(listOf(items[index]) + items.without(index).shuffled(), 0, 0)
                    } else {
                        it.setMediaItems(items, index, 0)
                    }
                    it.prepare()
                    it.play()
                }
            }

            "playerToggle" -> withController {
                if (it.isPlaying) {
                    it.pause()
                } else {
                    if (it.playbackState == Player.STATE_IDLE) it.prepare()
                    if (it.playbackState == Player.STATE_ENDED) it.seekToDefaultPosition(0)
                    it.play()
                }
            }

            "playerNext" -> withController { it.seekToNext() }
            "playerPrevious" -> withController { it.seekToPrevious() }
            "playerSeek" -> withController { it.seekTo((call.argument<Number>("positionMs") ?: 0).toLong()) }
            "playerSkipTo" -> withController { it.seekToDefaultPosition(call.argument<Int>("index") ?: 0) }
            "playerSetShuffle" -> withController { setShuffle(it, call.argument<Boolean>("enabled") ?: false) }
            "playerSetRepeat" -> withController { it.repeatMode = call.argument<Int>("mode") ?: Player.REPEAT_MODE_OFF }

            "playerEnqueue" -> {
                val tracks = call.argument<List<Map<String, Any?>>>("items").orEmpty()
                val next = call.argument<Boolean>("next") ?: false
                val source = call.argument<String>("sourceId")
                val sourceName = call.argument<String>("sourceName")
                if (tracks.isNotEmpty()) withController { enqueue(it, tracks, next, source, sourceName) }
            }

            "playerRemove" -> withController {
                val index = call.argument<Int>("index") ?: -1
                if (index in 0 until it.mediaItemCount) it.removeMediaItem(index)
            }

            "playerMove" -> withController { move(it, call.argument<Int>("from")!!, call.argument<Int>("to")!!) }

            "playerSleep" -> {
                PlaybackService.setSleepTimer(call.argument<Int>("minutes"), call.argument<Boolean>("trackEnd") ?: false)
                emitState()
            }

            "playerQueue" -> {
                withController { c -> result.success(c.items().map(QueueItems::toMap)) }
                return true
            }

            "playerRefresh" -> emitState()
            else -> return false
        }
        result.success(null)
        return true
    }

    private fun MediaController.items() = (0 until mediaItemCount).map(::getMediaItemAt)

    private fun <T> List<T>.without(index: Int) = filterIndexed { i, _ -> i != index }

    /**
     * Shuffles everything around the current song, which keeps playing first, or puts the queue back
     * in its original order around it.
     */
    private fun setShuffle(c: MediaController, enabled: Boolean) {
        if (c.shuffleModeEnabled == enabled) return
        c.shuffleModeEnabled = enabled
        val items = c.items()
        if (items.size < 2) return
        val current = c.currentMediaItemIndex
        val others = items.without(current)
        val before: List<MediaItem>
        val after: List<MediaItem>
        if (enabled) {
            before = emptyList()
            after = others.shuffled()
        } else {
            val order = QueueItems.order(items[current])
            val (earlier, later) = others.sortedBy(QueueItems::order).partition { QueueItems.order(it) < order }
            before = earlier
            after = later
        }
        // Only the songs around the current one are replaced, so it plays on without a gap.
        if (current < items.size - 1) c.removeMediaItems(current + 1, items.size)
        if (current > 0) c.removeMediaItems(0, current)
        if (after.isNotEmpty()) c.addMediaItems(after)
        if (before.isNotEmpty()) c.addMediaItems(0, before)
    }

    /** Adds songs right after the current one, or at the end. An empty player starts playing them. */
    private fun enqueue(
        c: MediaController,
        tracks: List<Map<String, Any?>>,
        next: Boolean,
        source: String?,
        sourceName: String?,
    ) {
        val orders = c.items().map(QueueItems::order)
        // Their place in the unshuffled queue: after the current song too, or last.
        val from = if (next) orders.getOrNull(c.currentMediaItemIndex) ?: 0.0 else orders.maxOrNull() ?: 0.0
        val to = (if (next) orders.filter { it > from }.minOrNull() else null) ?: (from + tracks.size + 1)
        val items = tracks.mapIndexed { i, track ->
            QueueItems.fromMap(track, from + (to - from) * (i + 1) / (tracks.size + 1), source, sourceName)
        }
        if (c.mediaItemCount == 0) {
            c.setMediaItems(items)
            c.prepare()
            c.play()
        } else {
            c.addMediaItems(if (next) c.currentMediaItemIndex + 1 else c.mediaItemCount, items)
        }
    }

    private fun move(c: MediaController, from: Int, to: Int) {
        val last = c.mediaItemCount - 1
        if (from == to || from !in 0..last || to !in 0..last) return
        c.moveMediaItem(from, to)
        if (c.shuffleModeEnabled) return // The original order is still the one to go back to.
        val before = if (to > 0) QueueItems.order(c.getMediaItemAt(to - 1)) else null
        val after = if (to < last) QueueItems.order(c.getMediaItemAt(to + 1)) else null
        val order = when {
            before != null && after != null -> (before + after) / 2
            before != null -> before + 1
            else -> after!! - 1
        }
        c.replaceMediaItem(to, QueueItems.withOrder(c.getMediaItemAt(to), order))
    }

    private fun emitState() {
        val c = controller ?: return
        val item = c.currentMediaItem
        val metadata = item?.mediaMetadata
        val next = c.nextMediaItemIndex.takeIf { it != C.INDEX_UNSET && it != c.currentMediaItemIndex }?.let(c::getMediaItemAt)
        emit(
            mapOf(
                "type" to "player",
                "uri" to item?.mediaId,
                "title" to metadata?.title?.toString(),
                "artist" to metadata?.artist?.toString(),
                "album" to metadata?.albumTitle?.toString(),
                "albumId" to (metadata?.extras?.getLong("albumId") ?: 0L),
                "index" to c.currentMediaItemIndex,
                "count" to c.mediaItemCount,
                "isPlaying" to c.isPlaying,
                "buffering" to (c.playbackState == Player.STATE_BUFFERING),
                "positionMs" to c.currentPosition,
                "durationMs" to c.duration.takeIf { it != C.TIME_UNSET }?.coerceAtLeast(0),
                "shuffle" to c.shuffleModeEnabled,
                "repeat" to c.repeatMode,
                "hasNext" to c.hasNextMediaItem(),
                "nextTitle" to next?.let(QueueItems::title),
                "sourceId" to item?.let(QueueItems::sourceId),
                "sourceName" to item?.let(QueueItems::sourceName),
                "sleepAtMs" to PlaybackService.sleepAtMs,
                "sleepAtTrackEnd" to PlaybackService.sleepAtTrackEnd,
            )
        )
    }

    private fun updateTicker() {
        val playing = controller?.isPlaying == true
        if (playing && ticker?.isActive != true) {
            ticker = scope.launch {
                while (isActive) {
                    delay(250)
                    emitState()
                }
            }
        } else if (!playing) {
            ticker?.cancel()
            ticker = null
        }
    }
}
