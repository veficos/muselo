import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/widgets.dart';
import 'play_line_animation.dart';
import 'play_line_press.dart';

/// Explicit host admission only; Android production always uses its native view.
/// The override follows the existing native-text experiment convention.
bool get playLineNativeDisplayEnabled =>
    Platform.isAndroid ||
    const bool.fromEnvironment('PLAY_LINE_NATIVE_DISPLAY_EXPERIMENT');

final _views = <int, _PlayLineNativeViewState>{};
const _channel = MethodChannel('com.muselo.app/playLineView');
bool _handlerInstalled = false;

class PlayLineNativeView extends StatefulWidget {
  const PlayLineNativeView({
    super.key,
    required this.animation,
    required this.props,
    required this.onPlay,
  });
  final PlayLineOpacity animation;
  final Map<String, Object?> props;
  final ValueChanged<double> onPlay;
  @override
  State<PlayLineNativeView> createState() => _PlayLineNativeViewState();
}

class _PlayLineNativeViewState extends State<PlayLineNativeView>
    with SingleTickerProviderStateMixin {
  late final PlayLineOpacity _buttonAnimation;
  late final PlayLinePress _press;
  int? _id;
  String? _sent;
  Map<String, Object?> get _props => {
    ...widget.props,
    'owner': widget.animation.nativeOwner,
    'epoch': widget.animation.nativeEpoch,
    'initialOpacity': widget.animation.value,
    'buttonOwner': _buttonAnimation.nativeOwner,
    'buttonEpoch': _buttonAnimation.nativeEpoch,
    'buttonInitialOpacity': _buttonAnimation.value,
  };

  @override
  void initState() {
    super.initState();
    widget.animation.attach();
    _buttonAnimation = PlayLineOpacity(vsync: this, initialValue: 1)..attach();
    _press = PlayLinePress(
      measure: (event, deliver) {
        if (_id == null) return;
        unawaited(
          _channel
              .invokeMapMethod<Object?, Object?>('measure', {
                'id': _id,
                'owner': widget.animation.nativeOwner,
                'epoch': widget.animation.nativeEpoch,
              })
              .then((region) {
                if (mounted && region != null) deliver(region);
              }),
        );
      },
      opacity: (target, duration) => _buttonAnimation.animateTo(
        target,
        playLinePressFrames(duration),
        (_) {},
      ),
      sound: () {
        if (_id != null) {
          unawaited(
            _channel.invokeMethod<bool>('sound', {
              'id': _id,
              'owner': widget.animation.nativeOwner,
              'epoch': widget.animation.nativeEpoch,
            }),
          );
        }
      },
      play: () =>
          widget.onPlay((widget.props['time'] as num).toDouble() / 1000),
    );
    if (!_handlerInstalled) {
      _handlerInstalled = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method != 'play' && call.method != 'touch') {
          throw MissingPluginException(call.method);
        }
        final args = call.arguments as Map;
        final state = _views[(args['id'] as num).toInt()];
        if (state == null || !state.mounted) return;
        final animation = state.widget.animation;
        if (args['owner'] != animation.nativeOwner ||
            args['epoch'] != animation.nativeEpoch) {
          return;
        }
        state._press.handle(call.method == 'play' ? {'action': 'click'} : args);
      });
    }
  }

  void _update() {
    if (_id == null) return;
    final props = _props, encoded = jsonEncode(_props);
    if (encoded == _sent) return;
    _sent = encoded;
    unawaited(
      _channel.invokeMethod<bool>('update', {'id': _id, 'props': props}),
    );
  }

  @override
  void didUpdateWidget(PlayLineNativeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    assert(identical(oldWidget.animation, widget.animation));
    _update();
  }

  @override
  void dispose() {
    _views.remove(_id);
    widget.animation.detach();
    _buttonAnimation.detach();
    _buttonAnimation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PlatformViewLink(
    viewType: 'muselo/playLine',
    surfaceFactory: (context, controller) => AndroidViewSurface(
      controller: controller as AndroidViewController,
      hitTestBehavior: PlatformViewHitTestBehavior.translucent,
      gestureRecognizers: const {},
    ),
    onCreatePlatformView: (params) {
      final props = _props;
      final controller = PlatformViewsService.initExpensiveAndroidView(
        id: params.id,
        viewType: 'muselo/playLine',
        layoutDirection: Directionality.of(context),
        creationParams: props,
        creationParamsCodec: const StandardMessageCodec(),
        onFocus: () => params.onFocusChanged(true),
      );
      controller.addOnPlatformViewCreatedListener(params.onPlatformViewCreated);
      controller.addOnPlatformViewCreatedListener((id) {
        if (!mounted) return;
        _id = id;
        _views[id] = this;
        _sent = jsonEncode(props);
        _update();
      });
      controller.create();
      return controller;
    },
  );
}
