import 'dart:async';
import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'native_text_view.dart' show nativeTextChannel;

class NativeTextGpuSurface extends StatefulWidget {
  final Map<String,Object?> props;
  final double dpr;
  const NativeTextGpuSurface({super.key,required this.props,required this.dpr});
  @override
  State<NativeTextGpuSurface> createState()=>_NativeTextGpuSurfaceState();
}

class _NativeTextGpuSurfaceState extends State<NativeTextGpuSurface> {
  int? _texture;
  Map<String,Object?> _args=const {};
  String? _wanted,_sent;
  bool _drawing=false;
  Object? _error;
  Future<void> _draw() async {
    if(_drawing)return;
    _drawing=true;
    try {
      while(mounted && _wanted!=_sent) {
        final key=_wanted;
        final args={..._args,if(_texture!=null)'textureId':_texture};
        final result=(await nativeTextChannel.invokeMapMethod<String,Object?>('drawGlyphTexture',args))!;
        final id=(result['textureId'] as num).toInt();
        if(!mounted) {
          await nativeTextChannel.invokeMethod('releaseGlyphTexture',{'textureId':id});
          return;
        }
        _texture=id;
        _sent=key;
        if(result['generation']==args['_metricsGeneration'] && _wanted==key) {
          setState(() {});
        }
      }
    } catch(error) {
      if(mounted)setState(()=>_error=error);
    } finally {_drawing=false;}
  }
  @override
  void dispose() {
    final id=_texture;
    if(id!=null)unawaited(nativeTextChannel.invokeMethod('releaseGlyphTexture',{'textureId':id}));
    super.dispose();
  }
  @override
  Widget build(BuildContext context)=>Semantics(
    label:widget.props['text'] as String,textDirection:Directionality.of(context),
    child:LayoutBuilder(builder:(context,constraints) {
      if(_error!=null)throw _error!;
      final width=(constraints.maxWidth*widget.dpr).round();
      final height=(constraints.maxHeight*widget.dpr).round();
      if(width<=0 || height<=0)return const SizedBox.expand();
      _args={...widget.props,'textureWidthPx':width,'textureHeightPx':height};
      _wanted=jsonEncode(_args);
      if(_wanted!=_sent)unawaited(_draw());
      final id=_texture;
      if(id==null)return const SizedBox.expand();
      return OverflowBox(alignment:Alignment.topLeft,
        minWidth:width/widget.dpr,maxWidth:width/widget.dpr,
        minHeight:height/widget.dpr,maxHeight:height/widget.dpr,
        child:Texture(textureId:id,filterQuality:FilterQuality.none));
    }),
  );
}
