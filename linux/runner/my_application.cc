#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include "flutter/generated_plugin_registrant.h"
#include "desktop_lyric_window.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  // 主窗口。创建后若再次收到 activate（用户又启动了一次 Muselo），只把它调到前台。
  GtkWindow* window;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Flutter 渲染出第一帧后才显示窗口，避免启动时闪一下黑屏。
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// GApplication::activate：首次创建主窗口，之后只负责把已有窗口调到前台。
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  // 单实例：应用以唯一 ID 注册到会话总线，后启动的进程会把 activate 转发到这里然后自行退出。
  // 窗口被收进托盘（隐藏）或最小化时，present 会同时显示并还原它。
  if (self->window != nullptr) {
    gtk_window_present(self->window);
    return;
  }
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;

  // 标题栏由 Flutter 自绘（lib/desktop/shell/title_bar.dart）。这里塞一个空的 titlebar：GTK 仍按客户端装饰
  // 绘制阴影、圆角和可拖拽缩放的边缘，但不再显示系统标题栏。窗口标题仍需设置，任务栏、窗口切换器和
  // 无障碍工具都会读取它。
  GtkWidget* empty_titlebar = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
  // 必须清掉主题给 .titlebar 的最小高度、内边距和背景，否则仍会露出一条空白标题栏。
  g_autoptr(GtkCssProvider) css = gtk_css_provider_new();
  gtk_css_provider_load_from_data(
      css, "* { min-height: 0; padding: 0; margin: 0; border: none; background: none; box-shadow: none; }", -1, nullptr);
  gtk_style_context_add_provider(gtk_widget_get_style_context(empty_titlebar), GTK_STYLE_PROVIDER(css),
                                 GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
  gtk_widget_set_size_request(empty_titlebar, -1, 0);
  gtk_widget_show(empty_titlebar);
  gtk_window_set_titlebar(window, empty_titlebar);
  gtk_window_set_title(window, "Muselo");

  gtk_window_set_default_size(window, 1280, 800);
  // 最小尺寸须与 lib/desktop/window.dart 的 minimumSize 保持一致。
  GdkGeometry hints = {};
  hints.min_width = 760;
  hints.min_height = 540;
  gtk_window_set_geometry_hints(window, nullptr, &hints, GDK_HINT_MIN_SIZE);

  // 窗口图标取 bundle 里 flutter_assets 中的应用图标，路径相对于可执行文件定位。
  g_autofree gchar* exe = g_file_read_link("/proc/self/exe", nullptr);
  if (exe != nullptr) {
    g_autofree gchar* dir = g_path_get_dirname(exe);
    g_autofree gchar* icon = g_build_filename(dir, "data", "flutter_assets", "assets", "images", "muselo-logo.png", nullptr);
    gtk_window_set_icon_from_file(window, icon, nullptr);
  }

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // FlView 背景色（首帧前可见）；需要透明时可改成 #00000000。
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // 等首帧再显示窗口；view 需要先 realize 才会开始渲染。
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  desktop_lyric_window_register(view);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// GApplication::local_command_line：记下传给 Dart 入口的参数，注册到会话总线并触发 activate。
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // 第一个参数是程序名，不传给 Dart。
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// GApplication::startup：目前没有额外工作。
static void my_application_startup(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// GApplication::shutdown：目前没有额外工作。
static void my_application_shutdown(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// GObject::dispose：释放保存的 Dart 入口参数。
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // 把程序名设为应用 ID，桌面环境才能把运行中的窗口对应到 .desktop 文件（图标、任务栏分组）。
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     static_cast<GApplicationFlags>(0), nullptr));
}
