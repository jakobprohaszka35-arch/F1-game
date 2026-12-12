class_name UI
extends RefCounted
## Kleine Helfer, damit die Menüs im Code gebaut werden können statt in
## vielen .tscn Dateien. Spart Merge Konflikte und ist leichter zu lesen.

const BG := Color("#0d0f14")
const PANEL := Color("#171a22")
const ACCENT := Color("#e10600")
const TEXT := Color("#f2f2f2")
const MUTED := Color("#9aa0ab")


static func theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 18
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#232838")
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	var hover := sb.duplicate()
	hover.bg_color = ACCENT
	var pressed := sb.duplicate()
	pressed.bg_color = ACCENT.darkened(0.3)
	t.set_stylebox("normal", "Button", sb)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("focus", "Button", hover)
	var panel := StyleBoxFlat.new()
	panel.bg_color = PANEL
	panel.set_corner_radius_all(6)
	panel.content_margin_left = 16
	panel.content_margin_right = 16
	panel.content_margin_top = 12
	panel.content_margin_bottom = 12
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_color("font_color", "Label", TEXT)
	return t


static func screen(owner: Control) -> VBoxContainer:
	# Der Screen hängt an einem normalen Node, darum Größe selbst ans Fenster binden
	owner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	owner.size = owner.get_viewport_rect().size
	owner.get_viewport().size_changed.connect(func(): owner.size = owner.get_viewport_rect().size)
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	owner.add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	owner.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	margin.add_child(v)
	return v


static func label(text: String, size: int = 18, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


static func title(text: String) -> Label:
	return label(text, 40, TEXT)


static func button(text: String, cb: Callable, min_w: int = 260) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 44)
	b.pressed.connect(cb)
	return b


static func panel(parent: Control, expand := true) -> VBoxContainer:
	var p := PanelContainer.new()
	if expand:
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	return v


static func scroll(parent: Control) -> VBoxContainer:
	var s := ScrollContainer.new()
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(s)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(v)
	return v


static func hbox(parent: Control, sep: int = 12) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	parent.add_child(h)
	return h


## Zeile "Beschriftung: Feld" für Formulare
static func row(parent: Control, caption: String, field: Control) -> Control:
	var h := hbox(parent, 8)
	var l := label(caption, 16, MUTED)
	l.custom_minimum_size.x = 190
	h.add_child(l)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(field)
	return field


static func spin(value: float, lo: float, hi: float, step: float = 1.0) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	return s


static func fmt_time(t: float) -> String:
	if t <= 0.0 or t > 3599.0:
		return "--:--.---"
	var m := int(t / 60.0)
	return "%d:%06.3f" % [m, t - m * 60.0]
