/* Native measurement geometry follows RN 0.73.11 NativeViewHierarchyManager
 * (Meta Platforms, MIT). Full license: docs/licenses/react-native.txt. */
package com.muselo.app.flutter;

import android.graphics.Matrix;
import android.graphics.RectF;
import java.util.ArrayList;
import java.util.List;

/** Owned target/root transform chains, evaluated on the native UI operation. */
public final class NativeViewGeometry {
  /** Resolves the current physical offset of one mounted native lifetime. */
  public interface ScrollResolver {
    int[] offset(int target, long generation);
  }
  private static final class ScrollStep {
    final int target;
    final long generation;
    final double sampledX, sampledY, xSign, ySign;
    ScrollStep(List<?> encoded) {
      target = ((Number) encoded.get(1)).intValue();
      generation = ((Number) encoded.get(2)).longValue();
      sampledX = ((Number) encoded.get(3)).doubleValue();
      sampledY = ((Number) encoded.get(4)).doubleValue();
      xSign = ((Number) encoded.get(5)).doubleValue();
      ySign = ((Number) encoded.get(6)).doubleValue();
    }
  }
  private static final class Bounds {
    final float width, height;
    final List<float[]> transforms = new ArrayList<>();
    final List<ScrollStep> scrollSteps = new ArrayList<>();
    Bounds(List<?> encoded) {
      if (encoded.size() != 4) throw new IllegalArgumentException("Measurement bounds");
      double density = ((Number) encoded.get(2)).doubleValue();
      width = (float) (((Number) encoded.get(0)).doubleValue() * density);
      height = (float) (((Number) encoded.get(1)).doubleValue() * density);
      for (Object value : (List<?>) encoded.get(3)) {
        List<?> matrix = (List<?>) value;
        ScrollStep scroll = null;
        if (matrix.size() == 7) {
          scroll = new ScrollStep(matrix);
          matrix = (List<?>) matrix.get(0);
        }
        if (matrix.size() != 16) throw new IllegalArgumentException("Measurement transform");
        transforms.add(new float[]{
          number(matrix, 0), number(matrix, 4), (float) (real(matrix, 12) * density),
          number(matrix, 1), number(matrix, 5), (float) (real(matrix, 13) * density),
          (float) (real(matrix, 3) / density), (float) (real(matrix, 7) / density), number(matrix, 15),
        });
        scrollSteps.add(scroll);
      }
    }
    private static double real(List<?> values, int index) { return ((Number) values.get(index)).doubleValue(); }
    private static float number(List<?> values, int index) { return ((Number) values.get(index)).floatValue(); }
    int[] pixels(ScrollResolver resolver) {
      RectF bounds = new RectF(0f, 0f, width, height);
      Matrix matrix = new Matrix();
      for (int index = 0; index < transforms.size(); index++) {
        float[] transform = transforms.get(index);
        ScrollStep scroll = scrollSteps.get(index);
        if (scroll != null) {
          int[] offset = resolver == null ? null : resolver.offset(scroll.target, scroll.generation);
          if (offset == null) return null;
          if (offset.length != 2) throw new IllegalArgumentException("Scroll offset");
          transform = transform.clone();
          transform[2] = (float) (transform[2] + (offset[0] - scroll.sampledX) * scroll.xSign);
          transform[5] = (float) (transform[5] + (offset[1] - scroll.sampledY) * scroll.ySign);
        }
        matrix.setValues(transform);
        matrix.mapRect(bounds);
      }
      return new int[]{Math.round(bounds.left), Math.round(bounds.top),
          Math.round(bounds.right - bounds.left), Math.round(bounds.bottom - bounds.top)};
    }
  }
  private final Bounds target, root;
  public NativeViewGeometry(List<?> target, List<?> root) {
    this.target = new Bounds(target); this.root = new Bounds(root);
  }
  public int[] pixels() {
    return pixels(null);
  }
  public int[] pixels(ScrollResolver resolver) {
    int[] rect = target.pixels(resolver), origin = root.pixels(resolver);
    if (rect == null || origin == null) return null;
    rect[0] -= origin[0]; rect[1] -= origin[1];
    return rect;
  }
}
