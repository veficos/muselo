package com.muselo.app.flutter;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.DashPathEffect;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Typeface;
import android.os.Looper;
import android.util.TypedValue;
import android.view.View;
import android.view.MotionEvent;
import android.view.ViewGroup;
import android.widget.TextView;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.StandardMessageCodec;
import io.flutter.plugin.platform.PlatformView;
import io.flutter.plugin.platform.PlatformViewFactory;
import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Map;

/** A hybrid-composition subtree whose alpha belongs to the existing animation graph. */
public final class PlayLineViewFactory implements AutoCloseable {
  public static final String TYPE = "muselo/playLine";
  public static final String CHANNEL = "com.muselo.app/playLineView";
  private final PlayLineAnimationChannel animation;
  private final NativeRuntimeMessageQueue messages;
  private final MethodChannel channel;
  private final Map<Integer, DisplayView> views = new HashMap<>();
  private final String fontAsset;
  private boolean closed;

  public PlayLineViewFactory(FlutterPlugin.FlutterPluginBinding binding,
      PlayLineAnimationChannel animation, NativeRuntimeMessageQueue messages) {
    this(binding.getBinaryMessenger(), binding.getPlatformViewRegistry(),
        binding.getFlutterAssets().getAssetFilePathByName("assets/fonts/icomoon.ttf"), animation, messages);
  }

  PlayLineViewFactory(io.flutter.plugin.common.BinaryMessenger messenger,
      io.flutter.plugin.platform.PlatformViewRegistry registry, String fontAsset,
      PlayLineAnimationChannel animation, NativeRuntimeMessageQueue messages) {
    this.animation = animation; this.messages = messages;
    this.fontAsset = fontAsset;
    channel = new MethodChannel(messenger, CHANNEL);
    channel.setMethodCallHandler((call, result) -> {
      try {
        if (closed) throw new IllegalStateException("PlayLine factory closed");
        Map<?,?> args = (Map<?,?>)call.arguments;
        int id = ((Number)args.get("id")).intValue();
        DisplayView view = views.get(id);
        if (view == null) { result.success(false); return; }
        if ("measure".equals(call.method)) {
          if (((Number)args.get("owner")).intValue()!=view.owner ||
              ((Number)args.get("epoch")).intValue()!=view.epoch || view.disposed) {
            result.success(null); return;
          }
          Map<String,Object> region=new HashMap<>();
          region.put("left",view.button.getLeft()/view.density());region.put("top",view.button.getTop()/view.density());
          region.put("width",view.button.getWidth()/view.density());region.put("height",view.button.getHeight()/view.density());
          messages.emit(() -> result.success(!closed && !view.disposed ? region : null));
          return;
        }
        if ("sound".equals(call.method)) {
          if (((Number)args.get("owner")).intValue()!=view.owner ||
              ((Number)args.get("epoch")).intValue()!=view.epoch || view.disposed) {
            result.success(false); return;
          }
          view.button.playSoundEffect(android.view.SoundEffectConstants.CLICK);
          result.success(true); return;
        }
        if (!"update".equals(call.method)) { result.notImplemented(); return; }
        view.update((Map<?,?>)args.get("props")); result.success(true);
      } catch (RuntimeException error) { result.error("playline_view", error.toString(), null); }
    });
    if (!registry.registerViewFactory(TYPE, new Factory(this))) {
      close(); throw new IllegalStateException("PlayLine view factory already registered");
    }
  }

  private static final class Factory extends PlatformViewFactory {
    final WeakReference<PlayLineViewFactory> owner;
    Factory(PlayLineViewFactory owner) { super(StandardMessageCodec.INSTANCE); this.owner = new WeakReference<>(owner); }
    @Override public PlatformView create(Context context, int id, Object args) {
      PlayLineViewFactory factory = owner.get();
      if (factory == null || factory.closed) throw new IllegalStateException("PlayLine engine detached");
      return factory.create(context, id, (Map<?,?>)args);
    }
  }

  private PlatformView create(Context context, int id, Map<?,?> props) {
    if (views.containsKey(id)) throw new IllegalStateException("Duplicate PlayLine view id");
    DisplayView view = new DisplayView(context, id, props);
    views.put(id, view);
    try {
      animation.bindDisplay(view.owner, view.epoch, view);
      animation.bindDisplay(view.buttonOwner, view.buttonEpoch, view.buttonTarget);
    }
    catch (RuntimeException error) { views.remove(id); view.release(); throw error; }
    return new PlatformView() {
      @Override public View getView() { return view; }
      @Override public void dispose() { views.remove(id, view); view.release(); }
    };
  }

  @Override public void close() {
    if (closed) return; closed = true; channel.setMethodCallHandler(null);
    for (DisplayView view : new ArrayList<>(views.values())) view.release();
    views.clear();
  }

  private final class DisplayView extends ViewGroup implements PlayLineAnimationChannel.OpacityTarget {
    final int id, owner, epoch, buttonOwner, buttonEpoch;
    final PlayLineAnimationChannel.OpacityTarget buttonTarget;
    final TextView label, button;
    final DashedLine line;
    boolean disposed;
    Map<?,?> props;
    DisplayView(Context context, int id, Map<?,?> props) {
      super(context); this.id = id;
      owner = integer(props, "owner"); epoch = integer(props, "epoch");
      buttonOwner = integer(props,"buttonOwner"); buttonEpoch = integer(props,"buttonEpoch");
      setClipChildren(false); setClipToPadding(false);
      setAlpha((float)number(props, "initialOpacity"));
      label = new TextView(context); button = new TextView(context); line = new DashedLine(context);
      button.setAlpha((float)number(props,"buttonInitialOpacity"));
      buttonTarget = value -> { if (!disposed) button.setAlpha((float)value); };
      label.setPadding(0,0,0,0); button.setPadding(0,0,0,0);
      label.setIncludeFontPadding(true); button.setIncludeFontPadding(true);
      label.setMinWidth(0); label.setMinHeight(0); button.setMinWidth(0); button.setMinHeight(0);
      button.setTypeface(Typeface.createFromAsset(context.getAssets(), fontAsset));
      button.setText("\ue905"); button.setClickable(true);
      button.setOnClickListener(v -> {
        final int time = integer(this.props, "time");
        Map<String,Object> event = new HashMap<>(); event.put("id", id); event.put("owner", owner);
        event.put("epoch", epoch); event.put("time", time);
        messages.emit(() -> { if (!closed && !disposed) channel.invokeMethod("play", event); });
      });
      button.setOnTouchListener((v, event) -> {
        String action;
        switch (event.getActionMasked()) {
          case MotionEvent.ACTION_DOWN: action="down"; break;
          case MotionEvent.ACTION_MOVE: action="move"; break;
          case MotionEvent.ACTION_UP: action="up"; break;
          case MotionEvent.ACTION_CANCEL: action="cancel"; break;
          default: return true;
        }
        Map<String,Object> touch = new HashMap<>();
        touch.put("id",id); touch.put("owner",owner); touch.put("epoch",epoch); touch.put("action",action);
        touch.put("x",(event.getX()+button.getLeft())/density());
        touch.put("y",(event.getY()+button.getTop())/density());
        touch.put("left",button.getLeft()/density()); touch.put("top",button.getTop()/density());
        touch.put("width",button.getWidth()/density()); touch.put("height",button.getHeight()/density());
        messages.emit(() -> { if (!closed && !disposed) channel.invokeMethod("touch",touch); });
        return true;
      });
      button.setFocusable(true);
      addView(label); addView(line); addView(button); update(props);
    }
    void update(Map<?,?> props) {
      if (integer(props,"owner") != owner || integer(props,"epoch") != epoch)
        throw new IllegalArgumentException("PlayLine view epoch changed");
      this.props = new HashMap<>(props);
      label.setText((String)props.get("label"));
      label.setTextColor(integer(props,"textColor")); button.setTextColor(integer(props,"buttonColor"));
      float scaled = getResources().getDisplayMetrics().scaledDensity;
      label.setTextSize(TypedValue.COMPLEX_UNIT_PX, (float)Math.ceil((float)number(props,"fontSize") * scaled));
      button.setTextSize(TypedValue.COMPLEX_UNIT_PX, (float)Math.ceil(px("iconSize")));
      boolean rtl = "rtl".equals(props.get("direction"));
      int leftPadding = Math.round(px(rtl ? "buttonPaddingRight" : "buttonPaddingLeft"));
      int totalPadding = Math.round(px("buttonPaddingLeft") + px("buttonPaddingRight"));
      button.setPadding(leftPadding,0,totalPadding-leftPadding,0);
      line.color = integer(props,"lineColor"); line.stroke = Math.round(px("lineWidth")); line.invalidate();
      int direction = "rtl".equals(props.get("direction")) ? LAYOUT_DIRECTION_RTL : LAYOUT_DIRECTION_LTR;
      setLayoutDirection(direction); label.setLayoutDirection(direction); button.setLayoutDirection(direction);
      for (TextView text : new TextView[]{label, button}) {
        if (Boolean.TRUE.equals(props.get("shadow"))) text.setShadowLayer(2, .2f*density(), .2f*density(), integer(props,"shadowColor"));
        else text.setShadowLayer(0,0,0,0);
      }
      requestLayout(); invalidate();
    }
    float density() { return getResources().getDisplayMetrics().density; }
    float px(String name) { return (float)number(props,name) * density(); }
    @Override protected void onMeasure(int widthSpec,int heightSpec) {
      int width=MeasureSpec.getSize(widthSpec), height=MeasureSpec.getSize(heightSpec);
      int unspecified=MeasureSpec.makeMeasureSpec(0,MeasureSpec.UNSPECIFIED);
      label.measure(MeasureSpec.makeMeasureSpec(width,MeasureSpec.AT_MOST),unspecified);
      button.measure(unspecified,unspecified);
      boolean rtl = "rtl".equals(props.get("direction"));
      float lineLeft = rtl ? button.getMeasuredWidth()+px("gap") : px("lineMargin");
      float lineRight = rtl ? width-px("lineMargin") : width-button.getMeasuredWidth()-px("gap");
      int lineWidth=Math.max(0,Math.round(lineRight)-Math.round(lineLeft));
      float center=px("lineTop")+px("contentHeight")/2;
      int lineHeight=Math.max(0,Math.round(center+px("lineWidth")/2)-Math.round(center-px("lineWidth")/2));
      line.measure(MeasureSpec.makeMeasureSpec(lineWidth,MeasureSpec.EXACTLY),MeasureSpec.makeMeasureSpec(lineHeight,MeasureSpec.EXACTLY));
      setMeasuredDimension(width,height);
    }
    @Override protected void onLayout(boolean changed,int l,int t,int r,int b) {
      int width=r-l;
      boolean rtl = "rtl".equals(props.get("direction"));
      int rowTop = Math.round(px("lineTop"));
      int buttonLeft=rtl ? 0 : width-button.getMeasuredWidth();
      int buttonTop=rowTop+Math.round((px("contentHeight")-button.getMeasuredHeight())/2);
      button.layout(buttonLeft,buttonTop,buttonLeft+button.getMeasuredWidth(),buttonTop+button.getMeasuredHeight());
      int lineTop=rowTop+Math.round((px("contentHeight")-px("lineWidth"))/2);
      int lineLeft=Math.round(rtl ? button.getMeasuredWidth()+px("gap") : px("lineMargin"));
      line.layout(lineLeft,lineTop,lineLeft+line.getMeasuredWidth(),lineTop+line.getMeasuredHeight());
      int labelLeft=Math.round(rtl ? px("labelRight") : width-px("labelRight")-label.getMeasuredWidth());
      int labelBottom=Math.round(b-t-px("labelBottom"));
      label.layout(labelLeft,labelBottom-label.getMeasuredHeight(),labelLeft+label.getMeasuredWidth(),labelBottom);
    }
    @Override public void setOpacity(double value) {
      if (Looper.myLooper()!=Looper.getMainLooper()) throw new IllegalStateException("Opacity requires UI thread");
      if (!disposed) setAlpha((float)value);
    }
    void release() {
      if (disposed) return; disposed=true;
      animation.unbindDisplay(owner,epoch,this);
      animation.unbindDisplay(buttonOwner,buttonEpoch,buttonTarget);
      button.setOnTouchListener(null); button.setOnClickListener(null); button.setClickable(false);
    }
  }

  private static final class DashedLine extends View {
    final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
    final Path path=new Path(); int color,stroke;
    DashedLine(Context context) { super(context); setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO); }
    @Override protected void onDraw(Canvas canvas) {
      if (stroke<=0) return;
      paint.setColor(color); paint.setStyle(Paint.Style.STROKE); paint.setStrokeWidth(stroke);
      paint.setPathEffect(new DashPathEffect(new float[]{stroke*3,stroke*3,stroke*3,stroke*3},0));
      path.reset(); path.moveTo(0,getHeight()-stroke/2); path.lineTo(getWidth(),getHeight()-stroke/2);
      canvas.drawPath(path,paint);
    }
  }
  private static double number(Map<?,?> props,String key) { return ((Number)props.get(key)).doubleValue(); }
  private static int integer(Map<?,?> props,String key) { return ((Number)props.get(key)).intValue(); }
}
