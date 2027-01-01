package org.micro23.micropandora.tv32;

import java.nio.charset.Charset;
import java.nio.charset.StandardCharsets;
import java.util.Locale;

/** Playback row in display order. Stations is one step left of the first button. */
enum PlaybackControls {
  DOWN("Thumbs down", "rate", "DOWN"),
  TIRED("Snooze", "snooze", ""),
  PLAY("", "", ""),
  SKIP("Skip forward", "", ""),
  UP("Thumbs up", "rate", "UP"),
  FULL_SCREEN("Select for full screen", "", "");

  final String label, command, rating;

  PlaybackControls(String label, String command, String rating) {
    this.label = label;
    this.command = command;
    this.rating = rating;
  }

  boolean enabled(boolean active, boolean canRate, boolean canSnooze, boolean canSkip) {
    if (this == FULL_SCREEN) return true;
    if (!active) return false;
    if (this == PLAY) return true;
    if (this == SKIP) return canSkip;
    if (this == TIRED) return canSnooze;
    return canRate;
  }

  static String liveStatus(boolean unavailable, boolean retry, boolean ready, boolean buffering, int attempts) {
    if (unavailable) return "Station unavailable   ·   Play to retry";
    if (retry) return "Paused   ·   Play to rejoin";
    if (!ready) return attempts == 0 ? "Connecting…" : "Reconnecting…   " + attempts + " / 3";
    return buffering ? "Buffering…" : "";
  }

  // Each prepared player owns one instance. A late callback cannot advance its successor.
  static final class PlaybackIntent {
    boolean autoplay = true;
    boolean actionPending, completed, delivered;
    private boolean retryEnd;
    private long firstStart = -1;

    // Some TV players announce completion immediately after start at position
    // zero. A pause/resume near the real end must not restart a whole song.
    void startedLocal(long now) {
      if (firstStart < 0) firstStart = now;
    }

    void retryLocal() {
      firstStart = -1;
    }

    boolean endedAtStart(long now, int position, int duration) {
      return firstStart >= 0 && now >= firstStart && now - firstStart <= 2500
          && duration >= 10000 && position >= 0 && position <= 250 && !completed;
    }

    // Feedback, snooze or skip may return a replacement track. Hold the
    // completion until the response proves this player is still current.
    String takeCompletion(boolean explicitPlay) {
      if (!autoplay || !completed || actionPending) return null;
      if (!delivered) {
        delivered = true;
        return "ended";
      }
      // A lost response can mean Pandora already advanced. Reconcile once
      // per Play press. A second native completion must never retry it.
      if (!explicitPlay || !retryEnd) return null;
      retryEnd = false;
      return "recover-end";
    }

    void endFailed() {
      retryEnd = true;
    }

    boolean acceptsReport(PlaybackIntent current, boolean changing) {
      return this == current && !changing && !completed;
    }
  }

  static final class Broadcast {
    String title = "", artist = "", lyrics;
    volatile int revision;
    private boolean requested;
    boolean hasSong() { return !title.isEmpty() && !artist.isEmpty(); }
    boolean update(String title, String artist) {
      title = title.trim();
      artist = artist.trim();
      if (title.isEmpty() || artist.isEmpty()) title = artist = "";
      if (this.title.equals(title) && this.artist.equals(artist)) return false;
      this.title = title;
      this.artist = artist;
      lyrics = null;
      requested = false;
      revision++;
      return true;
    }
    boolean requestLyrics() {
      if (!hasSong() || requested) return false;
      requested = true;
      return true;
    }
  }

  /** Text-only metadata supplied by the existing player. Never parse
   * artwork, compressed/encrypted frames or an unbounded metadata block. */
  static final class TimedSong {
    static final int MAX_PACKET = 65536;
    final String title, artist;

    private TimedSong(String title, String artist) {
      this.title = title;
      this.artist = artist;
    }

    static TimedSong read(byte[] packet, String station) {
      if (packet == null || packet.length < 10 || packet.length > MAX_PACKET) return null;
      String artist = "", title = "";
      if (packet[0] == 'I' && packet[1] == 'D' && packet[2] == '3') {
        int version = packet[3], length = number(packet, 6, true);
        if ((version != 3 && version != 4) || packet[5] != 0 || length < 10 || length > packet.length - 10)
          return null;
        int end = length + 10, pos = 10;
        for (int n = 0; n < 64 && pos <= end - 10 && packet[pos] != 0; n++) {
          int size = number(packet, pos + 4, version == 4);
          if (size < 0 || size > end - pos - 10) return null;
          if (packet[pos] == 'T' && packet[pos + 9] == 0) {
            String key = new String(packet, pos, 4, StandardCharsets.US_ASCII);
            if (key.equals("TIT2") || key.equals("TPE1")) {
              if (size <= 1 || size > 1536) return null;
              Charset charset;
              switch (packet[pos + 10]) {
                case 0: charset = StandardCharsets.ISO_8859_1; break;
                case 1: charset = StandardCharsets.UTF_16; break;
                case 2: charset = StandardCharsets.UTF_16BE; break;
                case 3: charset = StandardCharsets.UTF_8; break;
                default: return null;
              }
              String value = new String(packet, pos + 11, size - 1, charset).trim();
              if (key.equals("TIT2")) title = value;
              else artist = value;
            }
          }
          pos += 10 + size;
        }
      } else {
        if (packet.length > 4096) return null;
        String text = new String(packet, StandardCharsets.UTF_8);
        if (!text.startsWith("StreamTitle='")) return null;
        int end = text.indexOf("';", 13);
        if (end < 0) return null;
        title = text.substring(13, end).trim();
      }
      if (artist.isEmpty()) {
        int cut = title.indexOf(" - ");
        if (cut < 1 || cut != title.lastIndexOf(" - ")) return null;
        artist = title.substring(0, cut).trim();
        title = title.substring(cut + 3).trim();
      }
      if (artist.equalsIgnoreCase(title) || !clean(title, station) || !clean(artist, station)) return null;
      return new TimedSong(title, artist);
    }

    private static int number(byte[] bytes, int offset, boolean syncSafe) {
      int value = 0;
      for (int j = 0; j < 4; j++) {
        int b = bytes[offset + j] & 255;
        if (syncSafe && b >= 128) return -1;
        value = (value << (syncSafe ? 7 : 8)) | b;
      }
      return value;
    }

    private static boolean clean(String value, String station) {
      if (value.isEmpty() || value.length() > 180 || value.equalsIgnoreCase(station)) return false;
      for (int i = 0; i < value.length(); i++) {
        char c = value.charAt(i);
        if (Character.isISOControl(c) || Character.getType(c) == Character.FORMAT
            || c == '\ufffd' || c == '<' || c == '>' || c == '\u2028' || c == '\u2029') return false;
      }
      String text = value.toLowerCase(Locale.ROOT);
      return !text.contains("://") && !text.contains("www.") && !text.contains("adwtag=")
          && !text.contains("adtype=") && !text.contains("adbreak=")
          && !text.equals("unknown") && !text.equals("unknown artist") && !text.equals("unknown title")
          && !text.equals("advertisement") && !text.equals("live") && !text.equals("ad break")
          && !text.equals("station id") && !text.equals("commercial break") && !text.equals("various artists");
    }
  }

  static PlaybackControls move(int column, int direction) {
    return move(column, direction, false);
  }

  static PlaybackControls move(int column, int direction, boolean live) {
    // Live streams have no ratings, snooze or skip targets.
    if (live) return direction < 0 ? null : FULL_SCREEN;
    int next = column + direction;
    return next < 0 ? null : values()[Math.min(next, FULL_SCREEN.ordinal())];
  }
}
