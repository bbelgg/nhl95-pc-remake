extends RefCounted
## What a setting is called and what it does, the same words in Options, the pause menu's Game
## settings and Team settings, and the league's settings. The ids are the row names of
## FrontMenu.setting_specs() and team_entries(): code finds a row by its id, only the pages show
## these texts. Names and values are in sentence case; who plays without a controller is
## "Computer", the second team is "Away".
##
##   const SettingText := preload("res://frontend/SettingText.gd")

## id: [name, help]
const ABOUT := {
	"Period Length": ["Period length", "Minutes in a period."],
	"Penalties": ["Penalties", "Whether the referee calls penalties."],
	"Offsides": ["Offsides", "The puck must cross the blue line before the attackers do."],
	"Two Line Pass": ["Two line pass", "Whether a pass over two lines stops the play."],
	"Line Changes": ["Line changes", "Off: nobody changes. On: you change the lines yourself. Auto: the game changes them for you."],
	"Injuries": ["Injuries", "How often players get hurt."],
	"Speed": ["Skating speed", "How fast everybody skates."],
	"Shot Power": ["Shot power", "How hard the shots are."],
	"Pass Speed": ["Pass speed", "How fast the passes travel."],
	"Over Glass Shots": ["Shots over the glass", "Whether the puck can leave the rink."],
	"Goalie Envelope": ["Goalie coverage", "How much of the net the goalie covers. How to play under Extras tells more."],
	"Goalie Rebounds": ["Goalie rebounds", "Custom shows the percentages here. Random picks them for each match; Random ? also keeps them secret."],
	"Blue Line": ["Danger from the blue line", "How likely a shot from far away becomes a dangerous one."],
	"Goal Crease": ["Danger from the crease", "How likely a shot from close range becomes a dangerous one."],
	"Traffic Bonus Per Plr": ["Traffic bonus per player", "Added for each player between the shooter and the goal."],
	"Shot Accuracy Bonus": ["Shot accuracy bonus", "Added for an accurate shooter."],
	"Shot Velocity Bonus": ["Shot velocity bonus", "Added for a hard shot."],
	"Goalie Skill Rebound Bonus": ["Goalie skill", "Taken away when the goalie is good."],
	"Cornerward Rbd": ["Rebounds to the corner", "The share of dangerous shots that bounce to the corner."],
	"Rinkward Rbd": ["Rebounds to centre ice", "The share of dangerous shots that bounce back up the ice."],
	"Goalward Rbd": ["Rebounds to the goal", "What is left of the other two. These nearly always go in."],
	"Camera": ["Camera", "How close the camera follows the play."],
	"Music": ["Music", "Music in the menus and the arena."],
	"Sound": ["Sound effects", "Sticks, boards, skates and the crowd."],
	"Digitized Speech": ["Announcer", "The announcer's voice."],
	"Set": ["Roster set", "The league and season the team comes from."],
	"Team": ["Team", "Which team plays on this side."],
	"Jersey": ["Jersey", "The jersey the team wears. Either team can wear its home or its away jersey."],
	"Controller": ["Controller", "Who plays this team: a person with that controller, or the computer."],
	"Cursor": ["Cursor", "The label under the players: a name or a number, for your player or for all."],
	"Position Lock": ["Position lock", "Free: you switch to the player nearest the puck. Otherwise you stay in one position."],
	"Player": ["Locked player", "Who you play as when the position lock is Player."],
	"Goalie": ["Goalie", "Manual: you steer the goalie yourself."],
	"Skaters": ["Skaters", "How many skaters the team has on the ice."],
	"Drop Pass": ["Drop pass", "On: let go of the pass button with up or down held to leave the puck behind for a teammate."],
	"Pass Hesitation": ["Pass hesitation", "On: the pass winds up while you hold the button and goes when you let go."],
	"Shot Hesitation": ["Shot hesitation", "On: the shot winds up while you hold the button and goes when you let go."],
	"Edit Lines": ["Edit lines", "Choose who plays on which line."],
}

static func name_of(id: String) -> String:
	return ABOUT[id][0] if ABOUT.has(id) else id

static func help_of(id: String) -> String:
	return ABOUT[id][1] if ABOUT.has(id) else ""

## a value as the pages show it: "Fixed Width Far" is "Fixed width far", "number&position (all)"
## "Number and position (all)". Names (a team, a player, a controller, a roster set) stay as they are
static func value_of(id: String, value: String) -> String:
	if id == "Controller":
		return "Computer" if value == "CPU" else value
	if id in ["Set", "Team", "Player"]:
		return value
	var words := value.replace("&", " and ").split(" ")
	for i in words.size():
		if i > 0 and words[i].length() > 1 and words[i] != words[i].to_upper():
			words[i] = words[i].to_lower()
	var out := " ".join(words)
	return out.left(1).to_upper() + out.substr(1)
