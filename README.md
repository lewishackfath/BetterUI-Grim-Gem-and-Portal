# BetterUI - Grim Gem and Portal

<img align="right" src="plugins/grim-gem-selector/resources/ribbon.png" width="54" alt="">

BetterUI helps RuneScape players choose a Reaper assignment with the Grim Gem or attune a portal at War's Retreat. It turns **Pick a Task** and **Portal Attunement** into searchable, alphabetical grids of boss cards.

> Created using intellectual property belonging to Jagex Limited under the terms of [Jagex's Fan Content Policy](https://legal.jagex.com/docs/policies/fan-content-policy).
> This content is not endorsed by or affiliated with Jagex.

## Using BetterUI

Install **RSprite** from the Plugin Hub. **PrettyUI** is optional. BetterUI supports English interface labels.

Turn each grid on or off in the Plugins sidebar or settings cog. Open the Grim Gem or portal as usual.

- **Search** by boss or destination. Typing `Araxxi` also finds **Araxyte hive**.
- **Previous assignment** lets you choose the last task BetterUI recorded for this character.
- **Greyed-out cards** mark unavailable destinations, including bosses already assigned to either portal.
- **The eye button** switches between the grid and the original list.

**One click can accept a task or incur a portal fee.** If you see **Show in list**, use it to find the original row and make your selection there.

## Support and feedback

Use [GitHub Issues](https://github.com/lewishackfath/BetterUI-Grim-Gem-and-Portal/issues) to report a bug, suggest a feature or share feedback. Pull requests are welcome. For private help, email [support@hitmedia.com.au](mailto:support@hitmedia.com.au).

For bugs, include your BetterUI version, operating system and client (live or beta). Tell us which window was open, what you expected and what happened. Copy any warning or error code from the sidebar. You can still report a crash if the log is empty.

### Export a diagnostic report

The optional log reader collects saved BetterUI diagnostics and excerpts from recent RuneScape and Jagex Launcher logs. Nothing uploads automatically.

1. Note the time and time zone. If the sidebar says **Session log**, copy the message before quitting. Close RuneScape and the Jagex Launcher.
2. Open the [RS3 Persistent Storage Log Reader](https://github.com/lewishackfath/RS3-Persistent-Storage-Log-Reader) on GitHub and select **Code → Download ZIP**. Extract the entire ZIP and keep the files together.
3. Double-click **Export RS3 Logs.cmd** on Windows or **Export RS3 Logs.command** on macOS.
4. In the dated folder that opens, read `BetterUI.txt`. Email only the relevant lines to support. You can find the folder again under **RS3 Log Reports** in your home folder.

**Keep logs private.** Review `Jagex-review.txt` separately and remove personal details before sharing any excerpts. Never post raw logs on GitHub or share `PluginData.db`, account credentials or login codes.
