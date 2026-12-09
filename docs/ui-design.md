# UI design

How Edit Mode Plus looks and behaves for the player, on top of the rules
for every addon (`wow-addon-development/ui-principles.md`). Each says what
to do and why. When a change would break one, say so and decide on purpose:
either the change gives way, or the rule is updated (here, or in
`ui-principles.md` if it's for every addon).

Where the two pull apart, this addon looks like Edit Mode rather than like
Vendor Profit's window: it lives inside Edit Mode, so Edit Mode's dialogs
are its "game look".

## Part of Edit Mode

The addon should feel like more of Edit Mode, not an addon next to it.

- **Look:** Edit Mode's own pieces. Windows and bars use
  `DialogBorderTranslucentTemplate` (Edit Mode's dialog border and
  background), dropdowns `WowStyle1DropdownTemplate`, sliders
  `MinimalSliderWithSteppersTemplate`, buttons `UIPanelButtonTemplate`,
  close buttons `UIPanelCloseButton`. Labels in `GameFontHighlightMedium`,
  titles in `GameFontHighlightLarge`, hints in `GameFontHighlightSmall`
  grey, version and layout lines in `GameFontDisableSmall`.
- **Rows:** a setting is a row like the settings dialog's: the label on the
  left (100 wide), the control on the right (200 wide), 32 high. A row is
  only shown when it applies (frames get strata and frame level; textures
  get draw layer and sublevel; the raid container gets Wrap groups).
- **Add to Edit Mode, don't repeat it:** a row Blizzard's own dialog
  already has for the selected frame (Opacity, or a Visible setting) is
  left out of ours. Two controls for one thing, side by side, would fight
  and confuse. The exception is a value of ours already set: that row
  stays, with a hint, until it's reset.
- **Behavior:** Edit Mode's. Changes preview live and wait for Save;
  Revert undoes them; presets can't be saved. Nothing of ours saves
  behind Edit Mode's back while it's open.
- **Words:** Blizzard's where it has them (Default, Strata, Opacity), and
  short sentences in hints. Yellow (`ffd100`) for a hint that something
  isn't applied the way it looks (hidden but ghosted, waiting for combat),
  orange for not loaded.

## The panel

- **Docked to Blizzard's settings dialog** for the selected system: the
  same width or wider, right below it, and above it only when there's no
  room below. It moves with the dialog and hides with it.
- **On its own** for something picked: next to the Edit Mode window, with
  a close button, and the picked object outlined while it's shown.
- **Its title** says what's selected (the path), so it's clear which
  object the settings belong to.
- **Nothing to save:** an object without a stable name says so instead of
  showing settings that would be lost.

## The bar above the Edit Mode window

- Above the Edit Mode window, where it covers less than below (the cast
  bar sits there by default), sized to its contents: the name, **Pick any
  frame**, **All changes**.

## Hidden things in Edit Mode

- **Ghosted, not gone:** anything hidden, or set below 30% opacity, shows
  at 30% while Edit Mode is open, with a hint saying so. Otherwise it
  couldn't be found to be shown again.

## The overview window

- One window (`/emp`), movable, closed with Escape. It lists every change
  in the current layout, says which layout, and edits any frame by picking
  it or typing its name, with the same settings block as the panel.
