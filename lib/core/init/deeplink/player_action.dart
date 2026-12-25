import '../../player/player.dart';

/// 处理 `muselo://player/<action>` 播放控制链接。
///
/// [action] 取值：play、pause、skipNext、skipPrev、togglePlay、collect、uncollect、dislike；其它值忽略。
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
