class_name ModuleRow
extends HBoxContainer
## One line of the HUD's module list: name, health bar, power / state text. Scene: scenes/ui/widgets/module_row.tscn

@onready var name_label: Label = %NameLabel
@onready var bar: ProgressBar = %HealthBar
@onready var power_label: Label = %PowerLabel


## The expanded Modules panel gives the columns more room.
func set_expanded(on: bool) -> void:
	name_label.custom_minimum_size.x = 170.0 if on else 150.0
	bar.custom_minimum_size.x = 125.0 if on else 80.0
	power_label.custom_minimum_size.x = 70.0 if on else 54.0
