# Decisions

Why Edit Mode Plus works the way it does: each choice with its date, who made
it and the reason, including ideas tried and dropped, and bugs with what
really caused them. `README.md` says what each feature does; this says why.
Read the part you're about to change first, so a rejected idea isn't tried
again by accident. Add to it as decisions are made.

## Name and shape

- **First a window of its own, then Edit Mode** (2026-11-05, Josh). It began as
  "Stagehand": a window listing frames to show, hide and re-order (the
  gryphons behind the action bars). Josh's mockup ("open Edit Mode, click a
  frame, edit strata, visibility, transparency") moved it into Edit Mode,
  and the name became **Edit Mode Plus**. The window stayed as the overview
  (`/emp`), for changes outside Edit Mode and for listing every change.
  Stagehand was never released, so nothing of the old name was kept.
- **One addon folder inside the repository** (2026-11-05, Josh asked, Claude
  chose the layout). Josh asked for
  the code in a `src` folder; WoW loads an addon from a folder named like
  its `.toc`, so the addon lives in `EditModePlus/` and everything for
  development sits beside it.
- **The version shows in game** (2026-11-05, Josh): in the overview window and on
  the Options > AddOns page, read from the `.toc`. Both went with the
  strip-back below; the version is now only in the addon list.
- **Only the extra settings in Edit Mode** (2026-12-12, Josh). Josh no
  longer wanted `/emp` or the bar above the Edit Mode window ("Pick any
  frame", "All changes"): the addon is the extra settings and nothing else.
  Asked what should follow, Josh chose to remove the rest too: the
  overview window, its addon compartment entry and Options > AddOns page,
  the picker, and `/emp debug`. Settings for anything Edit Mode can't
  select (a picked texture, a minimap button, another addon's frame) are
  removed at login from every layout, and chat names each, rather than kept
  with no way left to see or change them. "Can select" means the frame has
  Edit Mode's `system` field, which every system template sets. One not
  loaded yet is left until it loads (checked again whenever settings are
  re-applied, e.g. another addon loading). Texture rows (draw layer,
  sublevel) went with the picker, as only a picked texture had them.

## Edit Mode integration

- **A panel docked to Blizzard's dialog, not rows inside it** (2026-11-05,
  Claude).
  Adding rows to `EditModeSystemSettingsDialog` means writing into
  Blizzard's frames, which taints Edit Mode and, through it, the action
  bars. Our own panel, attached below the dialog (above it when there's no
  room), looks like part of it and touches nothing of Blizzard's.
- **Docked a frame later** (2026-11-05, 1.1.0, Claude). Blizzard moves its dialog
  into place in the same call that selects a system, and a position can't
  be measured until the next frame, so the panel sometimes docked to where
  the dialog had been (Josh saw it over the Loot Window's dialog). It's
  placed at once, then again a frame later.
- **Changes follow Edit Mode's Save and Revert** (2026-11-05, Claude). While Edit
  Mode is open, changes go to a staged copy that previews live. Save keeps
  them, Revert All Changes drops them, and closing with unsaved changes
  asks (Blizzard has already reverted its own by then). The dialog's
  Revert Changes button reverts our changes to that system too.
- **Save and Revert enabled for our changes** (2026-11-05, Claude). Blizzard only
  enables them for its own changes, so with only ours there'd be no way to
  save. Calling `SetEnabled` on its buttons is a widget method, which
  taints nothing; clicking them runs Blizzard's own handlers, which we hook.
- **One set of settings per Edit Mode layout** (2026-11-05, Claude). New and copied
  layouts start from their source's settings (including unsaved ones);
  renaming and deleting carry them along. Character layouts are keyed by
  character and realm, as each character has its own. Presets can't be
  saved, as in Edit Mode. If Edit Mode never reports a layout, one
  `default` set is used after 5 seconds.
- **A character layout waits for the realm's name** (2026-12-02, Claude).
  Found reading the code, not seen here: Vendor Profit saw `GetRealmName()`
  return "" for the first moments after login (`forever-notes.md`). If
  that happened when the layout was first read, the layout was keyed
  without its realm, so its settings weren't found and new ones were saved
  under the wrong key. Now the key isn't known until the realm is: the
  layout is asked again each second for up to 30 seconds, and after each
  loading screen.
- **Hidden things stay visible at 30% in Edit Mode** (2026-11-05, Claude), or there
  would be no way to find and select them again.
- **Opacity multiplies Blizzard's** (2026-11-05, Claude) where a system has its own
  opacity setting, so the two don't fight.
- **Edit Mode's own settings aren't repeated** (2026-12-08, Josh). Action
  bars showed our Visibility next to Blizzard's Bar Visible, and buffs, raid
  frames and the objective tracker our Opacity next to theirs. Edit Mode
  Plus is meant to add to Edit Mode, not duplicate it, so a row is left out
  when the selected frame's own Edit Mode dialog shows a setting that does
  the same: one named `Opacity`, `Transparency`, `VisibleSetting` or
  `Visibility` in that system's setting enum (`Enum.EditMode<System>Setting`), and only if the
  system shows it (`ShouldShowSetting`, as Blizzard's dialog decides). This
  reads Blizzard's lists rather than naming systems, so a system Blizzard
  adds is covered too. Not quite the same everywhere: the objective
  tracker's Opacity fades only its background where ours faded all of it;
  it's left out there too, for consistency (Claude's call; easy to make an
  exception if the whole-tracker fade is missed).
  A value of ours set before first kept its row, with a hint to reset it;
  Josh still saw it as a duplicate, so now it's removed at login, from
  every layout, once Blizzard has applied the layout (its systems only know
  their settings then), and chat names each one removed and its old value.
  The frame then follows Edit Mode's own setting.
  The first version missed the damage meter, whose opacity Blizzard calls
  `Transparency` (Josh saw both side by side); every such name in Forever's
  Edit Mode is now listed, from a search of all its setting enums.
  `BackgroundTransparency` fades only a background, so ours stays there.
  Found while stripping back (2026-12-12): the gryphons' own setting is
  `Hidden` (`MainActionBarEndCap`, build 71427), a checkbox doing what our
  Visibility did, so it counts as visibility too.
- **A picker for what Edit Mode can't select** (2026-11-05, Claude): textures (the
  gryphons' art), minimap buttons, other addons' frames. The mouse wheel
  steps through everything stacked under the cursor, smallest first.
  Removed on 2026-12-12 (above).
- **Objects are saved by path** (2026-11-05, Claude): a global name plus parentKey
  steps, which survive reloads; table addresses don't.
- **Strata, not frame level, for the gryphons** (2026-11-05, Claude). In Forever
  they're Edit Mode systems at frame level 100, above the action bars at
  50. Blizzard places some action button effects relative to the gryphons'
  level, so lowering it misplaces them; a lower strata puts the bars on top
  without that.

## Hiding

- **Hidden in place, never reparented** (2026-11-30, 1.2.2, Josh found the
  bug and set the rule). Hiding first
  moved the object under a hidden frame of ours. Hiding Status Bar 2
  (`SecondaryStatusTrackingBarContainer`) then broke Edit Mode: Blizzard's
  code calls methods on `self:GetParent()`, which was now our frame, and the
  error stopped Edit Mode's own code. Now the object is hidden with the
  widget's built-in `Hide`, taken from its metatable, since Edit Mode
  systems replace `Hide` and `SetShown` with Lua versions that also break
  snapped frames apart. Hooks hide it again when Blizzard shows it, and
  remember whether Blizzard wants it shown for when it's unhidden. A test
  reproduces the old error.
- **Protected frames go to 0 opacity in combat** (2026-11-30, 1.2.2,
  Claude): they
  can't be hidden then, and `SetAlpha` is allowed. They're hidden properly
  when combat ends.

## Raid frames

- **Wrap groups by re-anchoring after Blizzard's layout** (2026-11-29,
  1.2.0, Josh asked, Claude chose how). Josh wanted groups 1-4 in one row and 5-8 below. The raid
  container is a `FlowContainer` that gives every group its own line and
  can't wrap lines, and no setting of Blizzard's changes that. So Blizzard
  lays out as usual and, after each `FlowContainer_DoLayout`, the groups past
  the chosen number are moved to the next row (or column, with horizontal
  groups). Blizzard's settings aren't touched. It needs a Separate Groups
  display type. (The commit for this, `0419dd3`, has a message meant for
  Vendor Profit by mistake.)
- **A secure driver keeps them wrapped in combat** (2026-11-29, 1.2.1,
  Claude).
  Josh saw the groups revert when the raid changed, then wrap again later:
  group frames hold secure unit buttons, so they can't be moved in combat
  and the wrap waited for combat to end. A secure handler snippet can move
  them: a `visibility` state driver on our handler re-sets its `statehidden`
  attribute after every `GROUP_ROSTER_UPDATE` (and every 0.2s), and the
  snippet runs on each. Restricted code can only anchor these frames to
  `$parent`, so the snippet places groups at offsets it measures. Not yet
  seen working in game.
- **The driver flooded "Invalid frame handle" errors** (2026-12-03, Josh
  found it, Claude fixed it). Josh's `General.log` had about 2,400 of them
  from `EditModePlusRaidDriver` in one evening, five a second (every state
  driver tick), in bursts that stopped and started on their own; WoW offered
  to disable all addons. The cause, from Forever's code: a frame handle made
  for a frame that isn't explicitly protected only works in combat while
  the frame is protected (`RestrictedFrames.lua`,
  `GetPossiblyForbiddenHandleFrame`: line 84 is that error). The raid
  container isn't explicitly protected; it's protected only through the
  secure unit buttons under it, and before the first raid of a session
  (solo, or in a party, whose frames live elsewhere) there are none. The
  snippet asked the container `IsVisible()` first thing, so in combat
  without raid frames every tick failed. That the bursts were such combats
  is likely, not confirmed: the log doesn't say. Now the snippet measures
  the groups first (always protected, through their unit buttons) and only
  touches the container when there are groups to wrap, which are its
  children, so it's protected then. And since restricted code can't catch
  an error and the driver runs every 0.2s, a "wrapping" flag set during each
  run catches a run that died: the snippet then stops for the session,
  RaidGroups waits for combat to end instead, and says so in chat once.
  The test stub now models handles and implicit protection the way the
  game does, and reproduces the error.
- **Rows line up under the tallest group** (2026-12-02, 1.2.3, Claude). Josh saw a
  group under a group that wasn't full sit too high. Group frames are only
  as tall as their members, and each wrapped group was anchored to the one
  above it. Now each row starts below the tallest group of the row above.
  Group sizes change through `frame.updateLayoutFunc`, a stored function
  that global hooks don't see, so the groups' `OnSizeChanged` is hooked
  instead.

## Releases and workflow

- **Built the playbook way** (2026-12-02, Josh). Josh asked for this addon
  to be built like all his addons (`wow-addon-development`: `playbook.md`,
  `forever-notes.md`, `ui-principles.md`, and `template/` for tooling), with
  Vendor Profit as the worked example: the same deploy and release scripts,
  workflows, docs and test rules, and the same module structure, without
  Vendor Profit's features.
- **Versions come from commit messages** from 1.2.3 on (2026-12-02, Josh;
  feat: minor, anything else: patch, `!`: major). Until then Josh asked for the version
  to be raised by hand with every change; the playbook replaced that.
- **deploy.bat** (with an optional gitignored `deploy.local.bat` for another
  install folder) and **update.bat** (merge main, fetch tags, deploy), the
  template's (2026-12-02; first taken from Vendor Profit, which they match
  apart from the names). Josh installs the addon himself; nothing writes to his
  WoW folder but these.

- **The template's test harness, this addon's own stub** (2026-12-02,
  Josh, on Claude's advice). `tests/test.py` follows the template's: its
  `client()` loader, a fresh client per scenario, and its rule checks at
  the end, with this addon's tests in between. `tests/wowstub.lua` stays
  this addon's own rather than merged into the template's, as the playbook
  otherwise asks: its tests depend on a frame model the template's stub
  doesn't have (sizes and anchors, protected frames that block changes in
  combat, `Show` firing `OnShow`, Edit Mode systems' `Hide` overrides over
  the built-in methods, Edit Mode's manager, secure handlers and state
  drivers), and the template's tooltip, items, money and menus aren't used
  here. Rebuilding one model into the other would cost hours and risk
  changing what the tests prove. Pieces of the template's stub come over
  when the addon first needs them.

## Open items

- **Unconfirmed in game**: the secure driver re-wrapping raid groups in
  combat (1.2.1), and no "Invalid frame handle" errors in combat outside a
  raid (2026-12-03).
