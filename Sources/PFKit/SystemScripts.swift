import Foundation

/// Shell scripts that are run as root to load, unload and inspect the rules.
///
/// PFGUI never edits `/etc/pf.conf`. The rules live in their own anchor below
/// `com.apple/*`, which the default macOS ruleset already evaluates. pf is
/// switched on with an enable reference (`pfctl -E`), as `/etc/pf.conf` asks for,
/// so other system services that use pf keep working.
public enum SystemScripts {
    public static let anchor = "com.apple/pfgui"
    public static let anchorFile = "/etc/pf.anchors/pfgui"
    public static let tokenFile = "/var/run/pfgui.token"
    public static let daemonLabel = "org.pfgui.startup"
    public static let daemonPlist = "/Library/LaunchDaemons/org.pfgui.startup.plist"

    /// Loads the anchor file into pf and makes sure pf is enabled.
    static let load = """
    ERR=$(/sbin/pfctl -a '\(anchor)' -f '\(anchorFile)' 2>&1) || { echo "$ERR" >&2; exit 1; }
    /sbin/pfctl -s info 2>/dev/null | /usr/bin/grep -q 'Status: Enabled' || /bin/rm -f '\(tokenFile)'
    if [ ! -f '\(tokenFile)' ]; then
      /sbin/pfctl -E 2>&1 | /usr/bin/awk '/Token/ { print $NF }' > '\(tokenFile)'
    fi
    """

    /// Validates the rules, installs them as the anchor file and loads them.
    public static func apply(anchorText: String) -> String {
        """
        set -e
        TMP=$(/usr/bin/mktemp /tmp/pfgui.XXXXXX)
        /bin/echo '\(base64(anchorText))' | /usr/bin/base64 -D > "$TMP"
        ERR=$(/sbin/pfctl -nf "$TMP" 2>&1) || { /bin/rm -f "$TMP"; echo "$ERR" >&2; exit 1; }
        /usr/bin/install -m 644 -o root -g wheel "$TMP" '\(anchorFile)'
        /bin/rm -f "$TMP"
        \(load)
        """
    }

    /// Removes the rules from pf, releases the enable reference and deletes the anchor file.
    public static let deactivate = """
    /sbin/pfctl -a '\(anchor)' -F all 2>/dev/null || true
    if [ -f '\(tokenFile)' ]; then
      TOKEN=$(/bin/cat '\(tokenFile)')
      if [ -n "$TOKEN" ]; then /sbin/pfctl -X "$TOKEN" 2>/dev/null || true; fi
      /bin/rm -f '\(tokenFile)'
    fi
    /bin/rm -f '\(anchorFile)'
    """

    /// Prints what pf itself reports, to verify the rules are really loaded.
    public static let inspect = """
    /sbin/pfctl -s info 2>/dev/null | /usr/bin/head -n 1
    echo
    echo "Rules loaded in anchor \(anchor):"
    /sbin/pfctl -a '\(anchor)' -sr 2>/dev/null
    """

    public static let installStartup = """
    set -e
    /bin/echo '\(base64(startupPlist))' | /usr/bin/base64 -D > '\(daemonPlist)'
    /usr/sbin/chown root:wheel '\(daemonPlist)'
    /bin/chmod 644 '\(daemonPlist)'
    """

    public static let removeStartup = "/bin/rm -f '\(daemonPlist)'"

    /// A launch daemon that reloads the applied rules at boot.
    public static var startupPlist: String {
        let script = "[ -f '\(anchorFile)' ] || exit 0\n\(load)"
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(daemonLabel)</string>
            <key>ProgramArguments</key>
            <array>
                <string>/bin/sh</string>
                <string>-c</string>
                <string>\(xmlEscaped(script))</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
        </dict>
        </plist>

        """
    }

    private static func base64(_ text: String) -> String {
        Data(text.utf8).base64EncodedString()
    }

    private static func xmlEscaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
