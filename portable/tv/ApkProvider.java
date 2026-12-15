package org.micro23.micropandora.tv32;

import android.content.*;
import android.database.*;
import android.net.Uri;
import android.os.*;
import android.provider.OpenableColumns;
import java.io.*;

/** Exposes exactly one read-only URI, only via the installer's temporary grant. */
public final class ApkProvider extends ContentProvider {
  static final String MIME = "application/vnd.android.package-archive";

  static Uri uri(Context c) {
    return Uri.parse("content://" + c.getPackageName() + ".updates/release.apk");
  }

  static File apk(Context c) {
    return new File(c.getCacheDir(), "release.apk");
  }

  public boolean onCreate() {
    return true;
  }

  public String getType(Uri u) {
    return uri(getContext()).equals(u) ? MIME : null;
  }

  public ParcelFileDescriptor openFile(Uri u, String mode) throws FileNotFoundException {
    if (!"r".equals(mode) || !uri(getContext()).equals(u)) throw new FileNotFoundException();
    return ParcelFileDescriptor.open(apk(getContext()), ParcelFileDescriptor.MODE_READ_ONLY);
  }

  public Cursor query(Uri u, String[] projection, String s, String[] args, String order) {
    if (!uri(getContext()).equals(u)) return null;
    MatrixCursor c =
        new MatrixCursor(new String[] {OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE});
    c.addRow(new Object[] {"Micro-Pandora-FireTV.apk", apk(getContext()).length()});
    return c;
  }

  public Uri insert(Uri u, ContentValues v) {
    throw new UnsupportedOperationException();
  }

  public int delete(Uri u, String s, String[] args) {
    throw new UnsupportedOperationException();
  }

  public int update(Uri u, ContentValues v, String s, String[] args) {
    throw new UnsupportedOperationException();
  }
}
