class_name RevealGlyph
extends Control
## 单个字符的「滚动换字」绘制节点（被动视图）。
##
## 输入只有两个纯数据：local_time（秒）与 shown（是否允许显示）。
## 节点自己不持有时间：每次滚动用到的朝向、翻转、进出方向都由管理器写进
## instances / steps（管理器可以继续追加），这里只负责按 local_time
## 画出当前应出现的 1~2 个字形。
##
## 遮罩由父节点（clip_contents = true）负责：滚出去、滚进来的字形
## 只有落在字符格里的部分可见。

const DIR_LEFT := Vector2i(-1, 0)
const DIR_RIGHT := Vector2i(1, 0)
const DIR_UP := Vector2i(0, -1)
const DIR_DOWN := Vector2i(0, 1)

var font: Font
var font_size: int = 16
var glyph: String = ""
## 基线（像素），一般等于 font.get_ascent(font_size)。
var baseline: float = 0.0
## 字形颜色。
var color: Color = Color.WHITE

## 时间轴（秒），由管理器写入。
var fade_duration: float = 0.25
var hold_duration: float = 0.0
var roll_duration: float = 0.18
var final_duration: float = 0.30

## 缓动：曲线非空时优先，否则用 Tween 的过渡 + 缓动类型。
var ease_curve: Curve
var ease_transition: Tween.TransitionType = Tween.TRANS_CUBIC
var ease_easing: Tween.EaseType = Tween.EASE_IN_OUT

## instances[i] = { rotation: 度(0/90/180/270), flip_x: bool, flip_y: bool }
## steps[k] = { out_dir: Vector2i, in_dir: Vector2i }：把 instances[k] 换成 instances[k+1]
## 约定：instances.size() == steps.size() + 1
var instances: Array[Dictionary] = []
var steps: Array[Dictionary] = []
## 最后一步是否为终态滚动（滚进正朝向、不翻转的字形）。
var closed: bool = false
## rebase 之后，第 0 步开始之前已经过去的秒数。
var time_offset: float = 0.0

## 是否允许显示：generate() 之后为 false，play() 之后为 true。
var shown: bool = false:
	set(value):
		shown = value
		_update_visibility()

## 本地时间（秒），唯一的时间输入。
var local_time: float = 0.0:
	set(value):
		if is_equal_approx(value, local_time):
			return
		local_time = value
		_update_visibility()
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_update_visibility()


## 当前计划的时间轴总时长（秒）。计划未 closed 时只是「当前这一段」的时长。
func get_total_duration() -> float:
	var total := maxf(time_offset, fade_duration + hold_duration)
	for k in steps.size():
		var is_last := closed and k == steps.size() - 1
		total += final_duration if is_last else roll_duration
	return total


## 缓动采样（0..1 → 0..1），绘制与测试共用。
func ease_sample(u: float) -> float:
	var x := clampf(u, 0.0, 1.0)
	if ease_curve != null:
		return clampf(ease_curve.sample_baked(x), 0.0, 1.0)
	return Tween.interpolate_value(0.0, 1.0, x, 1.0, ease_transition, ease_easing)


## 参数被外部改动后调用。
func refresh() -> void:
	queue_redraw()


func _update_visibility() -> void:
	visible = shown and local_time > 0.0


func _draw() -> void:
	if not shown or local_time <= 0.0:
		return
	if font == null or glyph.is_empty() or instances.is_empty() or steps.is_empty():
		return
	var t := local_time
	var head := fade_duration + hold_duration

	# 阶段一：第一个随机朝向的字形淡入。
	if t < fade_duration:
		_draw_instance(0, Vector2.ZERO, clampf(t / fade_duration, 0.0, 1.0) if fade_duration > 0.0 else 1.0)
		return
	# 阶段二：保持。
	if t < head:
		_draw_instance(0, Vector2.ZERO, 1.0)
		return

	var cursor := maxf(time_offset, head)
	if t < cursor:
		# rebase 之后、第一个保留步骤之前：画当前实例的静止态。
		_draw_instance(0, Vector2.ZERO, 1.0)
		return

	# 阶段三：逐次滚动。旧字形滚出遮罩的同时，新字形滚进来。
	for k in steps.size():
		var is_last := closed and k == steps.size() - 1
		var dur := final_duration if is_last else roll_duration
		if t < cursor + dur:
			if k + 1 >= instances.size():
				break
			var u := clampf((t - cursor) / dur, 0.0, 1.0) if dur > 0.0 else 1.0
			var e := ease_sample(u)
			# 走一个对角线长度：任何朝向的字形都能完全离开遮罩。
			var travel := size.length()
			_draw_instance(k, Vector2(steps[k].out_dir) * travel * e, 1.0)
			_draw_instance(k + 1, -Vector2(steps[k].in_dir) * travel * (1.0 - e), 1.0)
			return
		cursor += dur

	# 计划走完：只剩最后一个实例（终态时就是正朝向、不翻转的字形）。
	_draw_instance(instances.size() - 1, Vector2.ZERO, 1.0)


func _draw_instance(index: int, offset: Vector2, alpha: float) -> void:
	var inst: Dictionary = instances[index]
	var rotation_deg := float(inst.get("rotation", 0))
	var flip_x := bool(inst.get("flip_x", false))
	var flip_y := bool(inst.get("flip_y", false))
	var tint := Color(color.r, color.g, color.b, color.a * alpha)
	if is_zero_approx(rotation_deg) and not flip_x and not flip_y:
		# 正朝向、无翻转：不做变换，保证终态与普通文本逐像素一致。
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_string(font, Vector2(0.0, baseline) + offset, glyph, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, tint)
		return
	# 绕字符格中心旋转 / 翻转。
	var center := size * 0.5
	var flip_scale := Vector2(-1.0 if flip_x else 1.0, -1.0 if flip_y else 1.0)
	draw_set_transform(center + offset, deg_to_rad(rotation_deg), flip_scale)
	draw_string(font, Vector2(0.0, baseline) - center, glyph, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, tint)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
