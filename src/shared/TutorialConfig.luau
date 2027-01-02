--!strict
--[[
	The first match of a new player: alone against a few tame bots, one thing to learn after the other. The words are here; what
	counts as done is in client/UI/Tutorial, when the match ends in server/Services/TutorialService.
	{Key} in a text is shown as a key. The keys must match client/Keys, which puts in the one the player has chosen.
]]
local TutorialConfig = {}

-- Away: bots stand where they are. Still: one comes and lets itself be hit. Easy: one comes and fights, slowly and badly.
export type Lesson = "Away" | "Still" | "Easy"
export type Step = {
	id: string,
	title: string,
	goal: number, -- how often
	bots: Lesson,
	text: { Keyboard: string, Gamepad: string, Touch: string },
}

TutorialConfig.Bots = 3
TutorialConfig.WeaponSelect = 60 -- seconds; there is much to read the first time
TutorialConfig.Duration = 900 -- it ends when the last step is done; this is for somebody who walked away
TutorialConfig.Praise = 1 -- seconds between two steps
TutorialConfig.Skill = { reaction = 0.9, block = 0, aim = 32, aggression = 0.2, rope = 0, save = 0.2 }
TutorialConfig.BotDamage = 0.5 -- of what a blow of theirs normally does
TutorialConfig.BotKnockback = 0.55
-- The player cannot be eliminated, see TutorialService. Health a second, and seconds after a blow before it begins
TutorialConfig.Heal = 15
TutorialConfig.HealAfter = 2

TutorialConfig.Steps = {
	{
		id = "Jump",
		title = "DOUBLE JUMP",
		goal = 1,
		bots = "Away",
		text = {
			Keyboard = "Press {Space} to jump, and {Space} again in the air",
			Gamepad = "Press {A} to jump, and {A} again in the air",
			Touch = "Tap the {Jump} button, and again in the air",
		},
	},
	{
		id = "Dash",
		title = "DASH",
		goal = 1,
		bots = "Away",
		text = {
			Keyboard = "Press {Shift} to dash. Nothing can hit you for a moment",
			Gamepad = "Press {B} to dash. Nothing can hit you for a moment",
			Touch = "Tap the {Dash} button. Nothing can hit you for a moment",
		},
	},
	{
		id = "Hook",
		title = "GRAPPLE",
		goal = 2,
		bots = "Away",
		text = {
			Keyboard = "Look at a crystal or a ledge, hold {E} to fly to it, let go to keep the speed",
			Gamepad = "Look at a crystal or a ledge, hold {LB} to fly to it, let go to keep the speed",
			Touch = "Look at a crystal or ledge, hold the {Hook} button, let go to fly",
		},
	},
	{
		id = "Slide",
		title = "SLIDE",
		goal = 1,
		bots = "Away",
		text = {
			Keyboard = "Hold {C} while you run, or as you land, to keep your speed",
			Gamepad = "Press and hold the {Right stick} while you run, or as you land",
			Touch = "Hold the {Slide} button while you run, or as you land",
		},
	},
	{
		id = "Light",
		title = "ATTACK",
		goal = 1,
		bots = "Still",
		text = {
			Keyboard = "A bot is coming. Hit it with {Left mouse}. You swing the way you move the mouse",
			Gamepad = "A bot is coming. Hit it with {RT}. You swing the way you tilt the right stick",
			Touch = "A bot is coming. Tap to hit it, or swipe to choose the direction",
		},
	},
	{
		id = "Heavy",
		title = "HEAVY ATTACK",
		goal = 1,
		bots = "Still",
		text = {
			Keyboard = "Hold {R} to charge, let go to strike. It sends them flying",
			Gamepad = "Hold {RB} to charge, let go to strike. It sends them flying",
			Touch = "Hold, swipe and let go to strike hard. It sends them flying",
		},
	},
	{
		id = "Special",
		title = "SPECIAL",
		goal = 1,
		bots = "Still",
		text = {
			Keyboard = "Press {Q} for the special move of your weapon",
			Gamepad = "Press {Y} for the special move of your weapon",
			Touch = "Tap the {Special} button for the special move of your weapon",
		},
	},
	{
		id = "Block",
		title = "BLOCK",
		goal = 1,
		bots = "Easy",
		text = {
			Keyboard = "Now it hits back. Face it and hold {Right mouse} to block a blow",
			Gamepad = "Now it hits back. Face it and hold {LT} to block a blow",
			Touch = "Now it hits back. Face it and hold the {Shield} button",
		},
	},
	{
		id = "Win",
		title = "WIN THE FIGHT",
		goal = 1,
		bots = "Easy",
		text = {
			Keyboard = "Take out a bot: empty its health, or knock it off the edge",
			Gamepad = "Take out a bot: empty its health, or knock it off the edge",
			Touch = "Take out a bot: empty its health or knock it off the edge",
		},
	},
} :: { Step }

return TutorialConfig
