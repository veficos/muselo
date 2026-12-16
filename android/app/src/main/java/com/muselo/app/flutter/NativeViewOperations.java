/* UI batching/measurement order adapted from RN 0.73.11 UIViewOperationQueue
 * (Meta Platforms, MIT). Full license: docs/licenses/react-native.txt. */
package com.muselo.app.flutter;

import android.os.Handler;
import android.view.Choreographer;
import com.facebook.react.bridge.LifecycleEventListener;
import com.facebook.react.bridge.ReactApplicationContext;
import com.facebook.react.bridge.ReactNoCrashSoftException;
import com.facebook.react.bridge.ReactSoftExceptionLogger;
import com.facebook.react.bridge.RetryableMountingLayerException;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.BiConsumer;
import java.util.function.LongFunction;

/** UI-owned geometry mirror. Results, not Dart closures, cross the JS boundary. */
public final class NativeViewOperations implements LifecycleEventListener {
  /** UI graph operations and live offsets share this queue's execution stage. */
  public interface Environment extends NativeViewGeometry.ScrollResolver {
    Runnable decode(List<?> operation);
    boolean hasRoot(long node);
  }
  private static final class Command {
    final Runnable execute;
    int retries;
    Command(Runnable execute) { this.execute = execute; }
  }
  private static final class Geometry {
    final long view;
    final int[] pixels;
    final NativeViewGeometry transforms;
    final Long clippingNode;
    Geometry(long view, int[] pixels) {
      this.view = view; this.pixels = pixels.clone(); this.transforms = null; clippingNode = null;
    }
    Geometry(long view, NativeViewGeometry transforms, Long clippingNode) {
      this.view = view; this.pixels = null; this.transforms = transforms; this.clippingNode = clippingNode;
    }
    int[] pixels(Environment environment) {
      if (clippingNode != null && (environment == null || !environment.hasRoot(clippingNode))) return null;
      return transforms == null ? pixels : transforms.pixels(environment);
    }
  }
  private final ReactApplicationContext context;
  private final NativeFrameCoordinator frames;
  private final Handler main;
  private final LongFunction<Float> density;
  private final BiConsumer<Long, List<Double>> measured;
  private final Environment environment;
  private final Map<Long, Geometry> views = new HashMap<>();
  private final Object lock = new Object();
  private ArrayDeque<Runnable> creates = new ArrayDeque<>();
  private List<Command> commands = new ArrayList<>();
  private List<Runnable> batches = new ArrayList<>();
  private final Choreographer.FrameCallback frame = this::frame;
  private volatile boolean active, closed;
  private boolean illegal;

  public NativeViewOperations(ReactApplicationContext context, NativeFrameCoordinator frames,
                              Handler main, LongFunction<Float> density,
                              BiConsumer<Long, List<Double>> measured) {
    this(context, frames, main, density, measured, null);
  }

  public NativeViewOperations(ReactApplicationContext context, NativeFrameCoordinator frames,
                              Handler main, LongFunction<Float> density,
                              BiConsumer<Long, List<Double>> measured, Environment environment) {
    this.context = context; this.frames = frames; this.main = main;
    this.density = density; this.measured = measured; this.environment = environment;
    context.addLifecycleEventListener(this);
  }

  private void postFrame() {
    if (closed) return;
    frames.post(NativeFrameCoordinator.DISPATCH_UI, frame);
  }

  public void create(long tag, long view, boolean rooted) {
    enqueueCreate(() -> { if (rooted) views.put(tag, new Geometry(view, new int[4])); });
  }

  public void enqueueCreate(Runnable create) {
    if (create == null) throw new NullPointerException("View creation");
    synchronized (lock) {
      creates.addLast(create);
    }
  }

  /**
   * The receiver resolves the target on UI execution, not on submission. Keep
   * commands separate from ordinary view operations: every submitted batch
   * captures its own command list before capturing creates and measurements.
   */
  public void enqueueCommand(Runnable execute) {
    if (execute == null) throw new NullPointerException("View command");
    synchronized (lock) { commands.add(new Command(execute)); }
  }

  private void executeCommand(Command command) {
    try {
      command.execute.run();
    } catch (RetryableMountingLayerException error) {
      if (command.retries == 0) {
        command.retries++;
        synchronized (lock) { commands.add(command); }
      } else {
        ReactSoftExceptionLogger.logSoftException(
            "UIViewOperationQueue", new ReactNoCrashSoftException(error));
      }
    } catch (Throwable error) {
      ReactSoftExceptionLogger.logSoftException("UIViewOperationQueue", error);
    }
  }

  /** Decode/validate the whole batch before publishing any of its operations. */
  public void submit(List<?> encoded) {
    List<Runnable> operations = new ArrayList<>();
    for (Object value : encoded) {
      List<?> operation = (List<?>) value;
      int kind = ((Number) operation.get(0)).intValue();
      long tag = ((Number) operation.get(1)).longValue();
      if (kind == 1) {
        long view = ((Number) operation.get(2)).longValue();
        int[] rect = new int[4];
        for (int i = 0; i < 4; i++) rect[i] = ((Number) operation.get(i + 3)).intValue();
        Geometry geometry = new Geometry(view, rect);
        operations.add(() -> views.put(tag, geometry));
      } else if (kind == 2) {
        operations.add(() -> views.remove(tag));
      } else if (kind == 3) {
        long callback = ((Number) operation.get(2)).longValue();
        operations.add(() -> {
          Geometry geometry = views.get(tag);
          List<Double> result = new ArrayList<>();
          if (geometry != null) {
            float scale = density.apply(geometry.view);
            int[] pixels = geometry.pixels(environment);
            if (pixels != null) {
              result.add(0.0); result.add(0.0);
              for (int i : new int[]{2, 3, 0, 1}) {
                result.add((double) (((float) pixels[i]) / scale));
              }
            }
          }
          measured.accept(callback, result);
        });
      } else if (kind == 6) {
        long view = ((Number) operation.get(2)).longValue();
        Geometry geometry = new Geometry(view, new NativeViewGeometry(
            (List<?>) operation.get(3), (List<?>) operation.get(4)),
            ((Number) operation.get(5)).longValue());
        operations.add(() -> views.put(tag, geometry));
      } else if (kind >= 10 && environment != null) {
        operations.add(environment.decode(operation));
      } else throw new IllegalArgumentException("Unknown view operation " + kind);
    }
    synchronized (lock) {
      List<Command> pendingCommands = commands;
      commands = new ArrayList<>();
      ArrayDeque<Runnable> pendingCreates = creates;
      creates = new ArrayDeque<>();
      batches.add(() -> {
        for (Command command : pendingCommands) executeCommand(command);
        for (Runnable operation : pendingCreates) operation.run();
        for (Runnable operation : operations) operation.run();
      });
    }
    if (!active) main.post(this::guardedFlush);
  }

  private void flush() {
    if (illegal) return;
    final List<Runnable> ready;
    synchronized (lock) { ready = batches; batches = new ArrayList<>(); }
    try {
      for (Runnable batch : ready) batch.run();
    } catch (RuntimeException error) { illegal = true; throw error; }
  }

  private void guardedFlush() {
    try { flush(); }
    catch (RuntimeException error) { context.getExceptionHandler().handleException(error); }
  }

  private void frame(long time) {
    if (illegal || closed) return;
    try {
      while (16 - ((System.nanoTime() - time) / 1000000) >= 8) {
        final Runnable operation;
        synchronized (lock) { operation = creates.pollFirst(); }
        if (operation == null) break;
        try { operation.run(); }
        catch (RuntimeException error) { illegal = true; throw error; }
      }
      flush();
      postFrame();
    } catch (RuntimeException error) { context.getExceptionHandler().handleException(error); }
  }

  @Override public void onHostResume() { active = true; postFrame(); }
  @Override public void onHostPause() {
    active = false;
    frames.remove(NativeFrameCoordinator.DISPATCH_UI, frame);
    guardedFlush();
  }
  @Override public void onHostDestroy() {}
  public void detach() {
    context.removeLifecycleEventListener(this);
    closed = true;
    main.post(this::onHostPause);
  }
}
