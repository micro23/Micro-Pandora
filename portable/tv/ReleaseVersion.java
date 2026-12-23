package org.micro23.micropandora.tv32;

/** A label based on installed package metadata, not a pending release. */
final class ReleaseVersion {
  static String label(String version, long build) {
    String name = version == null ? "" : version.trim();
    if (name.isEmpty()) return build > 0 ? "Build " + build : "Version unavailable";
    return name + (build > 0 ? " (Build " + build + ")" : " (Build unavailable)");
  }
  private ReleaseVersion() {}
}
