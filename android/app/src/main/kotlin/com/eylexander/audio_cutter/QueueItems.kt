package com.eylexander.audio_cutter

import android.content.Context
import android.net.Uri
import android.os.Bundle
import android.util.Log
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import com.eylexander.audio_cutter.data.AudioLibrary
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.concurrent.Executors

/**
 * Songs as player items, and back. The extras carry what the player itself doesn't know:
 * - `order`: the song's place in the unshuffled queue. Shuffling really reorders the queue (so what
 *   the queue screen shows is what plays, and "Play next" is next), and this puts it back.
 * - `sourceId` / `sourceName`: where it was played from, e.g. "playlist:123" and "Road trip".
 */
object QueueItems {
    fun fromMap(track: Map<String, Any?>, order: Double, sourceId: String?, sourceName: String?): MediaItem {
        val uri = track["uri"] as String
        val albumId = (track["albumId"] as? Number)?.toLong() ?: 0L
        return MediaItem.Builder()
            .setMediaId(uri)
            .setUri(uri)
            .setRequestMetadata(MediaItem.RequestMetadata.Builder().setMediaUri(Uri.parse(uri)).build())
            .setMediaMetadata(
                MediaMetadata.Builder()
                    .setTitle(track["title"] as String?)
                    .setArtist(track["artist"] as String?)
                    .setAlbumTitle(track["album"] as String?)
                    .setArtworkUri(AudioLibrary.albumArtUri(albumId))
                    .setExtras(Bundle().apply {
                        putLong("albumId", albumId)
                        putDouble("order", order)
                        putString("sourceId", sourceId)
                        putString("sourceName", sourceName)
                    })
                    .build()
            )
            .build()
    }

    fun toMap(item: MediaItem): Map<String, Any?> = mapOf(
        "uri" to item.mediaId,
        "title" to title(item),
        "artist" to item.mediaMetadata.artist?.toString(),
        "album" to item.mediaMetadata.albumTitle?.toString(),
        "albumId" to (item.mediaMetadata.extras?.getLong("albumId") ?: 0L),
    )

    fun title(item: MediaItem): String =
        item.mediaMetadata.title?.toString() ?: Uri.parse(item.mediaId).lastPathSegment.orEmpty()

    fun order(item: MediaItem): Double = item.mediaMetadata.extras?.getDouble("order") ?: 0.0

    fun sourceId(item: MediaItem): String? = item.mediaMetadata.extras?.getString("sourceId")

    fun sourceName(item: MediaItem): String? = item.mediaMetadata.extras?.getString("sourceName")

    fun withOrder(item: MediaItem, order: Double): MediaItem {
        val extras = Bundle(item.mediaMetadata.extras ?: Bundle.EMPTY).apply { putDouble("order", order) }
        return item.buildUpon().setMediaMetadata(item.mediaMetadata.buildUpon().setExtras(extras).build()).build()
    }
}

/**
 * Remembers the queue, the current song and the position, so the music is still there after the app
 * was closed. The queue is a file, written only when it changes; the rest are preferences.
 */
class QueueStore(context: Context) {
    class Saved(val items: List<MediaItem>, val index: Int, val positionMs: Long)

    private val file = File(context.filesDir, "queue.json")
    private val prefs = context.getSharedPreferences("playback", Context.MODE_PRIVATE)
    private val writer = Executors.newSingleThreadExecutor()

    // Apart from [load]: they're the user's choice, and stay even when there's no queue to restore.
    val shuffle get() = prefs.getBoolean("shuffle", false)
    val repeat get() = prefs.getInt("repeat", Player.REPEAT_MODE_OFF)

    fun load(): Saved? = try {
        val json = if (file.exists()) JSONArray(file.readText()) else JSONArray()
        val items = (0 until json.length()).map { i ->
            val o = json.getJSONObject(i)
            QueueItems.fromMap(
                mapOf(
                    "uri" to o.getString("uri"),
                    "title" to o.text("title"),
                    "artist" to o.text("artist"),
                    "album" to o.text("album"),
                    "albumId" to o.optLong("albumId"),
                ),
                o.optDouble("order", i.toDouble()),
                o.text("sourceId"),
                o.text("sourceName"),
            )
        }
        if (items.isEmpty()) null else {
            val uri = prefs.getString("uri", null)
            val index = prefs.getInt("index", 0)
            // The queue and the position are saved separately: trust the song over its place.
            val at = if (items.getOrNull(index)?.mediaId == uri) index else items.indexOfFirst { it.mediaId == uri }
            Saved(
                items,
                at.coerceAtLeast(0),
                if (at >= 0) prefs.getLong("positionMs", 0) else 0,
            )
        }
    } catch (e: Exception) {
        Log.w("QueueStore", "Couldn't restore the queue", e)
        null
    }

    /** Files opened from another app are left out: the right to read them ends with the app. */
    fun saveQueue(items: List<MediaItem>) {
        val kept = items.filter { it.mediaId.startsWith("content://media/") }
        writer.execute {
            try {
                val json = JSONArray()
                for (item in kept) {
                    val o = JSONObject(QueueItems.toMap(item).filterValues { it != null })
                    o.put("order", QueueItems.order(item))
                    QueueItems.sourceId(item)?.let { o.put("sourceId", it) }
                    QueueItems.sourceName(item)?.let { o.put("sourceName", it) }
                    json.put(o)
                }
                val tmp = File(file.path + ".tmp")
                tmp.writeText(json.toString())
                tmp.renameTo(file)
            } catch (e: Exception) {
                Log.w("QueueStore", "Couldn't save the queue", e)
            }
        }
    }

    fun savePosition(uri: String?, index: Int, positionMs: Long, shuffle: Boolean, repeat: Int) {
        prefs.edit()
            .putString("uri", uri)
            .putInt("index", index)
            .putLong("positionMs", positionMs)
            .putBoolean("shuffle", shuffle)
            .putInt("repeat", repeat)
            .apply()
    }

    fun close() = writer.shutdown() // Finishes the pending write.

    private fun JSONObject.text(key: String): String? = if (has(key)) getString(key) else null
}
