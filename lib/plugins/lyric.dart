import 'lrc_file_parser.dart';
import '../config/legacy_values.dart' show legacyTruthy;
import '../utils/legacy_undefined.dart';

export 'lrc_file_parser.dart' show LyricLine, Lines;

typedef PlayHook = void Function(int line, String text);
typedef SetLyricHook = void Function(Lines lines);

class LrcLineData {
  int line;
  String text;
  LrcLineData(this.line, this.text);
}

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

  void removePlayHook(PlayHook hook) {
    final index = playHooks.indexOf(hook);
    if (playHooks.isNotEmpty) {
      playHooks.removeAt(index < 0 ? playHooks.length - 1 : index);
    }
  }

  void removeSetLyricHook(SetLyricHook hook) {
    final index = setLyricHooks.indexOf(hook);
    if (setLyricHooks.isNotEmpty) {
      setLyricHooks.removeAt(index < 0 ? setLyricHooks.length - 1 : index);
    }
  }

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

final lrcTools = LrcTools();

Future<void> init() async {
  lrcTools.init();
}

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

void setPlaybackRate(dynamic playbackRate) {
  lrcTools.lrc!.setPlaybackRate(playbackRate);
}

void toggleTranslation(dynamic isShow) {
  lrcTools.isShowTranslation = isShow;
  if (!legacyTruthy(lrcTools.lyricText)) return;
  lrcTools.setLyric();
}

void toggleRoma(dynamic isShow) {
  lrcTools.isShowRoma = isShow;
  if (!legacyTruthy(lrcTools.lyricText)) return;
  lrcTools.setLyric();
}

void play(num time) {
  lrcTools.isPlay = true;
  lrcTools.lrc!.play(time);
}

void pause() {
  lrcTools.isPlay = false;
  lrcTools.lrc!.pause();
}
