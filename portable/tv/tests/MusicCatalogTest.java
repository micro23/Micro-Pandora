package org.micro23.micropandora.tv32;

import java.util.*;

public class MusicCatalogTest {
  static void check(boolean yes) {if(!yes) throw new AssertionError();}
  public static void main(String[] args) {
    check(MusicCatalog.audio("audio/flac","Track"));
    check(MusicCatalog.audio("application/octet-stream","Track.Opus"));
    check(MusicCatalog.audio(null,"Track.mp3"));
    check(!MusicCatalog.audio("application/x-mpegurl","list.m3u"));
    check(!MusicCatalog.audio("image/png","cover.png"));
    check(MusicCatalog.safeHttps("https://music.example:8443/library/track.flac"));
    for(String denied:Arrays.asList("http://host/a.mp3", "file:///a.mp3", "content://provider/a.mp3",
        "https://person:secret@host/a.mp3","https:///a.mp3","https://host/a.mp3#private")) check(!MusicCatalog.safeHttps(denied));
    List<String> items=MusicCatalog.readM3u("https://music.example/mix/list.m3u",
        Arrays.asList("#EXTM3U","#EXTINF:120,Song label","./track.mp3","./track.mp3",
            "http://elsewhere/track.mp3","file:///secrets.wav","https://other.example/a.flac",
            "mixed http://url", "blank-image.png"));
    check(items.equals(Arrays.asList("https://music.example/mix/track.mp3","https://other.example/a.flac")));
    try {
      MusicCatalog.readM3u("https://video.example/a.m3u8",Arrays.asList("#EXTM3U","#EXT-X-VERSION:3","seg.mp3"));
      throw new AssertionError("HLS is not a collection of songs.");
    } catch(IllegalArgumentException expected) {}
    check("Home recording".equals(MusicCatalog.title("Home recording.flac")));
    System.out.println("Personal-music audio types, HTTPS boundaries and normal M3U routing passed.");
  }
}
