package com.localmediametadata.media3;

import android.net.Uri;
import android.util.Log;

import androidx.annotation.NonNull;
import androidx.annotation.OptIn;
import androidx.documentfile.provider.DocumentFile;
import androidx.media3.common.Format;
import androidx.media3.common.MediaItem;
import androidx.media3.common.Metadata;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.inspector.MetadataRetriever;
import androidx.media3.exoplayer.source.TrackGroupArray;
import androidx.media3.extractor.metadata.flac.PictureFrame;
import androidx.media3.extractor.metadata.id3.ApicFrame;

import com.facebook.react.bridge.Promise;
import com.facebook.react.bridge.ReactApplicationContext;
import com.google.common.util.concurrent.FutureCallback;
import com.google.common.util.concurrent.Futures;
import com.google.common.util.concurrent.ListenableFuture;
import com.localmediametadata.Utils;

import org.jaudiotagger.tag.id3.valuepair.ImageFormats;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.concurrent.Executor;

@OptIn(markerClass = UnstableApi.class)
public class MetadataMedia3 {
  private static class ThreadPerTaskExecutor implements Executor {
    public void execute(Runnable r) {
      new Thread(r).start();
    }
  }

  private static String writePic(ReactApplicationContext context, String filePath, String picDir, String mimeType, byte[] data) {
    File dir = new File(picDir);
    if (!dir.exists() && !dir.mkdirs()) return "";
    DocumentFile dFile = DocumentFile.fromSingleUri(context, Uri.parse(filePath));
    String ext = ImageFormats.getFormatForMimeType(mimeType);
    ext = ext == null ? "jpg" : ext.toLowerCase();
    File picFile = new File(picDir, Utils.getName(dFile.getName()) + "." + ext);
    try (FileOutputStream fos = new FileOutputStream(picFile)) {
      fos.write(data);
    } catch (IOException e) {
      e.printStackTrace();
      return "";
    }
    return picFile.getPath();
  }
  public static void readPic(ReactApplicationContext context, String uri, String picDir, Promise promise) {
    // Media3 1.11：MetadataRetriever 移到 media3-inspector，改为 Builder 创建、用完 close。
    MetadataRetriever retriever = new MetadataRetriever.Builder(context, MediaItem.fromUri(uri)).build();
    ListenableFuture<TrackGroupArray> trackGroupsFuture = retriever.retrieveTrackGroups();
    trackGroupsFuture.addListener(retriever::close, Runnable::run);
    Futures.addCallback(trackGroupsFuture, new FutureCallback<>() {
      @Override
      public void onSuccess(TrackGroupArray trackGroups) {
        for (int i = 0; i < trackGroups.length; i++) {
          Format format = trackGroups.get(i).getFormat(0);
          Metadata metadata = format.metadata;
          if (metadata == null) continue;
          for(int i2 = 0; i2 < metadata.length(); i2++) {
            Metadata.Entry entry = metadata.get(i2);
            if (entry instanceof ApicFrame) {
              ApicFrame pic = (ApicFrame) entry;
              if ("APIC".equals(pic.id) && pic.pictureType == 3) {
                promise.resolve(writePic(context, uri, picDir, pic.mimeType, pic.pictureData));
                return;
              }
            } else if (entry instanceof PictureFrame) {
              PictureFrame pic = (PictureFrame) entry;
              if (pic.pictureType == 3) {
                promise.resolve(writePic(context, uri, picDir, pic.mimeType, pic.pictureData));
                return;
              }
            }
          }
          promise.resolve("");
        }
      }

      @Override
      public void onFailure(@NonNull Throwable t) {
        Log.d(Utils.LOG, "error: " + t);
        promise.reject("-1", "read failed: " + t.getMessage());
      }
    }, new ThreadPerTaskExecutor());
  }
}
