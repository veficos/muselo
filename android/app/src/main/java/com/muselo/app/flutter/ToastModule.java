package com.muselo.app.flutter;

import android.widget.Toast;

import java.util.List;

import io.flutter.plugin.common.BinaryMessenger;

/** 通道 com.muselo.app/toast：显示系统 Toast，支持 gravity 与像素偏移。 */
final class ToastModule extends ChannelModule {
  ToastModule(BinaryMessenger messenger, ModuleHost host) {
    super(messenger, host, "toast");
  }

  @Override
  protected boolean handle(String method, List<?> args, Reply reply) {
    if (!"showWithGravityAndOffset".equals(method)) return false;
    String message = str(args, 0);
    int duration = (int) num(args, 1);
    int gravity = (int) num(args, 2);
    int x = (int) num(args, 3);
    int y = (int) num(args, 4);
    host.main.post(() -> {
      Toast toast = Toast.makeText(host.context, message, duration);
      toast.setGravity(gravity, x, y);
      toast.show();
    });
    reply.success(null);
    return true;
  }
}
