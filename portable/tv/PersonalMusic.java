package org.micro23.micropandora.tv32;

import android.content.*;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.provider.*;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import org.json.*;

final class PersonalMusic {
  static final String DEVICE="device.audio", LOOSE="files.selected", FAVORITES="favorites.audio";
  static final String TREE="tree:", WEB="web:";
  static final long MAX_FILE=128L*1024*1024, MAX_IMPORTED=512L*1024*1024, FREE_RESERVE=100L*1024*1024;
  final Context context;
  final ContentResolver resolver;
  final SharedPreferences prefs;
  private JSONArray groups, loose, stars;

  PersonalMusic(Context c) {
    context=c.getApplicationContext();
    resolver=context.getContentResolver();
    prefs=c.getSharedPreferences("personal_music",0);
    groups=read("groups"); loose=read("loose"); stars=read("stars");
  }
  private JSONArray read(String k) {
    try {return new JSONArray(prefs.getString(k,"[]"));} catch(JSONException e) {return new JSONArray();}
  }
  private void save() {
    prefs.edit().putString("groups",groups.toString())
        .putString("loose",loose.toString()).putString("stars",stars.toString()).apply();
  }
  static final class Song {
    final String uri,name;
    Song(String u,String n) {uri=u;name=n;}
    boolean remote() {return uri.startsWith("https://");}
    String title() {return MusicCatalog.title(name);}
  }
  private static JSONArray item(String a,String b) {return new JSONArray().put(a).put(b);}
  private static int index(JSONArray a,String id) {
    for(int i=0;i<a.length();i++) if(id.equals(a.optJSONArray(i).optString(0))) return i;
    return -1;
  }
  private static void entry(JSONArray a,String id,String name) {
    int idx=index(a,id);
    try {if(idx>=0) a.put(idx,item(id,name)); else a.put(item(id,name));}
    catch(JSONException ignored) {}
  }
  synchronized JSONArray rows() {
    JSONArray a=new JSONArray();
    if(stars.length()>0) a.put(item(FAVORITES,"Music Favorites"));
    if(loose.length()>0) a.put(item(LOOSE,"Picked songs"));
    for(int i=0;i<groups.length();i++) a.put(groups.optJSONArray(i));
    return a;
  }
  String display(Uri uri,String fallback) {
    try(Cursor c=resolver.query(uri,new String[]{OpenableColumns.DISPLAY_NAME},null,null,null)) {
      if(c!=null && c.moveToFirst() && !c.isNull(0)) return c.getString(0);
    } catch(RuntimeException ignored) {}
    return fallback;
  }
  synchronized void saveTree(Uri uri,String name) {
    entry(groups,TREE+uri,name);save();
  }
  synchronized void saveLoose(Uri uri,String name) {
    entry(loose,uri.toString(),name);save();
  }
  // Serialize the disk budget across concurrent picker results and Activity
  // recreation. A slow USB/cloud read must never own the library monitor
  // used on the main thread for rows, favorites and the source picker.
  private static final Object IMPORT_IO = new Object();
  private static final String INCOMING = "incoming-";
  String copyImport(Uri uri,String name) throws IOException {
    synchronized (IMPORT_IO) { return copyFile(uri, name); }
  }
  private String copyFile(Uri uri,String name) throws IOException {
    if(Thread.currentThread().isInterrupted()) throw new InterruptedIOException();
    String mime=resolver.getType(uri);
    if(!MusicCatalog.audio(mime,name)) throw new IOException("Not supported audio.");
    File dir=new File(context.getFilesDir(),"imported-audio"); dir.mkdirs();
    long total=0;
    File[] files=dir.listFiles();
    if(files==null) throw new IOException("Cannot check private audio storage.");
    for(File f:files) {
      // A killed process cannot run the finally block. With IMPORT_IO
      // held, no other copy is writing an incoming temporary file.
      if(f.getName().startsWith(INCOMING) && f.getName().endsWith(".part")
          && f.isFile() && f.delete()) continue;
      total+=f.length();
    }
    long allowance=Math.min(MAX_FILE,Math.min(MAX_IMPORTED-total,dir.getUsableSpace()-FREE_RESERVE));
    if(allowance<=0) throw new IOException("Too little free storage.");
    File temp=File.createTempFile(INCOMING,".part",dir);
    try {
      long size=0;
      try(InputStream in=resolver.openInputStream(uri);FileOutputStream out=new FileOutputStream(temp)) {
        if(in==null) throw new IOException("File not accessible.");
        byte[] b=new byte[32768]; int n;
        while((n=in.read(b))!=-1) {
          if(Thread.currentThread().isInterrupted()) throw new InterruptedIOException();
          if(size+n>allowance) throw new IOException("Audio exceeds the private import or free-space limit.");
          out.write(b,0,n);size+=n;
        }
      }
      if(Thread.currentThread().isInterrupted()) throw new InterruptedIOException();
      if(size==0) throw new IOException("Empty audio.");
      File done=new File(dir,UUID.randomUUID()+".audio");
      if(!temp.renameTo(done)) throw new IOException("Couldn’t store the imported track.");
      String content=Uri.fromFile(done).toString();
      synchronized (this) {
        entry(loose,content,name);
        save();
      }
      return content;
    } finally {
      if(temp.exists()) temp.delete();
    }
  }
  synchronized int pickedLinkCount() {
    int n=0;
    for(int i=0;i<loose.length();i++)
      if("content".equals(Uri.parse(loose.optJSONArray(i).optString(0)).getScheme())) n++;
    return n;
  }
  synchronized void clearPickedLinks() {
    for(int i=loose.length()-1;i>=0;i--) {
      String address=loose.optJSONArray(i).optString(0);
      Uri u=Uri.parse(address);
      if(!"content".equals(u.getScheme())) continue;
      loose.remove(i);
      int j=index(stars,address); if(j>=0) stars.remove(j);
      releaseGrant(u);
    }
    save();
  }
  private void releaseGrant(Uri uri) {
    try {resolver.releasePersistableUriPermission(uri,Intent.FLAG_GRANT_READ_URI_PERMISSION);}
    catch(SecurityException|IllegalArgumentException ignored) {}
  }
  synchronized int importedCount() {
    int n=0;
    for(int i=0;i<loose.length();i++) if(importedFile(loose.optJSONArray(i).optString(0))!=null) n++;
    return n;
  }
  void clearImports() {
    synchronized (IMPORT_IO) { removeCopies(); }
  }
  private synchronized void removeCopies() {
    for(int i=loose.length()-1;i>=0;i--) {
      String u=loose.optJSONArray(i).optString(0);
      File f=importedFile(u);
      if(f==null || (f.exists() && !f.delete())) continue;
      loose.remove(i);
      int j=index(stars,u);
      if(j>=0) stars.remove(j);
    }
    save();
  }
  File importedFile(String address) {
    Uri u=Uri.parse(address);
    if(!"file".equals(u.getScheme()) || u.getPath()==null) return null;
    // Never trust a URI to point outside our own import directory.
    try {
      File f=new File(u.getPath()).getCanonicalFile();
      File dir=new File(context.getFilesDir(),"imported-audio").getCanonicalFile();
      return dir.equals(f.getParentFile()) && f.getName().endsWith(".audio") ? f : null;
    } catch(IOException e) { return null; }
  }
  synchronized void saveDevice() {entry(groups,DEVICE,"On this device");save();}
  synchronized void saveWeb(String address,String name) {entry(groups,WEB+address,name);save();}
  synchronized boolean favorite(Song s) {return index(stars,s.uri)>=0;}
  synchronized void favorite(Song s,boolean on) {
    if(on) entry(stars,s.uri,s.name);
    else {int i=index(stars,s.uri); if(i>=0) stars.remove(i);}
    save();
  }
  synchronized boolean custom(String id) {return index(groups,id)>=0;}
  synchronized void edit(String id,String name,boolean remove) {
    int i=index(groups,id);
    if(i<0) return;
    if(remove) {
      groups.remove(i);
      if(id.startsWith(TREE)) {
        Uri tree=Uri.parse(id.substring(TREE.length()));
        for(int j=stars.length()-1;j>=0;j--) {
          Uri song=Uri.parse(stars.optJSONArray(j).optString(0));
          if(!Objects.equals(tree.getAuthority(),song.getAuthority()) || !DocumentsContract.isTreeUri(song)) continue;
          if(Objects.equals(DocumentsContract.getTreeDocumentId(tree),DocumentsContract.getTreeDocumentId(song)))
            stars.remove(j);
        }
        releaseGrant(tree);
      }
    } else entry(groups,id,name);
    save();
  }

  private static List<Song> fromSaved(JSONArray a) {
    List<Song> songs=new ArrayList<>();
    for(int i=0;i<a.length();i++) {
      JSONArray e=a.optJSONArray(i);
      if(e!=null) songs.add(new Song(e.optString(0),e.optString(1)));
    }
    return songs;
  }
  List<Song> songs(String id) throws Exception {
    if(FAVORITES.equals(id) || LOOSE.equals(id)) {
      synchronized(this) {return fromSaved(FAVORITES.equals(id)?stars:loose);}
    }
    if(DEVICE.equals(id)) return device();
    if(id.startsWith(TREE)) return tree(Uri.parse(id.substring(TREE.length())));
    if(id.startsWith(WEB)) return web(id.substring(WEB.length()));
    return Collections.emptyList();
  }
  private List<Song> tree(Uri tree) {
    List<Song> songs=new ArrayList<>();
    String root=DocumentsContract.getTreeDocumentId(tree);
    Set<String> seen=new HashSet<>();
    ArrayDeque<String> dirs=new ArrayDeque<>();
    ArrayDeque<Integer> depths=new ArrayDeque<>();
    dirs.add(root);depths.add(0);
    while(!dirs.isEmpty() && seen.size()<MusicCatalog.MAX_FOLDERS && songs.size()<MusicCatalog.MAX_TRACKS) {
      String parent=dirs.remove();int depth=depths.remove();
      if(!seen.add(parent)) continue;
      Uri children=DocumentsContract.buildChildDocumentsUriUsingTree(tree,parent);
      try(Cursor c=resolver.query(children,
          new String[]{DocumentsContract.Document.COLUMN_DOCUMENT_ID,
              DocumentsContract.Document.COLUMN_DISPLAY_NAME,DocumentsContract.Document.COLUMN_MIME_TYPE},
          null,null,null)) {
        while(c!=null && c.moveToNext() && songs.size()<MusicCatalog.MAX_TRACKS) {
          String id=c.getString(0),name=c.getString(1),mime=c.getString(2);
          if(DocumentsContract.Document.MIME_TYPE_DIR.equals(mime)) {
            if(depth<MusicCatalog.MAX_DEPTH && dirs.size()<MusicCatalog.MAX_FOLDERS) {
              dirs.add(id);depths.add(depth+1);
            }
          } else if(name!=null && MusicCatalog.audio(mime,name)) {
            songs.add(new Song(DocumentsContract.buildDocumentUriUsingTree(tree,id).toString(),name));
          }
        }
      }
    }
    songs.sort(Comparator.comparing(s->s.name,String.CASE_INSENSITIVE_ORDER));
    return songs;
  }
  private List<Song> device() {
    List<Song> songs=new ArrayList<>();
    if(Build.VERSION.SDK_INT>=29) {
      Set<String> volumes=MediaStore.getExternalVolumeNames(context);
      for(String volume:volumes) scanVolume(MediaStore.Audio.Media.getContentUri(volume),songs);
    } else scanVolume(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,songs);
    songs.sort(Comparator.comparing(s->s.name,String.CASE_INSENSITIVE_ORDER));
    return songs;
  }
  private void scanVolume(Uri media,List<Song> songs) {
    String[] columns={MediaStore.Audio.Media._ID,MediaStore.Audio.Media.DISPLAY_NAME};
    try(Cursor c=resolver.query(media,columns,null,null,null)) {
      while(c!=null && c.moveToNext() && songs.size()<MusicCatalog.MAX_TRACKS)
        if(!c.isNull(1)) songs.add(new Song(ContentUris.withAppendedId(media,c.getLong(0)).toString(),c.getString(1)));
    }
  }
  static void probeDirectAudio(String address) throws IOException {
    if(!MusicCatalog.safeHttps(address)) throw new IOException("An HTTPS music address is required.");
    HttpURLConnection c=(HttpURLConnection)new URL(address).openConnection();
    c.setInstanceFollowRedirects(false);
    c.setConnectTimeout(6000);c.setReadTimeout(6000);
    c.setRequestProperty("Range","bytes=0-0");
    try {
      int status=c.getResponseCode();
      if(status!=200 && status!=206) throw new IOException("Couldn’t open that HTTPS audio file.");
    } finally {c.disconnect();}
  }

  private static List<Song> web(String address) throws Exception {
    if(!MusicCatalog.safeHttps(address)) throw new IOException("An HTTPS music address is required.");
    String path=URI.create(address).getPath();
    if(MusicCatalog.audio("",path)) return Collections.singletonList(new Song(address,webName(address)));
    String low=path.toLowerCase(Locale.ROOT);
    if(!low.endsWith(".m3u") && !low.endsWith(".m3u8")) throw new IOException("Choose an audio file or M3U playlist.");
    HttpURLConnection c=(HttpURLConnection)new URL(address).openConnection();
    c.setInstanceFollowRedirects(false);
    c.setConnectTimeout(6000); c.setReadTimeout(6000);
    List<String> lines=new ArrayList<>();
    try {
      if(c.getResponseCode()!=200) throw new IOException("The playlist is not available at this HTTPS address.");
      try(InputStream in=c.getInputStream();ByteArrayOutputStream bytes=new ByteArrayOutputStream()) {
        byte[] b=new byte[8192]; int n;
        while((n=in.read(b))!=-1) {
          if(bytes.size()+n>1024*1024) throw new IOException("Playlist is too large.");
          bytes.write(b,0,n);
        }
        String s=new String(bytes.toByteArray(),StandardCharsets.UTF_8).replaceFirst("^\uFEFF","");
        lines=Arrays.asList(s.split("\\R"));
      }
    } finally {c.disconnect();}
    List<Song> songs=new ArrayList<>();
    for(String url:MusicCatalog.readM3u(address,lines)) songs.add(new Song(url,webName(url)));
    return songs;
  }
  static String webName(String address) {
    String path=URI.create(address).getPath();
    int slash=path.lastIndexOf('/');
    String name=path.substring(slash+1);
    return name.isEmpty()?"Network music":name;
  }
}
