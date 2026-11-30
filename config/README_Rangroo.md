# UNITY for Starfield — test build 0.1

AI NPC conversations in Starfield on the DwemerDistro stack. You activate NPCs, type a line, and they answer with generated text, Cartesia voice, lip sync and subtitles. They can also reply to each other (rechat) and chat unprompted (bored events).

This is a **test build**. The core loop works on my machine. What I most need to know is whether it installs and runs on yours, and what breaks.

---

## Requirements

| Thing | Notes |
|---|---|
| **Starfield 1.16.244.0** | **Hard requirement.** The plugin hooks raw engine addresses for this exact version. On any other version, audio will silently not play, or worse. Check `Starfield.exe` → Properties → Details. |
| SFSE (matching 1.16.244) | |
| CassiopeiaPapyrusExtender | Papyrus uses it for INI reads/writes and name lookups. |
| Starfield Creation Kit (Steam) | Its `Tools\` folder provides LipGenerator, FaceFX (`ffxc.exe` + `.facefx` actors) and the Wwise project. The watcher also uses `<Starfield>\Intermediate\Slice_00` / `Slice_01`. |
| Wwise **2021.1.14.8108** | Install through the Audiokinetic Launcher. Converts TTS wav → `.wem`. |
| Python 3.10+ | Standard library only, no pip installs. |
| DwemerDistro WSL + UNITYServer | See "Server" below. Port **8087**. |
| Cartesia API key + an LLM key | Entered in the UNITY admin UI. |

---

## Install

### 1. Mod
Install the `MantellaStarfield` mod folder like any other mod (MO2 or manual). It contains:
- `MantellaStarfield.esp` — **don't ESL-flag it** (see Known issues)
- `SFSE\Plugins\MantellaStarfield.dll` + `MantellaStarfield_Config.ini`
- `Scripts\MantellaDialogueQuestScript.pex` (+ source)
- `Sound\Voice\MantellaStarfield.esp\...`

`MantellaStarfield_Config.ini` works as shipped: the paths default to your Starfield folder. With MO2 you only need to set `VoiceDir2` to the mod's own voice folder (the example is in the file). The same file holds the keybinds (`[Keys]`) and a few tuning values (`[Tuning]`); edits apply the next time you launch the game.

### 2. Server
UNITYServer lives in the DwemerDistro WSL like CHIM/STOBE:
```bash
# in WSL (DwemerAI4Skyrim3)
cd /var/www/html
tar -xzf /mnt/c/path/to/UNITYServer.tar.gz        # creates UNITYServer/
sudo service postgresql start ; sudo service apache2 start
sudo -u postgres createdb -O dwemer unity 2>/dev/null
psql -h localhost -U dwemer -d unity -f /mnt/c/path/to/unity_db.sql
```
Then open `http://localhost:8087/UNITYServer/ui/config_hub.php` and put your own keys in **API Keys** / **LLM** / **TTS**. The DB dump has mine blanked out as `REPLACE_ME`.

The plugin finds the server through the launcher's discovery (`127.0.0.1:7135/discover?game=starfield`) and falls back to `127.0.0.1:8087`.

### 3. Voice/lip-sync watcher
1. Put `unity_wem_gen.py` anywhere, and copy `unity_wem_gen.example.ini` next to it as `unity_wem_gen.ini`.
2. Set `StarfieldDir`. **If you use MO2**, also set `BridgeDir` to `<MO2 instance>\overwrite\SFSE\MantellaStarfield` and `MO2VoiceDir`. The watcher runs outside the game, so it can't see MO2's virtual Data folder.
3. Run `python unity_wem_gen.py` and leave the window open while playing. At startup it prints a `WARNING` for any tool path it can't find. Fix those before testing.

---

## Controls

These are the defaults; change any of them in `[Keys]` of `MantellaStarfield_Config.ini`.

| Key | Action |
|---|---|
| **Numpad −** | Activate / deactivate the NPC under your crosshair. Only activated NPCs take part. |
| **G** | Look at an activated NPC → type a line → **G** again to send |
| **T** | Add more text before sending |
| **Esc** | End the conversation (or cancel typing) |
| **N** | Rename the targeted NPC |
| **V** | Push-to-talk (speech-to-text) |

---

## Test script

1. **Load in.** Within a few seconds a notification should say **"UNITY ready"**. If something's wrong it says what instead, e.g. "voice watcher not running", "server not reachable at …", or "Starfield x.y.z is not supported". Fix that and the message updates by itself. The SFSE log (`Documents\My Games\Starfield\SFSE\Logs\`) has the details: the resolved bridge folder, voice folders, keys and tuning values.
2. **Numpad −** on a Constellation member (Sarah is the most tested). You should get a notification.
3. **G** on her, type something, **G** to send. Within a few seconds the watcher window shows `processing … voice=NPCFSarahMorgan`, then `queued line`. You should hear her, see her lips move and see the real subtitle.
4. In the SFSE log, find `Found INFO form at plugin index 0x..`. That index **must match MantellaStarfield.esp's position in your load order**. If it doesn't, subtitles will be wrong (see Known issues). Please tell me either way.
5. Activate a second NPC nearby (Noel, Walter, Barrett, Sam, Andreja...) and keep talking. The other NPC may chime in (rechat). The right mouth should move for each speaker.
6. Wait about a minute without talking. Activated NPCs may start chatting on their own. This is probability-gated by `BORED_EVENT_CHANCE`, so some minutes produce nothing.
7. **Robustness:** press G then Esc without typing, and press G then send an empty line. G must still work afterwards.

---

## Known issues / rough edges

- **Only NPCs with a voice mapping get correct lip sync.** Mapped: Sarah, Noel, Walter, Sam, Cora, Andreja, Barrett, Vasco (no mouth, by design), Matteo, Vladimir, Heller, Lin. Anyone else falls back to Sarah's folder, so male NPCs get female mouth shapes. Automatic voice-type detection is the next thing I'm building.
- **Conversations are per-NPC.** Once you're talking to one NPC, pressing G on another doesn't switch until you Esc. Redirect by crosshair/name is designed but not built yet.
- **NPCs don't always "hear" each other.** If Noel and Walter trade lines, Sarah may act like she missed it. I suspect `chat.php` filters context history per target, and I'd love your eyes on that.
- **Each line is delivered through a CK scene,** with two scenes alternating between speakers. This is why look-at and "who's in the conversation" can feel off. I'm investigating whether the plugin can make actors speak directly (the way CHIM uses the subtitle manager) instead.
- **Subtitle lookup scans load order** for the first dialogue record with local ID `000826`. On an unusual load order another plugin could match first. An ESL-flagged esp won't be found at all.
- **Lip-sync copy sometimes fails** with "file in use" (`ActivateLips COPY FAILED` in the log). That line plays without lip movement, and the next line is fine.
- **Latency:** each line goes through TTS → Wwise → LipGenerator → ffxc, which takes a few seconds per line.
- **Kenshi leftovers:** the server was cloned from StobeServer. The live prompts are cleaned up, but you may still spot wasteland/Kenshi flavor somewhere.
- **The roster doesn't persist.** Activated NPCs are forgotten when you reload a save.

## What would help most
1. Did it install? Which step fought you?
2. The SFSE log, the Papyrus log (`Mantella:` lines) and the watcher window output from one session.
3. Anything you'd do differently on the server side, especially rechat/context and whether the voice setup should move toward your `*_voices.csv` approach.
