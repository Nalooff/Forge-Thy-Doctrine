extends CanvasLayer
## Autoload scene "SceneFader" (scenes/autoload/scene_fader.tscn): a black curtain that fades out, swaps the
## scene and fades in again. Everything that changes scene goes through Game.goto_scene -> here.

const FADE_TIME := 0.18

@onready var curtain: ColorRect = %Curtain

var busy := false


func change_scene(path: String) -> void:
	if busy:
		return
	busy = true
	curtain.mouse_filter = Control.MOUSE_FILTER_STOP
	var fade_out := create_tween()
	fade_out.tween_property(curtain, "color:a", 1.0, FADE_TIME)
	await fade_out.finished
	get_tree().change_scene_to_file(path)
	await get_tree().process_frame
	await get_tree().process_frame
	var fade_in := create_tween()
	fade_in.tween_property(curtain, "color:a", 0.0, FADE_TIME)
	await fade_in.finished
	curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	busy = false
