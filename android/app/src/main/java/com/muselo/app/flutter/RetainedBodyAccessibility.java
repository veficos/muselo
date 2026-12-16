package com.muselo.app.flutter;

import android.view.View;
import android.view.ViewGroup;
import android.view.ViewTreeObserver;
import com.muselo.app.R;
import io.flutter.embedding.android.FlutterView;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.BinaryMessenger;
import java.lang.ref.WeakReference;
import java.util.Map;
import java.util.WeakHashMap;
import java.util.concurrent.atomic.AtomicLong;

/** Owns an existing sole-child parent; never moves the Fragment's view. */
public final class RetainedBodyAccessibility {
  public static final int UNKNOWN = 0, IMPORTANT = 1, INCLUDE = 2, FALLBACK = 3;
  private static final AtomicLong revisions = new AtomicLong();
  private static final Map<BinaryMessenger, WeakReference<ChannelState>> channels = new WeakHashMap<>();

  public static void install(View fragmentView) {
    FlutterView root = findOnlyFlutterView(fragmentView);
    if (root == null || root.getTag(R.id.muselo_retained_body_binding) != null) return;
    Binding binding = new Binding(root);
    root.setTag(R.id.muselo_retained_body_binding, binding);
    root.addOnAttachStateChangeListener(binding);
    root.addFlutterEngineAttachmentListener(binding);
    if (root.isAttachedToWindow()) binding.onViewAttachedToWindow(root);
  }

  private static FlutterView findOnlyFlutterView(View view) {
    java.util.ArrayList<FlutterView> found = new java.util.ArrayList<>();
    collectFlutterViews(view, found);
    return found.size() == 1 ? found.get(0) : null;
  }
  private static void collectFlutterViews(View view, java.util.List<FlutterView> found) {
    if (view instanceof FlutterView) { found.add((FlutterView) view); return; }
    if (view instanceof ViewGroup) {
      ViewGroup group = (ViewGroup) view;
      for (int i = 0; i < group.getChildCount(); i++) collectFlutterViews(group.getChildAt(i), found);
    }
  }

  /** Called inside the framework's request. No request-mode state is cached. */
  public static int requestMode(View root) {
    Object tag = root.getTag(R.id.muselo_retained_body_binding);
    if (!(tag instanceof Binding)) return UNKNOWN;
    Binding binding = (Binding) tag;
    if (binding.root != root) return UNKNOWN;
    if (!binding.valid()) return binding.retainedEngineProvenance() ? FALLBACK : UNKNOWN;
    return root.getParentForAccessibility() == binding.parent ? INCLUDE : IMPORTANT;
  }

  private static ChannelState existingChannel(FlutterEngine engine) {
    WeakReference<ChannelState> ref = channels.get(engine.getDartExecutor().getBinaryMessenger());
    return ref == null ? null : ref.get();
  }

  /** Per-engine ownership of the retained body; keyed by the engine's messenger. */
  private static final class ChannelState {
    WeakReference<Binding> owner = new WeakReference<>(null);
    boolean ready, everReady;
    WeakReference<FlutterEngine> grantedEngine = new WeakReference<>(null);
    long newestBinding;
    void fallbackOwner(Binding binding) {
      if (!everReady || binding.serial < newestBinding) return;
      if (owner.get() == binding && !ready) return;
      newestBinding = binding.serial;
      owner = new WeakReference<>(binding);
      ready = false;
    }
    boolean publish(Binding binding, boolean value) {
      if (value && binding.serial < newestBinding) return false;
      if (!value && owner.get() != binding) return false;
      if (value) { newestBinding = binding.serial; everReady = true; grantedEngine = new WeakReference<>(binding.engine); }
      owner = new WeakReference<>(value ? binding : null);
      ready = value;
      return true;
    }
  }

  private static final class Binding implements View.OnAttachStateChangeListener,
      FlutterView.FlutterEngineAttachmentListener, ViewTreeObserver.OnGlobalLayoutListener {
    final FlutterView root;
    final long serial = revisions.incrementAndGet();
    ViewGroup parent;
    int previousImportance;
    FlutterEngine engine;
    ChannelState channel;
    ViewTreeObserver observer;
    WeakReference<FlutterEngine> witnessedEngine = new WeakReference<>(null);
    WeakReference<ChannelState> witnessedChannel = new WeakReference<>(null);
    boolean retainedEngineProvenance() {
      FlutterEngine attached = root.getAttachedFlutterEngine();
      ChannelState state = attached == null ? witnessedChannel.get() : existingChannel(attached);
      return state != null && state.everReady
          && state.grantedEngine.get() == (attached == null ? witnessedEngine.get() : attached)
          && state.grantedEngine.get() != null;
    }
    void witness(FlutterEngine candidate, ChannelState state) {
      witnessedEngine = new WeakReference<>(candidate);
      witnessedChannel = new WeakReference<>(state);
    }
    Binding(FlutterView root) { this.root = root; }
    boolean valid() {
      return parent != null && root.isAttachedToWindow() && parent.isAttachedToWindow()
          && root.getParent() == parent && parent.getChildCount() == 1 && parent.getChildAt(0) == root
          && root.getTag(R.id.muselo_retained_body_binding) == this
          && parent.getTag(R.id.muselo_retained_body_binding) == this
          && parent.getImportantForAccessibility() == View.IMPORTANT_FOR_ACCESSIBILITY_NO
          && engine != null && root.getAttachedFlutterEngine() == engine
          && channel != null && channel.owner.get() == this;
    }
    void tryBind() {
      if (valid()) return;
      release();
      FlutterEngine candidate = root.getAttachedFlutterEngine();
      if (!root.isAttachedToWindow() || candidate == null || !(root.getParent() instanceof ViewGroup)) return;
      ChannelState inherited = existingChannel(candidate);
      if (inherited != null && inherited.everReady && inherited.grantedEngine.get() == candidate) {
        witness(candidate, inherited);
        inherited.fallbackOwner(this);
      } else {
        witnessedEngine.clear();
        witnessedChannel.clear();
      }
      ViewGroup candidateParent = (ViewGroup) root.getParent();
      int importance = candidateParent.getImportantForAccessibility();
      if (candidateParent.getChildCount() != 1 || candidateParent.getChildAt(0) != root
          || candidateParent.getTag(R.id.muselo_retained_body_binding) != null
          || (importance != View.IMPORTANT_FOR_ACCESSIBILITY_AUTO && importance != View.IMPORTANT_FOR_ACCESSIBILITY_NO)) return;
      parent = candidateParent;
      previousImportance = importance;
      engine = candidate;
      parent.setTag(R.id.muselo_retained_body_binding, this);
      parent.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
      BinaryMessenger messenger = engine.getDartExecutor().getBinaryMessenger();
      WeakReference<ChannelState> ref = channels.get(messenger);
      channel = ref == null ? null : ref.get();
      if (channel == null) {
        channel = new ChannelState();
        channels.put(messenger, new WeakReference<>(channel));
      }
      if (!channel.publish(this, true)) release();
      else witness(engine, channel);
    }
    void release() {
      if (channel != null) channel.publish(this, false);
      if (parent != null && parent.getTag(R.id.muselo_retained_body_binding) == this) {
        parent.setTag(R.id.muselo_retained_body_binding, null);
        if (parent.getImportantForAccessibility() == View.IMPORTANT_FOR_ACCESSIBILITY_NO)
          parent.setImportantForAccessibility(previousImportance);
      }
      parent = null;
      engine = null;
      channel = null;
    }
    public void onViewAttachedToWindow(View view) {
      observer = root.getViewTreeObserver();
      observer.addOnGlobalLayoutListener(this);
      tryBind();
    }
    public void onViewDetachedFromWindow(View view) {
      if (observer != null && observer.isAlive()) observer.removeOnGlobalLayoutListener(this);
      observer = null;
      release();
    }
    public void onFlutterEngineAttachedToFlutterView(FlutterEngine engine) { tryBind(); }
    public void onFlutterEngineDetachedFromFlutterView() { release(); }
    public void onGlobalLayout() { tryBind(); }
  }
  private RetainedBodyAccessibility() {}
}
