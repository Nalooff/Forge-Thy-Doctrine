class_name ConsolePanel
extends Control
## The HUD's iron console frame. It is made of nodes, so it is visible and editable in the scene editor:
## Plate (the iron frame, a theme 9-slice) > Margin > Column > Header (title + lamps) / Tabs / Screen > Body.
## Put the content under "Body" (a VBoxContainer): it grows with the panel. The look lives in assets/ui/hud_theme.tres
## (types ConsolePlate, ConsoleScreen, ConsoleTab), baked by tools/bake_themes.gd from the PNGs of assets/ui/hud/.
## Scene: scenes/ui/widgets/console_panel.tscn

signal tab_changed(index: int)
@export var title := "":
	set(value):
		title = value
		if is_node_ready():
			title_label.text = value
@export var title_size := 15:
	set(value):
		title_size = value
		if is_node_ready():
			title_label.add_theme_font_size_override("font_size", value)
@export var draggable := false   # the title bar can be dragged (the HUD sub panel)
@export var drag_margin_left := 0.0   # room kept free on the left (for a tab that slides out of this panel)
var tab_active := 0
@onready var body: VBoxContainer = %Body
@onready var title_label: Label = %Title
@onready var header: Control = %Header
@onready var tab_row: HBoxContainer = %Tabs
var _tab_group := ButtonGroup.new()
var _dragging := false
var _drag_grab := Vector2.ZERO


func _ready() -> void:
	title_label.text = title
	title_label.add_theme_font_size_override("font_size", title_size)


## One tab per name, in a row between the title bar and the screen (empty list: no tab row).
func set_tabs(names: Array) -> void:
	for old in tab_row.get_children():
		old.queue_free()
	for i in names.size():
		var tab := Button.new()
		tab.theme_type_variation = &"ConsoleTab"
		tab.text = String(names[i])
		tab.toggle_mode = true
		tab.button_group = _tab_group
		tab.button_pressed = i == tab_active
		tab.focus_mode = Control.FOCUS_NONE
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.pressed.connect(_on_tab_pressed.bind(i))
		tab_row.add_child(tab)
	tab_row.visible = not names.is_empty()


func _on_tab_pressed(index: int) -> void:
	tab_active = index
	tab_changed.emit(index)


func _gui_input(event: InputEvent) -> void:
	if not draggable:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and header.get_rect().has_point(event.position + Vector2(0, 4)):
			_dragging = true
			_drag_grab = event.position
			accept_event()
		elif not event.pressed:
			_dragging = false
	elif event is InputEventMouseMotion and _dragging:
		_move_to(get_parent_control().get_local_mouse_position() - _drag_grab)
		accept_event()


## Drags the panel: switches it to top-left anchors (so it keeps its place) and clamps it into the viewport.
func _move_to(top_left: Vector2) -> void:
	var parent_size := get_parent_control().size
	var rect_size := size
	top_left = top_left.clamp(Vector2(drag_margin_left, 0.0), (parent_size - rect_size).max(Vector2(drag_margin_left, 0.0)))
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 0.0
	anchor_bottom = 0.0
	offset_left = top_left.x
	offset_top = top_left.y
	offset_right = top_left.x + rect_size.x
	offset_bottom = top_left.y + rect_size.y
