# Putting our own sounds into the game

Roblox only plays sounds that were uploaded to it. Until that is done, every sound has a stand-in that comes with Roblox. Silent until then: both pieces of music, the hum of a charge, the victory and defeat fanfares.

Nothing here uploads by itself. Somebody with access to the account that owns the experience does it by hand.

1. Our files are in `assets/audio`, 62 of them, 9.0 MB together. They were made by `tools/audio/synth.py`, so there is no licence to ask about.
2. In Studio, open the Asset Manager and choose Import, select the files, and wait for the green marks. Import them for the user or group that owns the experience.
3. Roblox checks each sound. A new one is private: only its owner can use it. If the experience belongs to somebody else, give it permission in the sound's settings.
4. Write the ids into the table `IDS` at the top of `src/shared/SoundConfig.luau`, under the name of the file without `.wav`:

   ```lua
   local IDS: { [string]: number } = {
   	MusicMenu = 1234567890,
   	Greatsword_Light = 1234567891,
   }
   ```

   They can go in one at a time. Start with `MusicMenu`, `MusicBattle` and `ChargeLoop`: those have no stand-in.
5. Press Play and listen. A misspelt name gives a warning in the output, and so does a sound the experience may not use.

Roblox's limits when this was written (December 2026): .wav, .mp3, .ogg or .flac, under 20 MB, up to 7 minutes and 48 kHz; free uploads per 30 days: 100, or 2,000 with a verified ID. Current ones: https://create.roblox.com/docs/audio/assets

## Changing a sound

```bash
python tools/audio/synth.py Parry      # makes one again; without a name, all of them (a minute)
python tools/audio/analyse.py          # clipping, clicks, loops that jump, names against SoundConfig
```

An uploaded sound cannot be replaced: upload the new file and change the id. For swings, `crest` in SoundConfig is the moment the sound is loudest, which analyse.py prints. The game starts the sound early enough for that moment to fall into the cut, so update it with the file.
