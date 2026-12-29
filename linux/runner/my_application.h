#ifndef FLUTTER_MY_APPLICATION_H_
#define FLUTTER_MY_APPLICATION_H_

#include <gtk/gtk.h>

G_DECLARE_FINAL_TYPE(MyApplication,
                     my_application,
                     MY,
                     APPLICATION,
                     GtkApplication)

/**
 * 创建承载 Flutter 引擎的 GTK 应用实例（单实例，应用 ID 见 APPLICATION_ID）。
 */
MyApplication* my_application_new();

#endif  // FLUTTER_MY_APPLICATION_H_
