# Yomani — Native macOS Journal

**Yomani** is a calm, private, local-first macOS journaling app built in native Swift (SwiftUI + AppKit). Inspired by Day One's editorial polish and memory resurfacing, Yomani keeps every daily page as a plain **Markdown file with YAML frontmatter** inside your own folder (**iCloud Drive**, **Google Drive for Desktop**, or local disk)—zero subscriptions, zero vendor accounts, zero lock-in.

## Highlights (v1.0)
- **Plain Markdown + YAML Source of Truth:** `<Vault>/<Journal>/YYYY/MM/YYYY-MM-DD.md` + `media/YYYY/MM/` paired with a fast, ephemeral **SQLite3 FTS5** search index stored locally in Application Support.
- **Warm "Today" Landing Strip:** Greeting, auto-captured location/weather, 1-click Mood check-in, and *Prompt of the Day* that smoothly folds away as soon as you start typing.
- **First-Class Mixed RTL/LTR Editing (Hebrew + English):** AppKit `NSTextView` with automatic per-paragraph writing direction, manual `⌃⌘←`/`⌃⌘→` overrides, live Markdown styling, and Unicode `NLTokenizer` word counting.
- **750-Word Daily Goal & Book-Length Milestones:** 3 stepping-stone checkpoints (**250 Warm-Up**, **500 In Flow**, **750 Full Page Complete**), forgiving streaks, **Smart Evening Nudge** notifications (auto-suppressed once you hit 750w), and lifetime book milestones (*Short Story → Novella → Full Novel → Memoir → Collected Works*).
- **Sprint Flow Mode (`⇧⌘S`):** 5-minute / 10-minute timed freewrite bursts that softly dim previous paragraphs so you stop editing yourself and hit flow.
- **520 Curated Offline Diary Prompts & Dynamic Templates:** 10 categories, favorites, custom prompts, answered history, and weekday auto-templates.
- **Habit Tracker with Native macOS Reminders:** Stored in your Primary Journal's daily YAML frontmatter with interactive `Mark Done` / `Snooze 30 min` notifications and Mood × Habit correlations.
- **Guided Saturday Review (`⌥⌘R`):** Auto-assembled Sunday–Saturday weekly digest (words, 750w days, habits, mood curve, week's photos, starred highlights) + 3 closing questions saved cleanly into Saturday's Markdown file.
- **Day One–Style Views & macOS Context:** Timeline, Calendar, On This Day, Media Gallery, Map View, Insights Dashboard, and collapsible **Today's Context Drawer** (Apple Calendar events + daily Apple Photos).
- **Privacy First:** Touch ID / Apple Watch / Password App Lock (`⌘L`), Mission Control privacy blur, and strictly opt-in **BYO-Key AI** (Anthropic Claude, OpenAI, or Google Gemini stored in macOS Keychain).

## Running on macOS (Xcode 16+ / macOS 15+)

Zero external Swift packages are required—everything builds natively using Apple frameworks and system `libsqlite3`.

### Option 1: Open directly in Xcode via SwiftPM
```bash
cd Yomani
open Package.swift
```
Select the **Yomani** scheme (My Mac) and press `⌘R` to run, or `⌘U` to run `YomaniCoreTests`.

### Option 2: Generate a full `.xcodeproj` bundle with entitlements & Info.plist (Recommended for Touch ID, Calendar, Photos, Location, and Notifications)
```bash
brew install xcodegen
cd Yomani
xcodegen generate
open Yomani.xcodeproj
```
Select your Signing Team in **Signing & Capabilities** (Personal Team works for all v1.0 features including Open-Meteo weather, EventKit, PhotoKit, CoreLocation, and Keychain), then press `⌘R`.

## Keyboard Shortcuts
| Shortcut | Action |
| :--- | :--- |
| `⌘N` | Open / Create Today's Page |
| `⌘T` | Append Timestamped Moment (`### HH:mm`) |
| `⇧⌘S` | Start 5-Minute Sprint Flow |
| `⌥⌘R` | Open Guided Saturday Review |
| `⌘K` | Command Palette (date jump, journals, actions) |
| `⇧⌘F` | Toggle Focus Mode |
| `⌥⌘I` | Toggle Habits & Context Drawer |
| `⌘L` | Lock Yomani immediately |
| `⌃⌘←` / `⌃⌘→` | Override paragraph RTL / LTR direction |
