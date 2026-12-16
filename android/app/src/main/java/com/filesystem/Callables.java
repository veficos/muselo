package com.filesystem;

import com.facebook.react.bridge.ReactApplicationContext;

import java.io.IOException;
import java.util.concurrent.Callable;

public class Callables {
  static class ReadFile implements Callable<Object> {
    private final ReactApplicationContext context;
    private final String filePath;
    private final String encoding;
    public ReadFile(ReactApplicationContext context, String filePath, String encoding) {
      this.context = context;
      this.filePath = filePath;
      this.encoding = encoding;
    }
    @Override
    public String call() throws IOException {
      return FileSystem.readFile(this.context, this.filePath, this.encoding);
    }
  }
  static class Cp implements Callable<Object> {
    private final ReactApplicationContext context;
    private final String fromPath;
    private final String toPath;
    public Cp(ReactApplicationContext context, String fromPath, String toPath) {
      this.context = context;
      this.fromPath = fromPath;
      this.toPath = toPath;
    }
    @Override
    public Object call() throws IOException {
      FileSystem.cp(this.context, this.fromPath, this.toPath);
      return null;
    }
  }
}
