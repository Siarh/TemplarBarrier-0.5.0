TemplarBarrier 0.5.0 — compact draggable toggle

BUTTON
- One compact button labelled B; width and height are half of the previous 105x30 control (52x15).
- Drag the button to move it. Its position is saved in the addon's user config.
- Click toggles the feature; every click is reported in the game chat.
- The addon always starts OFF after load.
- No command-line controls and no analytics window.

BARRIER RESET
- Keeps the exact two-branch Enterprise GoodScript.lua sequence:
  currentRank > 0: StoreBaseTalent -> ClearStoredTalents -> StoreBaseTalent -> ApplyStoredTalents
  currentRank == 0: StoreBaseTalent -> ApplyStoredTalents -> StoreBaseTalent -> ClearStoredTalents
- Coordinates retained from Enterprise: layer=0, line=2.
- No spell casts, no Keyran.
- A busy guard prevents a recursive barrier-change event from re-entering the reset sequence.
- Original shard restriction is retained: Legendary and Revolution cannot be armed.

IN-GAME DIAGNOSTICS
1. On load: "LOADED: movable B button ready; starts OFF".
2. Click B: "BARRIER RESET: ON". Click again: "BARRIER RESET: OFF".
3. After the first barrier change while ON:
   "DIAG: EVENT_AVATAR_BARRIERS_CHANGED received"
   "DIAG: talent 0/2 currentRank=..."
   "DIAG: Enterprise reset sequence completed"
4. If an API step fails, chat reports the exact failing function/step.

INTERPRETING THE TEST
- No DIAG event message after a barrier change: the client did not deliver the event to this callback.
- DIAG event appears, then RESET ERROR: the exact function/API failure is printed.
- Sequence completed, but barriers remain: the legacy sequence is being called but its 6.0 effect differs; do not assume successful reset from the diagnostic alone.

The archive structure and XML were checked offline. The addon has not been executed in the Allods client here, so in-game reset behavior still requires verification.
