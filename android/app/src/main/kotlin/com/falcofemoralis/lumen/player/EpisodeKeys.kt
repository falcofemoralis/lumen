package com.falcofemoralis.lumen.player

import androidx.media3.common.ForwardingSimpleBasePlayer
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture

/**
 * [player] as the media session sees it when Next and Previous are to switch the episode. There
 * is only ever one item in the player, so to it they are the start of the film and nothing: here
 * they are always there, and [onEpisode] is told which way to go.
 */
@UnstableApi
class EpisodeKeys(player: Player, private val onEpisode: (direction: Int) -> Unit) :
  ForwardingSimpleBasePlayer(player) {

  override fun getState(): State {
    val state = super.getState()
    return state.buildUpon()
      .setAvailableCommands(
        state.availableCommands.buildUpon()
          .addAll(
            Player.COMMAND_SEEK_TO_NEXT,
            Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM,
            Player.COMMAND_SEEK_TO_PREVIOUS,
            Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM
          )
          .build()
      )
      .build()
  }

  override fun handleSeek(mediaItemIndex: Int, positionMs: Long, seekCommand: Int): ListenableFuture<*> {
    val direction = when (seekCommand) {
      Player.COMMAND_SEEK_TO_NEXT, Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM -> 1
      Player.COMMAND_SEEK_TO_PREVIOUS, Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM -> -1
      else -> return super.handleSeek(mediaItemIndex, positionMs, seekCommand)
    }
    onEpisode(direction)
    return Futures.immediateVoidFuture()
  }
}
