# Pulse

Pulse is a native macOS menu bar app that puts Dock badges, favorite conversations, and shortcuts in one compact panel. It uses SwiftUI and AppKit.

<a href="docs/pulse.png"><img src="docs/pulse.png" width="420" alt="Pulse showing notification counts, two favorite conversations with read status, and eight Quick Access shortcuts"></a>

*Preview with sample messages and badge counts. Select the image for the full-size view.*

## Optional Pulse Dock placement

With Pulse Dock 1.2 or later running, turn on **Folders → Move Pulse from menu bar to end of Dock** in Pulse Dock settings. The teal phone bubble opens the inbox alongside the Dock. Pulse checks the current button location and running Dock process. If the Dock closes or the option is disabled, the menu-bar button returns automatically. Available badge labels from the local Dock helper can supplement missing badges. Some menu actions and badges still require Pulse’s own Accessibility access.

## Build and run

Use macOS 26 with the Xcode Command Line Tools or Xcode installed. Tested on Apple silicon with Swift 6.3.3.

```sh
git clone https://github.com/yoav-karmon/Pulse.git
cd Pulse
./build.sh .build
open .build/Pulse.app
```

The script runs the tests, builds the app, and verifies its local ad hoc signature. To install it, quit Pulse and copy the built app to your Applications folder. Rebuilding can cause macOS to request permissions again.

## Use Pulse

- Click the speech bubble with a handset to open the panel. Click again or press Escape to dismiss it. The menu bar count and Notifications header combine the available badges for your selected apps. With Pulse Dock 1.3 and helper 1.3, both interfaces read the same current badge snapshot.
- Use the gear beside **Notifications** to choose WhatsApp, Messages, Slack, Phone, FaceTime, Mail, Calendar, or Reminders. A clear tile means the app has no badge. A gray question mark means Pulse couldn't read a badge and excludes that app from the total. Keep the app in the Dock and enable its badges in macOS.
- Choose **Show All** to open Apple Notification Center. Pulse's history records badge changes while the app runs.
- Use **Edit** beside **Quick Access** to choose apps and settings. Right-click a shortcut to move or remove it.

## Permissions and data

- **Accessibility** lets Pulse read Dock badge labels, open supported app menus, and click the clock to show Notification Center. This permission grants broad access to app interfaces. Pulse does not need Screen Recording.
- **Messages favorites** use read-only queries against the local Messages database for the selected direct conversations. This feature requires Full Disk Access.
- **Slack favorites** require a Slack direct message ID and a user token with the `im:read` scope. Pulse sends the ID and token to Slack's API. The token stays in memory for the session. Never put a token into source code or an issue.
- Pulse saves app choices, shortcut order, and favorite names and identifiers in local user preferences. Badge history and message previews stay in memory. WhatsApp message previews use Apple Notification Center.

The tests use a temporary SQLite database and sample Slack data. No personal accounts or tokens are required to build.
