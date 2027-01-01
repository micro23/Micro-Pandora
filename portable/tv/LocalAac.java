package org.micro23.micropandora.tv32;

import android.content.Context;
import android.media.AudioFormat;
import android.media.MediaCodec;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.media.MediaPlayer;
import android.net.Uri;
import android.os.SystemClock;
import java.io.*;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.function.BooleanSupplier;

/** Last resort for a local AAC file that MediaPlayer ended immediately.
 * Decode on the audio worker, one codec buffer at a time. A private, unlinked
 * file lets Android play and seek the PCM without retaining a song in RAM. */
final class LocalAac {
  private LocalAac() {}

  private static final int MAX_BYTES = 128 * 1024 * 1024;
  private static final int RESERVE = 32 * 1024 * 1024;

  static void open(Context context, Uri uri, File copy, MediaPlayer player, int duration,
      BooleanSupplier cancelled) throws IOException {
    if (cancelled.getAsBoolean()) throw new InterruptedIOException();
    MediaExtractor source = new MediaExtractor();
    try {
      if (copy != null) {
        try (FileInputStream in = new FileInputStream(copy)) { source.setDataSource(in.getFD()); }
      } else if ("content".equals(uri.getScheme())) source.setDataSource(context, uri, null);
      else throw new IOException("Local files only");

      for (int track = 0; track < source.getTrackCount(); track++) {
        MediaFormat input = source.getTrackFormat(track);
        String mime = input.getString(MediaFormat.KEY_MIME);
        if (mime == null || !mime.startsWith("audio/")) continue;
        if (!MediaFormat.MIMETYPE_AUDIO_AAC.equals(mime)) break;
        source.selectTrack(track);
        File cache = context.getCacheDir();
        File temp = File.createTempFile("local-aac-", ".tmp", cache);
        try (RandomAccessFile wav = new RandomAccessFile(temp, "rw");
             FileInputStream playback = new FileInputStream(temp)) {
          if (!temp.delete()) throw new IOException("Cannot unlink audio cache");
          MediaCodec codec = MediaCodec.createDecoderByType(mime);
          try {
            codec.configure(input, null, null, 0);
            codec.start();
            decode(source, codec, wav, cache, duration, cancelled);
          } finally { codec.release(); }
          // Pass only a read-only descriptor across the media service boundary.
          // setDataSource duplicates it before returning.
          if (cancelled.getAsBoolean()) throw new InterruptedIOException();
          player.setDataSource(playback.getFD(), 0, wav.length());
        } finally {
          if (temp.exists()) temp.delete();
        }
        return;
      }
      throw new IOException("Not AAC");
    } finally { source.release(); }
  }

  private static void decode(MediaExtractor source, MediaCodec codec, RandomAccessFile out,
      File cache, int duration, BooleanSupplier cancelled) throws IOException {
    long deadline = SystemClock.elapsedRealtime() + 60000;
    MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
    boolean ended = false;
    int rate = 0, channels = 0, size = 0, nextCheck = 0;
    boolean checkFormat = true;
    out.seek(44);
    while (true) {
      if (cancelled.getAsBoolean() || Thread.currentThread().isInterrupted()
          || SystemClock.elapsedRealtime() >= deadline) throw new InterruptedIOException();
      if (!ended) {
        int input = codec.dequeueInputBuffer(1000);
        if (input >= 0) {
          ByteBuffer data = codec.getInputBuffer(input);
          data.clear();
          int n = source.readSampleData(data, 0);
          if (n < 0) {
            codec.queueInputBuffer(input, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
            ended = true;
          } else {
            codec.queueInputBuffer(input, 0, n, source.getSampleTime(), 0);
            source.advance();
          }
        }
      }
      int index = codec.dequeueOutputBuffer(info, 1000);
      if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) checkFormat = true;
      if (index < 0) continue;
      try {
        if (info.size > 0 && (info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
          if (checkFormat) {
            MediaFormat pcm = codec.getOutputFormat(index);
            if (size != 0 && (rate != pcm.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                || channels != pcm.getInteger(MediaFormat.KEY_CHANNEL_COUNT)))
              throw new IOException("PCM format changed during playback");
            checkFormat = false;
            rate = pcm.getInteger(MediaFormat.KEY_SAMPLE_RATE);
            channels = pcm.getInteger(MediaFormat.KEY_CHANNEL_COUNT);
            if (rate < 8000 || rate > 96000 || channels < 1 || channels > 2
                || (pcm.containsKey(MediaFormat.KEY_PCM_ENCODING)
                    && pcm.getInteger(MediaFormat.KEY_PCM_ENCODING) != AudioFormat.ENCODING_PCM_16BIT))
              throw new IOException("Unsupported PCM format");
          }
          if (size >= nextCheck) {
            long expected = (long) rate * channels * 2 * duration / 1000;
            if (expected > MAX_BYTES || cache.getUsableSpace() < RESERVE + Math.max(1048576, expected - size))
              throw new IOException("Not enough space for decoded audio");
            nextCheck = size + 1048576;
          }
          if (info.size > MAX_BYTES - size) throw new IOException("Audio too long");
          ByteBuffer data = codec.getOutputBuffer(index);
          data.limit(info.offset + info.size);
          data.position(info.offset);
          while (data.hasRemaining()) {
            if (out.getChannel().write(data) <= 0) throw new IOException("Short PCM write");
          }
          size += info.size;
        }
      } finally { codec.releaseOutputBuffer(index, false); }
      if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break;
    }
    int frame = channels * 2;
    if (size == 0 || size % frame != 0 || Math.abs(1000L * size / (rate * frame) - duration) > 1000)
      throw new IOException("Incomplete decoded audio");
    out.seek(0);
    out.write(header(rate, channels, size));
  }

  static byte[] header(int rate, int channels, int size) {
    int frame = channels * 2;
    return ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        .putInt(0x46464952).putInt(36 + size).putInt(0x45564157) // RIFF, WAVE
        .putInt(0x20746d66).putInt(16).putShort((short) 1).putShort((short) channels)
        .putInt(rate).putInt(rate * frame).putShort((short) frame).putShort((short) 16)
        .putInt(0x61746164).putInt(size).array(); // data
  }
}
