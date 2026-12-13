class_name OptionsForm
extends VBoxContainer
## The Options page: edits the Settings autoload directly (it saves itself).


func _ready() -> void:
	var assist: CheckButton = %AssistCheck
	assist.button_pressed = Settings.assist
	assist.toggled.connect(func(on: bool): Settings.assist = on)
	var shake: CheckButton = %ShakeCheck
	shake.button_pressed = Settings.shake
	shake.toggled.connect(func(on: bool): Settings.shake = on)
	var sensitivity: HSlider = %SensitivitySlider
	sensitivity.value = Settings.mouse_sens
	sensitivity.value_changed.connect(func(v: float): Settings.mouse_sens = v)
