"""Stage a separate, local-only Fire TV demo. Run from the checkout root."""
from pathlib import Path
from shutil import copytree, copy2, ignore_patterns
import argparse
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--phone",action="store_true",help="Stage the universal ARM phone preview")
phone = parser.parse_args().phone
root=Path('build/preview-phone' if phone else 'build/preview')
tv=root/'portable/tv'
tv.mkdir(parents=True, exist_ok=True)
# Prevent an obsolete layer from an earlier catalog from entering this APK.
for asset in (root / 'qml-1.1.1/winamp').glob("*.webp"):
    asset.unlink()
for f in ['LICENSE','manifest.json','helpers','qml-1.1.1','portable']:
 src=Path(f)
 if src.is_dir(): copytree(src,root/src,dirs_exist_ok=True,ignore=ignore_patterns('build', '.venv', '__pycache__'))
 else: copy2(src,root/src)
def patch(name,*pairs):
 p=tv/name
 s=p.read_text()
 for a,b in pairs:
  if a not in s: raise ValueError(f"Preview patch no longer matches {name}: {a}")
  s=s.replace(a,b)
 p.write_text(s)
patch('AndroidManifest.xml',('package="org.micro23.micropandora.tv32"','package="org.micro23.micropandora.winamp"'),('tv32.updates','winamp.updates'),('android:name=".','android:name="org.micro23.micropandora.tv32.'),('android:label="Micro-Pandora"','android:label="Winamp Preview"'))
patch('Updates.java',('void resume() {','void resume() { if (p != null) return;'),('void configure() {','void configure() { if (p != null) return;'),('void check(boolean explicit) {','void check(boolean explicit) { if (p != null) return;'),('return prefs.getBoolean("auto", true);','return false;'))
patch('WinampSkins.java',('boolean sampleLibrary() { return false; }','boolean sampleLibrary() { return deck.p.demo; }'))
patch('Deck.java',('  void expand() {', """  void expand() {
    if (p.demo) { full = viz != 7; invalidate(); return; }"""),
      ('prefs.getInt("theme", AlbumBackdrop.COVER)','prefs.getInt("theme", AlbumBackdrop.WINAMP)'),('running = playing;','running = p.demo ? !p.freeze : playing;'),('if (p.bands != null) p.bands.follow(pos);','''if (p.demo) {
        duration = 245000;
        if (!p.freeze) pos = (int)((now - p.demoStart) % duration);
        if (active && viz != 7) env.drift(pos, viz);
        if (cover == null) cover = p.sampleCover;
        return;
      }
      if (p.bands != null) p.bands.follow(pos);'''))
patch('Player.java',('    if (!restorePersonal) startPandora();','''    android.content.SharedPreferences previewPrefs = getSharedPreferences("winampPreview",0);
    demo = getIntent().getBooleanExtra("demo",!restorePersonal && !previewPrefs.getBoolean("showSignIn",false));
    if (demo && !getSharedPreferences("stage",0).contains("winampSkin"))
      getSharedPreferences("stage",0).edit().putInt("winampSkin",26).apply();
    if (!demo && !restorePersonal) startPandora();'''),('    if (restorePersonal) enterPersonal();','''    if (demo) {
      String[] names = {"Midnight Radio", "Indie Essentials", "Coffeehouse", "Synthwave", "Classic Rock", "Deep House", "Chill Out", "Piano Radio", "Soul Classics"};
      for (int i=0;i<names.length;i++) rows.put(new JSONArray().put("sample"+i).put(names[i]));
      station = names[0];
      stationId = "sample0";
      track = new JSONObject();
      try { track.put("name","Winamp View").put("artist","Violet Skies").put("album","Nightfall"); } catch (JSONException ignored) {}
      stations(rows,false);
      deck.setMode(4);
      deck.playing();
      deck.recordListen(stationId);
      sampleCover = deck.cover = deck.asset("starling-sky.jpg");
      deck.zone=2;
      deck.sel=0;
      deck.side=true;
      deck.hint("Menu for controls and skins    •    Rewind for EQ    •    Back for sign-in");
    } else if (restorePersonal) enterPersonal();'''),('  public boolean dispatchKeyEvent(KeyEvent event) {','''  public boolean dispatchKeyEvent(KeyEvent event) {
    if (demo && deck != null) {
      if (event.getAction() == KeyEvent.ACTION_DOWN && event.getRepeatCount()==0) {
        int k=event.getKeyCode();
        if (deck.popup==WinampSkins.PANEL || WinampSkins.isMenu(deck.popup) || deck.popup==1) {
          if (k==KeyEvent.KEYCODE_MENU) deck.menu(0);
          else if (k==KeyEvent.KEYCODE_BACK || k>=19 && k<=23 || k==KeyEvent.KEYCODE_ENTER) deck.key(k,0);
          return true;
        }
        if (deck.popup==7) {
          deck.key(k,0);
          return true;
        }
        if (k==KeyEvent.KEYCODE_BACK && !deck.full) {
          getSharedPreferences("winampPreview",0).edit().putBoolean("showSignIn",true).apply();
          finish();
          startActivity(new Intent(this,Player.class).putExtra("demo",false));
          return true;
        }
        if (k==KeyEvent.KEYCODE_MEDIA_NEXT) deck.skipSample();
        if (k==KeyEvent.KEYCODE_DPAD_LEFT && !deck.full && deck.skins.hasClock())
          deck.skins.toggleTime();
        else if (k==KeyEvent.KEYCODE_DPAD_LEFT || k==KeyEvent.KEYCODE_DPAD_RIGHT)
          deck.setMode((deck.selected()+(k==KeyEvent.KEYCODE_DPAD_LEFT?8:1))%9);
        if (k==KeyEvent.KEYCODE_DPAD_UP || k==KeyEvent.KEYCODE_DPAD_DOWN) {
          deck.sel=(deck.sel+(k==KeyEvent.KEYCODE_DPAD_UP?rows.length()-1:1))%rows.length();
          deck.sampleStation(deck.sel);
        }
        if (k==KeyEvent.KEYCODE_MENU) deck.menu(WinampSkins.MAIN);
        if (k==KeyEvent.KEYCODE_MEDIA_FAST_FORWARD) deck.skins.toggleShade();
        if (k==KeyEvent.KEYCODE_MEDIA_PREVIOUS) deck.previousStation();
        if (k==KeyEvent.KEYCODE_MEDIA_REWIND) deck.skins.eq.open();
        if (k==KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE) {
          freeze=!freeze;
          if (!freeze) demoStart=SystemClock.elapsedRealtime()-deck.pos;
        }
        if (k==KeyEvent.KEYCODE_BACK || k==KeyEvent.KEYCODE_DPAD_CENTER || k==KeyEvent.KEYCODE_ENTER) deck.full=!deck.full;
        deck.meter();
        deck.invalidate();
      }
      return true;
    }'''),('  JSONObject track;', '  Bitmap sampleCover; boolean demo, freeze; long demoStart=SystemClock.elapsedRealtime();\n  JSONObject track;'))
patch('Deck.java',('  void recordListen(String id) {', """  void recordListen(String id) {
    if (p.demo) { StationGrid.remember(recent, id); return; }"""),
      ('  void previousStation() {', """  private int sample;
  void skipSample() {
    if (!p.demo) return;
    String[] titles={"Winamp View", "After the Rain", "The Long Way Home", "Daybreak"};
    sample=(sample+1)%titles.length;
    try { p.track.put("name",titles[sample]); }
    catch (org.json.JSONException invalid) { throw new IllegalStateException(invalid); }
    p.demoStart=android.os.SystemClock.elapsedRealtime();
    pos=0;
    meter();
    invalidate();
  }

  void sampleStation(int item) {
    if (!p.demo || item<0 || item>=entries.size()) return;
    sel=item;
    p.station=entries.get(item)[1];
    p.stationId=entries.get(item)[0];
    recordListen(p.stationId);
    invalidate();
  }

  void previousStation() {
    if (p.demo) {
      if (popup!=0) return;
      for (String id: recent) {
        if (id.equals(p.stationId)) continue;
        for (int i=0;i<entries.size();i++)
          if (id.equals(entries.get(i)[0])) { sampleStation(i); return; }
      }
      say("No previous station available");
      return;
    }"""))
# Route taps inside the silent fixture without ever submitting a sample station.
patch('Deck.java',('  void activateTarget(int area, int item, boolean held) {\n    if (area==WinampPhone.COMMAND && phone.adaptive) { phone.command(item); return; }', """  void activateTarget(int area, int item, boolean held) {
    if (area==WinampPhone.COMMAND && phone.adaptive) { phone.command(item); return; }
    if (p.demo && area!=16 && area!=WinampSkins.MENU_TARGET && area!=WinampSkins.TIME && area!=17 && area!=WinampSkins.VOLUME && popup!=WinampSkins.PANEL) {
      if (area==4 && (WinampSkins.isMenu(popup) || popup==1)) { choice=item; select(); return; }
      if (area==WinampSkins.PREVIOUS) previousStation();
      else if (area==14) skins.toggleShade();
      else if (area==15) {
        p.freeze=item==0;
        if (!p.freeze) p.demoStart=SystemClock.elapsedRealtime()-pos;
      }
      else if (area==13 || area==1 && item==4) skins.picker();
      else if (area==2 && item>=0 && item<entries.size()) {
        sampleStation(item);
      } else if (area==1 && item==0) side=!side;
      else if (area==1 && item==1 || area==8) full=!full;
      else if (area==0 && item==3) { skipSample(); return; }
      else if (area==1 && item==2) setMode((selected()+1)%9);
      else if (area==0 && item==2) {
        p.freeze=!p.freeze;
        if (!p.freeze) p.demoStart=SystemClock.elapsedRealtime()-pos;
      }
      meter();
      invalidate();
      return;
    }"""))
patch('build.sh',('for target in tv armeabi-v7a arm64-v8a;', 'for target in armeabi-v7a;'))
patch('Player.java',('button(form, "App updates", () -> updates.check(true));','''button(form, "Winamp demo", () -> {
      finish();
      startActivity(new Intent(this,Player.class).putExtra("demo",true));
    });'''))
patch('Deck.java',('    theme = AlbumBackdrop.saved(', '    theme = p.demo ? AlbumBackdrop.WINAMP : AlbumBackdrop.saved('))

patch('pack.py', ('s / "portable/firetv-banner.png"', 's / "preview-banner.png"'))
copy2("scripts/winamp-preview-banner.png",root/"preview-banner.png")

patch("WinampPhone.java",("else if (d.popup==2) {","else if (d.popup==2) { if (i==7 || i==8) continue;"))
if phone:
    patch("build.sh",("for target in armeabi-v7a;", "for target in tv;"))
    patch("Deck.java",('prefs.getBoolean("autoHideStations", true)','prefs.getBoolean("autoHideStations", false)'))
patch("Player.java",("    personal = new PersonalMusic(this);",
    "    phoneLayout = " + ("true" if phone else "false") + ";\n    personal = new PersonalMusic(this);"))

from winamp_account import stage as stage_account
stage_account(tv, patch, phone)
