# Rebuilding UNITYServer

Your server's WSL disk (`ext4.vhdx`) was deleted around Sept 29 and was never backed up, so this recreates it the way it was built in July: StobeServer, renamed for Starfield, served on port 8087.

**Tested before shipping:** the clone, rename and PHP check ran against today's StobeServer (all PHP files parse). Schema import, Rangroo's update runner, `health.php` (`"ok":true`), the seed and the voice IDs all ran against a real PostgreSQL 16 + pgvector database. The Apache step can only run on your machine.

## Files

| File | What it is |
|---|---|
| `rebuild_unityserver.sh` | Builds the server inside WSL. |
| `stt.php`, `stt-whisper.php` | UNITY's speech-to-text endpoint, which returns plain text the way the plugin expects. Installed by the script. |
| `unity_seed_starfield.sql` | Clears StobeServer's inherited Kenshi content (Rangroo's "blank tables" step), then adds the Starfield prompt header, speech-only action list and 10 Constellation profiles. Safe to commit. |
| `fix_reply_labels.sh` | Makes the server record NPC replies to the player as talking to the player (it was guessing another NPC). The rebuild runs it; run it by hand on an existing server. |
| `local_voice_ids.sql` | Your Cartesia voice IDs. **Never commit this.** |

## Steps (PowerShell)

Unzip this folder to `C:\Users\elija\Downloads\unity_server_rebuild` first.

**1. Remove the broken WSL entry and reinstall the distro**
```powershell
wsl --unregister DwemerAI4Skyrim3
& "C:\DwemerDistro\DwemerDistroInstaller.exe"
```
Its disk is already gone, so unregistering loses nothing. Let the installer finish, then check that `wsl -l -v` lists `DwemerAI4Skyrim3`.

**2. Build the server** (takes a few minutes)
```powershell
wsl -d DwemerAI4Skyrim3 -u root -- bash /mnt/c/Users/elija/Downloads/unity_server_rebuild/rebuild_unityserver.sh
```
It ends with `UNITYServer is up`. If it stops with `ERROR:`, it tells you what's wrong, and nothing half-finished is left behind until the install step.
- If it says pgvector is unavailable, install StobeServer once from the DwemerDistro launcher (that sets pgvector up), then run step 2 again with `FORCE=1` added: `wsl -d DwemerAI4Skyrim3 -u root -- env FORCE=1 bash /mnt/c/...`.

**3. Seed it**
```powershell
$d = "/mnt/c/Users/elija/Downloads/unity_server_rebuild"
wsl -d DwemerAI4Skyrim3 -u root -- bash -c "PGPASSWORD=dwemer psql -h localhost -U dwemer -d unity -v ON_ERROR_STOP=1 -f $d/unity_seed_starfield.sql"
wsl -d DwemerAI4Skyrim3 -u root -- bash -c "PGPASSWORD=dwemer psql -h localhost -U dwemer -d unity -v ON_ERROR_STOP=1 -f $d/local_voice_ids.sql"
```
The first lists the 10 NPCs and `TALK`. The second lists 9 NPCs with voice IDs.

**4. Keys and connectors** in `http://localhost:8087/UNITYServer/ui/config_hub.php`, matching your July setup:
- **API Keys:** your OpenRouter key and your Cartesia key.
- **LLM:** an OpenRouter connector with model `openrouter/auto`, set as the default.
- **TTS:** a Cartesia connector with model `sonic-3`, selected on the default profile.
- **Voice Manager:** one `any/any/any` fallback Cartesia voice for NPCs without their own.

**5. Back it up: private GitHub repo.** Create **TheWhills/UNITYServer** at https://github.com/new, set it to **Private**, and don't add a README. Then:
```powershell
cd \\wsl.localhost\DwemerAI4Skyrim3\var\www\html\UNITYServer
git -c safe.directory='*' remote add origin https://github.com/TheWhills/UNITYServer.git
git -c safe.directory='*' push -u origin main
```
The script already made the first commit. Keys live in the database and `local_voice_ids.sql` stays in Downloads, so nothing secret goes to GitHub.

**6. Test:** start the watcher, launch the game and load a save. You should get **"UNITY ready"**.

## Notes
- This is built from **today's** StobeServer, not July's. The plugin's protocol (`inputtext`/`rechat`/`bored`, `profile`/`people`/`mode`/`rechat_depth`/`initiator`) is unchanged, but if something behaves differently, re-run step 2 with `env FORCE=1 STOBE_REF=<July commit>` to match the old version exactly.
- Muria Siarkiewicz still needs a profile before her voice ID applies, same as in July.
- The profiles are a starting point written from Starfield lore. Edit them in the admin UI (Unity NPCs tab) to taste.
