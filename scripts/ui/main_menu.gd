extends Node3D
## Main menu (scenes/main_menu.tscn): four buttons in a vertical list; pressing one draws a connector line to the
## entries it gives access to (Multi Player -> Join / Host, ...). The big spinning ship on the right is the last
## loaded ship. This script only drives the scene; every control lives in the scene tree.

const MAIN := ["Multi Player", "Single Player", "Creation", "Other"]
const TREE := {
	"Multi Player": ["Join", "Host"],
	"Single Player": ["Campaign", "Freematch", "Tutorial", "Sandbox"],
	"Creation": ["Ship creation", "Module creation", "Download creation"],
	"Other": ["Options", "Credits", "Quit"],
}
const BTN_X := 70.0
const BTN_W := 270.0
const BTN_H := 68.0
const OPT_X := 480.0
const OPT_W := 250.0
const OPT_H := 58.0

const OPTION_BUTTON_SCENE := preload("res://scenes/ui/menu/menu_option_button.tscn")
const INFO_LABEL_SCENE := preload("res://scenes/ui/menu/menu_info.tscn")
const SANDBOX_FORM_SCENE := preload("res://scenes/ui/menu/sandbox_form.tscn")
const FREEMATCH_FORM_SCENE := preload("res://scenes/ui/menu/freematch_form.tscn")
const OPTIONS_FORM_SCENE := preload("res://scenes/ui/menu/options_form.tscn")

var active := ""
var opt_nodes: Array = []

@onready var lines: LineTree = %Lines
@onready var main_btns: Array = %MainButtons.get_children()
@onready var options_root: Control = %Options
@onready var detail: ConsolePanel = %DetailPanel
@onready var big_preview: HullPreview = %HullPreview


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for i in range(main_btns.size()):
		var entry_name: String = MAIN[i]
		(main_btns[i] as Button).pressed.connect(func(): _open(entry_name))
	big_preview.setup(ShipLibrary.last_ship_bp())
	(main_btns[1] as Button).button_pressed = true
	_open("Single Player")


func _clear_options() -> void:
	for node in opt_nodes:
		(node as Node).queue_free()
	opt_nodes.clear()


func _open(entry: String) -> void:
	active = entry
	_clear_options()
	detail.visible = false
	var opts: Array = TREE[entry]
	var idx := MAIN.find(entry)
	var by := 215.0 + idx * 135.0 + BTN_H * 0.5
	var n := opts.size()
	var spacing := 112.0
	var start := clampf(by - float(n - 1) * spacing * 0.5, 160.0, 780.0 - float(n - 1) * spacing)
	var spine_x := BTN_X + BTN_W + 55.0
	var speed := 900.0         # px/s the spine grows at
	var stub_time := 0.2
	var branch_time := 0.2
	# 1) stub from the pressed button to the spine position
	var segs: Array = [[Vector2(BTN_X + BTN_W, by), Vector2(spine_x, by), 0.0, stub_time]]
	var ymin := by
	var ymax := by
	for i in range(n):
		var oy0 := start + float(i) * spacing
		ymin = minf(ymin, oy0)
		ymax = maxf(ymax, oy0)
	# 2) the spine spreads from the first bar, up and down at the same time
	if ymin < by:
		segs.append([Vector2(spine_x, by), Vector2(spine_x, ymin), stub_time, (by - ymin) / speed])
	if ymax > by:
		segs.append([Vector2(spine_x, by), Vector2(spine_x, ymax), stub_time, (ymax - by) / speed])
	var total := stub_time
	# 3) each branch leaves the spine as soon as the spine reaches its height
	for i in range(n):
		var oy := start + float(i) * spacing
		var delay := stub_time + absf(oy - by) / speed
		segs.append([Vector2(spine_x, oy), Vector2(OPT_X, oy), delay, branch_time])
		total = maxf(total, delay + branch_time)
		var option_name: String = opts[i]
		var b: Button = OPTION_BUTTON_SCENE.instantiate()
		b.text = option_name
		options_root.add_child(b)
		b.position = Vector2(OPT_X, oy - OPT_H * 0.5)
		b.size = Vector2(OPT_W, OPT_H)
		b.modulate.a = 0.0
		b.pressed.connect(func(): _on_option(entry, option_name))
		opt_nodes.append(b)
		var tw := b.create_tween()
		tw.tween_interval(delay + branch_time * 0.7)
		tw.tween_property(b, "modulate:a", 1.0, 0.2)
	lines.segs = segs
	lines.t = 0.0
	lines.queue_redraw()
	var tl := lines.create_tween()
	tl.tween_method(func(v: float): lines.t = v; lines.queue_redraw(), 0.0, total, total)


# ------------------------------------------------------------------ option actions
## Shows the detail panel under `title` (emptied), with `text` as its first line; returns the panel's body.
func _info(title: String, text: String) -> VBoxContainer:
	detail.title = title.to_upper()
	detail.queue_redraw()
	for c in detail.body.get_children():
		c.queue_free()
	detail.visible = true
	if text != "":
		var info: Label = INFO_LABEL_SCENE.instantiate()
		info.text = text
		detail.body.add_child(info)
	return detail.body


func _on_option(_main: String, opt: String) -> void:
	match opt:
		"Join", "Host":
			_info(opt, "Peer-to-peer lobbies (host / join, GameLobby, voice-to-text chat) are roadmap step 4 and are not in this prototype.")
		"Campaign":
			_info(opt, "The campaign is not available.")
		"Freematch":
			_freematch_cfg()
		"Tutorial":
			_sandbox_cfg(true)
		"Sandbox":
			_sandbox_cfg(false)
		"Ship creation":
			Game.editing_bp = {}
			Game.goto_scene(Game.SHIP_EDITOR)
		"Module creation", "Download creation":
			_info(opt, "Not in this prototype (community modules / downloads come later).\nShips are JSON files in:\n%s" % ProjectSettings.globalize_path(ShipLibrary.USER_SHIPS))
		"Options":
			_options()
		"Credits":
			_info(opt, "Design: Forge Thy Doctrine GDD (docs/).\nPrototype built with Godot 4.4 and AI assistance.")
		"Quit":
			get_tree().quit()


func _sandbox_cfg(tut: bool) -> void:
	var body := _info("Tutorial" if tut else "Sandbox - test range", "")
	var form: SandboxForm = SANDBOX_FORM_SCENE.instantiate()
	body.add_child(form)
	form.configure(tut)


func _freematch_cfg() -> void:
	var body := _info("Freematch", "")
	var form: FreematchForm = FREEMATCH_FORM_SCENE.instantiate()
	body.add_child(form)
	form.configure()


func _options() -> void:
	_info("Options", "").add_child(OPTIONS_FORM_SCENE.instantiate())
