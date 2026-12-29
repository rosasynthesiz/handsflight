/// The web browsers that we know on a Mac, by the start of their bundle ID.
public enum Browsers {
    private static let onMac = ["com.apple.Safari", "com.google.Chrome", "org.chromium.Chromium", "com.microsoft.edgemac", "org.mozilla.firefox", "org.mozilla.nightly",
                                "com.brave.Browser", "company.thebrowser.", "com.vivaldi.Vivaldi", "com.operasoftware.Opera"]

    public static func has(_ bundleID: String) -> Bool { onMac.contains(where: bundleID.hasPrefix) }
}
