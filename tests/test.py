"""Loads EditModePlus into a stubbed WoW client (real Lua 5.1) and checks behavior.

The stub follows Blizzard's Forever source (docs/architecture.md, "The game's
code we rely on"), but it is not the real client: anything here still needs
checking in game.

    pip install lupa
    python tests/test.py
"""
import pathlib
import re
import sys

from lupa import lua51

ADDON = pathlib.Path(__file__).resolve().parent.parent / "EditModePlus"
HERE = pathlib.Path(__file__).resolve().parent
TOC = (ADDON / "EditModePlus.toc").read_text()
# The files it loads, in order, as paths in the addon folder (the .toc writes
# them the game's way, Core\Core.lua).
FILES = [f.replace("\\", "/") for f in re.findall(r"^([\w\\]+\.lua)\s*$", TOC, re.M)]
TOC_VERSION = re.search(r"^## Version: (.+)$", TOC, re.M).group(1).strip()

results = []


def check(label, cond):
    results.append((label, bool(cond)))
    print(("PASS " if cond else "FAIL ") + label)


ADDED_GLOBALS = set()   # every global the addon's files define as they load


def client(before_load="", track_globals=False):
    """A fresh client with EditModePlus loaded and logged in, on the account
    layout "Josten". before_load runs after the stub and before the addon, to
    change what the addon sees at load. With track_globals, every global set
    from then on (by the addon, or the stub on its behalf) is listed in
    __newglobals."""
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute((HERE / "wowstub.lua").read_text())
    lua.execute('__stub.metadata.EditModePlus = { Version = "%s" }' % TOC_VERSION)
    lua.execute(before_load)
    if track_globals:
        lua.execute('''
            __newglobals = {}
            setmetatable(_G, { __newindex = function(t, k, v)
                __newglobals[#__newglobals + 1] = tostring(k); rawset(t, k, v)
            end })
        ''')
    ns = lua.eval("{}")
    loader = lua.execute("return function(src, name) return assert(loadstring(src, name)) end")
    names = "(function() local t = {} for k in pairs(_G) do t[#t + 1] = tostring(k) end return t end)()"
    before = set(lua.eval(names).values())
    for name in FILES:
        loader((ADDON / name).read_text(), "@" + name)("EditModePlus", ns)
    ADDED_GLOBALS.update(set(lua.eval(names).values()) - before)
    # The tests' handle on the addon. The game has no such global: the addon
    # keeps its table private (ns).
    lua.execute("return function(t) rawset(_G, 'EditModePlus', t) end")(ns.EditModePlus)
    lua.execute('''
        __stub.Fire("ADDON_LOADED", "EditModePlus")
        __stub.Fire("PLAYER_LOGIN")
        __stub.RunTimers()
        EditModeManagerFrame:UpdateLayoutInfo()
    ''')
    return lua.execute, lua.eval


# --- Loading -------------------------------------------------------------------
run, ev = client()
check("files loaded in toc order", FILES == ["Core/Core.lua", "Core/Events.lua", "Core/Paths.lua", "Core/Settings.lua", "Core/Frames.lua", "UI/Widgets.lua", "UI/Picker.lua", "FrameSettings/FrameSettings.lua", "RaidGroups/RaidGroups.lua", "Overview/Overview.lua", "EditModePanel/EditModePanel.lua", "Core/EditModeWatcher.lua"])
on_disk = sorted(f.relative_to(ADDON).as_posix() for f in ADDON.rglob("*.lua"))
check("the .toc loads every file in the addon's folders, and only those", on_disk == sorted(FILES))
# The README's file list, one table per folder, has every file under its own.
readme = (ADDON.parent / "README.md").read_text()
listed = {"%s/%s" % (folder, f) for folder, table in re.findall(r"^\*\*`(\w+)/`\*\*[^\n]*\n\n((?:\|[^\n]*\n)+)", readme, re.M)
          for f in re.findall(r"^\| `(\w+\.lua)` \|", table, re.M)}
check("the README lists every file under its folder", listed == set(FILES))
check("version read from the .toc", ev("EditModePlus.VERSION") == TOC_VERSION)
check("the .toc keeps the placeholder; releases and deploys stamp the real version", TOC_VERSION == "@project-version@")
check("Options > AddOns has its page", list(ev("__stub.categories").values()) == ["Edit Mode Plus"])
check("version shown in the window", ev('(function() for _, r in ipairs({EditModePlusFrame:GetRegions()}) do if r.__text == "v" .. EditModePlus.VERSION then return true end end end)()'))

# --- Profiles follow the active layout --------------------------------------
check("profile is the active account layout", ev("EditModePlus.Settings.GetProfileKey()") == "account:Josten")

# --- Paths -------------------------------------------------------------------
check("path for named frame", ev("EditModePlus.Paths.GetPath(Minimap)") == "Minimap")
check("path for end cap system", ev("EditModePlus.Paths.GetPath(MainActionBar.EndCaps.LeftEndCap)") == "MainActionBar.EndCaps.LeftEndCap")
check("path for texture", ev("EditModePlus.Paths.GetPath(MainActionBar.EndCaps.LeftEndCap.Texture)") == "MainActionBar.EndCaps.LeftEndCap.Texture")
check("resolve bad path", ev('EditModePlus.Paths.Resolve("MainActionBar.Nope")') is None)

# --- Outside Edit Mode, changes save immediately ----------------------------
run('EditModePlus.Settings.Set("Minimap", "visibility", "hide")')
check("hidden minimap not visible", not ev("Minimap:IsVisible()"))
check("saved straight to the layout", ev('EditModePlusDB.profiles["account:Josten"].entries.Minimap.visibility') == "hide")
check("hidden in place: parent unchanged", ev("Minimap:GetParent() == UIParent"))
run('Minimap:Show()')
check("Blizzard Show() can't reveal it", not ev("Minimap:IsShown()"))
run('Minimap:SetShown(true)')
check("Blizzard SetShown(true) can't reveal it", not ev("Minimap:IsShown()"))
run('Minimap:SetParent(WorldFrame)')
check("Blizzard reparenting it is left alone, still hidden", ev("Minimap:GetParent() == WorldFrame") and not ev("Minimap:IsShown()"))
run('EditModePlus.Settings.Set("Minimap", "visibility", nil)')
check("unhide shows it again (Blizzard last wanted it shown)", ev("Minimap:IsShown()") and ev("Minimap:GetParent() == WorldFrame"))
check("empty entry removed", ev('EditModePlus.Settings.GetEntry("Minimap")') is None)
run('Minimap:SetParent(UIParent)')

# Edit Mode systems: hide with the built-in method, not Blizzard's Lua override.
run('EditModePlus.Settings.Set("MultiBarBottomLeft", "visibility", "hide")')
check("system hidden", not ev("MultiBarBottomLeft:IsShown()"))
check("system's Lua Hide override not run (no snapped frames broken)", ev("__stub.snapBreaks") == 0)
run('MultiBarBottomLeft:ShowBase()')
check("Blizzard's ShowBase can't reveal it", not ev("MultiBarBottomLeft:IsShown()"))
run('__stub.combat = true; __stub.secure = true; MultiBarBottomLeft:Show(); __stub.secure = false')
check("shown by Blizzard in combat: invisible instead", ev("MultiBarBottomLeft:IsShown()") and ev("MultiBarBottomLeft:GetAlpha()") == 0)
check("nothing blocked doing it", len(list(ev("__stub.blocked").values())) == 0)
run('__stub.combat = false; __stub.Fire("PLAYER_REGEN_ENABLED")')
check("after combat: properly hidden, opacity restored", not ev("MultiBarBottomLeft:IsShown()") and ev("MultiBarBottomLeft:GetAlpha()") == 1)
run('EditModePlus.Settings.Clear("MultiBarBottomLeft")')
check("system back", ev("MultiBarBottomLeft:IsShown()") and ev("__stub.snapBreaks") == 0)

# --- Opacity multiplies Blizzard's own --------------------------------------
run('EditModePlus.Settings.Set("Minimap", "alpha", 0.5)')
check("opacity applied", abs(ev("Minimap:GetAlpha()") - 0.5) < 1e-6)
run('Minimap:SetAlpha(0.8)')  # e.g. Blizzard's own opacity setting
check("Blizzard opacity combines with ours", abs(ev("Minimap:GetAlpha()") - 0.4) < 1e-6)
run('EditModePlus.Settings.Set("Minimap", "alpha", nil)')
check("opacity reset restores Blizzard's value", abs(ev("Minimap:GetAlpha()") - 0.8) < 1e-6)
run('Minimap:SetAlpha(1)')

# --- Status Bar 2: hiding must keep the parent Blizzard relies on ------------
run('EditModePlus.Settings.Set("SecondaryStatusTrackingBarContainer", "visibility", "hide")')
check("Status Bar 2 hidden", not ev("SecondaryStatusTrackingBarContainer:IsVisible()"))
check("Status Bar 2 keeps its parent", ev("SecondaryStatusTrackingBarContainer:GetParent() == StatusTrackingBarManager"))
ok_update = run('''return (pcall(SecondaryStatusTrackingBarContainer.UpdateShownState, SecondaryStatusTrackingBarContainer))''')
check("Blizzard's bar update runs without error while hidden", ok_update)
check("and the bar stays hidden", not ev("SecondaryStatusTrackingBarContainer:IsShown()"))
enter = run('''
local ok, err = pcall(EditModeManagerFrame.EnterEditMode, EditModeManagerFrame)
return ok, tostring(err)
''')
check("entering Edit Mode with Status Bar 2 hidden doesn't error " + ("" if enter[0] else enter[1]), enter[0])
check("Edit Mode finished entering", ev("EditModePlus.Settings.IsEditMode()") and ev("EditModePlusToolbar:IsShown()"))
check("hidden bar shows faded in Edit Mode", ev("SecondaryStatusTrackingBarContainer:IsShown()") and abs(ev("SecondaryStatusTrackingBarContainer:GetAlpha()") - 0.3) < 1e-6)
exit_ = run('''
local ok, err = pcall(EditModeManagerFrame.ExitEditMode, EditModeManagerFrame)
return ok, tostring(err)
''')
check("leaving Edit Mode doesn't error " + ("" if exit_[0] else exit_[1]), exit_[0])
check("hidden again after Edit Mode", not ev("SecondaryStatusTrackingBarContainer:IsShown()") and abs(ev("SecondaryStatusTrackingBarContainer:GetAlpha()") - 1) < 1e-6)
run('SecondaryStatusTrackingBarContainer.shownBarIndex = 0; SecondaryStatusTrackingBarContainer:UpdateShownState()')
run('EditModePlus.Settings.Set("SecondaryStatusTrackingBarContainer", "visibility", nil)')
check("unhiding respects Blizzard hiding it meanwhile", not ev("SecondaryStatusTrackingBarContainer:IsShown()"))
run('SecondaryStatusTrackingBarContainer.shownBarIndex = 1; SecondaryStatusTrackingBarContainer:UpdateShownState()')
check("Blizzard can show it again once unhidden", ev("SecondaryStatusTrackingBarContainer:IsShown()"))

# --- Gryphon fix: end cap strata pinned below the bars ----------------------
run('EditModePlus.Settings.Set("MainActionBar.EndCaps.LeftEndCap", "strata", "LOW")')
check("end cap strata LOW", ev("MainActionBar.EndCaps.LeftEndCap:GetFrameStrata()") == "LOW")
check("end cap strata pinned", ev("MainActionBar.EndCaps.LeftEndCap:HasFixedFrameStrata()"))
run('MainActionBar:SetFrameStrata("HIGH")')
check("parent strata change doesn't drag it along", ev("MainActionBar.EndCaps.LeftEndCap:GetFrameStrata()") == "LOW")
run('MainActionBar.EndCaps.LeftEndCap:SetFrameStrata("MEDIUM")')
check("Blizzard direct strata change is reverted", ev("MainActionBar.EndCaps.LeftEndCap:GetFrameStrata()") == "LOW")
check("Describe shows Blizzard's value", ev('EditModePlus.Frames.Describe(MainActionBar.EndCaps.LeftEndCap).strata') == "MEDIUM")
run('EditModePlus.Settings.Set("MainActionBar.EndCaps.LeftEndCap", "strata", nil)')
check("reset restores Blizzard's last strata", ev("MainActionBar.EndCaps.LeftEndCap:GetFrameStrata()") == "MEDIUM")
run('MainActionBar:SetFrameStrata("MEDIUM")')

# --- Texture layers ----------------------------------------------------------
run('EditModePlus.Settings.Set("MainActionBar.EndCaps.LeftEndCap.Texture", "layer", "BACKGROUND")')
run('EditModePlus.Settings.Set("MainActionBar.EndCaps.LeftEndCap.Texture", "sublevel", -8)')
lay = ev("{MainActionBar.EndCaps.LeftEndCap.Texture:GetDrawLayer()}")
check("texture layer set", lay[1] == "BACKGROUND" and lay[2] == -8)
run('EditModePlus.Settings.Clear("MainActionBar.EndCaps.LeftEndCap.Texture")')
lay = ev("{MainActionBar.EndCaps.LeftEndCap.Texture:GetDrawLayer()}")
check("clear restores texture layer", lay[1] == "OVERLAY" and lay[2] == 5)

# --- Combat ------------------------------------------------------------------
run('__stub.combat = true')
run('EditModePlus.Settings.Set("MultiBarBottomLeft", "visibility", "hide")')
check("no blocked actions in combat", len(list(ev("__stub.blocked").values())) == 0)
check("pending in combat", ev('EditModePlus.Frames.GetStatus("MultiBarBottomLeft")') == "pending")
run('__stub.combat = false; __stub.Fire("PLAYER_REGEN_ENABLED")')
check("applied after combat", not ev("MultiBarBottomLeft:IsVisible()"))
check("still no snapped frames broken", ev("__stub.snapBreaks") == 0)
run('EditModePlus.Settings.Clear("MultiBarBottomLeft")')
check("bar back", ev("MultiBarBottomLeft:IsVisible()"))

# --- Edit Mode: docked panel -------------------------------------------------
run('EditModeManagerFrame:EnterEditMode()')
check("edit mode flag", ev("EditModePlus.Settings.IsEditMode()"))
check("toolbar shown", ev("EditModePlusToolbar:IsShown()"))
run('EditModeManagerFrame:SelectSystemFrame(MultiBarBottomLeft)')
check("panel docks to Blizzard's dialog", ev("EditModePlusPanel:IsShown()"))
check("panel targets the selected system", ev("EditModePlus.EditModePanel._test.Target()") == "MultiBarBottomLeft")
check("toolbar above the Edit Mode window when it fits", ev("(EditModePlusToolbar:GetPoint(1))") == "BOTTOM"
      and ev("select(2, EditModePlusToolbar:GetPoint(1)) == EditModeManagerFrame"))
run('EditModeManagerFrame.__rect = { 728, 360, 465, 700 }; EditModeManagerFrame:GetScript("OnDragStop")(EditModeManagerFrame)')
check("toolbar goes below when the window is at the top of the screen", ev("(EditModePlusToolbar:GetPoint(1))") == "TOP")
run('EditModeManagerFrame.__rect = { 728, 330, 465, 690 }; EditModeManagerFrame:GetScript("OnDragStop")(EditModeManagerFrame)')
check("toolbar wide enough for its label", ev("EditModePlusToolbar:GetWidth()") >= 16 + 100 + 14 + 120 + 6 + 100 + 14)
check("panel below the dialog when it fits", ev("(EditModePlusPanel:GetPoint(1))") == "TOP"
      and ev("(select(3, EditModePlusPanel:GetPoint(1)))") == "BOTTOM")
run('EditModeSystemSettingsDialog:Hide()')
check("panel hides with the dialog", not ev("EditModePlusPanel:IsShown()"))

# Blizzard's dialog reports a stale position during selection; the panel re-checks next frame.
run('''
EditModeSystemSettingsDialog.__rect = { 300, 40, 383, 200 }     -- stale: near the bottom
EditModeManagerFrame:SelectSystemFrame(MultiBarBottomLeft)
EditModeSystemSettingsDialog.__rect = { 300, 400, 383, 200 }    -- where it actually settles
''')
check("stale measurement places it above at first", ev("(EditModePlusPanel:GetPoint(1))") == "BOTTOM")
run('__stub.RunTimers()')
check("settled measurement moves it below", ev("(EditModePlusPanel:GetPoint(1))") == "TOP")
run('EditModeSystemSettingsDialog.__rect = { 300, 30, 383, 200 }; EditModeSystemSettingsDialog:GetScript("OnDragStop")(EditModeSystemSettingsDialog)')
check("dragged near the bottom: panel flips above", ev("(EditModePlusPanel:GetPoint(1))") == "BOTTOM")
run('EditModeSystemSettingsDialog.__rect = { 300, 400, 383, 350 }; EditModeSystemSettingsDialog:Hide()')

# --- Edit Mode: staged edits, Save --------------------------------------------
run('EditModeManagerFrame:SelectSystemFrame(MainActionBar.EndCaps.LeftEndCap)')
run('EditModePlus.Settings.Set("MainActionBar.EndCaps.LeftEndCap", "strata", "LOW")')
check("preview applies live", ev("MainActionBar.EndCaps.LeftEndCap:GetFrameStrata()") == "LOW")
check("not saved yet", ev('EditModePlusDB.profiles["account:Josten"].entries["MainActionBar.EndCaps.LeftEndCap"]') is None)
check("unsaved flag", ev("EditModePlus.Settings.HasUnsavedChanges()"))
check("Blizzard Save enabled for our change", ev("EditModeManagerFrame.SaveChangesButton:IsEnabled()"))
run('EditModeManagerFrame:SaveLayoutChanges()')
check("Save commits", ev('EditModePlusDB.profiles["account:Josten"].entries["MainActionBar.EndCaps.LeftEndCap"].strata') == "LOW")
check("Save button disabled again", not ev("EditModeManagerFrame.SaveChangesButton:IsEnabled()"))

# --- Edit Mode: Revert All ---------------------------------------------------
run('EditModePlus.Settings.Set("Minimap", "visibility", "hide")')
check("hidden is a ghost in Edit Mode", ev("Minimap:IsVisible()") and abs(ev("Minimap:GetAlpha()") - 0.3) < 1e-6)
run('EditModePlus.Settings.Set("Minimap", "alpha", 0.1)')
run('EditModePlus.Settings.Set("Minimap", "visibility", nil)')
check("opacity floor while editing", abs(ev("Minimap:GetAlpha()") - 0.3) < 1e-6)
run('EditModeManagerFrame:RevertAllChanges()')
check("Revert All discards", ev('EditModePlus.Settings.GetEntry("Minimap")') is None and abs(ev("Minimap:GetAlpha()") - 1) < 1e-6)
check("Revert keeps saved changes", ev("MainActionBar.EndCaps.LeftEndCap:GetFrameStrata()") == "LOW")

# --- Edit Mode: per-system revert --------------------------------------------
run('EditModePlus.Settings.Set("MainActionBar.EndCaps.LeftEndCap", "strata", "HIGH")')
run('EditModePlus.Settings.Set("Minimap", "alpha", 0.5)')
run('EditModeManagerFrame:RevertSystemChanges(MainActionBar.EndCaps.LeftEndCap)')
check("system revert restores that system", ev("MainActionBar.EndCaps.LeftEndCap:GetFrameStrata()") == "LOW")
check("system revert leaves others staged", ev('EditModePlus.Settings.GetEntry("Minimap").alpha') == 0.5)

# --- Edit Mode: exit with unsaved changes ------------------------------------
run('EditModeManagerFrame:ExitEditMode()')
check("toolbar hidden on exit", not ev("EditModePlusToolbar:IsShown()"))
check("asks about unsaved changes", list(ev("__stub.popups").values())[-1:] == ["EDITMODEPLUS_UNSAVED_CHANGES"])
check("change still previewed while asking", abs(ev("Minimap:GetAlpha()") - 0.5) < 1e-6)
run('StaticPopupDialogs.EDITMODEPLUS_UNSAVED_CHANGES.OnAccept()')
check("Save from the prompt commits", ev('EditModePlusDB.profiles["account:Josten"].entries.Minimap.alpha') == 0.5)

run('EditModeManagerFrame:EnterEditMode()')
run('EditModePlus.Settings.Set("Minimap", "alpha", 0.25)')
run('EditModeManagerFrame:ExitEditMode()')
run('StaticPopupDialogs.EDITMODEPLUS_UNSAVED_CHANGES.OnCancel()')
check("Discard from the prompt reverts", abs(ev("Minimap:GetAlpha()") - 0.5) < 1e-6)
n_popups = len(list(ev("__stub.popups").values()))
run('EditModeManagerFrame:EnterEditMode(); EditModeManagerFrame:ExitEditMode()')
check("no prompt without changes", len(list(ev("__stub.popups").values())) == n_popups)

# --- Layouts: switching, new from preset, rename, delete --------------------
run('EditModeManagerFrame:SelectLayout(1)')
check("switching layout switches profile", ev("EditModePlus.Settings.GetProfileKey()") == "preset:Modern")
check("other layout's changes undone", ev("MainActionBar.EndCaps.LeftEndCap:GetFrameStrata()") == "MEDIUM" and abs(ev("Minimap:GetAlpha()") - 1) < 1e-6)
run('EditModeManagerFrame:EnterEditMode()')
run('EditModePlus.Settings.Set("Minimap", "visibility", "hide")')
run('EditModeManagerFrame:SaveLayoutChanges()')  # preset: Blizzard asks for a new layout
run('EditModeManagerFrame:MakeNewLayout({ systems = {} }, Enum.EditModeLayoutType.Character, "Raid")')
check("new layout active", ev("EditModePlus.Settings.GetProfileKey()") == "char:Josten-Realm:Raid")
check("new layout got the unsaved changes", ev('EditModePlusDB.profiles["char:Josten-Realm:Raid"].entries.Minimap.visibility') == "hide")
check("preset left untouched", ev('next(EditModePlusDB.profiles["preset:Modern"].entries)') is None)
run('EditModeManagerFrame:ShowRenameLayoutDialog(4, EditModeManagerFrame.layoutInfo.layouts[4])')
run('EditModeManagerFrame:RenameLayout(4, "Raid2")')
check("rename moves the profile", ev('EditModePlusDB.profiles["char:Josten-Realm:Raid2"] ~= nil and EditModePlusDB.profiles["char:Josten-Realm:Raid"] == nil'))
check("rename keeps it active", ev("EditModePlus.Settings.GetProfileKey()") == "char:Josten-Realm:Raid2")
run('EditModeManagerFrame:ShowDeleteLayoutDialog(4, EditModeManagerFrame.layoutInfo.layouts[4])')
run('EditModeManagerFrame:DeleteLayout(4)')
check("delete removes the profile", ev('EditModePlusDB.profiles["char:Josten-Realm:Raid2"]') is None)
check("back on Josten after delete", ev("EditModePlus.Settings.GetProfileKey()") == "account:Josten")
check("Josten's changes back", ev("MainActionBar.EndCaps.LeftEndCap:GetFrameStrata()") == "LOW")

# --- Character layouts before the realm name is known -----------------------------
# Right after login GetRealmName() can still be empty. A character layout's
# settings are keyed by character and realm, so they must wait for it rather
# than be looked up (and saved) under a key without the realm.
run, ev = client('''
    EditModePlusDB = { profiles = { ["char:Josten-Realm:Raid"] = { entries = { Minimap = { visibility = "hide" } } } } }
    table.insert(EditModeManagerFrame.layoutInfo.layouts, { layoutType = 2, layoutName = "Raid", systems = {} })
    EditModeManagerFrame.layoutInfo.activeLayout = 4
    __realm = ""
    function GetRealmName() return __realm end
''')
check("no realm yet: no settings saved under a key without it",
      ev('(function() for k in pairs(EditModePlusDB.profiles) do if k:find("^char:") and k ~= "char:Josten-Realm:Raid" then return k end end end)()') is None)
run('__stub.RunTimers(); __stub.RunTimers()')
check("still no realm: still waiting", ev("EditModePlus.Settings.GetProfileKey()") != "char:Josten-Realm:Raid")
run('__realm = "Realm"; __stub.RunTimers()')
check("realm known a second later: the character layout's settings apply",
      ev("EditModePlus.Settings.GetProfileKey()") == "char:Josten-Realm:Raid" and not ev("Minimap:IsShown()"))

# --- Raid groups: wrap after N groups ------------------------------------------
def anchor(n):
    """(point, relative frame name, relative point, x, y) of CompactRaidGroup<n>."""
    return tuple(ev(f'''(function()
      local p, rel, rp, x, y = CompactRaidGroup{n}:GetPoint(1)
      return {{p, rel and rel:GetName(), rp, x, y}}
    end)()''').values())

run, ev = client()
check("raid groups start in one line", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 288, 0))
run('EditModePlus.Settings.Set("CompactRaidFrameContainer", "groupsPerLine", 4)')
check("group 5 moves under group 1", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 0, -120))
check("group 8 moves under group 4", anchor(8) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 216, -120))
check("groups 1-4 keep Blizzard's places", anchor(4) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 216, 0))
check("wrap saved to the layout", ev('EditModePlusDB.profiles["account:Josten"].entries.CompactRaidFrameContainer.groupsPerLine') == 4)
run('FlowContainer_DoLayout(CompactRaidFrameContainer)')
check("re-wraps after Blizzard lays out again", anchor(6) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 72, -120))
run('CompactRaidFrameContainer:SetRaidGroups(6)')
check("fewer groups: group 5 still under group 1", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 0, -120))
run('CompactRaidFrameContainer:SetRaidGroups(8)')
run('__stub.RunTimers()')
check("container resized to the wrapped groups", ev("CompactRaidFrameContainer:GetWidth()") == 4 * 72)

n_blocked_before_resize = len(list(ev("__stub.blocked").values()))
# Groups that aren't full are shorter; the next row starts below the tallest.
run('CompactRaidFrameContainer:SetRaidGroups(8, { 5, 5, 3, 5, 5, 5, 3, 5 })')
check("short group 3: group 7 still lines up with row 2", anchor(7) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 144, -120))
check("short group 3: group 5 unaffected", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 0, -120))
run('CompactRaidFrameContainer:SetRaidGroups(8, { 3, 4, 3, 4, 5, 5, 5, 5 })')
check("no full group in row 1: row 2 starts below the tallest (4 members)", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 0, -100))
run('CompactRaidGroup2:SetSize(72, 120)')   # a fifth member joins group 2, no relayout
check("a group growing moves row 2 down", anchor(8) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 216, -120))
run('__stub.combat = true; __stub.secure = true; CompactRaidGroup2:SetSize(72, 80); __stub.secure = false; __stub.TickStateDrivers()')
check("a group shrinking in combat: secure driver moves row 2 up", anchor(6) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 72, -100))
check("nothing blocked", len(list(ev("__stub.blocked").values())) == n_blocked_before_resize)
run('__stub.combat = true; __stub.secure = true; CompactRaidFrameContainer:SetRaidGroups(8, { 5, 5, 2, 5, 5, 5, 5, 5 }); __stub.secure = false; __stub.TickStateDrivers(); __stub.combat = false')
check("roster change in combat with a short group: aligned", anchor(7) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 144, -120))
run('CompactRaidFrameContainer:SetRaidGroups(8)')

run('CompactRaidFrameContainer.flowOrientation = "horizontal"; FlowContainer_DoLayout(CompactRaidFrameContainer)')
check("horizontal groups wrap into a new column", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 72, 0))
run('CompactRaidFrameContainer.flowOrientation = "vertical"; FlowContainer_DoLayout(CompactRaidFrameContainer)')

run('CompactRaidFrameContainer.groupMode = "flush"; EditModePlus.Events.Send("SettingsApplied")')
check("combined groups: wrap does nothing", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 288, 0))
run('CompactRaidFrameContainer.groupMode = "discrete"; EditModePlus.Events.Send("SettingsApplied")')
check("separate groups again: wraps", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 0, -120))

check("secure driver set up", ev("EditModePlus.RaidGroups._test.Driver() ~= nil"))
n_blocked = len(list(ev("__stub.blocked").values()))
run('__stub.combat = true; FlowContainer_DoLayout(CompactRaidFrameContainer); EditModePlus.Events.Send("SettingsApplied")')
check("raid change in combat: nothing blocked", len(list(ev("__stub.blocked").values())) == n_blocked)
check("raid change in combat: Blizzard's layout at first", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 288, 0))
run('__stub.TickStateDrivers()')
check("secure driver re-wraps in combat: group 5", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 0, -120))
check("secure driver re-wraps in combat: group 8", anchor(8) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 216, -120))
check("secure driver leaves groups 1-4", anchor(4) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 216, 0))
check("still nothing blocked", len(list(ev("__stub.blocked").values())) == n_blocked)
check("panel doesn't claim it's waiting", not ev("EditModePlus.RaidGroups.IsPending()"))
moves = ev("__stub.snippetMoves")
run('__stub.TickStateDrivers()')
check("later checks don't move anything", ev("__stub.snippetMoves") == moves)
run('CompactRaidFrameContainer:SetRaidGroups(6); __stub.TickStateDrivers()')
check("fewer groups in combat: group 6 under group 2", anchor(6) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 72, -120))
run('CompactRaidFrameContainer:SetRaidGroups(8); __stub.TickStateDrivers()')
run('__stub.combat = false; __stub.Fire("PLAYER_REGEN_ENABLED")')
check("after combat: wrapped", anchor(5)[1] in ("CompactRaidGroup1", "CompactRaidFrameContainer") and ev("CompactRaidGroup5:GetBottom()") == ev("CompactRaidGroup1:GetBottom()") - 120)

run('CompactRaidFrameContainer.flowOrientation = "horizontal"; FlowContainer_DoLayout(CompactRaidFrameContainer)')
run('__stub.combat = true; FlowContainer_DoLayout(CompactRaidFrameContainer); __stub.TickStateDrivers(); __stub.combat = false')
check("horizontal groups in combat: new column", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 72, 0))
run('CompactRaidFrameContainer.flowOrientation = "vertical"; FlowContainer_DoLayout(CompactRaidFrameContainer)')

run('__stub.combat = true; FlowContainer_DoLayout(CompactRaidFrameContainer); __stub.TickStateDrivers(); __stub.combat = false')
run('EditModePlus.Settings.Set("CompactRaidFrameContainer", "groupsPerLine", nil)')
check("turning it off puts groups back, even ones the driver moved", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 288, 0))
run('__stub.TickStateDrivers()')
check("driver stays off once it's turned off", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 288, 0))

run('EditModeManagerFrame:EnterEditMode()')
run('EditModeManagerFrame:SelectSystemFrame(CompactRaidFrameContainer)')
chosen = run('''
local f = EnumerateFrames()
while f do
  if rawget(f, "__menu") then
    local p, inPanel = f, false
    for _ = 1, 10 do p = rawget(p, "__parent"); if not p then break end; if p == EditModePlusPanel then inPanel = true end end
    if inPanel and pcall(f.__Choose, f, "After 4 groups") then return true end
  end
  f = EnumerateFrames(f)
end
return false
''')
check("Edit Mode panel offers Wrap groups for raid frames", chosen)
check("wrap previews in Edit Mode", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 0, -120))
check("not saved until Save", ev('EditModePlusDB.profiles["account:Josten"].entries.CompactRaidFrameContainer') is None)
run('EditModeManagerFrame:SaveLayoutChanges()')
check("Save keeps the wrap", ev('EditModePlusDB.profiles["account:Josten"].entries.CompactRaidFrameContainer.groupsPerLine') == 4)
run('EditModeManagerFrame:SelectSystemFrame(MultiBarBottomLeft)')
other = run('''
local f = EnumerateFrames()
while f do
  if rawget(f, "__menu") then
    local p, inPanel = f, false
    for _ = 1, 10 do p = rawget(p, "__parent"); if not p then break end; if p == EditModePlusPanel then inPanel = true end end
    if inPanel and pcall(f.__Choose, f, "After 4 groups") then
      -- Only count it if its row is showing.
      local row = rawget(f, "__parent")
      if row:IsShown() then return true end
    end
  end
  f = EnumerateFrames(f)
end
return false
''')
check("Wrap groups hidden for other frames", not other)
run('EditModeManagerFrame:ExitEditMode()')
run('EditModePlus.Settings.Clear("CompactRaidFrameContainer")')

# --- Raid groups: the secure driver when there are no raid frames ---------------
# Seen in game (General.log, 2026-12-03): "Invalid frame handle" from the
# driver's snippet five times a second. The raid container isn't explicitly
# protected, so its handle only works in combat while something secure is
# under it, and before the first raid of a session there's nothing: solo or
# in a party, every state-driver tick raised the error.
run, ev = client('__stub.NoRaidFramesYet()')
run('EditModePlus.Settings.Set("CompactRaidFrameContainer", "groupsPerLine", 4)')
check("no raid frames yet: the container isn't protected", not ev("(CompactRaidFrameContainer:IsProtected())"))
run('__stub.combat = true')
for _ in range(10):
    run('__stub.TickStateDrivers()')
check("no raid frames, in combat: the driver raises no errors", ev("#__stub.errors") == 0)
run('__stub.combat = false; __stub.Fire("PLAYER_REGEN_ENABLED")')
# The raid forms later: Blizzard makes the group frames, out of combat.
run('CompactRaidFrameContainer:SetRaidGroups(8)')
check("raid formed: wraps", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 0, -120))
run('__stub.combat = true; FlowContainer_DoLayout(CompactRaidFrameContainer); __stub.TickStateDrivers()')
check("raid formed: the driver re-wraps in combat", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 0, -120)
      and ev("#__stub.errors") == 0)
run('__stub.combat = false; __stub.Fire("PLAYER_REGEN_ENABLED")')

# A failure in the snippet can't repeat every 0.2 seconds: after one error
# the driver stops, says so once, and wrapping waits for combat to end.
run('''__stub.combat = true; FlowContainer_DoLayout(CompactRaidFrameContainer)
    CompactRaidGroup3.__implicitProtected = false''')
for _ in range(10):
    run('__stub.TickStateDrivers()')
check("a failing snippet errors once, not every tick", ev("#__stub.errors") == 1)
check("...and the panel says the groups wait for combat", ev("EditModePlus.RaidGroups.IsPending()"))
printed = len(list(ev("__stub.printed").values()))
run('CompactRaidGroup3.__implicitProtected = true; __stub.combat = false; __stub.Fire("PLAYER_REGEN_ENABLED")')
check("...it says so in chat once", len(list(ev("__stub.printed").values())) == printed + 1)
check("...and wraps after combat", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 0, -120))
run('__stub.combat = true; __stub.TickStateDrivers(); __stub.combat = false; __stub.Fire("PLAYER_REGEN_ENABLED")')
check("...and stays off, quietly, until a /reload", ev("#__stub.errors") == 1
      and len(list(ev("__stub.printed").values())) == printed + 1)

# A wrap saved by an earlier version loads like any other setting.
run, ev = client('EditModePlusDB = { profiles = { ["account:Josten"] = { entries = { CompactRaidFrameContainer = { groupsPerLine = 4 } } } } }')
check("a saved wrap applies at login", anchor(5) == ("TOPLEFT", "CompactRaidFrameContainer", "TOPLEFT", 0, -120))
run('EditModeManagerFrame:EnterEditMode(); EditModePlus.Settings.Set("CompactRaidFrameContainer", "groupsPerLine", 2)')
check("...and changing it in Edit Mode counts as unsaved", ev("EditModePlus.Settings.HasUnsavedChanges()"))

# --- Edit Mode's own settings aren't repeated ------------------------------------
# A system whose Edit Mode settings already have Opacity or a Visible setting
# doesn't get ours as well; the rest of the block stays.
def panel_rows():
    """Labels of the rows showing in the Edit Mode panel."""
    return list(ev('''(function()
      local out = {}
      local f = EnumerateFrames()
      while f do
        local label = rawget(f, "label")
        if label and f:IsVisible() then
          local p, inPanel = f, false
          for _ = 1, 10 do p = rawget(p, "__parent"); if not p then break end; if p == EditModePlusPanel then inPanel = true end end
          if inPanel then out[#out + 1] = label:GetText() end
        end
        f = EnumerateFrames(f)
      end
      return out
    end)()''').values())

def panel_hint():
    return ev('''(function()
      local f = EnumerateFrames()
      while f do
        for _, r in ipairs({ f:GetRegions() }) do
          local t = r.GetText and r:GetText()
          if t and t:find("Strata decides") and r:IsVisible() then return t end
        end
        f = EnumerateFrames(f)
      end
    end)()''') or ""

run, ev = client()
run('EditModeManagerFrame:EnterEditMode(); EditModeManagerFrame:SelectSystemFrame(MultiBarBottomLeft)')
rows = panel_rows()
check("an action bar has Edit Mode's Bar Visible, so no Visibility row of ours", "Visibility" not in rows)
check("...but its other rows stay", all(r in rows for r in ("Opacity", "Strata", "Frame level")))
run('EditModeManagerFrame:SelectSystemFrame(BuffFrame)')
rows = panel_rows()
check("the buff frame has Edit Mode's Opacity and Visibility, so neither of ours", "Opacity" not in rows and "Visibility" not in rows
      and "Strata" in rows)
run('EditModeManagerFrame:SelectSystemFrame(DamageMeter)')
rows = panel_rows()
check("the damage meter's Transparency is its Opacity: no Opacity row of ours", "Opacity" not in rows and "Visibility" not in rows
      and "Strata" in rows)
run('BuffFrame.__hidesOpacity = true; EditModeManagerFrame:SelectSystemFrame(BuffFrame)')
check("a setting Edit Mode doesn't show for this system: ours shows", "Opacity" in panel_rows())
run('BuffFrame.__hidesOpacity = nil')
run('EditModePlus.EditModePanel.ShowFree("Minimap")')
check("not an Edit Mode system: every row shows", all(r in panel_rows() for r in ("Visibility", "Opacity", "Strata")))
# Saved before this version: removed at login from every layout, the frame
# goes back to Edit Mode's own setting, and chat says so once.
run, ev = client('''EditModePlusDB = { profiles = {
    ["account:Josten"] = { entries = { DamageMeter = { alpha = 0.6, strata = "HIGH" }, Minimap = { alpha = 0.5 } } },
    ["preset:Modern"] = { entries = { MultiBarBottomLeft = { visibility = "hide" } } },
} }''')
check("a saved opacity Edit Mode already has is removed, the rest kept",
      ev("EditModePlusDB.profiles['account:Josten'].entries.DamageMeter.alpha") is None
      and ev("EditModePlusDB.profiles['account:Josten'].entries.DamageMeter.strata") == "HIGH"
      and ev("EditModePlusDB.profiles['account:Josten'].entries.Minimap.alpha") == 0.5)
check("...in every layout", ev("EditModePlusDB.profiles['preset:Modern'].entries.MultiBarBottomLeft") is None)
check("...the frame is back to Edit Mode's own", ev("DamageMeter:GetAlpha()") == 1)
said = [t for t in ev("__stub.printed").values() if "was removed" in t]
check("...and chat says so once for each", len(said) == 2 and any("Opacity for DamageMeter" in t and "(60%)" in t for t in said))
run('EditModeManagerFrame:UpdateLayoutInfo()')
check("...only once", len([t for t in ev("__stub.printed").values() if "was removed" in t]) == 2)
run('EditModeManagerFrame:EnterEditMode(); EditModeManagerFrame:SelectSystemFrame(DamageMeter)')
check("...and its row isn't there", "Opacity" not in panel_rows())
run('EditModeManagerFrame:ExitEditMode()')

# --- Picker ------------------------------------------------------------------
run, ev = client()
run('''
__picked = nil
EditModePlus.Picker:Start(function(p) __picked = p end, function() __done = true end)
__stub.cursor = {530, 50}
EditModePlusPicker:GetScript("OnUpdate")(EditModePlusPicker, 1)
''')
offered = []
for _ in range(5):
    offered.append(ev("EditModePlus.Picker._test.Current()"))
    run('EditModePlusPicker:GetScript("OnMouseWheel")(EditModePlusPicker, -1)')
run('EditModePlus.Picker:Stop()')
check("picker never offers Edit Mode's selection box", offered and not any(p and "Selection" in p for p in offered))
run('''
__picked = nil
EditModePlus.Picker:Start(function(p) __picked = p end)
__stub.cursor = {530, 50}
EditModePlusPicker:GetScript("OnUpdate")(EditModePlusPicker, 1)
EditModePlusPicker:GetScript("OnMouseDown")(EditModePlusPicker, "LeftButton")
''')
check("picker finds the gryphon", ev("__picked") in ("MainActionBar.EndCaps.LeftEndCap", "MainActionBar.EndCaps.LeftEndCap.Texture"))
check("done callback", ev("__done") == True)

# --- Free panel in Edit Mode -------------------------------------------------
run, ev = client()
run('EditModeManagerFrame:EnterEditMode()')
run('EditModeManagerFrame:SelectSystemFrame(MultiBarBottomLeft)')
run('EditModePlus.EditModePanel.ShowFree("Minimap")')
check("free panel shown", ev("EditModePlusPanel:IsShown()") and ev("EditModePlus.EditModePanel._test.Target()") == "Minimap")
check("Blizzard selection cleared", not ev("EditModeSystemSettingsDialog:IsShown()"))
run('EditModeManagerFrame:ExitEditMode()')
check("panel hidden on exit", not ev("EditModePlusPanel:IsShown()"))

# --- The settings block: dropdowns drive settings ----------------------------
run, ev = client()
run('SlashCmdList.EDITMODEPLUS("")')
check("the overview says which layout it shows", ev('(function() for _, r in ipairs({EditModePlusFrame:GetRegions()}) do if r.__text == "Layout: Josten" then return true end end end)()'))
run('EditModePlus.Settings.Set("CompactRaidFrameContainer", "groupsPerLine", 4)')
check("the overview lists a feature's own setting", "wrap after 4" in ev('EditModePlus.FrameSettings.Summary("CompactRaidFrameContainer")'))
run('EditModePlus.Settings.Clear("CompactRaidFrameContainer")')
run('EditModePlus.Overview:Select("MultiBarBottomLeft")')
picked = run('''
-- Find the visibility dropdown of the overview's controls: first menu with "Hidden".
local result
local seen = {}
local function scan(t)
  if seen[t] or result then return end
  seen[t] = true
  for _, v in pairs(t) do
    if type(v) == "table" then
      if rawget(v, "__menu") and rawget(v, "__parent") then
        local ok = pcall(v.__Choose, v, "Hidden")
        if ok then result = v return end
      end
      scan(v)
    end
  end
end
-- The block's frames are children created via CreateFrame, reachable through __parent links only,
-- so walk every frame the stub created.
local f = EnumerateFrames()
while f and not result do
  if rawget(f, "__menu") then
    local p = f
    local inOverview = false
    for _ = 1, 10 do p = rawget(p, "__parent"); if not p then break end; if p == EditModePlusFrame then inOverview = true end end
    if inOverview then
      local ok = pcall(f.__Choose, f, "Hidden")
      if ok then result = f end
    end
  end
  f = EnumerateFrames(f)
end
return result ~= nil
''')
check("choosing Hidden in the dropdown hides the bar", picked and not ev("MultiBarBottomLeft:IsVisible()"))
strata = run('''
local f = EnumerateFrames()
while f do
  if rawget(f, "__menu") then
    local p, inOverview = f, false
    for _ = 1, 10 do p = rawget(p, "__parent"); if not p then break end; if p == EditModePlusFrame then inOverview = true end end
    if inOverview and pcall(f.__Choose, f, "HIGH") then return true end
  end
  f = EnumerateFrames(f)
end
return false
''')
check("choosing a strata applies it", strata and ev("MultiBarBottomLeft:GetFrameStrata()") == "HIGH")
run('EditModePlus.Settings.Clear("MultiBarBottomLeft")')

# =============================================================================
# The rules (docs/architecture.md). Keep these at the end of the file.
# =============================================================================

# --- Architecture (docs/architecture.md) ---------------------------------------
# Every call one file makes into another module is checked against the rules:
# calls go down the layers, across between features only along the allowed
# links, never up; and only to names on the target module's list of public
# APIs, read from the architecture document. A file that's added must be given
# its module by its folder; a folder that's added needs its module here (and in
# the architecture document).
MODULE_FOLDER = {"Core": "Core", "UI": "UI kit", "FrameSettings": "Frame settings",
                 "EditModePanel": "Edit Mode panel", "Overview": "Overview", "RaidGroups": "Raid groups"}
MODULE_OF = {name: MODULE_FOLDER[name.split("/")[0]] for name in FILES
             if "/" in name and name.split("/")[0] in MODULE_FOLDER}
LAYER = {"Core": 0, "UI kit": 1, "Frame settings": 2, "Edit Mode panel": 3, "Overview": 3, "Raid groups": 3}
# Feature to feature (the architecture document's rule 2).
ALLOWED_ACROSS = {("Edit Mode panel", "Overview")}
ARCHITECTURE = (ADDON.parent / "docs" / "architecture.md").read_text()


def public_apis():
    """{ module: { "Table.name" or "Table.*" } }, from the document's list."""
    section = ARCHITECTURE.split("## Public APIs", 1)[1].split("\n## ", 1)[0]
    apis = {}
    for module, names in re.findall(r"^- \*\*(.+?)\*\*: (.+)$", section, re.M):
        apis[module] = set(re.findall(r"`([\w.*]+)`", names))
    return apis


def module_tables():
    """{ table: file } for every module table (EditModePlus.X = X)."""
    owner = {}
    for name in FILES:
        for table in re.findall(r"^EditModePlus\.([A-Z]\w*)\s*=\s*\1\s*$", (ADDON / name).read_text(), re.M):
            owner.setdefault(table, name)
    return owner


def module_calls():
    """{ (from file, to file, "Table.name") }: every use a file makes of another
    file's module table, directly (EditModePlus.X.f) or through a local alias."""
    owner = module_tables()
    calls = set()
    for name in FILES:
        code = re.sub(r"--[^\n]*", "", (ADDON / name).read_text())
        uses = re.findall(r"EditModePlus\.([A-Z]\w+)[.:](\w+)", code)
        for alias, table in re.findall(r"local\s+(\w+)\s*=\s*EditModePlus\.([A-Z]\w+)\b(?![.:])", code):
            uses += [(table, field) for field in re.findall(r"(?<![\w.])" + alias + r"[.:](\w+)", code)]
        for table, field in uses:
            if table in owner and owner[table] != name:
                calls.add((name, owner[table], table + "." + field))
    return calls


def breaks_rules(source, target, used, apis):
    a, b = MODULE_OF[source], MODULE_OF[target]
    if a == b:
        return None
    if LAYER[b] > LAYER[a]:
        return "upward"
    if LAYER[b] == LAYER[a] and (a, b) not in ALLOWED_ACROSS:
        return "across without an allowed link"
    api = apis.get(b, set())
    if used not in api and used.split(".")[0] + ".*" not in api:
        return "not in %s's public API" % b
    return None


def defines(source, name):
    """Whether source defines Table.name (a function, a method or a field)."""
    table, field = name.split(".")
    return re.search(r"(?:function\s+%s[.:]%s\s*\(|^%s\.%s\s*=)" % (table, field, table, field), source, re.M)


unplaced = [name for name in FILES if name not in MODULE_OF]
check("every file is in a module's folder" + (" (not placed: %s)" % ", ".join(unplaced) if unplaced else ""), not unplaced)
apis = public_apis()
check("the architecture document lists every module's public API", set(apis) == set(LAYER))
if not unplaced:
    broken = sorted("%s>%s (%s: %s)" % (source, used, target, why) for source, target, used in module_calls()
                    for why in [breaks_rules(source, target, used, apis)] if why)
    check("no calls that break the module rules" + (" (%s)" % "; ".join(broken) if broken else ""), not broken)
    # Every name on the list is one its module defines.
    owner = module_tables()
    sources = {module: "".join((ADDON / f).read_text() for f in FILES if MODULE_OF[f] == module) for module in LAYER}
    stale = sorted(name for module, names in apis.items() for name in names
                   if not name.endswith(".*") and not (
                       name.startswith("EditModePlus.") and module == "Core" and defines(sources[module], name)
                       or name.split(".")[0] in owner and MODULE_OF[owner[name.split(".")[0]]] == module
                       and defines(sources[module], name)))
    check("every name on the public API lists is defined by its module" + (" (%s)" % ", ".join(stale) if stale else ""),
          not stale)
    # The addon's own table (EditModePlus.X that isn't a module table) is
    # Core's: only Core puts things there, and another module uses only what
    # Core's list names, as EditModePlus.X.
    root = {}
    for name in FILES:
        code = re.sub(r"--[^\n]*", "", (ADDON / name).read_text())
        for field in re.findall(r"^function\s+EditModePlus\.(\w+)\s*\(", code, re.M) + re.findall(r"^EditModePlus\.(\w+)\s*=", code, re.M):
            if field not in owner:
                root.setdefault(field, set()).add(name)
    outside = sorted("%s (%s)" % (field, ", ".join(sorted(files))) for field, files in root.items()
                     if any(MODULE_OF[f] != "Core" for f in files))
    check("only Core puts things on the addon's own table" + (" (%s)" % "; ".join(outside) if outside else ""), not outside)
    unlisted = sorted({"%s>EditModePlus.%s" % (name, field) for name in FILES if MODULE_OF[name] != "Core"
                       for field in re.findall(r"EditModePlus\.(\w+)", re.sub(r"--[^\n]*", "", (ADDON / name).read_text()))
                       if field in root and "EditModePlus." + field not in apis["Core"]})
    check("other modules use only the names Core lists on the addon's own table" + (" (%s)" % "; ".join(unlisted) if unlisted else ""),
          not unlisted)


# --- The events bus ---------------------------------------------------------------
run, ev = client()
run('''
    __got = {}
    EditModePlus.Events.Listen("SettingsChanged", function(path) table.insert(__got, "a" .. tostring(path)) end)
    EditModePlus.Events.Listen("SettingsChanged", function() error("listener broke") end)
    EditModePlus.Events.Listen("SettingsChanged", function(path, extra) table.insert(__got, "b" .. tostring(extra)) end)
    EditModePlus.Events.Send("SettingsChanged", "Minimap", nil)
''')
check("an event reaches every listener, in order, with its arguments, a broken one reported but not stopping the rest",
      list(ev("__got").values()) == ["aMinimap", "bnil"] and ev("#__stub.errors") == 1)
misspelt = ev('(function() return select(2, pcall(EditModePlus.Events.Send, "SettingChanged")) end)()')
check("a misspelt event name is an error, not silence", "unknown event SettingChanged" in str(misspelt))
run('''
    __n = 0
    local function count() __n = __n + 1 end
    EditModePlus.Events.Listen("SettingsApplied", count)
    EditModePlus.Events.Send("SettingsApplied")
    EditModePlus.Events.Unlisten("SettingsApplied", count)
    EditModePlus.Events.Send("SettingsApplied")
''')
check("a listener that stops listening hears nothing more", ev("__n") == 1)
run('__paths = {}; EditModePlus.Events.Listen("SettingsChanged", function(path) table.insert(__paths, tostring(path)) end)')
run('EditModePlus.Settings.Set("Minimap", "alpha", 0.5); EditModeManagerFrame:SelectLayout(1)')
check("a change says which object changed; another layout says they all did", list(ev("__paths").values()) == ["Minimap", "nil"])
known = set(re.findall(r"^    (\w+) = true,", (ADDON / "Core" / "Events.lua").read_text(), re.M))
documented = set(re.findall(r"^\| `(\w+)` \|", (ADDON.parent / "docs" / "architecture.md").read_text(), re.M))
check("the events the bus knows are the ones the architecture document lists", known == documented and len(known) > 0)
code = "".join(re.sub(r"--[^\n]*", "", (ADDON / name).read_text()) for name in FILES)
silent = sorted(e for e in known if not re.search(r'Send\("%s"' % e, code))
unheard = sorted(e for e in known if not re.search(r'Listen\("%s"' % e, code))
check("every event is sent somewhere and heard somewhere" + (" (never sent: %s; never heard: %s)" % (silent, unheard)
      if silent or unheard else ""), not silent and not unheard)

# --- Text ---------------------------------------------------------------------------
# Every string in L is used somewhere.
sources = "".join((ADDON / name).read_text() for name in FILES)
keys = re.findall(r"^    ([A-Z][A-Z0-9_]+) = ", (ADDON / "Core" / "Core.lua").read_text(), re.M)
unused = [k for k in keys if not re.search(r"L\.%s\b" % k, sources)]
check("every string in L is used" + (" (unused: %s)" % ", ".join(unused) if unused else ""), keys and not unused)

# --- Test-only helpers -------------------------------------------------------------
# They live under Module._test (rule 6): the addon itself never reaches them,
# and none is left behind that no test uses.
helpers, misuse = set(), []
for name in FILES:
    code = re.sub(r"--[^\n]*", "", (ADDON / name).read_text())
    helpers |= set(re.findall(r"^function\s+(\w+\._test\.\w+)\s*\(", code, re.M))
    rest = re.sub(r"^\w+\._test = \{\}$|^function\s+\w+\._test\.\w+\s*\(", "", code, flags=re.M)
    misuse += ["%s:%d" % (name, rest.count("\n", 0, m.start()) + 1) for m in re.finditer(r"\b_test\b", rest)]
check("the addon never uses its test-only helpers" + (" (%s)" % ", ".join(misuse) if misuse else ""), not misuse)
tests = pathlib.Path(__file__).read_text()
unused = sorted(h for h in helpers if not re.search(r"\._test\.%s\b" % h.split(".")[2], tests))
check("every test-only helper is used by a test" + (" (unused: %s)" % ", ".join(unused) if unused else ""),
      helpers and not unused)

# --- Globals -------------------------------------------------------------------------
# No global table: the addon's own is private (rule 5). Its globals are only
# what the game needs by name: the saved variables, the slash command, the
# addon compartment function and named frames. Set at load or later.
run, ev = client(track_globals=True)
run('''
EditModeManagerFrame:EnterEditMode()
EditModeManagerFrame:SelectSystemFrame(MultiBarBottomLeft)
EditModePlus.Settings.Set("Minimap", "alpha", 0.5)
EditModeManagerFrame:ExitEditMode()
SlashCmdList.EDITMODEPLUS("")
''')
made = set(ev("__newglobals").values()) | ADDED_GLOBALS
check("the addon defines no global EditModePlus", "EditModePlus" not in made)
stray = sorted(g for g in made if g not in ("EditModePlusDB", "EditModePlus_OnAddonCompartmentClick")
               and not re.match(r"^SLASH_EDITMODEPLUS\d$", g) and not re.match(r"^EditModePlus[A-Z]\w*$", g))
check("no Lua errors along the way", ev("#__stub.errors") == 0)
check("its only globals are saved variables, the slash command, the compartment function and named frames"
      + (" (%s)" % ", ".join(stray) if stray else ""), not stray)

print()
failed = [label for label, ok in results if not ok]
print("%d passed, %d failed" % (len(results) - len(failed), len(failed)))
sys.exit(1 if failed else 0)
