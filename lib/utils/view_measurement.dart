import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:collection';

/// Physical bounding rectangle retained between ancestor transforms. Keeping
/// each intermediate rectangle matters: opposite rotations do not undo the
/// enlargement produced by the first axis-aligned bounding box.
class ViewMeasurementBounds {
  double left, top, right, bottom;
  ViewMeasurementBounds(double width, double height)
    : left = 0,
      top = 0,
      right = measurementFloat32(width),
      bottom = measurementFloat32(height);

  /// The matrix is Flutter's column-major child-to-parent paint transform.
  /// Convert logical translation/perspective to physical space before mapping
  /// the current float rectangle. Native layout rounding is a separate boundary.
  void transform(List<double> matrix, double density) {
    final f = measurementFloat32;
    final a = f(matrix[0]), b = f(matrix[4]), tx = f(matrix[12] * density);
    final c = f(matrix[1]), d = f(matrix[5]), ty = f(matrix[13] * density);
    final px = f(matrix[3] / density),
        py = f(matrix[7] / density),
        pw = f(matrix[15]);
    double component(double a, double b, double t, double x, double y) =>
        f(f(f(a * x) + f(b * y)) + t);
    var l = double.infinity, t = double.infinity;
    var r = double.negativeInfinity, bt = double.negativeInfinity;
    for (final point in [
      (left, top),
      (right, top),
      (right, bottom),
      (left, bottom),
    ]) {
      var x = component(a, b, tx, point.$1, point.$2);
      var y = component(c, d, ty, point.$1, point.$2);
      if (px != 0 || py != 0 || pw != 1) {
        final w = component(px, py, pw, point.$1, point.$2);
        x = f(x / w);
        y = f(y / w);
      }
      l = math.min(l, x);
      t = math.min(t, y);
      r = math.max(r, x);
      bt = math.max(bt, y);
    }
    left = l;
    top = t;
    right = r;
    bottom = bt;
  }

  List<int> get pixels => [
    measurementRoundPixel(left),
    measurementRoundPixel(top),
    measurementRoundPixel(right - left),
    measurementRoundPixel(bottom - top),
  ];
}

/// RN's measure callback has no arguments when the native view cannot be found.
/// Missing dimensions stay absent; consumers apply their own Math.ceil/defaults.
class ViewMeasurement {
  final double? width, height, pageX, pageY;
  const ViewMeasurement(
    this.width,
    this.height,
    this.pageX,
    this.pageY,
  );
  const ViewMeasurement.missing() : this(null, null, null, null);

  factory ViewMeasurement.fromPixels(List<int> rect, double density) {
    final d = measurementFloat32(density);
    double dip(int px) =>
        measurementFloat32(measurementFloat32(px.toDouble()) / d);
    return ViewMeasurement(
      dip(rect[2]),
      dip(rect[3]),
      dip(rect[0]),
      dip(rect[1]),
    );
  }
}

double measurementFloat32(double value) => (Float32List(1)..[0] = value)[0];

/// java.lang.Math.round(float), including negative halves and saturation.
int measurementRoundPixel(double value) {
  final f = measurementFloat32(value);
  if (f.isNaN) return 0;
  if (f >= 2147483647) return 2147483647;
  if (f <= -2147483648) return -2147483648;
  return (f + 0.5).floor();
}

typedef MeasurementCallback = void Function(ViewMeasurement result);

/// Operation order follows Paper UIViewOperationQueue. Geometry belongs to the
/// UI operations; callback delivery belongs to a separate JS/event queue.
class ViewMeasurementQueue {
  final ViewMeasurement Function(Object tag) read;
  final void Function(void Function()) scheduleUi;
  final void Function(void Function()) scheduleCallback;
  final void Function() requestFrame;
  List<void Function()> _operations = [];
  Queue<void Function()> _creates = Queue();
  final List<void Function()> _batches = [];
  bool _framesActive = false, _illegal = false;
  int _measurements = 0, _pendingCreates = 0;

  ViewMeasurementQueue({
    required this.read,
    required this.scheduleUi,
    required this.scheduleCallback,
    required this.requestFrame,
  });

  bool get hasBatches => _batches.isNotEmpty;
  bool get hasMeasurements => _measurements != 0;
  bool get hasPendingCreates => _pendingCreates != 0;

  void enqueueUpdate(void Function() operation) => _operations.add(operation);
  void enqueueCreate(void Function() operation) {
    _pendingCreates++;
    _creates.add(() {
      operation();
      _pendingCreates--;
    });
    if (_framesActive) requestFrame();
  }

  void measure(Object tag, MeasurementCallback callback) {
    _measurements++;
    _operations.add(() {
      final result = read(tag);
      _measurements--;
      scheduleCallback(() => callback(result));
    });
  }

  void dispatchViewUpdates() {
    final creates = _creates;
    final operations = _operations;
    _creates = Queue();
    _operations = [];
    _batches.add(() {
      for (final operation in creates) operation();
      for (final operation in operations) operation();
    });
    if (_framesActive) {
      requestFrame();
    } else {
      scheduleUi(flushPendingBatches);
    }
  }

  void resumeFrameCallback() {
    _framesActive = true;
    if (hasBatches || hasPendingCreates) requestFrame();
  }

  void pauseFrameCallback() {
    _framesActive = false;
    flushPendingBatches();
  }

  void dispatchFrame({bool Function()? hasTimeForCreate}) {
    if (_illegal) return;
    while (_creates.isNotEmpty && (hasTimeForCreate?.call() ?? true)) {
      final operation = _creates.removeFirst();
      try {
        operation();
      } catch (_) {
        _illegal = true;
        rethrow;
      }
    }
    flushPendingBatches();
    if (_framesActive && (hasBatches || hasPendingCreates)) requestFrame();
  }

  void flushPendingBatches() {
    if (_illegal) return;
    final batches = List.of(_batches);
    _batches.clear();
    for (final batch in batches) {
      try {
        batch();
      } catch (_) {
        _illegal = true;
        rethrow;
      }
    }
  }
}
