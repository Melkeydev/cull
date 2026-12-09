/// Which vulnerability-database products an installed app corresponds to.
///
/// The database has no notion of bundle identifiers, so this table is the scan's coverage: an app
/// that is not listed is not checked, and says so. Every product name here was confirmed to have
/// entries in the database. Some apps were filed under more than one name over the years.
public enum KnownProducts {
    public static func products(for app: AppInfo) -> [Product] {
        app.bundleID.flatMap { table[$0.lowercased()] } ?? []
    }

    static let table: [String: [Product]] = [
        // Browsers
        "com.google.chrome": [Product("google", "chrome")],
        "org.mozilla.firefox": [Product("mozilla", "firefox")],
        "com.brave.browser": [Product("brave", "brave", dropsFirstVersionComponent: true)],
        "com.microsoft.edgemac": [Product("microsoft", "edge_chromium")],
        "com.operasoftware.opera": [Product("opera", "opera_browser")],
        "org.torproject.torbrowser": [Product("torproject", "tor_browser")],
        // Talking to people
        "us.zoom.xos": [Product("zoom", "zoom"), Product("zoom", "meetings"), Product("zoom", "workplace_desktop")],
        "com.hnc.discord": [Product("discord", "discord")],
        "com.microsoft.teams": [Product("microsoft", "teams")],
        "com.microsoft.teams2": [Product("microsoft", "teams")],
        "org.whispersystems.signal-desktop": [Product("signal", "signal-desktop")],
        "net.whatsapp.whatsapp": [Product("whatsapp", "whatsapp_desktop")],
        "com.tdesktop.telegram": [Product("telegram", "telegram_desktop")],
        "com.teamviewer.teamviewer": [Product("teamviewer", "teamviewer")],
        // Building software
        "com.microsoft.vscode": [Product("microsoft", "visual_studio_code")],
        "com.todesktop.230313mzl4w4u92": [Product("anysphere", "cursor")],
        "com.apple.dt.xcode": [Product("apple", "xcode")],
        "com.docker.docker": [Product("docker", "desktop"), Product("docker", "docker_desktop")],
        "com.postmanlabs.mac": [Product("postman", "postman")],
        "com.googlecode.iterm2": [Product("iterm2", "iterm2")],
        "com.mitchellh.ghostty": [Product("ghostty", "ghostty")],
        "com.jetbrains.intellij": [Product("jetbrains", "intellij_idea")],
        "com.jetbrains.intellij.ce": [Product("jetbrains", "intellij_idea")],
        "org.wireshark.wireshark": [Product("wireshark", "wireshark")],
        "com.electron.ollama": [Product("ollama", "ollama")],
        "com.anthropic.claudefordesktop": [Product("anthropic", "claude_desktop")],
        // Virtual machines
        "org.virtualbox.app.virtualbox": [Product("oracle", "vm_virtualbox")],
        "com.vmware.fusion": [Product("vmware", "fusion")],
        "com.parallels.desktop.console": [Product("parallels", "parallels_desktop")],
        // Networks and passwords
        "io.tailscale.ipn.macsys": [Product("tailscale", "tailscale")],
        "io.tailscale.ipn.macos": [Product("tailscale", "tailscale")],
        "ch.protonvpn.mac": [Product("proton", "protonvpn"), Product("protonvpn", "protonvpn")],
        "com.okta.mobile": [Product("okta", "verify")],
        "com.1password.1password": [Product("1password", "1password")],
        "com.agilebits.onepassword7": [Product("agilebits", "1password")],
        "org.keepassxc.keepassxc": [Product("keepassxc", "keepassxc")],
        // Documents and media
        "notion.id": [Product("notion", "notion")],
        "md.obsidian": [Product("obsidian", "obsidian")],
        "com.apple.iwork.keynote": [Product("apple", "keynote")],
        "com.apple.iwork.pages": [Product("apple", "pages")],
        "com.apple.iwork.numbers": [Product("apple", "numbers")],
        "com.apple.garageband10": [Product("apple", "garageband")],
        "com.apple.imovieapp": [Product("apple", "imovie")],
        "org.libreoffice.script": [Product("libreoffice", "libreoffice")],
        "org.videolan.vlc": [Product("videolan", "vlc_media_player")],
        "com.spotify.client": [Product("spotify", "spotify")],
        "org.gimp.gimp-2.10": [Product("gimp", "gimp")],
        "org.audacityteam.audacity": [Product("audacityteam", "audacity")],
        "org.m0k.transmission": [Product("transmissionbt", "transmission")],
        "com.getdropbox.dropbox": [Product("dropbox", "dropbox")],
        "com.valvesoftware.steam": [Product("valvesoftware", "steam_client")],
        "net.battle.app": [Product("blizzard", "battle.net")],
    ]
}
