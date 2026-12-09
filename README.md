# Edit Mode Plus

Edit Mode Plus for World of Warcraft: Forever. Open Edit Mode, click anything, and change its visibility, opacity and draw order alongside Blizzard's own settings.

## Install

Copy the `EditModePlus` folder into `World of Warcraft\_forever_\Interface\AddOns\`, or download a release's zip and unzip it there. Everything in the folder is the addon. Everything outside it (this README, `docs/`, `tests/`, the scripts) is for development only. The folder must stay named `EditModePlus` to match `EditModePlus.toc`.

For development, `deploy.bat` mirrors the folder into AddOns and stamps the version from git; it says whether to `/reload` or restart WoW. WoW installed somewhere else? A `deploy.local.bat` next to it (git ignores it) can set `ADDONS`. `update.bat` brings the branch up to date with `main` and deploys.

## Use

**In Edit Mode**
- Click any system (action bars, gryphons, minimap, unit frames, ...). An Edit Mode Plus panel docks to Blizzard's settings dialog: below it, or above when there's no room below.
- **Visibility:** Default, Hidden, or Always shown. Hidden things stay visible at 30% while Edit Mode is open so you can still find them.
- **Opacity:** fades the whole frame. Opacity set on a frame Blizzard fades too multiplies with Blizzard's.
- Edit Mode Plus adds to Edit Mode and doesn't repeat it: a frame whose own Edit Mode settings already have Opacity or a Visible setting (action bars, buffs, the damage meter, the objective tracker, raid frames, ...) doesn't get ours too. One set before this was added is removed at login (in every layout), and chat says which, so the frame follows Edit Mode's own setting.
- **Strata / Frame level:** strata decides what draws on top. Frame level only orders frames within the same strata.
- **Wrap groups** (Raid Frames only): starts a new row of groups after the number you pick, e.g. groups 1-4 on top and 5-8 below. Each new row starts below the tallest group of the row above, so groups that aren't full don't throw it off. With horizontal groups it starts a new column instead. It needs a Separate Groups display type. If the raid changes mid-fight, the groups re-wrap on the next frame.
- **Pick any frame** (in the Edit Mode Plus bar above the Edit Mode window) selects things Edit Mode can't, such as textures, minimap buttons and other addons' frames.
- Changes preview live and follow Edit Mode: **Save** keeps them and **Revert All Changes** undoes them. Closing Edit Mode with unsaved Edit Mode Plus changes asks whether to save them.

**Layouts**
- Settings are saved per Edit Mode layout and switch when the layout switches.
- New and copied layouts start with the settings of the layout they came from. Renaming or deleting a layout carries its settings along.
- Presets (Modern, Classic) can't be saved, same as in Edit Mode: Save asks for a new layout name.

**Outside Edit Mode**
- `/emp` or `/editmodeplus` (or **All changes** in the bar above the Edit Mode window, the addon compartment, or Options > AddOns) lists every change in the current layout. Changes made there save immediately.
- `/emp pick` starts the picker. `/emp debug` toggles debug messages.
- Changes to protected frames, such as action bars, wait until combat ends.

**The gryphons:** in Forever they're Edit Mode systems at frame level 100, above the action bars at 50. Select one, set **Strata** to LOW, and the bars draw over it. Use strata, not frame level: Blizzard places some action button effects relative to the gryphons' level.

## How it works

- Each object is saved by path: a global name plus parentKey steps, such as `MainActionBar.EndCaps.LeftEndCap`.
- Hidden objects are hidden in place with the widget's built-in `Hide` (from its metatable), never reparented: Blizzard code often calls methods on `self:GetParent()`, and Edit Mode systems replace `Hide`/`SetShown` with Lua versions that break snapped frames apart. Hooks on `Show`/`SetShown`/`ShowBase`/`SetShownBase` and `OnShow` hide it again when Blizzard shows it, and remember whether Blizzard wants it shown for when it's unhidden. Protected frames can't be hidden in combat, so they're set to 0 opacity until combat ends.
- Hooks on `SetParent`, `Hide`, `SetAlpha`, `SetFrameStrata`, `SetFrameLevel` and `SetDrawLayer` re-apply settings when Blizzard's code changes them. The value Blizzard set is remembered and restored on **Default**.
- The Edit Mode integration only reads Edit Mode's state and hooks it with `hooksecurefunc`/`HookScript`. It never writes into Blizzard's frames or tables, to keep Edit Mode and the action bars free of taint. Its one action on Blizzard's UI is enabling the Save and Revert buttons when only Edit Mode Plus has changes.
- Raid group wrapping re-anchors the `CompactRaidGroupN` frames after each `FlowContainer_DoLayout` of `CompactRaidFrameContainer`. Blizzard's flow layout gives every group its own line and can't wrap lines, so its settings aren't touched. In combat the group frames are protected, so a secure handler snippet (`EditModePlusRaidDriver`) does the re-anchoring: a `visibility` state driver re-sets its `statehidden` attribute right after each `GROUP_ROSTER_UPDATE` and every 0.2s, which runs the snippet. Restricted code can only anchor these frames to `$parent`, so it places wrapped groups at measured offsets from the container. It only touches the container when there are groups to wrap (before the first raid of a session the container isn't protected, and its handle fails in combat), and if the snippet ever fails it stops after that one error and wrapping waits for combat to end until the next `/reload`.

Files, one folder per module (`docs/architecture.md` says how they may use each other), in `EditModePlus/`:

**`Core/`**: what every part of the addon shares: the saved settings, applying them, and following Edit Mode.

| File | What it does |
| --- | --- |
| `Core.lua` | The in-game text, the version, chat messages and a few helpers |
| `Events.lua` | The events bus: how modules tell each other news without calling each other (`docs/architecture.md`) |
| `Paths.lua` | Naming any frame or texture by a path, so its settings find it again after a reload |
| `Settings.lua` | The saved settings: per Edit Mode layout, staged while Edit Mode is open; the only code that reads or writes `EditModePlusDB` |
| `Frames.lua` | Applying the settings to frames and textures, and the hooks that keep them applied |
| `EditModeWatcher.lua` | Settings following Edit Mode's layouts, Save and Revert; enabling Save and Revert for our changes; telling the rest of the addon when Edit Mode opens and closes |

**`UI/`**, the UI kit: what every window is built from.

| File | What it does |
| --- | --- |
| `Widgets.lua` | Labels, buttons, rows, dropdowns, sliders and borders that look like Edit Mode's own |
| `Picker.lua` | The picker: outlines what's under the cursor, the mouse wheel steps through what's stacked there |

**`FrameSettings/`**: the settings block, shared by the Edit Mode panel and the overview.

| File | What it does |
| --- | --- |
| `FrameSettings.lua` | The block of settings for one frame or texture, and its one-line summary; features add rows of their own to it |

**`EditModePanel/`**: Edit Mode Plus inside Edit Mode.

| File | What it does |
| --- | --- |
| `EditModePanel.lua` | The panel docked to Edit Mode's settings dialog, and the bar above the Edit Mode window |

**`Overview/`**: the overview window.

| File | What it does |
| --- | --- |
| `Overview.lua` | The overview window (`/emp`), the addon compartment entry and the Options > AddOns page |

**`RaidGroups/`**: raid group wrapping.

| File | What it does |
| --- | --- |
| `RaidGroups.lua` | Wrapping raid groups onto several rows or columns, in and out of combat, and its Wrap groups row |

Saved data, for the whole account (`EditModePlusDB`):

- `profiles[layoutKey] = { entries = { [path] = entry } }`: the settings of each Edit Mode layout. `layoutKey` is `account:<name>`, `preset:<name>`, or `char:<character>-<realm>:<name>` for a character's own layouts (`default` when Edit Mode never reported a layout). `path` is a global name plus parentKey steps.
- An entry holds only what was changed: `visibility` (`"hide"` or `"show"`), `alpha` (0 to 1, multiplied with Blizzard's), `strata`, `level`, `layer` and `sublevel` (textures), and `groupsPerLine` (the raid frame container only).
- `debug`: whether `/emp debug` messages are on.
- `version`: the saved data's format (1).

## Tests

`tests/` loads the addon into a stubbed WoW client running real Lua 5.1. The stub follows the call order of Blizzard's Forever source (build 1.60.1.71346):

```powershell
pip install lupa
python tests/test.py
```

The stub is not the real client. Anything it passes still needs checking in game.

## Contributing

`CLAUDE.md` holds the project's rules and the routine for every change (tests, README, branch, commit message, pull request), for Claude sessions and people alike. Personal additions go in a `CLAUDE.local.md`, which git ignores. `docs/decisions.md` says why things are the way they are, `docs/architecture.md` how the code is divided and which parts of Blizzard's code it relies on, and `docs/ui-design.md` how it looks.

`main` is protected: every change goes through a pull request. `.github/workflows/test.yml` checks each one: the tests pass, every commit is a [Conventional Commit](https://www.conventionalcommits.org/) (`feat: ...`, `fix: ...`), the `.toc` still says `## Version: @project-version@`, and it notes what merging would release.

## Releases

Releases are automatic, and nobody sets the version by hand. `EditModePlus.toc` says `## Version: @project-version@`; the real version is worked out from the commit messages. Merging into `main` runs `.github/workflows/release.yml`, which, if anything in `EditModePlus/` changed since the last release:

1. works out the version (`scripts/next-version.sh`) from the commits since the last release that changed the addon, the biggest wins:
   - `feat!:` or `BREAKING CHANGE`: major (1.2.3 → 2.0.0)
   - `feat:`: minor (1.2.3 → 1.3.0)
   - anything else: patch (1.2.3 → 1.2.4)
2. runs the tests (no release if any fail),
3. stamps the version into the `.toc` inside the zip and checks every file it loads is there,
4. zips the `EditModePlus` folder as `EditModePlus-<version>.zip`,
5. publishes a GitHub release tagged `v<version>`, titled *Edit Mode Plus &lt;version&gt;*, with the commit messages since the last release as its notes.
