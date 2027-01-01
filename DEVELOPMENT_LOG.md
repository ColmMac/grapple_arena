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
