/// The PlayLine TouchableOpacity specialization of RN 0.73.11 Pressability.
/// There are no press delays, disabled state, hitSlop or long-press callback.
class PlayLinePress {
  PlayLinePress({
    required this.opacity,
    required this.play,
    this.sound,
    this.measure,
  });
  final void Function(double target, int milliseconds) opacity;
  final void Function() play;
  final void Function()? sound;
  final void Function(Map event, void Function(Map region) deliver)? measure;
  bool _hasRegion = false;
  bool _responding = false, _inside = false;
  double _left = 0, _top = 0, _right = 0, _bottom = 0;

  void _measure(Map event) {
    final request = measure;
    if (request == null) {
      _receiveRegion(event);
    } else {
      request(event, _receiveRegion);
    }
  }

  void _receiveRegion(Map event) {
    if ((event['left'] as num) == 0 &&
        (event['top'] as num) == 0 &&
        (event['width'] as num) == 0 &&
        (event['height'] as num) == 0)
      return;
    _hasRegion = true;
    _left = (event['left'] as num).toDouble();
    _top = (event['top'] as num).toDouble();
    _right = _left + (event['width'] as num).toDouble();
    _bottom = _top + (event['height'] as num).toDouble();
  }

  void handle(Map event) {
    switch (event['action']) {
      case 'down':
        _responding = true;
        _inside = true;
        _measure(event);
        _measure(event);
        opacity(0.2, 0);
      case 'move':
        if (!_responding || !_hasRegion) return;
        final x = (event['x'] as num).toDouble(),
            y = (event['y'] as num).toDouble();
        final inside =
            x > _left - 20 &&
            x < _right + 20 &&
            y > _top - 20 &&
            y < _bottom + 30;
        if (inside == _inside) return;
        _inside = inside;
        if (inside) {
          _measure(event);
          opacity(0.2, 150);
        } else {
          opacity(1, 250);
        }
      case 'up':
        if (!_responding) return;
        _responding = false;
        if (_inside) {
          _inside = false;
          opacity(1, 250);
          sound?.call();
          play();
        }
      case 'cancel':
        if (!_responding) return;
        _responding = false;
        if (_inside) {
          _inside = false;
          opacity(1, 250);
        }
      case 'click':
        play();
    }
  }
}

List<double> playLinePressFrames(int milliseconds) {
  final count = (milliseconds / (1000 / 60)).round();
  double ease(double t) {
    if (t < 0.5) {
      final x = t * 2;
      return x * x / 2;
    }
    final x = (1 - t) * 2;
    return 1 - x * x / 2;
  }

  return [for (var i = 0; i < count; i++) ease(i / count), ease(1)];
}
