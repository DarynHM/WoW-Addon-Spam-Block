# Addon Spam Block: project notes

A WoW Forever addon (`## Interface: 16001`) that hides login chat lines and "What's New" windows from the addons the
user picks, leaving every other addon alone. Folder and TOC: `!AddonSpamBlock` (the `!` makes it load first).
Saved variable: `AddonSpamBlockDB` (per account). Slash: `/asb`, `/spamblock`.

## Working rules

- **Edit the repo, then copy to the game.** Source of truth: this repo. After a change,
  copy `*.lua`, `!AddonSpamBlock.toc` and `!AddonSpamBlock_Forever.toc` to `<WoW folder>\_forever_\Interface\AddOns\!AddonSpamBlock`.
  Never edit the game folder directly.
- **Test before deploying:** `luajit tests/run.lua` (attribution logic) and `luajit tests/smoke.lua` (the whole addon
  against stubbed WoW globals). Compile-check every file with `luajit -b <file> /dev/null`.
- A new file in the .toc needs a full game restart; other changes need only `/reload`.
- Commit locally; don't push unless asked.

## How it works

- **Who printed or showed something:** `debugstack()` lines name the addon file (`Interface/AddOns/<Folder>/...`).
  `Attribution.lua` (pure Lua, unit tested) takes the first folder that isn't this addon, `Blizzard_*`, a library
  (`Libs/`, `LibStub`, `Ace*-3.0`, `CallbackHandler`, `ForeverCore`, `Lib*` folders) or a chat addon passing the line
  on: a known one (`A.CHAT_ADDONS`: Prat-3.0, Chatter, Glass, Chattynator, BasicChatMods, ChatMod) or any addon line
  running a function whose name contains `AddMessage`. This is automatic; there is no setting for it (0.1.0 had one,
  `db.pipeline`, now cleared on load). Keep jargon like this out of the settings panel. A stack through `ChatEdit_*`/`ParseText`/`SlashCmd` is a typed command: it passes
  and starts a 2.5 s grace period. A mouse-down on any frame other than the 3D world (`GLOBAL_MOUSE_DOWN`) also
  starts a grace period.
- **Chat (`Chat.lua`):** each chat frame's `AddMessage` is replaced by a wrapper. It is wrapped at load, then again at
  PLAYER_LOGIN and on the frame after PLAYER_ENTERING_WORLD, so the wrapper is outermost (ahead of Prat's secure hooks,
  whose Timestamps post-hook would re-stamp the previous line if a line were dropped beneath it). An inner copy passes
  a line an outer copy already checked (the `passFrame`/`passText` marker). Lines printed before the saved variables
  load are queued and decided on ADDON_LOADED. Outside the login window, `debugstack` is skipped unless some addon is
  set to "always".
- **Popups (`Popups.lua`):** none of the installed addons use StaticPopup for What's New; each makes a window on
  UIParent and shows it 4–10 s after login. During the login window an OnUpdate scanner checks UIParent's children
  every 0.05 s. A newly shown window is hidden if it is listed as "hide" in `db.frames`, or if it looks like a popup
  (DIALOG / FULLSCREEN / FULLSCREEN_DIALOG strata, listed in `UISpecialFrames`, or a name with
  WhatsNew/News/Changelog/Welcome/Intro/Splash) and its addon has Popups ticked. A hidden window gets an OnShow hook
  that hides it again during the login window. Owner: `frame:GetSourceLocation()` when the client has it, otherwise
  a `hooksecurefunc("CreateFrame")` record of named frames, otherwise the frame name's prefix. StaticPopups are caught
  by a `hooksecurefunc("StaticPopup_Show")` post-hook.
- **Window picker (`Options.lua`, end of file):** "Pick a window..." on the Options page, or `/asb pick` (`/asb hide`
  is an alias). A full-screen TOOLTIP-strata catcher takes the clicks; each 0.03 s it finds the topmost visible
  UIParent child under the mouse (by strata, then frame level; screen-sized holders skipped) and draws a blue box with
  the window's name and addon over it. Left-click stores `db.frames[name] = "hide"` and hides it now; an unnamed
  window turns on Block popups for its addon instead. Right-click or Escape cancels. The Settings window steps aside
  while picking and reopens on the Options page, which lists picked windows with Remove.
- **Login window:** from load until `db.window` (default 60) seconds after the first PLAYER_ENTERING_WORLD; a /reload
  counts unless `db.onReload` is off.

## Releasing (CurseForge and WowUp Hub)

- **Two identical TOCs:** `!AddonSpamBlock_Forever.toc` is how WowUp Hub recognises WoW Forever; `!AddonSpamBlock.toc`
  is the fallback. Edit both together; `tests/run.lua` fails if they differ.
- **Version:** the TOCs say `## Version: @project-version@`, which the BigWigs packager replaces with the tag. Locally
  the AddOns list shows the raw token; that's expected.
- **To release:** add a section to `CHANGELOG.md`, commit, then `git tag -a vX.Y.Z -m "Addon Spam Block X.Y.Z"` and push
  `main` and the tag (only when the user says so). `.github/workflows/release.yml` builds the zip, makes the GitHub
  release and uploads to CurseForge (project 1869976, `## X-Curse-Project-ID` in both TOCs, token in the `CF_API_TOKEN` repo secret;
  without it the packager skips CurseForge).
- `.pkgmeta` leaves out `tests`, `art`, `dist` and the docs. `dist/` (git-ignored) holds hand-built zips.

## Secret values (Forever has them)

Other players' chat text reaching `AddMessage`, and `debugstack()` itself, can be secret strings: comparing one or
calling a string method on it errors while our code runs (0.1.0 hit both: `passText == text` in `Chat.lua`,
`stack:gmatch` in `Attribution.lua`). `A.IsSecret` (`issecretvalue`, or a guarded comparison) is checked first: a secret
line passes through untouched, and a secret stack names no addon. Check any new Blizzard-sourced string the same way.

## Known behaviour

- Leatrix_Plus restores chat history through `AddMessage` after a /reload, so it shows many lines in the list. Those
  are only hidden if Leatrix_Plus itself is blocked.
- Anonymous windows (NodeSight) can only be attributed with `GetSourceLocation`. The picker can't remember them by
  name; it turns on Block popups for their addon instead (needs a known owner).
- Settings panel text is for players, not developers: no internal terms (the 0.1.0 "chat pipeline" field confused
  the user and was removed).

## Unverified in game (check with `/asb test`)

- `ScriptRegion:GetSourceLocation()`
- `debugstack` path format on Forever (assumed `[string "@Interface/AddOns/..."]` or similar; any form containing
  `AddOns/<Folder>/` works)
- `GLOBAL_MOUSE_DOWN`, `GetMouseFoci`, `ChatEdit_SendText` (Mainline names), `FCF_OpenTemporaryWindow`,
  `StaticPopup_FindVisible`
