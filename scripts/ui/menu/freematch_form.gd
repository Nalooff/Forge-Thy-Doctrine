class_name FreematchForm
extends VBoxContainer
## Freematch setup: ship, map, rules, bot counts and kill limit.

const RULESETS := ["tdm", "elim", "dm"]

@onready var ship_option: ShipOption = %ShipOption
@onready var map_picker: MapPicker = %MapPicker
@onready var rule_option: OptionButton = %RuleOption
@onready var allies: SpinBox = %AllySpin
@onready var enemies: SpinBox = %EnemySpin
@onready var kills: SpinBox = %KillsSpin


func configure() -> void:
	map_picker.setup(MapDefs.DEFAULT_ID)
	%StartButton.pressed.connect(_start)


func _start() -> void:
	var entry := ship_option.choose()
	Game.session = {"mode": "freematch", "ship": entry["bp"], "return_scene": Game.MAIN_MENU, "ruleset": RULESETS[rule_option.selected],
		"bots_ally": int(allies.value), "bots_enemy": int(enemies.value), "kill_limit": int(kills.value), "map": map_picker.selected_id()}
	Game.goto_scene(Game.ARENA)
