# Architecture

How the addon's code is divided into modules, what each one owns, how
modules may talk to each other, and which parts of Blizzard's code the addon
relies on. Read it before adding a file, moving code between files, or
making one part of the addon use another.

The method is the playbook's (`wow-addon-development/playbook.md`,
"Architecture"); Vendor Profit is the full-size example. The UI rules live
in `ui-design.md`; why individual features are the way they are lives in
`decisions.md`. This file is only about structure.

## Why

By 2026-12-02 the addon was six files and about 2,700 lines, all in one
folder, sharing one table that was also a global (`EditModePlus`). Small,
but already tangled in the ways the playbook's architecture is there to
prevent:

- **Calls up.** The settings block (`Controls.lua`), shared by both windows,
  reached up into the raid feature to draw its Wrap groups row and its
  hints.
- **A loop.** The Edit Mode panel opened the overview window, and the
  overview window asked the Edit Mode code for the layout's name.
- **One file doing three jobs.** `Core.lua` held the saved data, the
  applying of settings to frames with every hook that keeps them applied,
  and paths, so a change to one risked the others.
- **Broadcasts.** Any change called every listener with no word of what
  changed, and the raid feature sent that broadcast itself.
- **A global table.** Any macro or addon could reach (and change) the
  addon's insides.

The fix is the playbook's: modules with sealed insides and
small public interfaces, news sent as named events, and tests that check
the rules.

## Before the refactor

```
 UI.lua  <---->  EditMode.lua          (a loop)
    \               /
     +- Controls.lua --> RaidGroups.lua (an upward call)
     |       |
     +-------+-- Picker.lua
             |
          Core.lua  (saved data, applying, hooks, paths, the broadcast)
```

Every file took `EditModePlus` from `ns`, and `Core.lua` also made it a
global. The order of work below took it to the layers and modules that
follow.

## Layers

```
 Features      Edit Mode panel     Overview     Raid groups
                     |                |              |
 Shared              +-- Frame settings (the block) -+
                              |
 Foundation    Core (with the events bus)        UI kit
```

- **Features** are what a player sees and does: the panel docked in Edit
  Mode (with the toolbar above the Edit Mode window), the overview window
  (`/emp`), and raid group wrapping.
- **Frame settings** is the block of settings for one frame or texture,
  used by both windows. Features add their own rows to it (Raid groups adds
  Wrap groups) through its extension point, so it never calls up.
- **Foundation**: Core (saved settings, applying them to frames, paths,
  the events bus, watching Edit Mode) and the UI kit (the Edit Mode styled
  widgets, the picker).

## The rules

1. **Calls go down.** A module may call the public API of any module in a
   lower layer. Nothing calls up.
2. **Across only through an API, never in a circle.** One feature may call
   another feature's public API. Feature-to-feature calls must not form a
   loop. Allowed today:
   - Edit Mode panel → Overview (the bar's All changes button opens it)

   A new one needs a line here, and must not close a loop.
3. **News goes up as events.** When a lower layer needs to tell others
   something (the settings changed, Edit Mode opened, the layout switched),
   it sends an event on the bus. The sender doesn't know or care who
   listens.
4. **Each module owns its saved data.** Only the owning module reads or
   writes its keys of `EditModePlusDB` (see the table below). Others ask
   through its API.
5. **Insides are sealed.** A module keeps its internals as file-local
   `local`s and exports one table: its public API. Module tables hang off
   the addon's own table, which is private: each file gets it from the
   addon's namespace (`local EditModePlus = ns.EditModePlus`), and there's
   no global `EditModePlus`. The addon's only globals are what the game
   needs by name: the saved variables, the slash command, the addon
   compartment function, the popup and named frames (a test checks).
6. **Tests belong to the module they test.** A module's tests may use any
   of its functions. Helpers that exist only for tests go under
   `Module._test`, which the addon itself never uses. Tests touch saved data
   directly only to seed an older save, or to check what's saved.
7. **The rules are tested.** A test scans every file for uses of other
   modules and checks each against the layers, the allowed links between
   features, and the target module's public API (listed below; the test
   reads that list and checks each name exists). It also checks that every
   event is in the catalogue, and is both sent and heard somewhere.
8. **Blizzard is read and hooked, never written.** See "The game's code we
   rely on" below and the rules in `CLAUDE.md`.

## Modules

| Module | Folder and files | Owns saved data | Listens to |
|---|---|---|---|
| **Core** | `Core/`: Core, Events, Paths, Settings, Frames, EditModeWatcher | `profiles`, `debug`, `version` (all in Settings) | its own: Frames applies `SettingsChanged`; the watcher enables Save on `SettingsChanged`, `SettingsApplied` |
| **UI kit** | `UI/`: Widgets, Picker | none | none |
| **Frame settings** | `FrameSettings/`: FrameSettings | none | none |
| **Edit Mode panel** | `EditModePanel/`: EditModePanel | none | `EditModeEntered`, `EditModeExited`, `SettingsChanged`, `SettingsApplied` |
| **Overview** | `Overview/`: Overview | none | `SettingsChanged`, `SettingsApplied` |
| **Raid groups** | `RaidGroups/`: RaidGroups | none (its `groupsPerLine` is a field of Settings' entries, added with `Settings.AddField`) | `SettingsChanged`, `SettingsApplied` |

## Public APIs

What each module offers the others: the only names another module may use.
The test reads this list: a call into another module that isn't on it
fails, and so does a name here that its module doesn't define. Add a name
when another module needs it, after checking it belongs in the API (a
question about the module's data, or an action on it) rather than reaching
into how the module works.

- **Core**: `EditModePlus.GHOST_ALPHA`, `EditModePlus.L`, `EditModePlus.LAYERS`, `EditModePlus.MAX_LEVEL`, `EditModePlus.MAX_SUBLEVEL`, `EditModePlus.MIN_LEVEL`, `EditModePlus.MIN_SUBLEVEL`, `EditModePlus.Print`, `EditModePlus.Readable`, `EditModePlus.SafeCall`, `EditModePlus.STRATA`, `EditModePlus.VERSION`, `EditModeWatcher.LayoutName`, `EditModeWatcher.OwnSettings`, `Events.Listen`, `Events.Send`, `Events.Unlisten`, `Frames.Describe`, `Frames.GetStatus`, `Paths.GetParentOf`, `Paths.GetPath`, `Paths.Resolve`, `Settings.AddField`, `Settings.Clear`, `Settings.ClearAll`, `Settings.GetEntry`, `Settings.GetSortedPaths`, `Settings.HasUnsavedChanges`, `Settings.IsEditMode`, `Settings.Set`, `Settings.ToggleDebug`
- **UI kit**: `Picker.ClearHighlight`, `Picker.Flash`, `Picker.Highlight`, `Picker.RefreshHighlight`, `Picker.Start`, `Picker.Stop`, `Widgets.Border`, `Widgets.Button`, `Widgets.Clamp`, `Widgets.Dropdown`, `Widgets.Label`, `Widgets.ROW_HEIGHT`, `Widgets.Row`, `Widgets.Slider`, `Widgets.Solid`
- **Frame settings**: `FrameSettings.AddRow`, `FrameSettings.Create`, `FrameSettings.Summary`, `FrameSettings.WIDTH`
- **Overview**: `Overview.Toggle`
- **Edit Mode panel**: none
- **Raid groups**: none

`EditModePlus.X` is a name on the addon's own table rather than a module
table: Core's shared helpers (text, the version, chat, constants). Only
Core puts names there, and the test checks other modules' uses of them
against this list like any other call.

## Events

Names are past tense: something that happened. Delivery is immediate: `Send`
calls every listener before it returns, in the order they started listening.
A listener's error is reported and doesn't stop the others. Arguments are
plain values (paths, layout keys), never a module's internal tables.

| Event | Sent by | Arguments | Means |
|---|---|---|---|
| `SettingsChanged` | Core | a path, or none | the settings in effect changed: one object's, or all of them (another layout, Save, Revert, a layout renamed) |
| `SettingsApplied` | Core; Raid groups | none | the same settings were applied again (Edit Mode opened or closed, a loading screen, another addon loaded, combat ended): what's applied, waiting for combat or not loaded may have changed |
| `EditModeEntered` | Core (Edit Mode watcher) | none | Edit Mode opened (after settings started staging) |
| `EditModeExited` | Core (Edit Mode watcher) | none | Edit Mode closed (before staged settings are kept or dropped) |

Add an event here when you add one; a listener for an event that isn't in
this table is a mistake.

## The game's code we rely on

From Blizzard's Forever source, build 1.60.1.71346 (the Edit Mode
settings below; the rest last read at 1.60.1.71139)
([wow-ui-source](https://github.com/Gethe/wow-ui-source/tree/forever),
branch `forever`), under `Interface/AddOns/`. When a new build comes out,
read these again. The stub in `tests/wowstub.lua` follows them.

- **Edit Mode** (`Blizzard_EditMode/Shared/`):
  - `EditModeSettingDisplayInfo.lua`: `EditModeSettingDisplayInfoManager:
    GetSystemSettingDisplayInfo(system)` lists a system's own settings
    (`setting`, a value of `Enum.EditMode<System>Setting`, where `<System>`
    is the key of `system` in `Enum.EditModeSystem`). The dialog shows one
    when the system frame's `ShouldShowSetting(setting)` says so
    (`EditModeDialogs.lua`, `UpdateSettings`). Systems with `Opacity`:
    unit frames, buffs and debuffs, the objective tracker (its background
    only), the swing timer, cooldown viewers, the personal resource
    display; with `Transparency`: the damage meter, encounter events; with
    `VisibleSetting` or `Visibility`: action bars, buffs and debuffs, the
    swing timer, cooldown viewers, the personal resource display, the
    damage meter, encounter events.
  - `EditModeManager.lua`, `EditModeManagerFrameMixin`:
    `IsEditModeActive`, `GetActiveLayoutInfo` (`layoutType`, `layoutName`),
    `UpdateLayoutInfo` (the active layout may have changed),
    `HasActiveChanges` / `SetHasActiveChanges` (Blizzard's own unsaved
    changes; we hook it to enable Save and Revert for ours),
    `SaveLayoutChanges` / `SaveLayouts` (sends `EditMode.SavedLayouts`),
    `RevertAllChanges` (also runs on leaving Edit Mode, while
    `IsEditModeActive` is already false, and at the start of
    `MakeNewLayout`), `RevertSystemChanges(systemFrame)`,
    `ShowNewLayoutDialog(layoutInfo)` then `MakeNewLayout(newLayoutInfo,
    layoutType, layoutName)` (it may reject the name), `ShowRenameLayoutDialog`
    then `RenameLayout(layoutIndex, layoutName)`, `ShowDeleteLayoutDialog`
    then `DeleteLayout(layoutIndex)`, the buttons `SaveChangesButton` and
    `RevertAllChangesButton`, and `layoutInfo.layouts`.
  - EventRegistry: `EditMode.Enter`, `EditMode.Exit`, `EditMode.SavedLayouts`,
    `EditMode.NewLayoutCancel`. `Enum.EditModeLayoutType` (`Account`,
    `Character`, `Preset`).
  - `EditModeDialogs.lua`: `EditModeSystemSettingsDialog:AttachToSystemFrame
    (systemFrame)` selects a system and moves the dialog in the same call,
    so its position settles a frame later.
  - `EditModeSystemTemplates.lua`: systems keep `ShowBase`/`HideBase`/
    `SetShownBase` and replace `Hide` with `HideOverride`, which breaks
    snapped frames apart. Hence hiding with the metatable's `Hide`.
- **Raid frames**:
  - `Blizzard_FrameXMLBase/FlowContainer.lua`: `FlowContainer_DoLayout
    (container)` lays every `isFlowGroup` object on its own line and never
    wraps; `flowOrientation`, `flowHorizontalSpacing`,
    `flowVerticalSpacing`.
  - `Blizzard_CompactRaidFrames/Blizzard_CompactRaidFrameContainer.lua`:
    `CompactRaidFrameContainer`, `GetGroupMode()` (`"discrete"` for
    separate groups, `"flush"` otherwise).
  - `Blizzard_UnitFrame/Shared/CompactRaidGroup.lua`: `CompactRaidGroupN`
    frames hold secure unit buttons (so they're protected) and resize
    through the stored `frame.updateLayoutFunc`, which global hooks don't
    see; we hook `OnSizeChanged`.
- **Secure code** (`Blizzard_RestrictedAddOnEnvironment/`):
  `SecureHandlers.lua` (`SecureHandlerAttributeTemplate`,
  `_onattributechanged`, `SecureHandlerSetFrameRef`) and
  `SecureStateDriver.lua` (`RegisterStateDriver(frame, "visibility", ...)`
  re-sets `statehidden` every 0.2s and after `GROUP_ROSTER_UPDATE`).
  Restricted `SetPoint` here only anchors to `"$parent"`. Not yet seen
  working in game. `RestrictedInfrastructure.lua`: a frame's handle is
  made once, the first time it's referenced, as explicitly protected or
  not; `RestrictedFrames.lua` (`GetPossiblyForbiddenHandleFrame`): a handle
  that isn't explicitly protected works in combat only while its frame is
  protected, else every method raises "Invalid frame handle". Restricted
  `SetAttribute` and `GetAttribute` refuse names starting with `_`.
- **Status bars** (`Blizzard_StatusTrackingBar/Shared/StatusTrackingManager.lua`):
  `StatusTrackingBarContainerMixin:UpdateShownState` calls its parent's
  methods: the error that ended reparenting (1.2.2).

## Order of work

Each step is its own commit, all tests passing after it. Adding or moving
files means restarting WoW, not `/reload`. Mark each step done here as it
lands.

1. **Done (2026-12-02).** `chore`: the template's tooling (deploy,
   update, version and commit scripts, workflows); the `.toc` keeps
   `@project-version@`.
2. **Done (2026-12-02).** `docs`: `CLAUDE.md`, the README's file list and
   saved data, `decisions.md`, this file, `ui-design.md`.
   Then `chore`: `deploy.bat`, `update.bat` and `.gitignore` made the
   template's exactly (its deploy flag named after the addon, its header).
3. **Done (2026-12-02).** `test`: the template's test harness
   (`client()`: a fresh client per scenario, the addon's globals tracked)
   and the rules tests that pass today (the `.toc` loads every file, the
   README lists every file).
4. **Done (2026-12-02).** `fix`: character layouts keyed before the
   realm's name is known (a test reproduces it).
5. `refactor`, one commit each, no change in behavior:
   1. **Done (2026-12-02).** The events bus (`Events.lua`) with its
      catalogue, replacing the broadcast: `SettingsChanged` (with the path
      that changed, or none for all) and `SettingsApplied`. A listener's
      error is now reported like any Lua error, where the broadcast only
      printed it with `/emp debug` on.
   2. **Done (2026-12-02).** All in-game text in the `L` table in
      `Core.lua` (77 strings), with a test that every one is used.
   3. **Done (2026-12-02).** No global `EditModePlus`. Every file already
      took the addon's table from `ns`; only the global itself went. The
      tests' loader hands them the table instead.
   4. **Done (2026-12-02).** No calls up and no loop. The settings block
      has an extension point (`Controls.AddRow`): Raid groups adds its Wrap
      groups row, hints and overview summary itself, and the block no
      longer knows it. Following Edit Mode's layouts, Save and Revert, the
      unsaved-changes question and enabling Save moved from the panel into
      Core as `EditModeWatcher.lua`, which sends `EditModeEntered` and
      `EditModeExited`; the panel keeps its own windows. The overview asks
      Core for the layout's name, so only the panel calls the overview.
      Load order: `Controls.lua` now loads before `RaidGroups.lua` (it
      registers nothing with the game), and the watcher loads last, where
      its code was.
   5. **Done (2026-12-02).** `Core.lua` split into `Settings.lua` (the saved
      data, the only code that touches `EditModePlusDB`), `Frames.lua`
      (applying, the hooks, waiting for combat) and `Paths.lua`; `Core.lua`
      keeps the text, the version and the helpers. Each has its own table
      (`Settings.Set`, `Frames.GetStatus`, `Paths.GetPath`), not the addon's.
      Settings sends `SettingsChanged` and Frames, listening first, applies
      it. The overview's own `Settings` hid the game's `Settings` (the
      Options > AddOns page) in a first try; it now names the game's
      `GameSettings`, and a test checks the page is registered. Raid groups registers its `groupsPerLine` field with
      `Settings.AddField`, so Settings no longer names it. `/emp debug` goes
      through `Settings.ToggleDebug`. The 5-second fallback layout is
      Settings'; the re-applies after login stay Frames'.
   6. **Done (2026-12-02).** Test-only helpers under `Module._test`: the
      panel's target (`EditMode._test.Target`), the picker's candidate
      (`Picker._test.Current`) and the raid driver (`RaidGroups._test.Driver`).
      The panel's and bar's frames, which nothing used, are no longer on
      its table. A test checks the addon never uses a `_test` helper and
      that every one is used by a test.
   7. **Done (2026-12-02).** The UI kit split out of the settings block
      (`Widgets.lua`: labels, buttons, rows, dropdowns, sliders, and the
      Edit Mode border both windows had a copy of), and the modules' tables
      named after what they are: `FrameSettings` (was `Controls`),
      `Overview` (was `UI`), `EditModePanel` (was `EditMode`). Files keep
      their names until the next step. A step added while building: the
      folders step would otherwise have mixed a split into the moves.
   8. **Done (2026-12-02).** One folder per module inside `EditModePlus/`
      (`Core/`, `UI/`, `FrameSettings/`, `EditModePanel/`, `Overview/`,
      `RaidGroups/`), the files named after their modules
      (`Controls.lua` → `FrameSettings.lua`, `UI.lua` → `Overview.lua`,
      `EditMode.lua` → `EditModePanel.lua`), and the README's file list
      grouped the same way. The `.toc` keeps the load order it had. The
      rules test (the template's): a file's module comes from its folder; calls
      between modules go down, across only along the allowed link, and
      only to names on the public API lists above, each of which must
      exist. `SafeCall`, `Readable` and `VERSION` became plain names on the
      addon's table so the test sees them.

## Test in game when the refactor is done

Josh tests once, after the last step, not between steps. Each step adds
what it moved here; when something's wrong, `git bisect` over the step
commits finds the one that broke it.

- **Step 4, the realm fix:** on a character using a character layout with
  Edit Mode Plus settings, log in (not just `/reload`): its settings apply
  within a few seconds, and `/emp` names that layout. Nothing changes for
  account layouts.
- **Step 5.1, events:** restart WoW (a file was added). The addon loads with
  no Lua errors. In Edit Mode, changing a setting updates the panel at once
  (its hints, Revert Changes) and enables Save and Revert All Changes; Save,
  Revert All and switching layouts update the panel and the overview
  (`/emp`). Raid groups: after a roster change in combat, the "groups wrap
  again when combat ends" hint clears when combat ends.
- **Step 5.2, text:** every label, button, hint and chat message reads as
  before: the panel's rows and hints (a frame, a texture, the raid frames),
  the bar above Edit Mode, the picker's tooltip, the overview window (its
  list, counts, footer, Reset all's question), the unsaved-changes question
  on leaving Edit Mode, `/emp debug`, and the Options > AddOns page.
- **Step 5.3, no global:** the addon loads with no Lua errors (any file that
  still used the global would fail at once); `/emp`, the addon compartment
  entry and Options > AddOns open the overview. `/run print(EditModePlus)`
  prints `nil`.
- **Step 5.4, no cycles:** restart WoW (a file was added). The raid frames'
  panel has Wrap groups and its hints (needs Separate Groups; "start a new
  row/column"); other frames don't. The overview lists a raid wrap ("wrap
  after 4") and shows the layout's name. Entering Edit Mode shows the bar;
  leaving hides it and the panel. Layouts: switch, make a new one from a
  preset and from your own, rename, delete; each keeps its settings. Save,
  Revert All Changes, a system's Revert Changes, and leaving with unsaved
  changes (the question, then Save or Discard). Save and Revert enable for
  our changes alone.
- **Step 5.5, Core split:** restart WoW (files were added). Everything in
  the steps above again, briefly, plus: hidden things stay hidden when
  Blizzard shows them (Status Bar 2, an action bar), strata and level stick
  after a `/reload`, settings made outside Edit Mode save at once, a
  protected frame changed in combat says it waits and applies after, and
  a raid wrap set before this version still loads (its saved field).
- **Step 5.6, test-only helpers:** nothing new in game; the addon loads with
  no Lua errors, the picker works (wheel, click, Escape) and raid groups
  wrap in and out of combat.
- **Step 5.7, UI kit:** restart WoW (a file was added). The panel, the bar
  and the overview look as before: borders, labels, buttons, the dropdowns
  and the opacity slider (drag it and use its arrows), the frame level
  stepper.
- **Step 5.8, folders:** restart WoW (not `/reload`: the game reads the
  file list at startup). The addon loads with no Lua errors; Edit Mode's
  panel and bar, the overview, the picker and raid wrapping all work.

## Choices made along the way

Defaults chosen while planning, recorded so they can be changed on purpose:

- **Module tables are named for the module** (`Settings.Set`,
  `FrameSettings.Create`), not left on the addon's table as before: the
  split made a renaming pass anyway, and the API lists read better.
- **The load order stayed as it was** (steps 5.4 and 5.8), apart from the
  settings block loading before Raid groups (it registers nothing with the
  game), so the game's events reach the modules in the same order. The
  Edit Mode watcher loads last, where its code was.
- **Picker is part of the UI kit**, not a feature: both windows use it, and
  it knows nothing of settings.
- **Raid groups' setting lives in Settings' entries** (`groupsPerLine`),
  like every other setting, so it follows layouts, Save and Revert with no
  code of its own. Raid groups registers the field with Settings rather
  than Settings knowing about raids.
