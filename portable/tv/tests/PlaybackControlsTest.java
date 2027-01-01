package org.micro23.micropandora.tv32;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import static org.micro23.micropandora.tv32.PlaybackControls.TimedSong;

public final class PlaybackControlsTest {
  static void check(boolean condition) {
    if (!condition) throw new AssertionError();
  }

  static int syncSafe(int n) {
    return (n & 127) | (n >> 7) << 8;
  }

  static byte[] packet(int version, String title, String artist) {
    ByteBuffer out = ByteBuffer.allocate(2048);
    out.put(new byte[]{'I','D','3',(byte)version,0,0}).putInt(0);
    for (String key : new String[]{"TIT2", "TPE1"}) {
      if (key.equals("TPE1") && artist == null) continue;
      byte[] raw = (key.equals("TIT2") ? title : artist).getBytes(version == 4 ?
          StandardCharsets.UTF_8 : StandardCharsets.UTF_16);
      out.put(key.getBytes(StandardCharsets.US_ASCII));
      out.putInt(version == 4 ? syncSafe(raw.length+1) : raw.length+1);
      out.putShort((short)0).put((byte)(version == 4 ? 3 : 1)).put(raw);
    }
    out.putInt(6,syncSafe(out.position()-10));
    return Arrays.copyOf(out.array(),out.position());
  }

  static void timedMetadata() {
    for (int version : new int[]{3, 4}) {
      String title = "É" + new String(new char[142]).replace('\0','T');
      byte[] valid = packet(version, title, "Fixture artist");
      TimedSong song = TimedSong.read(valid, "FM");
      check(song != null && song.title.equals(title) && song.artist.equals("Fixture artist"));
      for (int i = 0; i < valid.length; i++) check(TimedSong.read(Arrays.copyOf(valid,i), "FM") == null);
      valid[14] = (byte)255;
      check(TimedSong.read(valid, "FM") == null);
    }
    check(TimedSong.read(packet(4,"Artist - Title",null),"FM").artist.equals("Artist"));
    check(TimedSong.read(packet(3,"Station ID","Artist"),"FM") == null);
    check(TimedSong.read(packet(3,"Title","FM"),"FM") == null);
    check(TimedSong.read(packet(4,"Bad\nTitle","Artist"),"FM") == null);
    check(TimedSong.read(packet(4,"https://example.invalid","Artist"),"FM") == null);
    check(TimedSong.read(new byte[65537], "FM") == null);
    TimedSong icy = TimedSong.read("StreamTitle='Artist - Title';StreamUrl='';".getBytes(StandardCharsets.UTF_8),"FM");
    check(icy != null && icy.artist.equals("Artist") && icy.title.equals("Title"));
    check(TimedSong.read("StreamTitle='A - B - C';".getBytes(StandardCharsets.UTF_8),"FM") == null);
    check(TimedSong.read("StreamTitle='Unknown - Title';".getBytes(StandardCharsets.UTF_8),"FM") == null);
    check(TimedSong.read("StreamTitle='Artist - Title".getBytes(StandardCharsets.UTF_8),"FM") == null);
    System.out.println("Bounded ID3v2.3, ID3v2.4 and ICY title parsing, truncation and ad rejection passed");
  }

  static void pendingCompletion() {
    PlaybackControls.PlaybackIntent song = new PlaybackControls.PlaybackIntent();
    check(song.autoplay && song.takeCompletion(true) == null);
    check(song.acceptsReport(song, false) && !song.acceptsReport(song, true));
    // Finish during a rating, skip or snooze request. Only drain the end
    // for an action that leaves this song in place (including a rejection).
    song.actionPending = true;
    song.completed = true;
    check(song.takeCompletion(false) == null && song.takeCompletion(true) == null);
    check(!song.acceptsReport(song, false));
    song.actionPending = false;
    check("ended".equals(song.takeCompletion(false)));
    check(song.takeCompletion(false) == null && song.takeCompletion(true) == null);
    // A lost end response needs explicit Play, even after duplicate callbacks.
    song.endFailed();
    check(song.takeCompletion(false) == null);
    check("recover-end".equals(song.takeCompletion(true)));
    check(song.takeCompletion(true) == null);
    song.endFailed();
    check("recover-end".equals(song.takeCompletion(true)));
    check(song.takeCompletion(false) == null);

    // A successful skip hands playback to another intent. The old end and
    // any delayed transport reports belong only to the discarded player.
    PlaybackControls.PlaybackIntent old = new PlaybackControls.PlaybackIntent();
    old.actionPending = old.completed = true;
    PlaybackControls.PlaybackIntent next = new PlaybackControls.PlaybackIntent();
    check(!old.acceptsReport(next, false) && !song.acceptsReport(next, false));
    check(old.takeCompletion(false) == null && next.takeCompletion(false) == null);
    next.autoplay = false;
    next.completed = true;
    check(next.takeCompletion(false) == null);
    next.autoplay = true;
    check("ended".equals(next.takeCompletion(true)) && next.takeCompletion(false) == null);
    System.out.println("Deferred song completion, lost-response retry, pause and stale reports passed");
  }

  public static void main(String[] args) {
    PlaybackControls.PlaybackIntent local = new PlaybackControls.PlaybackIntent();
    check(!local.endedAtStart(500, 0, 120021));
    local.startedLocal(500);
    check(local.endedAtStart(900, 0, 120021));
    check(local.endedAtStart(3000, 21, 10000));
    check(!local.endedAtStart(400, 0, 120021));
    check(!local.endedAtStart(900, 0, -1));
    check(!local.endedAtStart(900, 0, 9999));
    check(!local.endedAtStart(900, 119994, 120021));
    check(!local.endedAtStart(900, -1, 120021));
    local.startedLocal(121000);
    check(!local.endedAtStart(121001, 0, 120021));
    local.retryLocal();
    check(!local.endedAtStart(900, 0, 120021));
    local.startedLocal(700);
    check(local.endedAtStart(900, 0, 120021));
    local.completed = true;
    check(!local.endedAtStart(900, 0, 120021));
    pendingCompletion();
    timedMetadata();
    PlaybackControls button = PlaybackControls.move(2, -1);
    check(button == PlaybackControls.TIRED && button.command.equals("snooze"));
    button = PlaybackControls.move(button.ordinal(), -1);
    check(button == PlaybackControls.DOWN && button.command.equals("rate") && button.rating.equals("DOWN"));
    check(PlaybackControls.move(button.ordinal(), -1) == null);
    button = PlaybackControls.move(2, 1);
    check(button == PlaybackControls.SKIP);
    button = PlaybackControls.move(button.ordinal(), 1);
    check(button == PlaybackControls.UP && button.command.equals("rate") && button.rating.equals("UP"));
    check(!PlaybackControls.DOWN.enabled(false, true, true, true));
    check(PlaybackControls.DOWN.enabled(true, true, false, false));
    check(!PlaybackControls.TIRED.enabled(true, true, false, false));
    check(PlaybackControls.TIRED.enabled(true, false, true, false));
    check(!PlaybackControls.UP.enabled(true, false, true, false));
    check(PlaybackControls.PLAY.enabled(true, false, false, false));
    check(!PlaybackControls.SKIP.enabled(true, true, true, false));
    check(PlaybackControls.SKIP.enabled(true, false, false, true));
    check(PlaybackControls.move(5, 1) == PlaybackControls.FULL_SCREEN);
    // The only live transport target is Play. Skip the hidden buttons in
    // both directions, even on the first frame of a station change.
    for (int i = 0; i < 5; i++) {
      check(PlaybackControls.move(i, -1, true) == null);
      check(PlaybackControls.move(i, 1, true) == PlaybackControls.FULL_SCREEN);
      check(PlaybackControls.move(i, -1, false) == PlaybackControls.move(i, -1));
    }
    check(HeaderControls.move(HeaderControls.FULL_SCREEN.ordinal(), 1) == HeaderControls.VISUALIZER);
    check(HeaderControls.move(HeaderControls.SETTINGS.ordinal(), -1) == HeaderControls.LYRICS);
    check(PlaybackControls.liveStatus(false, false, false, false, 0).startsWith("Connecting"));
    check(PlaybackControls.liveStatus(false, false, false, false, 2).contains("2 / 3"));
    check(PlaybackControls.liveStatus(false, false, true, true, 1).startsWith("Buffering"));
    check(PlaybackControls.liveStatus(false, false, true, false, 1).isEmpty());
    check(PlaybackControls.liveStatus(false, true, false, false, 2).startsWith("Paused"));
    check(PlaybackControls.liveStatus(true, true, false, false, 3).contains("retry"));
    PlaybackControls.Broadcast item = new PlaybackControls.Broadcast();
    check(!item.update("", "Artist") && !item.requestLyrics());
    check(item.update("Title", "Artist") && item.requestLyrics() && !item.requestLyrics());
    int revision = item.revision;
    item.lyrics = "fixture";
    check(!item.update(" Title", "Artist ") && item.revision == revision && item.lyrics.equals("fixture"));
    check(item.update("Another", "Artist") && item.revision != revision && item.lyrics == null);
    check(item.requestLyrics() && item.update("", "") && !item.hasSong() && !item.requestLyrics());
  }
}
