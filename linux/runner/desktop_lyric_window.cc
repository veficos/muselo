#include "desktop_lyric_window.h"

#include <cairo.h>
#include <gtk/gtk.h>

#include <cstring>
#include <string>
#include <vector>

namespace {

struct Button {
  std::string id;
  double x0, y0, x1, y1;  // 单位是位图像素，不是窗口坐标
};

// 浮窗的全部状态。base 是未播放部分的整幅位图，played 是已播放配色的位图；
// 绘制时把 played 按 progress 裁剪到 clip 矩形（位图像素）内叠加在 base 上。
struct LyricWindow {
  FlMethodChannel* channel = nullptr;
  GtkWidget* window = nullptr;
  cairo_surface_t* base = nullptr;
  cairo_surface_t* played = nullptr;
  int image_width = 0;
  int image_height = 0;
  double clip[4] = {0, 0, 0, 0};
  double progress = 0;
  std::vector<Button> buttons;
  bool locked = false;
  bool hovered = false;
  guint moved_source = 0;
  guint hover_source = 0;
};

LyricWindow* g_lyric = nullptr;

double number_value(FlValue* map, const char* key, double fallback) {
  if (map == nullptr || fl_value_get_type(map) != FL_VALUE_TYPE_MAP) return fallback;
  FlValue* v = fl_value_lookup_string(map, key);
  if (v == nullptr) return fallback;
  switch (fl_value_get_type(v)) {
    case FL_VALUE_TYPE_FLOAT:
      return fl_value_get_float(v);
    case FL_VALUE_TYPE_INT:
      return static_cast<double>(fl_value_get_int(v));
    default:
      return fallback;
  }
}

// Dart 传来的是预乘 alpha 的 RGBA 字节；cairo ARGB32 按本机字节序存 uint32，小端机上内存顺序是 B G R A，
// 所以逐像素重排。数据长度不足或尺寸非法时返回 nullptr。
cairo_surface_t* surface_from_rgba(FlValue* bytes, int width, int height) {
  if (bytes == nullptr || fl_value_get_type(bytes) != FL_VALUE_TYPE_UINT8_LIST) return nullptr;
  const size_t length = fl_value_get_length(bytes);
  if (width <= 0 || height <= 0 || length < static_cast<size_t>(width) * height * 4) return nullptr;
  const uint8_t* src = fl_value_get_uint8_list(bytes);
  cairo_surface_t* surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height);
  cairo_surface_flush(surface);
  unsigned char* dst = cairo_image_surface_get_data(surface);
  const int stride = cairo_image_surface_get_stride(surface);
  for (int y = 0; y < height; y++) {
    const uint8_t* s = src + static_cast<size_t>(y) * width * 4;
    uint32_t* d = reinterpret_cast<uint32_t*>(dst + static_cast<size_t>(y) * stride);
    for (int x = 0; x < width; x++, s += 4) {
      d[x] = (static_cast<uint32_t>(s[3]) << 24) | (static_cast<uint32_t>(s[0]) << 16) |
             (static_cast<uint32_t>(s[1]) << 8) | s[2];
    }
  }
  cairo_surface_mark_dirty(surface);
  return surface;
}

void invoke(const char* method, FlValue* args) {
  if (g_lyric == nullptr || g_lyric->channel == nullptr) return;
  fl_method_channel_invoke_method(g_lyric->channel, method, args, nullptr, nullptr, nullptr);
}

void apply_input_shape() {
  if (g_lyric == nullptr || g_lyric->window == nullptr) return;
  GdkWindow* gdk_window = gtk_widget_get_window(g_lyric->window);
  if (gdk_window == nullptr) return;
  if (g_lyric->locked) {
    // 锁定后输入区域只保留按钮（悬停时出现的解锁按钮），其他位置的鼠标事件穿透给下面的窗口。
    // 按钮坐标是位图像素，需要按窗口实际尺寸缩放。
    cairo_region_t* region = cairo_region_create();
    const double sx = gtk_widget_get_allocated_width(g_lyric->window) / static_cast<double>(MAX(1, g_lyric->image_width));
    const double sy = gtk_widget_get_allocated_height(g_lyric->window) / static_cast<double>(MAX(1, g_lyric->image_height));
    for (const auto& b : g_lyric->buttons) {
      cairo_rectangle_int_t r = {static_cast<int>(b.x0 * sx), static_cast<int>(b.y0 * sy),
                                 static_cast<int>((b.x1 - b.x0) * sx + 0.5), static_cast<int>((b.y1 - b.y0) * sy + 0.5)};
      cairo_region_union_rectangle(region, &r);
    }
    gdk_window_input_shape_combine_region(gdk_window, region, 0, 0);
    cairo_region_destroy(region);
  } else {
    gdk_window_input_shape_combine_region(gdk_window, nullptr, 0, 0);
  }
}

gboolean on_draw(GtkWidget* widget, cairo_t* cr, gpointer) {
  cairo_save(cr);
  cairo_set_operator(cr, CAIRO_OPERATOR_SOURCE);
  cairo_set_source_rgba(cr, 0, 0, 0, 0);
  cairo_paint(cr);
  cairo_restore(cr);
  if (g_lyric == nullptr || g_lyric->base == nullptr || g_lyric->image_width <= 0) return TRUE;
  const double sx = gtk_widget_get_allocated_width(widget) / static_cast<double>(g_lyric->image_width);
  const double sy = gtk_widget_get_allocated_height(widget) / static_cast<double>(g_lyric->image_height);
  cairo_save(cr);
  cairo_scale(cr, sx, sy);
  cairo_set_source_surface(cr, g_lyric->base, 0, 0);
  cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_GOOD);
  cairo_paint(cr);
  if (g_lyric->played != nullptr && g_lyric->progress > 0) {
    const double x0 = g_lyric->clip[0], y0 = g_lyric->clip[1], x1 = g_lyric->clip[2], y1 = g_lyric->clip[3];
    if (x1 > x0 && y1 > y0) {
      cairo_rectangle(cr, x0, y0, (x1 - x0) * g_lyric->progress, y1 - y0);
      cairo_clip(cr);
      cairo_set_source_surface(cr, g_lyric->played, 0, 0);
      cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_GOOD);
      cairo_paint(cr);
    }
  }
  cairo_restore(cr);
  return TRUE;
}

const Button* hit_button(double x, double y) {
  GtkWidget* w = g_lyric->window;
  const double sx = g_lyric->image_width / static_cast<double>(MAX(1, gtk_widget_get_allocated_width(w)));
  const double sy = g_lyric->image_height / static_cast<double>(MAX(1, gtk_widget_get_allocated_height(w)));
  const double px = x * sx, py = y * sy;
  for (const auto& b : g_lyric->buttons) {
    if (px >= b.x0 && px < b.x1 && py >= b.y0 && py < b.y1) return &b;
  }
  return nullptr;
}

gboolean on_button_press(GtkWidget* widget, GdkEventButton* event, gpointer) {
  if (g_lyric == nullptr || event->type != GDK_BUTTON_PRESS || event->button != 1) return FALSE;
  if (hit_button(event->x, event->y) != nullptr) return TRUE;  // 按钮在松开时才触发，这里只吞掉按下事件
  if (g_lyric->locked) return TRUE;
  gtk_window_begin_move_drag(GTK_WINDOW(widget), static_cast<gint>(event->button), static_cast<gint>(event->x_root),
                             static_cast<gint>(event->y_root), event->time);
  return TRUE;
}

gboolean on_button_release(GtkWidget*, GdkEventButton* event, gpointer) {
  if (g_lyric == nullptr || event->button != 1) return FALSE;
  const Button* b = hit_button(event->x, event->y);
  if (b != nullptr) {
    g_autoptr(FlValue) args = fl_value_new_map();
    fl_value_set_string_take(args, "id", fl_value_new_string(b->id.c_str()));
    invoke("action", args);
  }
  return TRUE;
}

void set_hover(bool hovered) {
  if (g_lyric->hovered == hovered) return;
  g_lyric->hovered = hovered;
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "value", fl_value_new_bool(hovered));
  invoke("hover", args);
}

// 悬停状态靠轮询光标位置判断，而不是 enter/leave 事件：锁定后窗口收不到鼠标事件，
// 但仍需知道光标是否停在歌词上，以便显示解锁按钮。窗口隐藏后自动停止轮询。
gboolean poll_hover(gpointer) {
  if (g_lyric == nullptr) return G_SOURCE_REMOVE;
  if (g_lyric->window == nullptr || !gtk_widget_get_visible(g_lyric->window)) {
    g_lyric->hover_source = 0;
    set_hover(false);
    return G_SOURCE_REMOVE;
  }
  GdkDisplay* display = gtk_widget_get_display(g_lyric->window);
  GdkDevice* pointer = gdk_seat_get_pointer(gdk_display_get_default_seat(display));
  gint px = 0, py = 0, x = 0, y = 0, w = 0, h = 0;
  gdk_device_get_position(pointer, nullptr, &px, &py);
  gtk_window_get_position(GTK_WINDOW(g_lyric->window), &x, &y);
  gtk_window_get_size(GTK_WINDOW(g_lyric->window), &w, &h);
  set_hover(px >= x && px < x + w && py >= y && py < y + h);
  return G_SOURCE_CONTINUE;
}

gboolean report_moved(gpointer) {
  if (g_lyric == nullptr) return G_SOURCE_REMOVE;
  g_lyric->moved_source = 0;
  if (g_lyric->window == nullptr || !gtk_widget_get_visible(g_lyric->window)) return G_SOURCE_REMOVE;
  gint x = 0, y = 0;
  gtk_window_get_position(GTK_WINDOW(g_lyric->window), &x, &y);
  g_autoptr(FlValue) args = fl_value_new_map();
  fl_value_set_string_take(args, "x", fl_value_new_float(x));
  fl_value_set_string_take(args, "y", fl_value_new_float(y));
  invoke("moved", args);
  return G_SOURCE_REMOVE;
}

gboolean on_configure(GtkWidget*, GdkEventConfigure*, gpointer) {
  // 拖动时会连续触发，做 400ms 防抖后才上报位置；位置没变的上报由 Dart 端忽略。
  if (g_lyric == nullptr) return FALSE;
  if (g_lyric->moved_source != 0) g_source_remove(g_lyric->moved_source);
  g_lyric->moved_source = g_timeout_add(400, report_moved, nullptr);
  return FALSE;
}

void on_realize(GtkWidget*, gpointer) { apply_input_shape(); }

void ensure_window() {
  if (g_lyric->window != nullptr) return;
  GtkWidget* window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
  gtk_window_set_title(GTK_WINDOW(window), "Muselo Lyrics");
  gtk_window_set_decorated(GTK_WINDOW(window), FALSE);
  gtk_window_set_resizable(GTK_WINDOW(window), FALSE);
  gtk_window_set_keep_above(GTK_WINDOW(window), TRUE);
  gtk_window_set_skip_taskbar_hint(GTK_WINDOW(window), TRUE);
  gtk_window_set_skip_pager_hint(GTK_WINDOW(window), TRUE);
  gtk_window_set_accept_focus(GTK_WINDOW(window), FALSE);
  gtk_window_set_focus_on_map(GTK_WINDOW(window), FALSE);
  gtk_window_set_type_hint(GTK_WINDOW(window), GDK_WINDOW_TYPE_HINT_UTILITY);
  gtk_window_stick(GTK_WINDOW(window));
  gtk_widget_set_app_paintable(window, TRUE);
  GdkScreen* screen = gtk_widget_get_screen(window);
  GdkVisual* visual = gdk_screen_get_rgba_visual(screen);
  if (visual != nullptr) gtk_widget_set_visual(window, visual);
  gtk_widget_add_events(window, GDK_BUTTON_PRESS_MASK | GDK_BUTTON_RELEASE_MASK | GDK_STRUCTURE_MASK);
  g_signal_connect(window, "draw", G_CALLBACK(on_draw), nullptr);
  g_signal_connect(window, "button-press-event", G_CALLBACK(on_button_press), nullptr);
  g_signal_connect(window, "button-release-event", G_CALLBACK(on_button_release), nullptr);
  g_signal_connect(window, "configure-event", G_CALLBACK(on_configure), nullptr);
  g_signal_connect(window, "realize", G_CALLBACK(on_realize), nullptr);
  // 拦下 delete-event，用户无法用快捷键关掉浮窗，显隐只由应用控制。
  g_signal_connect(window, "delete-event", G_CALLBACK(gtk_true), nullptr);
  g_lyric->window = window;
}

// 处理 Dart 端调用：show / hide / images（整幅位图、裁剪区、按钮表、进度）/ progress / locked。
void method_call_cb(FlMethodChannel*, FlMethodCall* call, gpointer) {
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  if (strcmp(method, "show") == 0) {
    ensure_window();
    const int width = static_cast<int>(number_value(args, "width", 600) + 0.5);
    const int height = static_cast<int>(number_value(args, "height", 120) + 0.5);
    gtk_widget_set_size_request(g_lyric->window, width, height);
    gtk_window_resize(GTK_WINDOW(g_lyric->window), width, height);
    gtk_window_move(GTK_WINDOW(g_lyric->window), static_cast<int>(number_value(args, "x", 0)),
                    static_cast<int>(number_value(args, "y", 0)));
    gtk_widget_show(g_lyric->window);
    // keep_above 依赖窗口管理器；再手动 raise 一次，保证没有窗口管理器时（如 Xvfb）也不被主窗口盖住。
    if (GdkWindow* gdk_window = gtk_widget_get_window(g_lyric->window)) gdk_window_raise(gdk_window);
    apply_input_shape();
    if (g_lyric->hover_source == 0) g_lyric->hover_source = g_timeout_add(120, poll_hover, nullptr);
  } else if (strcmp(method, "hide") == 0) {
    if (g_lyric->window != nullptr) gtk_widget_hide(g_lyric->window);
    g_lyric->hovered = false;
  } else if (strcmp(method, "images") == 0) {
    const int width = static_cast<int>(number_value(args, "width", 0));
    const int height = static_cast<int>(number_value(args, "height", 0));
    cairo_surface_t* base = surface_from_rgba(fl_value_lookup_string(args, "base"), width, height);
    if (base != nullptr) {
      cairo_surface_t* played = surface_from_rgba(fl_value_lookup_string(args, "played"), width, height);
      if (g_lyric->base != nullptr) cairo_surface_destroy(g_lyric->base);
      if (g_lyric->played != nullptr) cairo_surface_destroy(g_lyric->played);
      g_lyric->base = base;
      g_lyric->played = played;
      g_lyric->image_width = width;
      g_lyric->image_height = height;
      FlValue* clip = fl_value_lookup_string(args, "clip");
      if (clip != nullptr && fl_value_get_type(clip) == FL_VALUE_TYPE_LIST && fl_value_get_length(clip) == 4) {
        for (size_t i = 0; i < 4; i++) {
          FlValue* v = fl_value_get_list_value(clip, i);
          g_lyric->clip[i] = fl_value_get_type(v) == FL_VALUE_TYPE_FLOAT ? fl_value_get_float(v)
                                                                          : static_cast<double>(fl_value_get_int(v));
        }
      }
      g_lyric->buttons.clear();
      FlValue* buttons = fl_value_lookup_string(args, "buttons");
      if (buttons != nullptr && fl_value_get_type(buttons) == FL_VALUE_TYPE_LIST) {
        for (size_t i = 0; i < fl_value_get_length(buttons); i++) {
          FlValue* b = fl_value_get_list_value(buttons, i);
          if (fl_value_get_type(b) != FL_VALUE_TYPE_LIST || fl_value_get_length(b) != 5) continue;
          double r[4];
          for (size_t k = 0; k < 4; k++) {
            FlValue* v = fl_value_get_list_value(b, k + 1);
            r[k] = fl_value_get_type(v) == FL_VALUE_TYPE_FLOAT ? fl_value_get_float(v)
                                                               : static_cast<double>(fl_value_get_int(v));
          }
          g_lyric->buttons.push_back({fl_value_get_string(fl_value_get_list_value(b, 0)), r[0], r[1], r[2], r[3]});
        }
      }
      g_lyric->progress = number_value(args, "progress", g_lyric->progress);
      apply_input_shape();
      if (g_lyric->window != nullptr) gtk_widget_queue_draw(g_lyric->window);
    }
  } else if (strcmp(method, "progress") == 0) {
    g_lyric->progress = number_value(args, "value", 0);
    if (g_lyric->window != nullptr) gtk_widget_queue_draw(g_lyric->window);
  } else if (strcmp(method, "locked") == 0) {
    FlValue* v = fl_value_lookup_string(args, "value");
    g_lyric->locked = v != nullptr && fl_value_get_type(v) == FL_VALUE_TYPE_BOOL && fl_value_get_bool(v);
    apply_input_shape();
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  fl_method_call_respond_success(call, nullptr, nullptr);
}

// 主窗口的 FlView（连同引擎）销毁时一起清理：移除悬停轮询和位置上报定时器、销毁浮窗，
// 保证退出过程中不会再有回调经通道访问已关闭的引擎。
void on_view_destroy(GtkWidget*, gpointer) {
  if (g_lyric == nullptr) return;
  LyricWindow* lyric = g_lyric;
  g_lyric = nullptr;
  if (lyric->hover_source != 0) g_source_remove(lyric->hover_source);
  if (lyric->moved_source != 0) g_source_remove(lyric->moved_source);
  if (lyric->window != nullptr) gtk_widget_destroy(lyric->window);
  // 故意不释放 channel：引擎此时已关闭，释放它或更换处理器都会访问已销毁的任务队列导致崩溃；
  // 进程马上就会退出，泄漏无影响。
  if (lyric->base != nullptr) cairo_surface_destroy(lyric->base);
  if (lyric->played != nullptr) cairo_surface_destroy(lyric->played);
  delete lyric;
}

}  // namespace

void desktop_lyric_window_register(FlView* view) {
  if (g_lyric != nullptr) return;
  g_lyric = new LyricWindow();
  FlEngine* engine = fl_view_get_engine(view);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_lyric->channel = fl_method_channel_new(fl_engine_get_binary_messenger(engine), "muselo/desktop_lyric_window",
                                           FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(g_lyric->channel, method_call_cb, nullptr, nullptr);
  g_signal_connect(view, "destroy", G_CALLBACK(on_view_destroy), nullptr);
}
