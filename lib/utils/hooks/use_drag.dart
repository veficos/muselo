/// 进度条拖动的计算：把横向拖动换算成 0–1 的进度。
/// 拖动中通过 [setDragProgress] 更新预览进度，松手时用 [onSetProgress] 提交最终进度。
class DragHelper {
  final void Function(double progress) onSetProgress;
  final void Function(bool drag) onDragState;
  final void Function(double progress) setDragProgress;
  DragHelper(this.onSetProgress, this.onDragState, this.setDragProgress);

  bool isDraging = false;
  double dragStartX = 0;
  double dragStartProgress = 0;
  double dragProgress = 0;
  double progressWidth = 0;

  void onLayout(double width) => progressWidth = width;

  /// 开始拖动：[offsetX] 为全局 x，[locationX] 为相对控件的 x，按下位置立即成为当前进度。
  void onDragStart(double offsetX, double locationX) {
    isDraging = true;
    dragStartX = offsetX;
    var val = progressWidth == 0 ? 0.0 : locationX / progressWidth;
    if (val < 0) val = 0;
    if (val > 1) val = 1;
    setDragProgress(dragStartProgress = dragProgress = val);
    onDragState(true);
  }

  void onDragEnd() {
    if (isDraging) onSetProgress(dragProgress);
    isDraging = false;
    onDragState(false);
  }

  void dispose() {
    isDraging = false;
  }

  void onDrag(double offsetX) {
    if (!isDraging || progressWidth == 0) return;
    var progress = dragStartProgress + (offsetX - dragStartX) / progressWidth;
    if (progress > 1) {
      progress = 1;
    } else if (progress < 0) {
      progress = 0;
    }
    setDragProgress(dragProgress = progress);
  }
}
