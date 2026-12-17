extends Node
## Developer tool: regenerates the theme resources the game loads (assets/ui/*.tres).
##   godot --headless --path . res://tools/bake_themes.tscn
## Edit the look here (or open the .tres in the editor), bake, commit the .tres files.


func _ready() -> void:
	print("hud_theme: ", ResourceSaver.save(hud_theme(), "res://assets/ui/hud_theme.tres"))
	print("editor_theme: ", ResourceSaver.save(editor_theme(), "res://assets/ui/editor_theme.tres"))
	print("menu_theme: ", ResourceSaver.save(menu_theme(), "res://assets/ui/menu_theme.tres"))
	get_tree().quit()


static func hud_theme() -> Theme:
	var t := Theme.new()
	t.default_font = UiStyle.body_font()
	t.default_font_size = 15
	for cls in ["Label", "Button", "CheckButton", "OptionButton", "RichTextLabel"]:
		t.set_color("font_color", cls, Hud.AMBER)
		t.set_color("font_outline_color", cls, Color(0, 0, 0, 0.95))
		# buttons sit on solid fills: an outline only smears their (dark on orange) pressed text
		t.set_constant("outline_size", cls, 0 if cls in ["Button", "CheckButton", "OptionButton"] else 2)
	t.set_color("default_color", "RichTextLabel", Hud.AMBER)
	t.set_color("font_outline_color", "RichTextLabel", Color(0, 0, 0, 0.95))
	t.set_constant("outline_size", "RichTextLabel", 2)
	t.set_color("font_hover_color", "Button", Hud.EMBER)
	t.set_color("font_pressed_color", "Button", Color(0.06, 0.02, 0.01))
	t.set_color("font_focus_color", "Button", Hud.AMBER)
	for st in [["normal", Color(0.1, 0.055, 0.045)], ["hover", Color(0.3, 0.13, 0.05)], ["pressed", Hud.ORANGE], ["disabled", Color(0.06, 0.05, 0.05)]]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = st[1]
		sb.border_color = Hud.ORANGE_DIM if st[0] != "pressed" else Hud.EMBER
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(1)
		sb.content_margin_left = 5
		sb.content_margin_right = 5
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		sb.shadow_color = Color(0, 0, 0, 0.8)
		sb.shadow_size = 1
		t.set_stylebox(st[0], "Button", sb)
		t.set_stylebox(st[0], "OptionButton", sb)
	for st2 in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
		var cb := StyleBoxFlat.new()
		cb.bg_color = Color(0, 0, 0, 0)
		cb.content_margin_left = 2
		cb.content_margin_right = 2
		t.set_stylebox(st2, "CheckButton", cb)
	for ck in ["font_pressed_color", "font_hover_color", "font_hover_pressed_color", "font_focus_color"]:
		t.set_color(ck, "CheckButton", Hud.EMBER)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.025, 0.02)
	bg.set_border_width_all(1)
	bg.border_color = Color(0, 0, 0)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Hud.ORANGE
	t.set_stylebox("background", "ProgressBar", bg)
	t.set_stylebox("fill", "ProgressBar", fill)
	_console_types(t)
	return t


## The console chrome: textures of assets/ui/hud/ (made by tools/make_hud_textures.py) as 9-slice boxes.
static func _console_types(t: Theme) -> void:
	t.set_type_variation("ConsolePlate", "Panel")
	t.set_stylebox("panel", "ConsolePlate", _slice("console_plate", [14, 31, 14, 18], [0, 0, 0, 0]))
	t.set_type_variation("ConsoleScreen", "PanelContainer")
	t.set_stylebox("panel", "ConsoleScreen", _slice("console_screen", [10, 10, 10, 10], [6, 4, 6, 4]))
	t.set_type_variation("ConsoleTab", "Button")
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		var tex := "tab_normal"
		if st == "hover":
			tex = "tab_hover"
		elif st in ["pressed", "hover_pressed"]:
			tex = "tab_active"
		if st == "focus":
			t.set_stylebox(st, "ConsoleTab", StyleBoxEmpty.new())
		else:
			t.set_stylebox(st, "ConsoleTab", _slice(tex, [7, 2, 7, 2], [6, 3, 6, 3]))
	t.set_color("font_pressed_color", "ConsoleTab", Color(0.06, 0.02, 0.01))
	t.set_color("font_hover_pressed_color", "ConsoleTab", Color(0.06, 0.02, 0.01))
	t.set_font_size("font_size", "ConsoleTab", 12)
	t.set_type_variation("ConsoleTitle", "Label")
	t.set_font("font", "ConsoleTitle", UiStyle.display_font())
	t.set_constant("outline_size", "ConsoleTitle", 3)


## margins = [left, top, right, bottom] of the 9-slice, content = the inner padding.
static func _slice(tex_name: String, margins: Array, content: Array) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = load("res://assets/ui/hud/%s.png" % tex_name)
	sb.texture_margin_left = margins[0]
	sb.texture_margin_top = margins[1]
	sb.texture_margin_right = margins[2]
	sb.texture_margin_bottom = margins[3]
	sb.content_margin_left = content[0]
	sb.content_margin_top = content[1]
	sb.content_margin_right = content[2]
	sb.content_margin_bottom = content[3]
	return sb


static func _toggle_icon(on: bool) -> ImageTexture:
	var w := 40
	var h := 20
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var r := h * 0.5
	var knob := Vector2(w - r if on else r, r)
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5)
			var seg := Vector2(clampf(p.x, r, w - r), r)
			var d := p.distance_to(seg)
			if d > r - 0.5:
				continue
			var col := Color(0.62, 0.27, 0.07) if on else Color(0.09, 0.05, 0.045)
			if d > r - 2.5:
				col = Hud.EMBER if on else UiStyle.MENU_RED
			if p.distance_to(knob) <= r - 4.0:
				col = Color(0.06, 0.02, 0.01) if on else Hud.ORANGE_DIM
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


static func editor_theme() -> Theme:
	var t := hud_theme()
	var body := UiStyle.body_font()
	var disp := UiStyle.display_font(700)
	t.default_font = body
	t.default_font_size = 17
	for cls in ["Label", "CheckButton", "LineEdit", "SpinBox", "ItemList", "PopupMenu", "RichTextLabel", "TooltipLabel"]:
		t.set_font("font", cls, body)
		t.set_font_size("font_size", cls, 17)
	for cls in ["Button", "OptionButton", "MenuButton"]:
		t.set_font("font", cls, disp)
		t.set_font_size("font_size", cls, 15)
		t.set_color("font_color", cls, Hud.EMBER)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, Color(0.06, 0.02, 0.01))
		t.set_color("font_hover_pressed_color", cls, Color(0.06, 0.02, 0.01))
		t.set_color("font_disabled_color", cls, Color(0.4, 0.3, 0.25))
		t.set_color("font_outline_color", cls, Color(0, 0, 0, 0.9))
		t.set_constant("outline_size", cls, 3)
		t.set_stylebox("normal", cls, UiStyle.box(Color(0.07, 0.05, 0.05, 0.92), UiStyle.MENU_RED, 3, 8.0))
		t.set_stylebox("hover", cls, UiStyle.box(Color(0.2, 0.09, 0.05, 0.95), Hud.EMBER, 3, 8.0))
		t.set_stylebox("pressed", cls, UiStyle.box(Hud.ORANGE, Color(0, 0, 0), 3, 8.0))
		t.set_stylebox("hover_pressed", cls, UiStyle.box(Hud.ORANGE, Color(0, 0, 0), 3, 8.0))
		t.set_stylebox("disabled", cls, UiStyle.box(Color(0.05, 0.04, 0.04, 0.85), Color(0.2, 0.08, 0.08), 3, 8.0))
	t.set_font("bold_font", "RichTextLabel", disp)
	t.set_font("normal_font", "RichTextLabel", body)
	t.set_font_size("normal_font_size", "RichTextLabel", 17)
	t.set_font_size("bold_font_size", "RichTextLabel", 17)
	for cls2 in ["CheckButton"]:
		for st in ["checked", "checked_mirrored"]:
			t.set_icon(st, cls2, _toggle_icon(true))
		for st2 in ["unchecked", "unchecked_mirrored"]:
			t.set_icon(st2, cls2, _toggle_icon(false))
		for st3 in ["checked_disabled", "checked_disabled_mirrored"]:
			t.set_icon(st3, cls2, _toggle_icon(true))
		for st4 in ["unchecked_disabled", "unchecked_disabled_mirrored"]:
			t.set_icon(st4, cls2, _toggle_icon(false))
		t.set_color("font_color", cls2, Hud.AMBER)
	# text fields
	t.set_stylebox("normal", "LineEdit", UiStyle.box(Color(0.03, 0.02, 0.02, 0.95), Hud.ORANGE_DIM, 2, 6.0))
	t.set_stylebox("focus", "LineEdit", UiStyle.box(Color(0.06, 0.035, 0.03, 0.95), Hud.ORANGE, 2, 6.0))
	t.set_stylebox("read_only", "LineEdit", UiStyle.box(Color(0.03, 0.02, 0.02, 0.95), UiStyle.MENU_RED, 2, 6.0))
	t.set_color("font_color", "LineEdit", Hud.EMBER)
	t.set_color("caret_color", "LineEdit", Hud.ORANGE)
	t.set_color("selection_color", "LineEdit", Color(0.95, 0.42, 0.08, 0.45))
	# lists and popup menus
	t.set_stylebox("panel", "ItemList", UiStyle.box(Color(0.03, 0.02, 0.02, 0.95), UiStyle.MENU_RED, 2, 4.0))
	for st5 in ["selected", "selected_focus"]:
		t.set_stylebox(st5, "ItemList", UiStyle.box(Hud.ORANGE_DIM, Hud.ORANGE, 1, 2.0))
	t.set_stylebox("hovered", "ItemList", UiStyle.box(Color(0.2, 0.09, 0.05, 0.9), UiStyle.MENU_RED, 1, 2.0))
	t.set_stylebox("focus", "ItemList", StyleBoxEmpty.new())
	t.set_color("font_color", "ItemList", Hud.AMBER)
	t.set_color("font_hovered_color", "ItemList", Color.WHITE)
	t.set_color("font_selected_color", "ItemList", Color.WHITE)
	t.set_stylebox("panel", "PopupMenu", UiStyle.box(Color(0.04, 0.03, 0.03, 0.98), UiStyle.MENU_RED, 3, 6.0))
	t.set_stylebox("hover", "PopupMenu", UiStyle.box(Hud.ORANGE_DIM, Hud.ORANGE, 1, 3.0))
	t.set_color("font_color", "PopupMenu", Hud.AMBER)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_font("font", "PopupMenu", disp)
	t.set_font_size("font_size", "PopupMenu", 15)
	t.set_type_variation("EditorPanel", "PanelContainer")
	t.set_stylebox("panel", "EditorPanel", UiStyle.panel())
	t.set_stylebox("panel", "TooltipPanel", UiStyle.box(Color(0.04, 0.03, 0.03, 0.98), Hud.ORANGE_DIM, 2, 6.0))
	# sliders, scroll bars, separators
	t.set_stylebox("slider", "HSlider", UiStyle.box(Color(0.03, 0.02, 0.02), UiStyle.MENU_RED, 1, 2.0))
	var gf := StyleBoxFlat.new()
	gf.bg_color = Hud.ORANGE
	gf.set_corner_radius_all(2)
	gf.content_margin_top = 3
	gf.content_margin_bottom = 3
	t.set_stylebox("grabber_area", "HSlider", gf)
	var gh := gf.duplicate()
	gh.bg_color = Hud.EMBER
	t.set_stylebox("grabber_area_highlight", "HSlider", gh)
	for bar in ["VScrollBar", "HScrollBar"]:
		var sbg := StyleBoxFlat.new()
		sbg.bg_color = Color(0.03, 0.02, 0.02)
		t.set_stylebox("scroll", bar, sbg)
		var g1 := StyleBoxFlat.new()
		g1.bg_color = Hud.ORANGE_DIM
		g1.set_corner_radius_all(2)
		t.set_stylebox("grabber", bar, g1)
		var g2 := g1.duplicate()
		g2.bg_color = Hud.ORANGE
		t.set_stylebox("grabber_highlight", bar, g2)
		t.set_stylebox("grabber_pressed", bar, g2)
	for sep in ["HSeparator", "VSeparator"]:
		var ln := StyleBoxLine.new()
		ln.color = UiStyle.MENU_RED
		ln.thickness = 2
		ln.vertical = (sep == "VSeparator")
		t.set_stylebox("separator", sep, ln)
	return t


## The HUD theme plus the main menu's type variations: MenuTitle / MenuSubtitle (Label) and
## MenuMainButton / MenuOptionButton (Button). Use them through a node's `theme_type_variation`.
static func menu_theme() -> Theme:
	var t := hud_theme()
	t.default_font_size = 20      # the menu is read from further away than the cockpit
	t.set_constant("separation", "VBoxContainer", 12)
	var display := UiStyle.display_font(800)
	for pair in [["MenuTitle", 62, Color(0.96, 0.9, 0.82)], ["MenuSubtitle", 28, Hud.ORANGE]]:
		t.set_type_variation(pair[0], "Label")
		t.set_font("font", pair[0], display)
		t.set_font_size("font_size", pair[0], pair[1])
		t.set_color("font_color", pair[0], pair[2])
		t.set_color("font_outline_color", pair[0], Color(0, 0, 0))
		t.set_constant("outline_size", pair[0], 8)
	for variant in [["MenuMainButton", 22, Color(0.02, 0.02, 0.02)], ["MenuOptionButton", 18, UiStyle.MENU_RED]]:
		var type_name: String = variant[0]
		t.set_type_variation(type_name, "Button")
		t.set_font("font", type_name, display)
		t.set_font_size("font_size", type_name, variant[1])
		t.set_color("font_color", type_name, Hud.EMBER)
		t.set_color("font_hover_color", type_name, Color.WHITE)
		t.set_color("font_pressed_color", type_name, Color(0.06, 0.02, 0.01))
		t.set_stylebox("normal", type_name, _menu_box(Color(0.07, 0.05, 0.05, 0.92), variant[2]))
		t.set_stylebox("hover", type_name, _menu_box(Color(0.2, 0.09, 0.05, 0.95), Hud.EMBER))
		t.set_stylebox("pressed", type_name, _menu_box(Hud.ORANGE, Color(0, 0, 0)))
		t.set_stylebox("hover_pressed", type_name, _menu_box(Hud.ORANGE, Color(0, 0, 0)))
	return t


static func _menu_box(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(2)
	sb.shadow_color = Color(0, 0, 0, 0.8)
	sb.shadow_size = 3
	return sb
