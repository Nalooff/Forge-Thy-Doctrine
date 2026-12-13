class_name ModuleRow
extends HBoxContainer
## One line of the HUD's module list: name, health bar, power / state text. Scene: scenes/ui/widgets/module_row.tscn

@onready var name_label: Label = %NameLabel
@onready var bar: ProgressBar = %HealthBar
@onready var power_label: Label = %PowerLabel
