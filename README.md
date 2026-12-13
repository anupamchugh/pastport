# Pastport

**Find anything you have seen before. Pastport searches your Safari history in plain words, privately on your Mac.**

Pastport is a native macOS app, iPhone and iPad app, and CLI. It helps you find a page again, see what you have been into, check your privacy (trackers and links that carry a location), and review trips and bookings, all from your own Safari history. Safari analysis runs locally, behind Touch ID, with no cloud account or hosted database. Apple Foundation Models run on-device; local Ollama remains available for CLI phrasing. The separate Connected tools assistant can contact the services shown in each approval request.

![Pastport Recent view](docs/pastport-recent.png)

## The boundary

Swift computes the facts. The on-device model only phrases a small evidence packet. If the evidence does not contain an answer, Pastport should say it does not know.

The live history database is copied to a temporary location and queried read-only. Query strings are stripped by default, sensitive threads are gated, and the history conversation has no network tools. Connected tools receive no Safari history.

## What it finds

- **Movements** — coordinates and timestamps carried by links.
- **Bookings** — booking-like pages, including confirmation and checkout URLs. A visit does not prove a purchase, reservation, or completed trip.
- **Threads** — short bursts of related activity.
- **Trackers** — redirects, interstitials, and attribution parameters.

## Mac window

After Touch ID, the Mac window is a sidebar: Pages, Reading List, open tabs, Ask, Night, Alfred, and Codex. Pages shows hour bars, the sites you opened most, and a 7-by-24 grid. Each cell is a count of pages opened. An empty cell means no page was opened then.

The Reading List is read from a copy of Safari’s bookmarks file, and only the Reading List folder. Open tabs come from Safari after that read, and they do not hold the history load. A page’s **Copy link** puts the title and the address on the pasteboard with the query string and fragment removed.

If macOS refuses the history copy, the locked screen explains Full Disk Access and opens that setting. Touch ID does not grant Full Disk Access. A newly installed Pastport is a new app to macOS, so an older switch does not carry over.

**Night** compares Health sleep samples with pages opened from 11 p.m. to 4 a.m., and only after you press Compare. The sentences are built in Swift from those numbers. A page opened is not time awake, and the numbers do not say why a night went the way it did. Lock clears the comparison. The Mac development build is ad-hoc signed and does not include the HealthKit entitlement, so Health may refuse the read. The page counts still appear. The iPhone target does include that entitlement.

Alfred lists GitHub repository names from a Batmobile helper you choose. It does not show clipboard text.

**Music** can show a daily count of up to 100 recent MusicKit items by last-played date for the last seven days. You request the summary after unlocking; it does not show track names, measure listening time, or combine music with Safari history. MusicKit may contact Apple Music, and Lock clears the summary.

The question chips on Ask are fixed sentences in Swift, chosen from what is already loaded (sites, yesterday, research, repositories, places, booking pages). Apple Intelligence does not write those chips. When you send a question, the on-device model only phrases an evidence packet Swift already counted. `HistoryQuery` is the typed query (`pastport.history_query.v1`). `@Generable` types shape an answer. They do not decide the facts.

## MCP

`pastport mcp` is a local stdio bridge. The tools are `pastport_status`, `pastport_search`, `pastport_top_sites`, and `pastport_query_trails`. A trail query is a `pastport.history_query.v1` value, at most 366 days, and it needs your approval of `history.query`. Results are site, kind, day, and a short path. Query strings are removed. Health and the Night comparison are not MCP tools.

## iPhone and iPad

iOS does not let apps read Safari history, and Pastport on iPhone and iPad says so on its Timeline. The one way in is a Safari export you choose: export your history from Safari's settings, pick the ZIP in Pastport and pass Face ID. Only the history file is read, in memory, with size limits; query strings and fragments are dropped, passwords, cards and bookmarks in the ZIP are ignored, and the import is cleared when you lock or leave the app. Otherwise it builds a timeline from what iOS allows: **photo activity** (the same local, read-only Photos reader; screenshots are counted, never inspected) and **screenshots you add** with the photo picker. A screenshot's text is read on the device and emails, one-time codes and card numbers are replaced before it is shown or used; the image itself is not kept.

After a Safari export is imported, the timeline shows the same week grid of pages opened. Shortcuts can open the locked timeline, hand a question to Ask, or import an export you choose. Those intents read nothing until you unlock. Siri does not speak the answer.

**Ask → Timeline** answers over that evidence with Apple Foundation Models and three read-only tools (`timeline_counts`, `photo_activity`, `added_screenshots`). Answers stream, can be stopped, list the tools they used, and are kept only when every number in them appears in the evidence. Without Apple Intelligence, Ask replies with the recorded facts and says why. **Connected tools** works as on the Mac. Leaving the app clears everything that was read, like screen lock on the Mac.

## Install

Requires macOS 27 or later. Apple Foundation Models require Apple Intelligence enabled on a supported Mac; sessions use dynamic profiles. Download the signed, notarized app from the [latest release](https://github.com/anupamchugh/pastport/releases/latest), or build it yourself:

```bash
git clone https://github.com/anupamchugh/pastport
cd pastport
brew install xcodegen
./install.sh
```

The app starts with history and Photos closed. Choose **Read history**, then grant Full Disk Access to the app in System Settings if needed. Photos are optional: **Photo activity → Read photo activity** authenticates first and asks for Photos access only when you choose. It reads up to 500 local images, checks ordinary photos on the device for scene labels (such as beach or food; nothing leaves the device and no photo is kept), and counts screenshots from metadata only, without reading their pixels. Photos stored only in iCloud are counted without labels and are never downloaded.

Choose **All retained history** in the model/window menu to remove the date cutoff. The coverage line shows unique visits, discovered Safari sources, retained dates, and whether the safety cap was reached. A failed source fails the read; a capped result is labelled partial. Safari may have already deleted older history, so this is not a lifetime record.

**Explore** starts with exact counts and source evidence, then offers research, travel, privacy, and places questions when matching evidence exists. **Ask → History** keeps a conversation over the authorized in-memory snapshot. Date-qualified questions narrow that snapshot; unsupported date phrases return no evidence rather than widening the query. History text is treated as untrusted source material.

Answers stream completed, validated sections from typed `@Generable` output. Each section cites a deterministic evidence field. Numeric checks reject unsupported counts and completed-booking claims; the source excerpts remain visible for checking model interpretations. These checks do not make every natural-language interpretation infallible.

**Session details** shows the profile mode, turn, measured duration, actual tool calls/results, per-turn token usage when available, and context occupancy labelled as tokenized or estimated. Context is rebuilt near its budget; macOS 27 can retain bounded complete turns. A new focus changes the dynamic profile and its small tool set. This profile describes the conversation workflow, not a personality inferred from browsing.

**Ask → Connected tools** is a separate conversation with optional Weather, Web, Calendar, Reminders, Contacts, Music, Location, Health, and Web Metadata tools from FoundationModelsKit. At most three tools can be selected. All start off. Each call shows its exact arguments, destination, and service and waits for approval. OS permissions are separate. Contacts, Calendar, Reminders, and Music are restricted to supported read operations; Health is unavailable when the platform reports no support. Lock, clear, or changing tools invalidates pending work. Web and Weather may use external services; Safari evidence is not included in that conversation.

The implementation pins [FoundationModelsKit](https://github.com/rryam/FoundationModelsKit) in `Package.resolved`. It follows Apple's [dynamic-session API](https://developer.apple.com/documentation/foundationmodels/composing-dynamic-sessions) and native Foundation Models tools; no MCP server is required for these in-app tools.

**Export to Foundation Lab** saves an explicit JSON experiment containing category counts and coverage only. It excludes URLs, titles, searches, coordinates, and answers. Import that file in Foundation Lab's Library to inspect and run an on-device experiment; the import does not grant Safari access or execute automatically. The exported file persists until you delete it.

**Lock & clear** clears cached history, photo activity and answers in both the window and menu-bar panel. Screen lock does the same. Changing the date range clears old evidence before another read.

The source installer creates an ad-hoc-signed local development build, not a notarized distribution. The safe demo mode uses fictional data, never reads Safari history, and exists only in Debug builds (`--demo` builds Debug):

```bash
./install.sh --demo
```

## CLI

```bash
pastport recent
pastport bookings
pastport trail
pastport trackers
pastport photos --days 30
pastport agent --all "Which booking-like pages appear, and what do they prove?"
pastport eval --runs 3
```

`recent`, `search`, `top`, `when`, `stats`, `bookings`, and `trackers` run without a model. `brief`, `trail`, `threads`, `ask`, `agent`, and `eval` can use Apple Foundation Models or local Ollama.

## Build a DMG

Use Xcode and XcodeGen. To produce an explicitly labelled local preview without distribution credentials:

```bash
./package-release.sh --unsigned-preview
```

For a public distribution, supply your Developer ID identity and either existing `asc` authentication or a notarytool keychain profile:

```bash
./package-release.sh --sign 'Developer ID Application: Your Name (TEAMID)' --asc
# Or use an existing notarytool keychain profile:
./package-release.sh --sign 'Developer ID Application: Your Name (TEAMID)' --notary-profile YOUR_PROFILE
```

The script builds the native app, checks its version, creates DMG and ZIP artifacts and a SHA-256 manifest. The signed path notarizes and staples both the app and DMG and runs Gatekeeper verification. It never installs the app or publishes to GitHub. Unsigned previews are not suitable for public distribution.

## Development

```bash
swift test
xcodegen generate   # Pastport (macOS) and PastportiOS (iPhone, iPad) schemes
```

`PastportKit` is the cross-platform core (detectors, sources as protocols, Foundation Models sessions, the `@Observable` `TimelineModel`). `PastportUI` holds the shared SwiftUI views. `PastportMac` holds the Mac-only adapters: the Safari reader (`/usr/bin/sqlite3` on a copied database), notifications, screen lock and Ollama.

Detectors use synthetic visits and wire-format shape, not brand-name lists. Contributions should preserve that rule.

MIT licensed.
