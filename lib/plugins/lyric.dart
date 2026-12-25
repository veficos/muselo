import 'lrc_file_parser.dart';
import '../config/legacy_values.dart' show legacyTruthy;
import '../utils/legacy_undefined.dart';

export 'lrc_file_parser.dart' show LyricLine, Lines;

// 应用内歌词播放器：包一层 [Lyric]，保存原文 / 翻译 / 罗马音并按开关组合扩展歌词，
// 把换行与换歌词事件分发给各界面登记的钩子（歌词页、桌面歌词等）。

/// 换行回调：行号与正文；歌词被替换时会以 (-1, '') 通知一次。
typedef PlayHook = void Function(int line, String text);
/// 换歌词回调：新歌词的全部行。
typedef SetLyricHook = void Function(Lines lines);

/// 当前行的行号与正文。
class LrcLineData {
  int line;
  String text;
  LrcLineData(this.line, this.text);
}

/// 歌词播放器状态与钩子的持有者；全局只有一个实例 [lrcTools]。
class LrcTools {
  bool isInited = false;
  Lyric? lrc;
  final LrcLineData currentLineData = LrcLineData(0, '');
  Lines currentLines = [];
  final List<PlayHook> playHooks = [];
  final List<SetLyricHook> setLyricHooks = [];
  bool isPlay = false;
  dynamic isShowTranslation = false;
  dynamic isShowRoma = false;
  dynamic lyricText = '';
  dynamic translationText = '';
  dynamic romaText = '';

  /// 创建底层 [Lyric]；只执行一次。
  void init() {
    if (isInited) return;
    isInited = true;
    lrc = Lyric(
      onPlay: onPlay,
      onSetLyric: onSetLyric,
    );
  }

  void onPlay(int line, String text) {
    currentLineData.line = line;
    currentLineData.text = text;
    for (var index = 0; index < playHooks.length; index++) {
      playHooks[index](line, text);
    }
  }

  void onSetLyric(Lines lines) {
    currentLines = lines;
    currentLineData.line = 0;
    currentLineData.text = '';
    for (var index = 0; index < playHooks.length; index++) {
      playHooks[index](-1, '');
    }
    for (var index = 0; index < setLyricHooks.length; index++) {
      setLyricHooks[index](lines);
    }
  }

  /// 移除换行钩子。与原 JS 实现（splice(indexOf, 1)）一致：找不到时会移除最后一个钩子。
  void removePlayHook(PlayHook hook) {
    final index = playHooks.indexOf(hook);
    if (playHooks.isNotEmpty) {
      playHooks.removeAt(index < 0 ? playHooks.length - 1 : index);
    }
  }

  /// 移除换歌词钩子，找不到时同样移除最后一个。
  void removeSetLyricHook(SetLyricHook hook) {
    final index = setLyricHooks.indexOf(hook);
    if (setLyricHooks.isNotEmpty) {
      setLyricHooks.removeAt(index < 0 ? setLyricHooks.length - 1 : index);
    }
  }

  /// 按翻译 / 罗马音开关组合扩展歌词，并交给底层播放器重新解析。
  void setLyric() {
    final extendedLyrics = <dynamic>[];
    if (legacyTruthy(isShowTranslation) && legacyTruthy(translationText)) {
      extendedLyrics.add(translationText);
    }
    if (legacyTruthy(isShowRoma) && legacyTruthy(romaText)) {
      extendedLyrics.add(romaText);
    }
    lrc!.setLyric(lyricText, extendedLyrics);
  }
}

/// 全局歌词播放器。
final lrcTools = LrcTools();

/// 初始化歌词播放器。
Future<void> init() async {
  lrcTools.init();
}

/// 设置原文、翻译与罗马音歌词，并停止播放状态（等待随后的 [play] 给出位置）。
void setLyric(
  dynamic lyric, [
  dynamic translation = legacyUndefined,
  dynamic romalrc = legacyUndefined,
]) {
  lrcTools.isPlay = false;
  lrcTools.lyricText = lyric;
  lrcTools.translationText = translation;
  lrcTools.romaText = romalrc;
  lrcTools.setLyric();
}

/// 设置歌词播放速率。
void setPlaybackRate(dynamic playbackRate) {
  lrcTools.lrc!.setPlaybackRate(playbackRate);
}

/// 切换是否显示翻译；已有歌词时立即重新解析。
void toggleTranslation(dynamic isShow) {
  lrcTools.isShowTranslation = isShow;
  if (!legacyTruthy(lrcTools.lyricText)) return;
  lrcTools.setLyric();
}

/// 切换是否显示罗马音；已有歌词时立即重新解析。
void toggleRoma(dynamic isShow) {
  lrcTools.isShowRoma = isShow;
  if (!legacyTruthy(lrcTools.lyricText)) return;
  lrcTools.setLyric();
}

/// 从 [time]（ms）开始播放歌词。
void play(num time) {
  lrcTools.isPlay = true;
  lrcTools.lrc!.play(time);
}

/// 暂停歌词。
void pause() {
  lrcTools.isPlay = false;
  lrcTools.lrc!.pause();
}
