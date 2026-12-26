class_name Toasts
extends VBoxContainer
## Short messages that pop up as small cards and fade (pickups, events). Newest at the bottom,
## at most MAX at once. `last()` is the newest text (tests).

const MAX := 4
const LIFE := 4.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)
	alignment = BoxContainer.ALIGNMENT_BEGIN


func add(msg: String) -> void:
	var live := get_children().filter(func(c: Node) -> bool: return not c.is_queued_for_deletion())
	if live.size() >= MAX:
		live[0].queue_free()
	var p := UiKit.panel("Inset")
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.set_meta("text", msg)
	var l := UiKit.label(msg, 14)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.custom_minimum_size = Vector2(300, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(l)
	add_child(p)
	if not is_inside_tree():
		return
	p.modulate.a = 0.0
	var tw := p.create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.15)
	tw.tween_interval(LIFE)
	tw.tween_property(p, "modulate:a", 0.0, 0.6)
	tw.tween_callback(p.queue_free)


func last() -> String:
	for i in range(get_child_count() - 1, -1, -1):
		var c := get_child(i)
		if not c.is_queued_for_deletion():
			return c.get_meta("text", "")
	return ""
