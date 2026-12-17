class_name SegBar
extends VBoxContainer
## Vertical segmented gauge (hull, power, thrust, weapons, heat). Scene: scenes/ui/widgets/seg_bar.tscn
## (12 TextureRect cells + a caption). It stretches with whatever container it sits in; set `value` (0..1).

@export var label := "":
	set(v):
		label = v
		if is_node_ready():
			caption.text = v
@export var col := Hud.ORANGE:
	set(v):
		col = v
		_refresh()
@export var warn := false:
	set(v):
		warn = v
		_refresh()
var value := 0.0:
	set(v):
		if is_equal_approx(v, value):
			return
		value = v
		_refresh()
@onready var cells_box: Control = %Cells
@onready var caption: Label = %Caption
const LIT := preload("res://assets/ui/hud/seg_lit.png")
const DIM := preload("res://assets/ui/hud/seg_dim.png")


func _ready() -> void:
	caption.text = label
	_refresh()


func _refresh() -> void:
	if not is_node_ready():
		return
	var lit_col := col
	if warn:
		lit_col = Hud.RED if value < 0.25 else (Hud.AMBER if value < 0.5 else col)
	var n := cells_box.get_child_count()
	for i in n:
		var cell := cells_box.get_child(n - 1 - i) as TextureRect   # the first child is the top cell
		var lit := float(i) / float(n) < value - 0.001
		cell.texture = LIT if lit else DIM
		cell.modulate = lit_col if lit else Color.WHITE
