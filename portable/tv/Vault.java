package org.micro23.micropandora.tv32;

import android.content.*;
import android.security.keystore.*;
import android.util.Base64;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;

public final class Vault {
  private final SharedPreferences pref;
  private static final String ALIAS = "MicroPandoraSession";

  public Vault(Context c) {
    pref = c.getSharedPreferences("listener", 0);
  }

  private SecretKey key() throws Exception {
    KeyStore ks = KeyStore.getInstance("AndroidKeyStore");
    ks.load(null);
    if (ks.containsAlias(ALIAS)) return (SecretKey) ks.getKey(ALIAS, null);
    KeyGenerator g = KeyGenerator.getInstance("AES", "AndroidKeyStore");
    g.init(
        new KeyGenParameterSpec.Builder(
                ALIAS, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes("GCM")
            .setEncryptionPaddings("NoPadding")
            .build());
    return g.generateKey();
  }

  public boolean save(String s) {
    try {
      Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
      c.init(Cipher.ENCRYPT_MODE, key());
      byte[] b = c.doFinal(s.getBytes(StandardCharsets.UTF_8));
      return pref.edit()
          .putString("iv", Base64.encodeToString(c.getIV(), 2))
          .putString("data", Base64.encodeToString(b, 2))
          .commit();
    } catch (Exception e) {
      return false;
    }
  }

  public String load() {
    if (!pref.contains("data")) return "";
    try {
      Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
      c.init(
          Cipher.DECRYPT_MODE,
          key(),
          new GCMParameterSpec(128, Base64.decode(pref.getString("iv", ""), 2)));
      return new String(
          c.doFinal(Base64.decode(pref.getString("data", ""), 2)), StandardCharsets.UTF_8);
    } catch (Exception e) {
      // A locked or temporarily unavailable keystore is not a missing record.
      // Leave the ciphertext intact rather than deleting a recoverable sign-in.
      return null;
    }
  }

  public boolean clear() {
    return pref.edit().clear().commit();
  }
}
