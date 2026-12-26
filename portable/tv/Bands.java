package org.micro23.micropandora.tv32;

import android.media.*;
import java.io.*;
import java.nio.*;
import java.util.*;

/** Decode the same private track descriptor as MediaPlayer. Never opens the microphone. */
final class Bands {
  volatile boolean stop;
  volatile int count;
  // The volatile count publishes completed rows to the UI. Allocate the
  // index and FFT buffers on the decoder thread, only for a usable track.
  private float[][] frames;

  float[] at(int ms) {
    int i = Math.max(0, ms / 25);
    return i < count ? frames[i] : null;
  }

  void decode(MediaExtractor ex) {
    MediaCodec codec = null;
    try {
      android.os.Process.setThreadPriority(8);
      MediaFormat fmt = null;
      for (int n = 0; n < ex.getTrackCount(); n++) {
        MediaFormat f = ex.getTrackFormat(n);
        if (f.getString("mime").startsWith("audio/")) {
          fmt = f;
          ex.selectTrack(n);
          break;
        }
      }
      if (fmt == null || stop) return;
      frames = new float[60000][];
      Stereo fft = new Stereo();
      int remaining = 0;
      codec = MediaCodec.createDecoderByType(fmt.getString("mime"));
      codec.configure(fmt, null, null, 0);
      codec.start();
      MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
      boolean eos = false, floating = false;
      int channels = fmt.getInteger("channel-count"), rate = fmt.getInteger("sample-rate");
      int idle = 0;
      while (!stop && count < frames.length && idle++ < 400) {
        if (!eos) {
          int i = codec.dequeueInputBuffer(3000);
          if (i >= 0) {
            ByteBuffer in = codec.getInputBuffer(i);
            in.clear();
            int len = ex.readSampleData(in, 0);
            if (len < 0) {
              eos = true;
              codec.queueInputBuffer(i, 0, 0, 0, 4);
            } else {
              codec.queueInputBuffer(i, 0, len, ex.getSampleTime(), 0);
              ex.advance();
            }
          }
        }
        int k = codec.dequeueOutputBuffer(info, 4000);
        if (k == -2) {
          MediaFormat f = codec.getOutputFormat();
          channels = f.getInteger("channel-count");
          rate = f.getInteger("sample-rate");
          floating =
              f.containsKey("pcm-encoding")
                  && f.getInteger("pcm-encoding") == AudioFormat.ENCODING_PCM_FLOAT;
        }
        if (k < 0) continue;
        idle = 0;
        if (info.size > 0) {
          ByteBuffer pcm = codec.getOutputBuffer(k).order(ByteOrder.LITTLE_ENDIAN);
          int stride = (floating ? 4 : 2) * channels;
          while (pcm.remaining() >= stride && count < frames.length) {
            int next = pcm.position() + stride;
            float l = floating ? pcm.getFloat() : pcm.getShort() / 32768f;
            float r = channels < 2 ? l : floating ? pcm.getFloat() : pcm.getShort() / 32768f;
            pcm.position(next);
            fft.add(l, r);
            remaining -= Stereo.FPS;
            if (remaining <= 0) {
              remaining += rate;
              frames[count] = fft.transform(rate);
              count++;
            }
          }
        }
        codec.releaseOutputBuffer(k, false);
        if ((info.flags & 4) != 0) break;
        if (count % 100 == 0) Thread.sleep(20);
      }
      if (!stop) android.util.Log.i("MicroBands", "Analyzed frames " + count);
    } catch (Exception e) {
      android.util.Log.w("MicroBands", "Decoder " + e.getClass().getSimpleName());
    } finally {
      ex.release();
      if (codec != null) codec.release();
    }
  }
}
