# Development log

What was changed in the long session on the branch `claude/compassionate-dirac-ie832i`, newest last. One commit for each improvement, so each can be reverted alone. Nothing here has been seen in Studio: everything was checked with `tools/check.sh` on the imitated engine.

## 1. Matches that are won early count

**Before.** Rewards for taking part, placing and winning needed half a match *of full length*. A team that won in two minutes got no win bonus, no win and no match in its statistics, and no progress in challenges such as "play 3 matches".

**Now.** What counts is how much of *this* match somebody was there for. A match still has to last a tenth of its full length, so throwing one away in seconds pays nothing. Shards for taking part still grow with the time played.

**Where.** `ProgressionRules.tookPart`, `ProgressionService`, `MatchService` (`fought`), `ProgressionConfig.Rewards.LeastShare`. Tests: `systems`, `modes tdm`.

## 2. Bought inspect animations can be seen

**Before.** The four inspect styles in the shop (300 to 1000 Shards) only changed the preview there. In a match everybody made the same movement, and nobody else saw it.

**Now.** Spin, Salute, Toss and Flourish are movements of their own, with every weapon, and the others in the match see them. After a team match the whole winning team celebrates instead of one person.

**Where.** `Poses.inspect`, `AnimationController`, request `Inspect` in `Net`, `CosmeticsService`. Tests: `movement`, `security` (who is told, and that a flood is not passed on).

**To judge in Studio.** Whether the four movements look good from in front and from behind.

## 3. The end of a match says who won

**Before.** "TIME, That was the match" stood on the screen after every match, also when a team had reached its points, when a duel was won, or when the other side had left. The sound at the results went by the own place in the table: somebody on the winning team in fourth place heard the sound of a defeat, the best player of the losing team that of a victory.

**Now.** VICTORY, DEFEAT or DRAW with the score, "They left", or who won a free for all and where you came. The clock stands still at the moment of an early win. Sounds, results, banner and celebration use the same answer from the server.

**Where.** New `Util/Verdict.luau`, `MatchInfo.outcome`, `ModeService.why`, `Notices`, `Results`, `AudioController`, `AnimationController`. Tests: `modes rules`, `modes tdm`, `modes duel-end`, `ui`.

## 4. Overtime

**Before.** A team match that was level when the clock ran out was a draw. That is easy to reach in capture the flag.

**Now.** It goes on for up to 60 seconds: the next elimination wins, the next flag wins, or a lead of 5 seconds on the hill. Everybody is told, the line under the clock says what is needed, and the results say "In overtime". Still level after that, it is a draw. Free for all and duels have no overtime.

**Where.** `ModeConfig.Modes[...].overtime` and `ModeConfig.Overtime`, `ModeService.extraTime`, the end of `active` in `MatchService`, `Hud`. To switch it off, take `overtime` out of the modes. Tests: `modes overtime`, `modes overtime-draw`.

**To judge in Studio.** Whether 60 seconds and 5 seconds on the hill are right.

## 5. The place on the screen is the place that is paid for

**Before.** With equal scores the table on the screen had an order of its own (more eliminations first, and shared places), the server another (fewer deaths first). So somebody could see "2nd" during the match and be told "You came 3rd" after it.

**Now.** The screen shows the order of the server.

**Where.** `UI/Board.luau`. Tests: `ui rules`.

## 6. Eliminations say more

- The panel after being eliminated says how much health the other one had left: "23 health left", or "They are out as well".
- "REVENGE" when you get whoever got you last, "STREAK ENDED" when your elimination ended a streak of three or more. Words only, the points are the same.
- In team modes the names in the list of eliminations have the colours of the teams.

**Where.** `KillEntry` (`ended`, `health`, `killerTeam`, `victimTeam`), `ScoreService`, `Notices`, `Hud`, `KillFeed`. Tests: `integration`, `ui`.

## 7. The clock speaks up

"1 MINUTE LEFT" with how it stands ("You are 2nd", "Your team is behind"), and a tick for each of the last five seconds. Nothing in the tutorial; in duels and overtime only the ticks.

**Where.** `watchClock` in `Notices`, `Verdict.standing`. Tests: `ui details`, `modes rules`.

## 8. Honours after the match

Under the table of the results: most damage, most ring-outs, longest streak, most assists (at most three of them, and only from a worthwhile amount upwards). So somebody in sixth place can still have been the best at something. On a phone they follow the rewards in the same list. Not in matches with fewer than three fighters.

**Where.** `ScoreRules.honours` and `hurt`, `ScoreService`, `Types.Honour`, `Results`. Tests: `systems`, `ui`.

## 9. Looking on in duels

**Before.** Somebody who was out in a 2v2 or 3v3 duel saw the fight over a teammate's shoulder, but with the large "Knocked out" panel in the middle of the picture until the round was over.

**Now.** After the first moment the panel gives way to a strip at the bottom: who is being watched, in the colour of their team. Space, A on a gamepad or a tap on the strip goes to the next teammate (opponents only once no teammate is left). The camera stays with the same one until then.

**Where.** `watched` in `CameraController`, `buildWatching` in `Hud`, `Intents.WatchNext`, state key `Watching`. Tests: `modes duel-watch`, `ui`.

## 10. Inspect on a phone

On a touch screen there was no way to show off the weapon, although the animations for it are sold there too. Now a tap on the health plate does it, and "How to play" says so.

**Where.** `Hud` (`ShowWeapon`), `Controls`. Tests: `ui`.

**Taken back.** Commit 7405174 also added `UI/Danger.luau`, red edges at low health. That was a mistake: `Reticle` already draws them, so they showed twice. It is out again, and the edges are as they were before.

## 11. The nearest challenge after a match

**Before.** Daily challenges were only on the home screen. After a match nobody saw that one more ring-out would have finished one.

**Now.** Under the rewards stands the open challenge of today that is closest to done, with its bar. With many rewards or something unlocked it is further down the list, which scrolls.

**Where.** `rewards` in `Results`. Tests: `ui`.

## 12. Where a blow came from

**Before.** Somebody hit from behind saw red edges and a number, but not which way to turn.

**Now.** An arc round the middle of the screen points at the attacker, red, or blue if the blow was blocked. It turns with the camera, follows them and fades within about a second. Up to three at once. There is none for blows from the front, where the attacker can be seen.

**Where.** `buildArcs` in `Reticle`. Tests: `ui`.

**To judge in Studio.** Size and strength: `size`, `thick` and `ARC_SECONDS` there.

## 13. Choosing the keys

**Before.** Every key was fixed. Somebody whose keyboard or hand did not suit them had no way out.

**Now.** Settings has a page "Keys" for the eight actions on the keyboard: press the button, then the key. If another action has that key, the two change places, so nothing is ever left without one. Walking, M, Tab and the keys of Roblox itself cannot be taken. The page "Controls" and the tutorial name the chosen keys, by the letter printed on the player's own keyboard. "Reset all" brings back the old ones. Mouse buttons, gamepad and touch are as they were.

**Where.** New `client/Keys.luau`, `Settings`, `InputController`, setting `Keys` in `State` and `ProfileSchema` (saved like the others, old saves need nothing). The imitated engine jumped on Space even with that state switched off, which Roblox does not; it now follows Roblox. Tests: `ui details`, `integration clients`, `systems`.

## 14. Whoever walks away gives up the place

**Before.** Pressing Play signs somebody up for every match that follows. A player who left the keyboard stood in the arena match after match, as a free elimination in the place of a real player, or as a dead weight for a team.

**Now.** After 45 seconds of a running match in which nothing was pressed or moved, the game asks "ARE YOU THERE?". After another 15 they go back to the menu, exactly as if they had pressed Leave, and read there what happened. Not in duels, in the tutorial, or in Studio.

**Where.** New `Controllers/AwayController`, `GameConfig.Match.Away`. Tests: `integration away`.

## 15. The arena never stands still

**Before.** A match only began once somebody pressed Play, and it stopped as soon as the last real player left it. Whoever left halfway saw the whole game stop, which gave the bots away.

**Now.** The main arena plays one match after the other for as long as the server is up, with the usual number of fighters, votes, modes and maps. Play puts you into the match that is running, as it already did when other people were in one. If you leave, it goes on without you, and after a few seconds somebody new takes the place. You can come back into the same match and keep your score. In the last 45 seconds you wait for the next one, as before. Duels and the tutorial still end when nobody is left in them.

**Good to know.** Roblox shuts a server down when the last player leaves the *game*, and nothing can change that. So a match runs on while you are in the menu or others are on the server, but not in a server with nobody on it.

**Where.** `nonstop`, `deserted` and `topUp` in `MatchService`; `GameConfig.Bots.KeepPlaying` switches it off. Tests: `integration nonstop`.

**To judge in Studio.** Whether the noise and movement of a fight behind the menu is pleasant or distracts.

## 16. Another weapon in the middle of a match

**Before.** The weapon chosen at the start stayed until the match was over.

**Now.** The menu during a match (M) has "Change weapon": look at all four, then press "Take it". You have it when you next come back into the arena, in a duel from the next round, and during the countdown at once. So nobody can swap in the middle of a fight, to escape a cooldown for example. As often as you like, on PC, phone and gamepad. Not in the tutorial. Mastery for the match goes to the weapon you held longest.

**Where.** `changeWeapon`, `rearm` and `mainWeapon` in `MatchService`, `Collection.buildChange`, `PauseMenu`. Tests: `integration change`, `ui`.

**To judge in Studio.** Whether waiting for the next spawn feels right, or whether it should change at once when nobody is near.

## 17. Less work for matches that never stop

**Before.** Since matches run all the time (15), a phone in the menu posed every fighter of a fight it could not see, and whoever sat there heard the alarm and the wind of every arena event. On the server, bots asked about two hundred times a second whether there is ground somewhere, with two rays each time.

**Now.** In the menu nobody far away is animated, and events are neither heard nor seen. Bots use one ray, and the second only while something is about to fall. They decide exactly as before: a test compares both answers all over the islands.

Measured in the imitated engine, where only the comparison counts: animation in the menu 2.77 ms a frame before, 0.03 now; bots on the server 3.2 ms a step before, 2.0 now.

**Where.** `interval` in `AnimationController`, `ArenaService.isSafe`, `wind` in `AudioController`, `weather` in `EffectsController`, `stepStreaks` in `ArenaController`. Tests: new part `perf menu`, `integration arena`.

**To judge in Studio.** MicroProfiler on a phone, in the menu during a match.

## 18. No waiting for bots

**Before.** Whoever pressed Play in the last 45 seconds of a match waited for its end, even if only bots were in it.

**Now.** Then it ends within ten seconds. With a real player in it nothing changes: their match is never cut short.

**Where.** `over` in `MatchService`, `GameConfig.Match.HurryUp`. Tests: `integration nonstop`.
