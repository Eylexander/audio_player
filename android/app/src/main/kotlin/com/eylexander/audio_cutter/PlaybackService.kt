package com.eylexander.audio_cutter

import android.app.PendingIntent
import android.content.Intent
import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Timeline
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.ShuffleOrder
import androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * Plays music in the background. Media3 takes care of the media notification, lock screen
 * controls, headset buttons and audio focus. The queue and position are saved as they change and
 * restored (paused) the next time the service starts.
 */
@OptIn(UnstableApi::class)
class PlaybackService : MediaSessionService() {

    /** What the UI needs beyond a MediaController. It runs in the same process, on the main thread. */
    companion object {
        private var running: PlaybackService? = null

        /** Called with the title of a song that couldn't be played. */
        var onTrackFailed: ((String) -> Unit)? = null

        /** When the sleep timer stops the music (wall clock), or null. */
        var sleepAtMs: Long? = null
            private set

        /** The sleep timer waits for the end of the current song. */
        var sleepAtTrackEnd = false
            private set

        /** Stops the music in [minutes], or at the end of the song. Neither turns the timer off. */
        fun setSleepTimer(minutes: Int?, trackEnd: Boolean) {
            running?.startSleepTimer(minutes, trackEnd)
        }

        private const val SAVE_EVERY_MS = 5_000L
        private const val FADE_MS = 6_000L
        private const val FADE_STEPS = 40
    }

    private val scope = MainScope()
    private lateinit var store: QueueStore
    private lateinit var player: ExoPlayer
    private var session: MediaSession? = null
    private var saver: Job? = null
    private var sleepJob: Job? = null

    /** Songs that failed in a row, so a queue of missing files doesn't go round forever. */
    private var failures = 0

    /** The last move in the queue went backwards, so skipping a missing song goes on that way. */
    private var goingBack = false

    private val listener = object : Player.Listener {
        override fun onTimelineChanged(timeline: Timeline, reason: Int) {
            if (reason == Player.TIMELINE_CHANGE_REASON_PLAYLIST_CHANGED) {
                store.saveQueue((0 until player.mediaItemCount).map(player::getMediaItemAt))
            }
        }

        override fun onEvents(player: Player, events: Player.Events) {
            savePosition()
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            saver?.cancel()
            if (isPlaying) {
                failures = 0
                saver = scope.launch {
                    while (isActive) {
                        delay(SAVE_EVERY_MS)
                        savePosition()
                    }
                }
            }
        }

        override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
            if (reason != Player.PLAY_WHEN_READY_CHANGE_REASON_END_OF_MEDIA_ITEM) return
            startSleepTimer(null, false)
            // Pressing play later starts a song, not the last instant of this one.
            if (player.repeatMode == Player.REPEAT_MODE_ONE || !player.hasNextMediaItem()) player.seekTo(0)
            else player.seekToNextMediaItem()
        }

        override fun onPositionDiscontinuity(
            oldPosition: Player.PositionInfo,
            newPosition: Player.PositionInfo,
            reason: Int,
        ) {
            if (oldPosition.mediaItemIndex != newPosition.mediaItemIndex) {
                goingBack = reason == Player.DISCONTINUITY_REASON_SEEK &&
                    newPosition.mediaItemIndex == oldPosition.mediaItemIndex - 1
            }
        }

        /** A deleted or unreadable file: say so and go on with the next song. */
        override fun onPlayerError(error: PlaybackException) {
            val item = player.currentMediaItem ?: return
            if (!player.playWhenReady) return // Restored, but not asked to play yet.
            onTrackFailed?.invoke(QueueItems.title(item))
            failures++
            val back = goingBack && player.hasPreviousMediaItem()
            if (failures < player.mediaItemCount && (back || player.hasNextMediaItem())) {
                if (back) player.seekToPreviousMediaItem() else player.seekToNextMediaItem()
                player.prepare()
            } else {
                failures = 0
                player.pause()
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        store = QueueStore(this)
        player = ExoPlayer.Builder(this)
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(C.USAGE_MEDIA)
                    .setContentType(C.AUDIO_CONTENT_TYPE_MUSIC)
                    .build(),
                /* handleAudioFocus = */ true,
            )
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_LOCAL)
            // The default policy retries for 3 seconds, for networks. A missing file stays missing.
            .setMediaSourceFactory(
                DefaultMediaSourceFactory(this).setLoadErrorHandlingPolicy(DefaultLoadErrorHandlingPolicy(0))
            )
            // By default nothing plays until a second is buffered, for networks too. With less than
            // that left in a song and the next file missing, it would never come.
            .setLoadControl(
                DefaultLoadControl.Builder()
                    .setBufferDurationsMs(
                        DefaultLoadControl.DEFAULT_MIN_BUFFER_MS,
                        DefaultLoadControl.DEFAULT_MAX_BUFFER_MS,
                        /* bufferForPlaybackMs = */ 0,
                        /* bufferForPlaybackAfterRebufferMs = */ 0,
                    )
                    .build()
            )
            .build()
        // PlayerBridge shuffles the queue itself, so the player goes through it as it is. Its
        // shuffle mode only remembers that the queue is shuffled.
        player.setShuffleOrder(ShuffleOrder.UnshuffledShuffleOrder(0))
        store.load()?.let {
            player.setMediaItems(it.items, it.index, it.positionMs)
            player.shuffleModeEnabled = it.shuffle
            player.repeatMode = it.repeat
            player.prepare()
        }
        player.addListener(listener)
        running = this

        val openApp = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        session = MediaSession.Builder(this, player)
            .setSessionActivity(openApp)
            .setCallback(object : MediaSession.Callback {
                // Media items lose their playback uri when they travel from a controller to the
                // session, so rebuild it from the media id (which is the uri).
                override fun onAddMediaItems(
                    mediaSession: MediaSession,
                    controller: MediaSession.ControllerInfo,
                    mediaItems: MutableList<MediaItem>,
                ): ListenableFuture<MutableList<MediaItem>> = Futures.immediateFuture(
                    mediaItems.map { item ->
                        if (item.localConfiguration != null) item
                        else item.buildUpon().setUri(item.requestMetadata.mediaUri ?: Uri.parse(item.mediaId)).build()
                    }.toMutableList()
                )
            })
            .build()
    }

    private fun savePosition() = store.savePosition(
        player.currentMediaItem?.mediaId,
        player.currentMediaItemIndex,
        player.currentPosition,
        player.shuffleModeEnabled,
        player.repeatMode,
    )

    private fun startSleepTimer(minutes: Int?, trackEnd: Boolean) {
        sleepJob?.cancel()
        sleepJob = null
        player.volume = 1f // In case it was fading out.
        sleepAtTrackEnd = trackEnd
        player.pauseAtEndOfMediaItems = trackEnd
        sleepAtMs = minutes?.let { System.currentTimeMillis() + it * 60_000L }
        if (minutes == null) return
        sleepJob = scope.launch {
            delay(minutes * 60_000L - FADE_MS)
            for (step in FADE_STEPS - 1 downTo 0) {
                player.volume = step / FADE_STEPS.toFloat()
                delay(FADE_MS / FADE_STEPS)
            }
            sleepAtMs = null
            player.pause()
            player.volume = 1f
        }
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

    override fun onTaskRemoved(rootIntent: Intent?) {
        savePosition()
        if (!player.playWhenReady || player.mediaItemCount == 0) stopSelf()
    }

    override fun onDestroy() {
        savePosition()
        running = null
        sleepAtMs = null
        sleepAtTrackEnd = false
        scope.cancel()
        player.removeListener(listener)
        session?.release()
        session = null
        player.release()
        store.close()
        super.onDestroy()
    }
}
