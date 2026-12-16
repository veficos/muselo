import '../../player/player.dart';

/// action: 'play' | 'pause' | 'skipNext' | 'skipPrev' | 'togglePlay' | 'collect' | 'uncollect' | 'dislike'
Future<void> handlePlayerAction(String action) async {
  switch (action) {
    case 'play':
      play();
    case 'pause':
      pause();
    case 'skipNext':
      playNext();
    case 'skipPrev':
      playPrev();
    case 'togglePlay':
      togglePlay();
    case 'collect':
      collectMusic();
    case 'uncollect':
      uncollectMusic();
    case 'dislike':
      dislikeMusic();
  }
}
