# Security and privacy

Mend is Lua code loaded into Hammerspoon. Review the code before installing it, as with any Hammerspoon configuration.

Mend changes two keys in the `com.knollsoft.Rectangle` preference domain, after saving their previous values. It can ask a running Rectangle to quit normally and reopen so those settings take effect. It does not force-kill Rectangle or modify other preference domains.

The screen identifier you select and your restore baseline are stored in Hammerspoon's local settings. Do not upload your Hammerspoon settings database when reporting a bug. The repository and release archive contain no settings database, credentials, actual display identifiers, or personal configurations.

Mend makes no network requests and does not collect telemetry. Any upstream Hammerspoon or Rectangle update checks are independent of Mend. The project does not bundle those applications or request additional macOS permissions.

For a non-sensitive bug, include the Mend version, macOS/Hammerspoon/Rectangle versions, and reproduction steps in a GitHub issue. Remove display identifiers, screenshots of private work, and usernames first. If reporting a vulnerability would expose private information, use GitHub's private vulnerability reporting when available; do not publish secrets in an issue.
