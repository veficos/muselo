package com.muselo.app.flutter;

import android.content.Context;
import android.content.ComponentCallbacks2;
import android.content.res.Configuration;
import android.graphics.Typeface;
import android.graphics.Bitmap;
import android.graphics.PixelFormat;
import android.media.Image;
import android.media.ImageReader;
import android.os.Handler;
import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;
import java.lang.ref.WeakReference;
import android.graphics.Canvas;
import android.graphics.PorterDuff;
import android.view.Surface;
import io.flutter.view.TextureRegistry;
import android.os.Build;
import android.text.BoringLayout;
import android.text.Layout;
import android.text.SpannableString;
import android.text.Spanned;
import android.text.StaticLayout;
import android.text.TextPaint;
import android.text.TextUtils;
import android.text.style.LineHeightSpan;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.StandardMessageCodec;
import io.flutter.plugin.platform.PlatformView;
import io.flutter.plugin.platform.PlatformViewFactory;

/** Experimental native text backend. Geometry follows RN 0.73 Text shadow measurement. */
public final class NativeTextChannel implements FlutterPlugin, ComponentCallbacks2 {
  private Context context;
  private MethodChannel channel;
  private TextureRegistry textureRegistry;
  private final Map<Long,GlyphTexture> glyphTextures=new HashMap<>();
  private final Map<Integer, TextView> views = new HashMap<>();
  private final Map<Integer, Map<String,Object>> viewProps = new HashMap<>();
  private volatile int generation;
  private ReadbackBackend readback;
  private String metricsSignature;
  public static void install(FlutterEngine engine) {
    if(!engine.getPlugins().has(NativeTextChannel.class))engine.getPlugins().add(new NativeTextChannel());
  }
  @Override public void onAttachedToEngine(FlutterPluginBinding binding) {
    context=binding.getApplicationContext();
    readback=new ReadbackBackend();
    textureRegistry=binding.getTextureRegistry();
    channel=new MethodChannel(binding.getBinaryMessenger(), "com.muselo.app/nativeText");
    metricsSignature=metricSignature();
    context.registerComponentCallbacks(this);
    channel.setMethodCallHandler((call,result)->{
      try {
        Map<String,Object> args=(Map<String,Object>)call.arguments;
        if("measure".equals(call.method))result.success(measure(args));
        else if("hardwareRaster".equals(call.method)){if(readback==null)throw new UnsupportedOperationException("Requires API23");readback.enqueue(args,result);}
        else if("drawGlyphTexture".equals(call.method)) {
          GlyphTexture texture;
          if(args.get("textureId") instanceof Number) {
            texture=glyphTextures.get(((Number)args.get("textureId")).longValue());
            if(texture==null)throw new IllegalStateException("Glyph texture already disposed");
          } else {
            texture=new GlyphTexture();glyphTextures.put(texture.entry.id(),texture);
          }
          try {result.success(texture.draw(args));}
          catch(RuntimeException error){glyphTextures.remove(texture.entry.id());texture.release();throw error;}
        }
        else if("releaseGlyphTexture".equals(call.method)) {
          GlyphTexture texture=glyphTextures.remove(((Number)args.get("textureId")).longValue());
          if(texture!=null)texture.release();result.success(true);
        }
        else if("getMetrics".equals(call.method))result.success(metrics());
        else if("longPress".equals(call.method)) {
          TextView view=views.get(((Number)args.get("id")).intValue());
          result.success(view!=null && view.performLongClick());
        } else if("update".equals(call.method)) {
          int id=((Number)args.get("id")).intValue();TextView view=views.get(id);
          if(view!=null) {
            Map<String,Object> props=new HashMap<>((Map<String,Object>)args.get("props"));
            props.put("_viewId",id);viewProps.put(id,props);configure(view,props);
          }
          result.success(view!=null);
        } else result.notImplemented();
      }catch(RuntimeException e){result.error("native-text",e.toString(),null);}
    });
    boolean registered=binding.getPlatformViewRegistry().registerViewFactory("muselo/nativeText",new NativeTextFactory(this));
    if(!registered)throw new IllegalStateException("Native text factory already registered");
  }
  private static final class NativeTextFactory extends PlatformViewFactory {
    private final WeakReference<NativeTextChannel> owner;
    NativeTextFactory(NativeTextChannel plugin){super(StandardMessageCodec.INSTANCE);owner=new WeakReference<>(plugin);}
    @Override public PlatformView create(Context viewContext,int id,Object args){
      NativeTextChannel plugin=owner.get();
      if(plugin==null || plugin.channel==null)throw new IllegalStateException("Native text engine detached");
      return plugin.createView(viewContext,id,args);
    }
  }
  private PlatformView createView(Context viewContext,int id,Object args){
    TextView view=new TextView(viewContext);Map<String,Object> props=new HashMap<>((Map<String,Object>)args);
    props.put("_viewId",id);configure(view,props);views.put(id,view);viewProps.put(id,props);
    return new PlatformView(){
      @Override public View getView(){return view;}
      @Override public void dispose(){views.remove(id);viewProps.remove(id);}
    };
  }
  @Override public void onDetachedFromEngine(FlutterPluginBinding binding){
    if(readback!=null){readback.close();readback=null;}
    for(GlyphTexture texture:glyphTextures.values())texture.release();glyphTextures.clear();textureRegistry=null;
    context.unregisterComponentCallbacks(this);channel.setMethodCallHandler(null);views.clear();viewProps.clear();channel=null;
  }
  private String metricSignature(){
    android.util.DisplayMetrics dm=context.getResources().getDisplayMetrics();
    Configuration config=context.getResources().getConfiguration();
    String locales=config.getLocales().toLanguageTags();
    return dm.density+"/"+dm.scaledDensity+"/"+locales+"/"+(Build.VERSION.SDK_INT>=31 ? config.fontWeightAdjustment:0);
  }
  private Map<String,Object> metrics(){
    android.util.DisplayMetrics dm=context.getResources().getDisplayMetrics();Map<String,Object> result=new HashMap<>();
    result.put("density",(double)dm.density);result.put("scaledDensity",(double)dm.scaledDensity);result.put("generation",generation);result.put("signature",metricSignature());result.put("supportsGlyphTexture",true);return result;
  }
  @Override public void onConfigurationChanged(Configuration configuration){
    String next=metricSignature();if(next.equals(metricsSignature))return;
    metricsSignature=next;generation++;
    for(Map.Entry<Integer,TextView> entry:views.entrySet())configure(entry.getValue(),viewProps.get(entry.getKey()));
    if(channel!=null)channel.invokeMethod("metricsChanged",metrics());
  }
  @Override public void onLowMemory(){if(readback!=null)readback.clear();}
  @Override public void onTrimMemory(int level){
    if(level>=ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW)onLowMemory();
  }
  private final class ReadbackBackend {
  private final Object replyLock=new Object();
  private final java.util.Set<Completion> replies=new java.util.HashSet<>();
  private final class Completion implements MethodChannel.Result {
    private MethodChannel.Result delegate;
    Completion(MethodChannel.Result result){delegate=result;}
    @Override public void success(Object value){synchronized(replyLock){if(delegate==null)return;MethodChannel.Result result=delegate;delegate=null;replies.remove(this);result.success(value);}}
    @Override public void error(String code,String message,Object details){synchronized(replyLock){if(delegate==null)return;MethodChannel.Result result=delegate;delegate=null;replies.remove(this);result.error(code,message,details);}}
    @Override public void notImplemented(){synchronized(replyLock){if(delegate==null)return;MethodChannel.Result result=delegate;delegate=null;replies.remove(this);result.notImplemented();}}
  }
  private Completion track(MethodChannel.Result result){
    synchronized(replyLock){Completion reply=new Completion(result);if(closing)reply.error("hardware-raster","Engine detached",null);else replies.add(reply);return reply;}
  }
  private void post(Completion reply,Runnable task){
    if(closing)return;
    if(!readbackHandler.post(()->{if(!closing)task.run();}) && reply!=null)reply.error("hardware-raster","Worker stopped",null);
  }
  ReadbackBackend(){worker.start();readbackHandler=new Handler(worker.getLooper());}
  void enqueue(Map<String,Object> props,MethodChannel.Result result){
    Completion reply=track(result);
    post(reply,()->{try{hardwareRaster(props,reply);}catch(RuntimeException error){reply.error("hardware-raster",error.toString(),null);}});
  }
  void clear(){post(null,this::clearReadbackPool);}
  void close(){
    synchronized(replyLock){
      if(closing)return;closing=true;
      for(Completion reply:new ArrayList<>(replies))reply.error("hardware-raster","Engine detached",null);
    }
    readbackHandler.post(()->{readbackHandler.removeCallbacks(readbackFrame);readbackQueue.clear();readbackScheduled=false;clearReadbackPool();for(ReadbackSlot slot:readbackActive)slot.close();readbackActive.clear();worker.quitSafely();});
  }
  private final List<ReadbackSlot> readbackPool=new ArrayList<>();
  private final java.util.Set<ReadbackSlot> readbackActive=new java.util.HashSet<>();
  private final android.os.HandlerThread worker=new android.os.HandlerThread("Muselo text readback");
  private final Handler readbackHandler;
  private volatile boolean closing;
  private long cacheEpoch;
  private static final int MAX_ACTIVE_READBACKS=2;
  private static int readbackCapacity(int value){int n=16;while(n<value && n<8192)n*=2;return n;}
  private final class ReadbackSlot {
    final int width,height;final ImageReader reader;final Surface surface;
    Runnable timeout;boolean closed,finished;long cacheEpoch;
    ReadbackSlot(int w,int h){width=w;height=h;reader=ImageReader.newInstance(w,h,PixelFormat.RGBA_8888,2);surface=reader.getSurface();}
    void close(){if(closed)return;closed=true;finished=true;if(timeout!=null)readbackHandler.removeCallbacks(timeout);reader.setOnImageAvailableListener(null,null);surface.release();reader.close();}
  }
  private void clearReadbackPool(){cacheEpoch++;for(ReadbackSlot slot:readbackPool)slot.close();readbackPool.clear();}
  private void releaseReadback(ReadbackSlot slot){
    readbackActive.remove(slot);scheduleReadback();if(slot.closed)return;
    if(closing || slot.cacheEpoch!=cacheEpoch){slot.close();return;}
    int pixels=slot.width*slot.height;for(ReadbackSlot item:readbackPool)pixels+=item.width*item.height;
    if(readbackPool.size()<16 && pixels<=1048576)readbackPool.add(slot);else slot.close();
  }
  private final class ReadbackRequest {
    final Map<String,Object> props;final MethodChannel.Result result;final int width,height;final long cacheEpoch;int x,y;
    ReadbackRequest(Map<String,Object> p,MethodChannel.Result r){props=p;result=r;width=(int)num(p,"rasterWidthPx",0);height=(int)num(p,"rasterHeightPx",0);cacheEpoch=Boolean.FALSE.equals(p.get("_retainReadback"))?-1:ReadbackBackend.this.cacheEpoch;}
  }
  private final List<ReadbackRequest> readbackQueue=new ArrayList<>();
  private boolean readbackScheduled;
  private final Runnable readbackFrame=()->{readbackScheduled=false;drawReadbackBatch();};
  private void scheduleReadback(){if(!closing && readbackActive.size()<MAX_ACTIVE_READBACKS && !readbackScheduled && !readbackQueue.isEmpty()){readbackScheduled=true;readbackHandler.post(readbackFrame);}}
  private void hardwareRaster(Map<String,Object> props,MethodChannel.Result result) {
    ReadbackRequest request=new ReadbackRequest(props,result);
    if(request.width<=0 || request.height<=0 || request.width>8192 || request.height>8192 || (long)readbackCapacity(request.width)*readbackCapacity(request.height)>4194304L)throw new IllegalArgumentException("Invalid raster size");
    readbackQueue.add(request);scheduleReadback();
  }
  private void drawReadbackBatch() {
    if(closing || readbackActive.size()>=MAX_ACTIVE_READBACKS || readbackQueue.isEmpty())return;
    int width=512;for(ReadbackRequest r:readbackQueue)width=Math.max(width,readbackCapacity(r.width));
    int heightLimit=Math.min(2048,4194304/width);heightLimit=Math.max(heightLimit,readbackCapacity(readbackQueue.get(0).height));
    if((long)width*heightLimit>4194304L)width=readbackCapacity(readbackQueue.get(0).width);
    final List<ReadbackRequest> requests=new ArrayList<>();int x=0,y=0,lineHeight=0;
    while(!readbackQueue.isEmpty()){
      ReadbackRequest r=readbackQueue.get(0);if(r.width>width)break;
      if(x+r.width>width){x=0;y+=lineHeight;lineHeight=0;}
      if(y+r.height>heightLimit)break;
      r.x=x;r.y=y;requests.add(readbackQueue.remove(0));x+=r.width;lineHeight=Math.max(lineHeight,r.height);
    }
    int height=readbackCapacity(y+lineHeight);
    ReadbackSlot found=null;
    for(int i=0;i<readbackPool.size();i++){ReadbackSlot item=readbackPool.get(i);if(item.width>=width && item.height>=height){found=readbackPool.remove(i);break;}}
    if(found==null)found=new ReadbackSlot(width,height);
    final ReadbackSlot slot=found;slot.finished=false;slot.cacheEpoch=cacheEpoch;
    for(ReadbackRequest request:requests)if(request.cacheEpoch!=cacheEpoch){slot.cacheEpoch=-1;break;}
    readbackActive.add(slot);scheduleReadback();
    final int configGeneration=generation;
    slot.timeout=()->{if(!slot.finished){slot.close();releaseReadback(slot);for(ReadbackRequest r:requests)r.result.error("hardware-raster","Image delivery timed out",null);}};
    readbackHandler.postDelayed(slot.timeout,5000);
    slot.reader.setOnImageAvailableListener(source->{
      if(slot.finished || slot.closed)return;
      Image image=source.acquireNextImage();if(image==null)return;
      slot.finished=true;readbackHandler.removeCallbacks(slot.timeout);
      try {
        Image.Plane plane=image.getPlanes()[0];int stride=plane.getRowStride(),pixelStride=plane.getPixelStride();
        if(pixelStride!=4)throw new IllegalStateException("Unexpected pixel stride "+pixelStride);
        ByteBuffer pixels=plane.getBuffer();
        for(ReadbackRequest r:requests){
          Bitmap bitmap=null;
          try {
            ByteBuffer packed=ByteBuffer.allocateDirect(r.width*r.height*4);
            for(int rowIndex=0;rowIndex<r.height;rowIndex++){ByteBuffer row=pixels.duplicate();int offset=(r.y+rowIndex)*stride+r.x*4;row.position(offset);row.limit(offset+r.width*4);packed.put(row);}
            packed.rewind();bitmap=Bitmap.createBitmap(r.width,r.height,Bitmap.Config.ARGB_8888);bitmap.copyPixelsFromBuffer(packed);
            ByteArrayOutputStream png=new ByteArrayOutputStream();if(!bitmap.compress(Bitmap.CompressFormat.PNG,100,png))throw new IllegalStateException("PNG encoding failed");
            Map<String,Object> response=new HashMap<>();response.put("png",png.toByteArray());response.put("generation",configGeneration);r.result.success(response);
          }catch(RuntimeException error){r.result.error("hardware-raster",error.toString(),null);}finally{if(bitmap!=null)bitmap.recycle();}
        }
      } catch(RuntimeException error){for(ReadbackRequest r:requests)r.result.error("hardware-raster",error.toString(),null);}
      finally {image.close();releaseReadback(slot);}
    },readbackHandler);
    try {
      Canvas canvas=slot.surface.lockHardwareCanvas();
      try {
        canvas.drawColor(0,PorterDuff.Mode.CLEAR);
        for(ReadbackRequest r:requests){
          TextView view=new TextView(context);configure(view,r.props);
          view.measure(View.MeasureSpec.makeMeasureSpec(r.width,View.MeasureSpec.EXACTLY),View.MeasureSpec.makeMeasureSpec(r.height,View.MeasureSpec.EXACTLY));view.layout(0,0,r.width,r.height);
          int saved=canvas.save();canvas.translate(r.x,r.y);canvas.clipRect(0,0,r.width,r.height);view.draw(canvas);canvas.restoreToCount(saved);
        }
      }finally{slot.surface.unlockCanvasAndPost(canvas);}
    } catch(RuntimeException error){slot.close();releaseReadback(slot);for(ReadbackRequest r:requests)r.result.error("hardware-raster",error.toString(),null);}
  }
  }
  private final class GlyphTexture {
    final TextureRegistry.SurfaceTextureEntry entry=textureRegistry.createSurfaceTexture();
    Surface surface;
    final TextView view=new TextView(context);
    int width,height,canvasWidth,canvasHeight;
    Map<String,Object> draw(Map<String,Object> props) {
      int w=(int)num(props,"textureWidthPx",0),h=(int)num(props,"textureHeightPx",0);
      if(w<=0 || h<=0 || (long)w*h>4194304L)throw new IllegalArgumentException("Invalid glyph texture size");
      if(w!=width || h!=height){
        if(surface!=null)surface.release();
        width=w;height=h;entry.surfaceTexture().setDefaultBufferSize(w,h);
        surface=new Surface(entry.surfaceTexture());
      }
      configure(view,props);
      view.measure(View.MeasureSpec.makeMeasureSpec(w,View.MeasureSpec.EXACTLY),View.MeasureSpec.makeMeasureSpec(h,View.MeasureSpec.EXACTLY));
      view.layout(0,0,w,h);
      Canvas canvas=surface.lockHardwareCanvas();
      try {
        canvasWidth=canvas.getWidth();canvasHeight=canvas.getHeight();
        if(canvasWidth!=w || canvasHeight!=h)throw new IllegalStateException("Hardware canvas size does not match text layout");
        canvas.drawColor(0,PorterDuff.Mode.CLEAR);view.draw(canvas);
      }
      finally {surface.unlockCanvasAndPost(canvas);}
      Map<String,Object> result=new HashMap<>();result.put("textureId",entry.id());result.put("generation",generation);
      result.put("width",w);result.put("height",h);result.put("hardware",canvas.isHardwareAccelerated());return result;
    }
    void release(){if(surface!=null){surface.release();surface=null;}entry.release();}
  }
  private static double num(Map<String, Object> p, String k, double fallback) {
    Object value=p.get(k); return value instanceof Number ? ((Number)value).doubleValue() : fallback;
  }
  private int fontSize(Map<String, Object> p) {
    float sp=(float) num(p,"fontSize",15);
    float px=sp*context.getResources().getDisplayMetrics().scaledDensity;
    return (int)Math.ceil(px);
  }
  private Typeface typeface(Map<String, Object> p) {
    int weight=(int)num(p,"weight",400); boolean italic=Boolean.TRUE.equals(p.get("italic"));
    Typeface base= p.get("family") instanceof String ? Typeface.create((String)p.get("family"),0) : Typeface.DEFAULT;
    return Build.VERSION.SDK_INT>=28 ? Typeface.create(base,weight,italic)
      : Typeface.create(base,(weight>=700 ? Typeface.BOLD : 0)|(italic ? Typeface.ITALIC : 0));
  }
  private SpannableString text(Map<String, Object> p) {
    SpannableString text=new SpannableString((String)p.get("text"));
    if(p.get("runs") instanceof List) {
      for(Object value:(List<?>)p.get("runs")) {
        Map<String,Object> run=(Map<String,Object>)value;
        int start=(int)num(run,"start",0),end=(int)num(run,"end",0);
        if(start<0 || end>text.length() || start>=end)throw new IllegalArgumentException("Invalid rich text range");
        text.setSpan(p.get("metricSpans") instanceof List ? new RunDrawStyle(run):new RunStyle(run),start,end,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        if(!(p.get("lineHeightSpans") instanceof List))addLineHeight(text,run,start,end);
        if(run.get("link") instanceof Number && p.get("_viewId") instanceof Number) {
          final int id=((Number)p.get("_viewId")).intValue();
          final Object revision=p.get("_revision"),link=run.get("link");
          text.setSpan(new android.text.style.ClickableSpan(){
            @Override public void updateDrawState(TextPaint paint) {}
            @Override public void onClick(View view) {
              Map<String,Object> current=viewProps.get(id);
              if(channel==null || current==null || !java.util.Objects.equals(revision,current.get("_revision")))return;
              Map<String,Object> event=new HashMap<>();event.put("id",id);event.put("_revision",revision);event.put("link",link);
              channel.invokeMethod("spanTap",event);
            }
          },start,end,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        }
      }
      if(p.get("metricSpans") instanceof List) {
        List<?> spans=(List<?>)p.get("metricSpans");
        float scaled=context.getResources().getDisplayMetrics().scaledDensity;
        for(int priority=0;priority<spans.size();priority++) {
          Map<String,Object> node=(Map<String,Object>)spans.get(spans.size()-1-priority);
          if(node.get("parentFontSize") instanceof Number && !Boolean.TRUE.equals(node.get("explicitTypeface"))) {
            int parentSize=(int)Math.ceil((float)num(node,"parentFontSize",15)*scaled);
            float parentSpacing=parentSize==0 ? 0:(float)num(node,"parentLetterSpacing",0)*scaled/parentSize;
            if(parentSize==fontSize(node) && parentSpacing==letterSpacing(node))continue;
          }
          int start=(int)num(node,"start",0),end=(int)num(node,"end",0);
          if(start<0 || end>text.length() || start>end)throw new IllegalArgumentException("Invalid metric range");
          int flags=(start==0?Spanned.SPAN_INCLUSIVE_INCLUSIVE:Spanned.SPAN_EXCLUSIVE_INCLUSIVE)
              |(Math.max(255-priority,0)<<Spanned.SPAN_PRIORITY_SHIFT);
          text.setSpan(new RunMetricStyle(node),start,end,flags);
        }
      }
      if(p.get("lineHeightSpans") instanceof List) {
        List<?> spans=(List<?>)p.get("lineHeightSpans");
        float scaled=context.getResources().getDisplayMetrics().scaledDensity;
        for(int priority=0;priority<spans.size();priority++) {
          Map<String,Object> node=(Map<String,Object>)spans.get(spans.size()-1-priority);
          float height=(float)num(node,"lineHeight",0)*scaled;
          if(node.get("parentLineHeight") instanceof Number &&
              height==(float)num(node,"parentLineHeight",0)*scaled)continue;
          int start=(int)num(node,"start",0),end=(int)num(node,"end",0);
          if(start<0 || end>text.length() || start>end)throw new IllegalArgumentException("Invalid line-height range");
          int flags=(start==0?Spanned.SPAN_INCLUSIVE_INCLUSIVE:Spanned.SPAN_EXCLUSIVE_INCLUSIVE)
              |(Math.max(255-priority,0)<<Spanned.SPAN_PRIORITY_SHIFT);
          text.setSpan(new OriginalLineHeight(height),start,end,flags);
        }
      }
    } else {
      if(Boolean.TRUE.equals(p.get("underline")))text.setSpan(new android.text.style.UnderlineSpan(),0,text.length(),Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
      if(Boolean.TRUE.equals(p.get("strikethrough")))text.setSpan(new android.text.style.StrikethroughSpan(),0,text.length(),Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
      addLineHeight(text,p,0,text.length());
    }
    return text;
  }
  private void addLineHeight(SpannableString text,Map<String,Object> p,int start,int end) {
    if(start<end && p.get("lineHeight") instanceof Number) {
      float px=(float)num(p,"lineHeight",0)*context.getResources().getDisplayMetrics().scaledDensity;
      text.setSpan(new OriginalLineHeight(px),start,end,Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
    }
  }
  private final class RunDrawStyle extends android.text.style.CharacterStyle {
    private final RunStyle style;
    RunDrawStyle(Map<String,Object> p) {style=new RunStyle(p);}
    @Override public void updateDrawState(TextPaint p) {style.updateDrawState(p);}
  }
  private final class RunMetricStyle extends android.text.style.MetricAffectingSpan {
    private final RunStyle style;
    RunMetricStyle(Map<String,Object> p) {style=new RunStyle(p);}
    @Override public void updateMeasureState(TextPaint p) {style.updateMeasureState(p);}
    @Override public void updateDrawState(TextPaint p) {style.updateMeasureState(p);}
  }
  /** Fully inherited, disjoint UTF-16 runs; measurement and drawing share metrics. */
  private final class RunStyle extends android.text.style.MetricAffectingSpan {
    private final int size,color,shadowColor;
    private final Typeface face;
    private final float spacing,shadowDx,shadowDy,shadowRadius;
    private final boolean underline,strike,styledTypeface;
    RunStyle(Map<String,Object> p) {
      size=fontSize(p);face=typeface(p);spacing=letterSpacing(p);styledTypeface=Boolean.TRUE.equals(p.get("typefaceStyle"));
      color=(int)(long)num(p,"color",0xff000000L);
      underline=Boolean.TRUE.equals(p.get("underline"));strike=Boolean.TRUE.equals(p.get("strikethrough"));
      float density=context.getResources().getDisplayMetrics().density;
      shadowDx=(float)num(p,"shadowDx",0)*density;shadowDy=(float)num(p,"shadowDy",0)*density;
      shadowRadius=(float)num(p,"shadowRadius",0);shadowColor=(int)(long)num(p,"shadowColor",0);
    }
    @Override public void updateMeasureState(TextPaint p) {p.setTextSize(size);if(styledTypeface){p.setTypeface(face);p.setSubpixelText(true);}p.setLetterSpacing(spacing);}
    @Override public void updateDrawState(TextPaint p) {
      updateMeasureState(p);p.setColor(color);p.setUnderlineText(underline);p.setStrikeThruText(strike);
      p.setShadowLayer(shadowRadius,shadowDx,shadowDy,shadowColor);
    }
  }
  private TextPaint paint(Map<String, Object> p) {
    TextPaint paint=new TextPaint(TextPaint.ANTI_ALIAS_FLAG);
    paint.setTextSize(fontSize(p)); paint.setTypeface(typeface(p));
    paint.setLetterSpacing(letterSpacing(p));
    return paint;
  }
  private float letterSpacing(Map<String,Object> p){
    return fontSize(p)==0 ? 0 : (float)num(p,"letterSpacing",0)*context.getResources().getDisplayMetrics().scaledDensity/fontSize(p);
  }
  private int textGravity(Map<String,Object> p) {
    boolean rtl="rtl".equals(p.get("direction"));Object align=p.get("align");
    if("center".equals(align))return Gravity.CENTER_HORIZONTAL;
    if("left".equals(align))return rtl ? Gravity.RIGHT:Gravity.LEFT;
    if("right".equals(align))return rtl ? Gravity.LEFT:Gravity.RIGHT;
    if("end".equals(align))return Gravity.END;
    return Gravity.START;
  }
  private Layout.Alignment alignment(Map<String, Object> p) {
    int gravity=textGravity(p);
    if(gravity==Gravity.CENTER_HORIZONTAL)return Layout.Alignment.ALIGN_CENTER;
    if(gravity==Gravity.RIGHT || gravity==Gravity.END)return Layout.Alignment.ALIGN_OPPOSITE;
    return Layout.Alignment.ALIGN_NORMAL;
  }
  private Layout layout(Map<String, Object> p) {
    SpannableString text=text(p); TextPaint paint=paint(p);
    float width=(float)num(p,"maxWidthPx",-1); boolean unlimited=width<0;
    BoringLayout.Metrics boring=BoringLayout.isBoring(text,paint);
    float desired=boring==null ? Layout.getDesiredWidth(text,paint):Float.NaN;
    if(boring!=null && (unlimited || boring.width<=width))
      return BoringLayout.make(text,paint,Math.max(0,boring.width),alignment(p),1,0,boring,true);
    int layoutWidth= boring==null && (unlimited || desired<=width)
      ? (int)Math.ceil(desired) : (int)(Build.VERSION.SDK_INT>29 ? Math.ceil(width):width);
    layoutWidth=Math.max(0,layoutWidth);
    StaticLayout.Builder builder=StaticLayout.Builder.obtain(text,0,text.length(),paint,layoutWidth)
      .setAlignment(alignment(p)).setLineSpacing(0,1).setIncludePad(true)
      .setBreakStrategy(textBreakStrategy(p)).setHyphenationFrequency(Layout.HYPHENATION_FREQUENCY_NONE);
    if(Build.VERSION.SDK_INT>=28)builder.setUseLineSpacingFromFallbacks(true);
    return builder.build();
  }
  private Map<String,Object> measure(Map<String,Object> p) {
    Layout layout=layout(p); int max=(int)num(p,"maxLines",Integer.MAX_VALUE);
    int count=Math.min(max<=0 ? Integer.MAX_VALUE:max,layout.getLineCount()); float width=0;
    CharSequence text=layout.getText();
    for(int i=0;i<count;i++) {
      int end=layout.getLineEnd(i);
      width=Math.max(width,end>0 && text.charAt(end-1)=='\n' ? layout.getLineMax(i):layout.getLineWidth(i));
    }
    float maxWidth=(float)num(p,"maxWidthPx",-1);
    if(maxWidth>=0)width=Math.min(width,maxWidth);
    if(Build.VERSION.SDK_INT>29)width=(float)Math.ceil(width);
    Map<String,Object> result=details(layout);
    result.put("width",(double)width);result.put("height",layout.getLineBottom(count-1));
    result.put("baseline",layout.getLineBaseline(layout.getLineCount()-1)); result.put("visibleBaseline",layout.getLineBaseline(count-1));result.put("fontSize",fontSize(p));result.put("generation",generation);
    return result;
  }
  private int textBreakStrategy(Map<String,Object> p) {
    if("simple".equals(p.get("textBreakStrategy")))return Layout.BREAK_STRATEGY_SIMPLE;
    if("balanced".equals(p.get("textBreakStrategy")))return Layout.BREAK_STRATEGY_BALANCED;
    return Layout.BREAK_STRATEGY_HIGH_QUALITY;
  }
  private void configure(TextView v,Map<String,Object> p) {
    v.setPadding(0,0,0,0);v.setMinWidth(0);v.setMinHeight(0);v.setIncludeFontPadding(true);
    v.setTextSize(TypedValue.COMPLEX_UNIT_PX,fontSize(p));v.setTypeface(typeface(p));
    v.setTextColor((int)(long)num(p,"color",0xff424242L));v.setLineSpacing(0,1);v.setLetterSpacing(letterSpacing(p));
    v.setLayoutDirection("rtl".equals(p.get("direction")) ? View.LAYOUT_DIRECTION_RTL:View.LAYOUT_DIRECTION_LTR);
    if(p.get("shadowColor") instanceof Number){
      float density=context.getResources().getDisplayMetrics().density;
      v.setShadowLayer((float)num(p,"shadowRadius",0),(float)num(p,"shadowDx",0)*density,(float)num(p,"shadowDy",0)*density,(int)(long)num(p,"shadowColor",0));
    }else v.setShadowLayer(0,0,0,0);
    v.setGravity(Gravity.TOP|textGravity(p));
    v.setBreakStrategy(textBreakStrategy(p));v.setHyphenationFrequency(Layout.HYPHENATION_FREQUENCY_NONE);
    if(Build.VERSION.SDK_INT>=28)v.setFallbackLineSpacing(true);
    int max=(int)num(p,"maxLines",Integer.MAX_VALUE);v.setMaxLines(max<=0 ? Integer.MAX_VALUE:max);
    v.setEllipsize(max>0 && max<Integer.MAX_VALUE ? TextUtils.TruncateAt.END:null);
    v.setTextIsSelectable(Boolean.TRUE.equals(p.get("selectable")));
    v.setMovementMethod(Boolean.TRUE.equals(p.get("interactive")) ? android.text.method.LinkMovementMethod.getInstance():(Boolean.TRUE.equals(p.get("selectable")) ? android.text.method.ArrowKeyMovementMethod.getInstance():null));
    v.setText(text(p));
  }
  private static Map<String,Object> details(Layout l) {
    Map<String,Object> result=new HashMap<>();List<Map<String,Object>> lines=new ArrayList<>();
    for(int i=0;i<l.getLineCount();i++) {Map<String,Object> line=new HashMap<>();line.put("width",(double)l.getLineWidth(i));line.put("baseline",l.getLineBaseline(i));line.put("bottom",l.getLineBottom(i));line.put("ellipsisCount",l.getEllipsisCount(i));lines.add(line);}
    result.put("lines",lines);return result;
  }
  /** Port of RN CustomLineHeightSpan; Copyright Meta Platforms, Inc., MIT. */
  private static final class OriginalLineHeight implements LineHeightSpan {
    private final int height;
    OriginalLineHeight(float value) {height=(int)Math.ceil(value);}
    @Override public void chooseHeight(CharSequence t,int start,int end,int sv,int v,android.graphics.Paint.FontMetricsInt fm) {
      if(fm.descent>height) {fm.bottom=fm.descent=Math.min(height,fm.descent);fm.top=fm.ascent=0;}
      else if(-fm.ascent+fm.descent>height) {fm.bottom=fm.descent;fm.top=fm.ascent=-height+fm.descent;}
      else if(-fm.ascent+fm.bottom>height) {fm.top=fm.ascent;fm.bottom=fm.ascent+height;}
      else if(-fm.top+fm.bottom>height) {fm.top=fm.bottom-height;}
      else {int add=height-(-fm.top+fm.bottom);fm.top-=Math.ceil(add/2f);fm.bottom+=Math.floor(add/2f);fm.ascent=fm.top;fm.descent=fm.bottom;}
    }
  }
}
