class_name HudLog
extends Node
## The round log panel: objectives text / message log, and the scoreboard of ship names (top right).

var _tick := 0
@onready var score_label: Label = %ScoreLabel
@onready var log_box: RichTextLabel = %LogBox


func _ready() -> void:
	%ObjectivesTab.pressed.connect(_show_log.bind(false))
	%LogTab.pressed.connect(_show_log.bind(true))


func _show_log(on: bool) -> void:
	log_box.visible = on
	score_label.visible = not on


func add(t: String) -> void:
	log_box.append_text(t + "\n")


func refresh(hud: Hud) -> void:
	score_label.text = _objective_text(hud.arena)
	_tick += 1
	if _tick % 2 == 0:
		_refresh_scoreboard(hud.ship)


func _objective_text(arena) -> String:
	var t := ""
	if arena.mode == "freematch":
		match arena.ruleset:
			"elim":
				t = "TEAM ELIMINATION\nOne life each. Be the last\nteam standing.\n\n"
			"dm":
				t = "DEATHMATCH\nEveryone is an enemy.\nFirst to %d kills wins.\n\n" % arena.kill_limit
			_:
				t = "TEAM DEATHMATCH\nUnlimited respawns. First\nteam to %d kills wins.\n\n" % arena.kill_limit
	else:
		t = "TEST RANGE\nNo objectives. Spawn dummies,\nfly, and fire at your own hull.\n\n"
	return t + arena.score_text()


func _refresh_scoreboard(player: Ship) -> void:
	var t := "[color=#f26b14][b]NAME[/b][/color]\n"
	for s in get_tree().get_nodes_in_group("ships"):
		var o := s as Ship
		var col := "#ffd070" if o == player else ("#40f266" if o.team == player.team else "#ff4a30")
		t += "[color=%s]%s[/color]\n" % [col, o.name]
	for s in get_tree().get_nodes_in_group("wrecks"):
		t += "[color=#666060][s]%s[/s][/color]\n" % (s as Ship).name
	(%ScoreBox as RichTextLabel).text = t
