# BetterUI - Grim Gem and Portal

<img align="right" src="plugins/grim-gem-selector/resources/ribbon.png" width="54" alt="">

BetterUI helps RuneScape players choose a Reaper assignment with the Grim Gem or attune a portal at War's Retreat. It turns **Pick a Task** and **Portal Attunement** into searchable grids of boss cards with animated portraits where available.

> Created using intellectual property belonging to Jagex Limited under the terms of [Jagex's Fan Content Policy](https://legal.jagex.com/docs/policies/fan-content-policy).
> This content is not endorsed by or affiliated with Jagex.

## Using BetterUI

Install **RSprite** from the Plugin Hub for arena backgrounds. RuneScape supplies the animated boss models. **PrettyUI** is optional. BetterUI supports English interface labels.

Choose **Grim Gem** or **Portal** in the Plugins sidebar to enable a grid or change its filters. The settings cog offers the same controls. Open the Grim Gem or portal as usual. Use the mouse wheel or the scrollbar on the right to browse the portraits.

Use the dropdown to sort alphabetically in either direction or by boss release, oldest or newest first. Bosses with unknown release dates appear last in chronological order. Each picker shares its order between the grid and the standard list. In the standard list, search at the top and change the order at the bottom right. If BetterUI cannot verify the original rows, it leaves the standard list unchanged.

War's Portal is on by default. If you use **Better Teleport UIs 1.1.0 or later**, untick **Enable War's Portal UI Tweaks** in BetterUI's settings to avoid changing the same window twice. Grim Gem stays available.

- **Search** by boss or destination. Try `Ambassador` for **Shadow Reef**, `Araxxor` for **Araxyte hive**, `Hermod` for **Rasial's Citadel** or `Vermyx` for **Sanctum of Rebirth**. Searching `Shadow Reef` in the Grim Gem also finds **The Ambassador**.
- **Locked cards** show a darkened boss model and `???` without an arena. A padlock replaces the model if the portrait or lighting is unavailable. Destinations assigned to either portal keep their names and show **Already attuned**. Both kinds of card are disabled.
- **The eye button** switches between **Gallery** and **List**. Each picker remembers your choice. If the window is too small for full-size portraits, BetterUI uses List for that opening.

**One click can accept a task or incur a portal fee.** If you see **Show in list**, use it to find the original row and make your selection there.

### Pick a Task

- **Random Assignment** sits beside **Previous assignment**. It scrolls to a randomly suggested boss from all eligible results. Click the highlighted card to accept. The button is unavailable if BetterUI cannot verify the controls or finds no eligible matches.
- **Previous assignment** lets you choose the last task recorded for this character when the boss is available and visible in your preferences.
- Choose **Manage** in Gallery or **Manage Boss List** under **Grim Gem** in the sidebar or settings cog. All three open the same pop-up window. Its search includes hidden bosses and leaves your Pick a Task search unchanged.
- Tick a boss to show it in both views or untick it to hide it. **Unhide all** restores all manually hidden bosses, even those outside the search results. The Gallery updates as you change filters or tick boxes. **Done** and **X** close the window and keep your changes.
- **Hide Locked Bosses** filters unavailable bosses in both views. **Drop "The"** removes the leading article from labels and sort order in both views. You can still search by the original name.

Select **Done** to return. BetterUI saves the sort order, filters and hidden bosses locally. These choices apply only to Grim Gem.

### Portal Attunement

Under **War's Portal Attunement** in the settings cog, tick **Hide Already Attuned Locations** to omit both current destinations. **Hide Locked Locations** separately hides unavailable destinations. You can use either filter or both. Search remains in the live portal window.

BetterUI checks the game’s rows, your two portal destinations and available boss kill counts. It also checks whether you’ve completed [Eclipse of the Heart](https://runescape.wiki/w/Eclipse_of_the_Heart) for Amascut. These checks can disable a card. They never override a game lock. Quest progress and boss kill counts aren’t saved.

## Screenshots

| Window | Examples |
| --- | --- |
| Grim Gem | [Boss gallery](submission/1.png) · [Manage Boss List](submission/2.png) · [Search and sort in List view](submission/4.png) |
| War's Portal | [Hide locked destinations](submission/3.png) · [Locked and already attuned destinations](submission/5.png) |
| Settings | [Local log and support logging](submission/6.png) |

## Support and feedback

Use [GitHub Issues](https://github.com/lewishackfath/BetterUI-Grim-Gem-and-Portal/issues) to report a bug, suggest a feature or share feedback. Pull requests are welcome. For private help, email [support@hitmedia.com.au](mailto:support@hitmedia.com.au).

For bugs, include your BetterUI version, operating system and client (live or beta). Tell us which window was open, what you expected and what happened. You can still report a crash if the log is empty.

### Local log

Open **Log** in the sidebar or **Local log** in the settings cog. BetterUI keeps up to eight entries locally. **Support logging** is off by default. Turn it on for troubleshooting to include window sizes, row counts and layout changes. Turn it off again when finished. The log excludes search text, character names, assignments and raw exceptions.

With entries available, choose **Export text**, click in the field, select all and copy into a private support message. **Back** returns to the log. Editing the copy leaves saved entries unchanged. **Clear log** removes the history and keeps your settings. After you clear a layout warning, BetterUI waits for the window to recover or close before reporting the same issue again.

### Export a diagnostic report

For a file containing recognised warnings and errors and separate excerpts from RuneScape and Jagex Launcher logs, use the optional reader. Copy any extra **INFO** entries using **Export text** first. The reader filters those out. Nothing uploads automatically.

1. Note the time and time zone. If the sidebar says **Session log**, copy the message before quitting. Close RuneScape and the Jagex Launcher.
2. Open the [RS3 Persistent Storage Log Reader](https://github.com/lewishackfath/RS3-Persistent-Storage-Log-Reader) on GitHub and select **Code → Download ZIP**. Extract the entire ZIP and keep the files together.
3. Double-click **Export RS3 Logs.cmd** on Windows or **Export RS3 Logs.command** on macOS.
4. In the dated folder that opens, read `BetterUI.txt`. Email only the relevant lines to support. You can find the folder again under **RS3 Log Reports** in your home folder.

**Keep logs private.** Review `Jagex-review.txt` separately and remove personal details before sharing any excerpts. Never post raw logs on GitHub or share `PluginData.db`, account credentials or login codes.

## Building from source

From the repository root, run `python3 scripts/package_selector.py --candidate`. The script uses the Python standard library to check the manifest, artwork and Lua file list, then builds and verifies two ZIPs in `dist/candidate/`.

- Use `grim-gem-selector-1.0.0.zip` for local testing. It contains the plugin folder.
- Use `grim-gem-selector-1.0.0-submission.zip` for the Plugin Hub. It has `plugin.json` and `main.lua` at the root.

Python is only needed to build the ZIPs. The script does not install or publish the plugin.
