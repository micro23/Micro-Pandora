package org.micro23.micropandora.tv32;

import java.net.URI;
import java.util.*;

final class MusicCatalog {
  static final int MAX_TRACKS=10000, MAX_FOLDERS=1500, MAX_DEPTH=16;
  static boolean audio(String mime, String name) {
    if(mime!=null && mime.startsWith("audio/") && !mime.equals("audio/x-mpegurl")) return true;
    String n=name.toLowerCase(Locale.ROOT);
    return n.matches(".*\\.(mp3|m4a|aac|wav|ogg|oga|opus|flac|mp4|aif|aiff|amr|mid|midi)$");
  }
  static boolean safeHttps(String s) {
    try {
      URI u=URI.create(s);
      return "https".equalsIgnoreCase(u.getScheme()) && u.getHost()!=null && u.getUserInfo()==null
          && u.getFragment()==null;
    } catch(IllegalArgumentException e) { return false; }
  }
  static List<String> readM3u(String base, List<String> lines) {
    List<String> result=new ArrayList<>();
    Set<String> seen=new HashSet<>();
    for(String line:lines) {
      String s=line.trim();
      if(s.startsWith("#EXT-X-")) throw new IllegalArgumentException("HLS manifest, not a music playlist.");
      if(s.isEmpty() || s.startsWith("#")) continue;
      try {
        URI u=URI.create(base).resolve(s);
        String text=u.toString();
        if(safeHttps(text) && audio("",u.getPath()) && seen.add(text)) result.add(text);
        if(result.size()>=MAX_TRACKS) break;
      } catch(IllegalArgumentException e) { /* Ignore invalid entries, preserve the rest. */ }
    }
    return result;
  }
  static String title(String filename) {
    int dot=filename.lastIndexOf('.');
    return dot>0?filename.substring(0,dot):filename;
  }
}
