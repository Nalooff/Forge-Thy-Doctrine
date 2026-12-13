class_name UiStyle
extends RefCounted
## Shared look of the game: black iron, ember orange, dark red borders (same as the main menu).
## Fonts: Cinzel (display, dramatic capitals) and Barlow Condensed (body text).

const MENU_RED := Color(0.62, 0.06, 0.1)
const PANEL_BG := Color(0.05, 0.034, 0.034, 0.94)

static var _cache := {}


static func display_font(weight := 700) -> Font:
	var key := "display%d" % weight
	if _cache.has(key):
		return _cache[key]
	var base = load("res://assets/fonts/Cinzel-Variable.ttf")
	var out: Font = ThemeDB.fallback_font
	if base != null:
		var fv := FontVariation.new()
		fv.base_font = base
		fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("weight"): weight}
		out = fv
	_cache[key] = out
	return out


static func body_font() -> Font:
	if _cache.has("body"):
		return _cache["body"]
	var base = load("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
	var out: Font = base if base != null else ThemeDB.fallback_font
	_cache["body"] = out
	return out


static func box(bg: Color, border: Color, width := 2, margin := 6.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(2)
	sb.shadow_color = Color(0, 0, 0, 0.8)
	sb.shadow_size = 3
	sb.content_margin_left = margin
	sb.content_margin_right = margin
	sb.content_margin_top = margin * 0.7
	sb.content_margin_bottom = margin * 0.7
	return sb


static func panel() -> StyleBoxFlat:
	return box(PANEL_BG, MENU_RED, 3, 9.0)
