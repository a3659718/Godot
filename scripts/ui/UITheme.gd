class_name UITheme
## Builds the shared UI theme in code (dark translucent panels, orange accent).

const ACCENT := Color(1.0, 0.6, 0.18)
const PANEL := Color(0.06, 0.07, 0.1, 0.82)
const TEXT := Color(0.95, 0.95, 0.97)

static var _theme: Theme
static var _font: Font


## Bundled Noto Sans TC subset (Latin + every Chinese string in I18n.gd) so Chinese renders on the web too.
static func font() -> Font:
	if _font == null:
		_font = load("res://assets/fonts/NotoSansTC-Game.ttf")
	return _font


static func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font()
	t.default_font_size = 22
	t.set_stylebox("normal", "Button", _box(Color(0.14, 0.16, 0.22, 0.92), 10, Color(1, 1, 1, 0.12)))
	t.set_stylebox("hover", "Button", _box(Color(0.22, 0.25, 0.33, 0.95), 10, ACCENT))
	t.set_stylebox("pressed", "Button", _box(ACCENT.darkened(0.25), 10, ACCENT))
	t.set_stylebox("focus", "Button", _box(Color(0, 0, 0, 0), 10, ACCENT))
	t.set_stylebox("disabled", "Button", _box(Color(0.1, 0.1, 0.12, 0.7), 10, Color(1, 1, 1, 0.05)))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(1, 1, 1, 0.35))
	t.set_stylebox("panel", "PanelContainer", _box(PANEL, 14, Color(1, 1, 1, 0.08)))
	t.set_stylebox("panel", "Panel", _box(PANEL, 14, Color(1, 1, 1, 0.08)))
	t.set_stylebox("normal", "LineEdit", _box(Color(0.1, 0.11, 0.15, 0.95), 8, Color(1, 1, 1, 0.15)))
	t.set_stylebox("focus", "LineEdit", _box(Color(0.1, 0.11, 0.15, 0.95), 8, ACCENT))
	t.set_stylebox("normal", "OptionButton", _box(Color(0.14, 0.16, 0.22, 0.92), 8, Color(1, 1, 1, 0.12)))
	t.set_stylebox("hover", "OptionButton", _box(Color(0.22, 0.25, 0.33, 0.95), 8, ACCENT))
	t.set_stylebox("background", "ProgressBar", _box(Color(0, 0, 0, 0.55), 5, Color(1, 1, 1, 0.1)))
	t.set_stylebox("fill", "ProgressBar", _box(Color(0.9, 0.25, 0.25), 5, Color(0, 0, 0, 0)))
	t.set_color("font_outline_color", "Label", Color(0, 0, 0, 1))
	t.set_constant("outline_size", "Label", 6)
	t.set_stylebox("slider", "HSlider", _box(Color(0, 0, 0, 0.5), 4, Color(1, 1, 1, 0.1)))
	_theme = t
	return t


static func _box(bg: Color, radius: int, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_border_width_all(2 if border.a > 0.0 else 0)
	s.border_color = border
	s.content_margin_left = 16
	s.content_margin_right = 16
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	return s


static func bar_fill(color: Color) -> StyleBoxFlat:
	var s := _box(color, 5, Color(0, 0, 0, 0))
	s.content_margin_top = 0
	s.content_margin_bottom = 0
	return s


static func label(text: String, size: int = 22, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func button(text: String, callback: Callable, min_width: float = 320.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_width, 56)
	b.pressed.connect(func() -> void:
		Audio.play("ui")
		callback.call())
	return b
