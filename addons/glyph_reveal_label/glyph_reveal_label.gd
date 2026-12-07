class_name GlyphRevealLabel
extends Label
## 逐字符「滚动换字」显现的文本组件（继承 Label）。
##
## 每个字符格先淡入一个随机朝向 / 翻转的字形，然后连续做 roll_count 次滚动：
## 每次滚动里，旧字形滚出遮罩的同时新字形滚进来，两者同时进行；
## 新字形的进场方向不会与该次离场方向相反。
## 最后一次滚动换成朝向、翻转都正确的字形，从任意方向滚进来对齐。
##
## 开启 infinite 后不会落定：管理器按需为每个字符继续追加滚动步骤，
## 直到调用 stop() 才补一次终态滚动落定。
##
## 组件继承 Label：text、对齐、字体、字号、颜色、行距全部走 Label 与主题，
## 可以直接用 add_theme_font_override / LabelSettings。
## Label 自身的绘制被关闭（visible_characters = 0），字形只由字符节点画。
##
## 节点结构：
##   GlyphRevealLabel（本节点）
##   └── Cell（普通 Control，clip_contents = true，作遮罩）
##       └── RevealGlyph（自绘字形）
##
## 生命周期：
##   generate(text)      重建字符节点，初始不可见
##   play()              变为可见并播放
##   appear()            出现但不播放：只播淡入，停在随机朝向的初始画面
##   generate_and_play() 先后执行以上两个
##   stop()              无限滚动时落定；否则等价于 skip()
##   skip()              立即到终态

signal finished

## 缓动类型。
enum EaseType { LINEAR, EASE_IN, EASE_OUT, EASE_IN_OUT }

## 播放速度倍率。
@export var speed: float = 1.0:
	set(value):
		speed = maxf(value, 0.0)

## 滚动缓动类型。
@export var ease_type: EaseType = EaseType.EASE_IN_OUT:
	set(value):
		ease_type = value
		_push_reveal_params()

## 正式滚动次数（不含最后一次正确朝向的滚动）。
@export var roll_count: int = 4:
	set(value):
		roll_count = maxi(value, 0)
		_rebuild_if_ready()

## 是否无限滚动：一直滚不停、永不落定，直到 stop()。
@export var infinite: bool = false:
	set(value):
		if infinite == value:
			return
		infinite = value
		if is_node_ready():
			if is_playing and not infinite:
				stop()
			else:
				_rebuild()

@export_group("Timeline")

## 第一个随机朝向字形的淡入时长（秒）。
@export var fade_duration: float = 0.25:
	set(value):
		fade_duration = maxf(value, 0.0)
		_rebuild_if_ready()

## 淡入后保持多久再开始滚动（秒）。
@export var hold_duration: float = 0.0:
	set(value):
		hold_duration = maxf(value, 0.0)
		_rebuild_if_ready()

## 单次滚动的时长（秒）。
@export var roll_duration: float = 0.18:
	set(value):
		roll_duration = maxf(value, 0.0)
		_rebuild_if_ready()

## 最后一次（换成正确朝向字形）的滚动时长（秒）。
@export var final_duration: float = 0.30:
	set(value):
		final_duration = maxf(value, 0.0)
		_rebuild_if_ready()

## 相邻字符的起始间隔（秒）。
@export var char_stagger: float = 0.0:
	set(value):
		char_stagger = maxf(value, 0.0)
		_rebuild_if_ready()

## 每行额外的起始延迟（秒）。
@export var line_stagger: float = 0.0:
	set(value):
		line_stagger = maxf(value, 0.0)
		_rebuild_if_ready()

@export_group("Easing")

## 滚动曲线；非空时优先于 ease_type。
@export var ease_curve: Curve:
	set(value):
		ease_curve = value
		_push_reveal_params()

## ease_type 使用的过渡曲线族。
@export var ease_transition: Tween.TransitionType = Tween.TRANS_CUBIC:
	set(value):
		ease_transition = value
		_push_reveal_params()

@export_group("Random")

## 随机种子：同一个种子下每个字符的朝向 / 翻转 / 方向可复现。
@export var random_seed: int = 0:
	set(value):
		random_seed = value
		_rebuild_if_ready()

## 最后一次（正确朝向）滚动是否允许任意方向进场。
## 关闭时同样受「不能与离场方向相反」约束。
@export var final_entry_any_direction: bool = true:
	set(value):
		final_entry_any_direction = value
		_rebuild_if_ready()

@export_group("Layout")

## 最大宽度（像素）。0 表示不自动换行。
## 注意：Label 自身的 autowrap_mode 不参与排版，组件会把它强制设为 OFF。
@export var max_width: float = 0.0:
	set(value):
		max_width = maxf(value, 0.0)
		_rebuild_if_ready()

## 像素字体：开启后字符节点使用最近邻采样。
@export var pixel_font: bool = false:
	set(value):
		pixel_font = value
		_push_reveal_params()

## 进入场景树后是否自动播放。
@export var auto_play: bool = false

## 是否正在播放。
var is_playing: bool = false

## 已播放的秒数。可以直接写入，外部驱动用。
var elapsed: float:
	get:
		return _elapsed
	set(value):
		_elapsed = maxf(value, 0.0)
		_apply_time()

## 整段进度（0..1）。无限滚动没有终点，这个值只在有限模式下有意义。
var progress: float:
	get:
		return clampf(_elapsed / maxf(get_total_duration(), 0.0001), 0.0, 1.0)
	set(value):
		_elapsed = clampf(value, 0.0, 1.0) * get_total_duration()
		_apply_time()

const BLANK_CHARS: String = " \t\r\u3000"
const APPEND_BATCH: int = 16
const REBASE_THRESHOLD: int = 256
const REBASE_DROP: int = 128

var _cells: Array[Control] = []
var _glyphs: Array[RevealGlyph] = []
var _rngs: Array[RandomNumberGenerator] = []
var _starts: PackedFloat32Array = PackedFloat32Array()
var _cell_lines: PackedInt32Array = PackedInt32Array()
var _cell_xs: PackedFloat32Array = PackedFloat32Array()
var _cell_ys: PackedFloat32Array = PackedFloat32Array()
var _line_widths: PackedFloat32Array = PackedFloat32Array()
var _elapsed: float = 0.0
var _generated_text: String = ""
var _last_alignment: int = 0
var _last_width: float = 0.0
var _finished_emitted: bool = false
## appear() 模式：只推进到「淡入 + 保持」结束，不进入滚动。
var _appear_only: bool = false


func _ready() -> void:
	# 关闭 Label 自身的绘制：字形只由字符节点画。
	visible_characters = 0
	# 排版由组件自己负责（按 max_width 换行），不让基类参与。
	autowrap_mode = TextServer.AUTOWRAP_OFF
	# 需要一直轮询 text 的变化（原生属性没有 setter）。
	set_process(true)
	# 尺寸变化时重新对齐。
	resized.connect(_relayout)
	_rebuild()
	_generated_text = text
	if auto_play and not text.is_empty():
		play()


func _exit_tree() -> void:
	set_process(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_node_ready():
		# 字体 / 字号 / 行距可能变了，重新排版。
		_rebuild()


func _process(delta: float) -> void:
	# 基类绘制必须始终关闭：引擎在改文本等情况下可能重置 visible_characters。
	if visible_characters != 0:
		visible_characters = 0
	if text != _generated_text:
		generate(text)
		if auto_play and not text.is_empty():
			play()
		return
	# 对齐与宽度都是原生 / 外部状态：变化时重新对齐。
	if horizontal_alignment != _last_alignment or not is_equal_approx(size.x, _last_width):
		_last_alignment = horizontal_alignment
		_last_width = size.x
		_relayout()
	if not is_playing:
		return
	_elapsed += delta * speed
	_apply_time()


## 删除旧字符节点并按文本重新生成，初始不可见。
func generate(new_text: String) -> void:
	text = new_text
	_generated_text = new_text
	is_playing = false
	_finished_emitted = false
	_appear_only = false
	_rebuild()


## 变为可见并播放。尚未生成时先按当前 text 生成。
func play(from_start: bool = true) -> void:
	if _glyphs.is_empty() and not text.is_empty():
		generate(text)
	if _glyphs.is_empty():
		return
	if from_start:
		_elapsed = 0.0
	_finished_emitted = false
	_appear_only = false
	for view in _glyphs:
		view.shown = true
	is_playing = true
	_apply_time(false)


## 出现但不播放：只播第一个随机朝向字形的淡入，然后停在初始画面，
## 不做任何滚动，也不发出 finished。尚未生成时先按当前 text 生成。
## 每个字符各自停在「淡入 + 保持」结束处，所以即使有字符错峰也不会有人提前开滚。
func appear() -> void:
	if _glyphs.is_empty() and not text.is_empty():
		generate(text)
	if _glyphs.is_empty():
		return
	_elapsed = 0.0
	_finished_emitted = false
	_appear_only = true
	for view in _glyphs:
		view.shown = true
	is_playing = true
	_apply_time(false)


## 先后执行 generate() 与 play()。
func generate_and_play(new_text: String) -> void:
	generate(new_text)
	play()


## 无限滚动时停止继续追加步骤，补一次终态滚动落定；否则等价于 skip()。
func stop() -> void:
	_appear_only = false
	var had_open := false
	for i in _glyphs.size():
		if not _glyphs[i].closed:
			_close_plan(_glyphs[i], _rngs[i])
			had_open = true
	if had_open and is_playing:
		# 继续播放到落定，_apply_time 会在全部收敛时发出 finished。
		_apply_time()
		return
	skip()


## 立即到终态（并让字符节点可见）。
func skip() -> void:
	_appear_only = false
	for i in _glyphs.size():
		if not _glyphs[i].closed:
			_close_plan(_glyphs[i], _rngs[i])
	for view in _glyphs:
		view.shown = true
	_elapsed = get_total_duration() + 1.0
	is_playing = false
	_apply_time()


## 重新排版并重建全部字符节点。
func rebuild() -> void:
	_rebuild()


## 整段总时长（秒）：最后一个字符的起点 + 它当前计划的时间轴。
func get_total_duration() -> float:
	var total := 0.0
	for i in _glyphs.size():
		total = maxf(total, _starts[i] + _glyphs[i].get_total_duration())
	return total


## 单个字符的时间轴时长（秒），只在有限模式下有意义。
func get_cell_duration() -> float:
	return fade_duration + hold_duration + float(roll_count) * roll_duration + final_duration


## 当前的全部字符节点（只读副本，供测试与调试使用）。
func get_glyph_nodes() -> Array[RevealGlyph]:
	return _glyphs.duplicate()


func _rebuild_if_ready() -> void:
	if is_node_ready():
		_rebuild()


func _rebuild() -> void:
	var keep_playing := is_playing

	for cell in _cells:
		var parent := cell.get_parent()
		if parent != null:
			# 立即摘出场景树，避免当帧残留。
			parent.remove_child(cell)
		cell.queue_free()
	_cells.clear()
	_glyphs.clear()
	_rngs.clear()
	_starts.clear()
	_cell_lines.clear()
	_cell_xs.clear()
	_cell_ys.clear()
	_line_widths.clear()

	var f := get_theme_font("font")
	var px := get_theme_font_size("font_size")
	var line_h := f.get_height(px)
	var ascent := f.get_ascent(px)
	var spacing := float(get_theme_constant("line_spacing"))
	var lines := _wrap_lines(f, px)

	var line_widths := PackedFloat32Array()
	var block_w := 0.0
	for line in lines:
		var w := f.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x
		line_widths.append(w)
		block_w = maxf(block_w, w)
	if max_width > 0.0:
		block_w = maxf(block_w, max_width)

	var index := 0
	var y := 0.0
	for li in lines.size():
		var line := lines[li]
		for ci in line.length():
			var ch := line[ci]
			# 前缀宽度差：包含 kerning，不能逐字符累加 get_char_size。
			var x0 := f.get_string_size(line.substr(0, ci), HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x
			var x1 := f.get_string_size(line.substr(0, ci + 1), HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x
			var advance := x1 - x0
			if _is_blank(ch) or advance <= 0.0:
				continue
			var cell := Control.new()
			cell.clip_contents = true
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cell.size = Vector2(advance, line_h)
			add_child(cell)

			var view := RevealGlyph.new()
			view.font = f
			view.font_size = px
			view.glyph = ch
			view.baseline = ascent
			view.fade_duration = fade_duration
			view.hold_duration = hold_duration
			view.roll_duration = roll_duration
			view.final_duration = final_duration
			view.size = cell.size
			var rng := RandomNumberGenerator.new()
			rng.seed = hash(Vector2i(index, ch.unicode_at(0))) + random_seed
			_build_initial_plan(view, rng)
			cell.add_child(view)

			_cells.append(cell)
			_glyphs.append(view)
			_rngs.append(rng)
			_starts.append(float(index) * char_stagger + float(li) * line_stagger)
			_cell_lines.append(li)
			_cell_xs.append(x0)
			_cell_ys.append(y)
			index += 1
		y += line_h + spacing

	_line_widths = line_widths
	custom_minimum_size = Vector2(block_w, maxf(y - spacing, 0.0))
	if not (get_parent() is Container):
		size = custom_minimum_size
	_relayout()
	_last_alignment = horizontal_alignment
	_last_width = size.x

	_push_reveal_params()
	if keep_playing:
		for view in _glyphs:
			view.shown = true
		_apply_time(false)
	else:
		_elapsed = 0.0
		for view in _glyphs:
			view.shown = false
			view.local_time = 0.0
		_apply_time(false)


## 按控件自身宽度重新对齐每一行（与 Label 的 horizontal_alignment 一致）。
## 控件尺寸变化时（容器拉伸、Label 最小尺寸变化）由 resized 信号触发。
func _relayout() -> void:
	if _cells.is_empty() or _line_widths.is_empty():
		return
	var width := size.x
	for i in _cells.size():
		var li := _cell_lines[i]
		var x_offset := (width - _line_widths[li]) * _align_factor()
		_cells[i].position = Vector2(x_offset + _cell_xs[i], _cell_ys[i])


## 初始计划：roll_count + 1 个随机实例 + roll_count 次正式滚动；
## 有限模式再补一次终态滚动（滚进正朝向、不翻转的字形）。
func _build_initial_plan(view: RevealGlyph, rng: RandomNumberGenerator) -> void:
	view.instances.clear()
	view.steps.clear()
	view.closed = false
	view.time_offset = 0.0
	for i in roll_count + 1:
		view.instances.append(_random_instance(rng))
	for k in roll_count:
		view.steps.append(_random_step(rng, true))
	if infinite:
		# 无限滚动：不补终态步骤，由管理器按需继续追加。
		while view.steps.size() < 2:
			view.steps.append(_random_step(rng, true))
			view.instances.append(_random_instance(rng))
	else:
		view.steps.append(_random_step(rng, not final_entry_any_direction))
		view.instances.append({"rotation": 0, "flip_x": false, "flip_y": false})
		view.closed = true


func _random_instance(rng: RandomNumberGenerator) -> Dictionary:
	return {
		"rotation": rng.randi_range(0, 3) * 90,
		"flip_x": rng.randf() < 0.5,
		"flip_y": rng.randf() < 0.5,
	}


func _random_step(rng: RandomNumberGenerator, respect_rule: bool) -> Dictionary:
	var dirs: Array[Vector2i] = [
		RevealGlyph.DIR_LEFT, RevealGlyph.DIR_RIGHT, RevealGlyph.DIR_UP, RevealGlyph.DIR_DOWN
	]
	var out_dir: Vector2i = dirs[rng.randi_range(0, 3)]
	var in_dir: Vector2i = dirs[rng.randi_range(0, 3)]
	if respect_rule:
		# 进场方向不能与离场方向相反（否则两个字形会迎面相撞）。
		while in_dir == -out_dir:
			in_dir = dirs[rng.randi_range(0, 3)]
	return {"out_dir": out_dir, "in_dir": in_dir}


## 无限滚动：保证计划比当前本地时间领先，必要时批量追加。
func _ensure_plan(view: RevealGlyph, rng: RandomNumberGenerator, t: float) -> void:
	if view.closed:
		return
	var roll := maxf(view.roll_duration, 0.0001)
	# 每轮重新计算「还需要多少步」：rebase 会推进 time_offset，所需步数随之减少。
	while true:
		var head := maxf(view.time_offset, view.fade_duration + view.hold_duration)
		var needed := int(ceil((t - head) / roll)) + 2
		if view.steps.size() >= needed:
			break
		for i in APPEND_BATCH:
			view.steps.append(_random_step(rng, true))
			view.instances.append(_random_instance(rng))
		# 追加一批就立刻 rebase：只丢弃已经完全过去的步骤，
		# 让数组始终保持在阈值附近，不会随无限滚动无限增长。
		while view.steps.size() > REBASE_THRESHOLD:
			var max_drop := int(floor((t - view.time_offset) / roll)) - 1
			var drop := mini(REBASE_DROP, max_drop)
			if drop <= 0:
				break
			var steps: Array[Dictionary] = []
			for i in range(drop, view.steps.size()):
				steps.append(view.steps[i])
			var instances: Array[Dictionary] = []
			for i in range(drop, view.instances.size()):
				instances.append(view.instances[i])
			view.steps = steps
			view.instances = instances
			view.time_offset += float(drop) * view.roll_duration


## 补一次终态滚动并关闭计划：之后不再追加，时间轴自然走到落定。
func _close_plan(view: RevealGlyph, rng: RandomNumberGenerator) -> void:
	view.steps.append(_random_step(rng, not final_entry_any_direction))
	view.instances.append({"rotation": 0, "flip_x": false, "flip_y": false})
	view.closed = true


func _wrap_lines(f: Font, px: int) -> PackedStringArray:
	var out := PackedStringArray()
	for raw in text.split("\n"):
		if max_width <= 0.0 or raw.is_empty():
			out.append(raw)
			continue
		var line := ""
		var pending_space := ""
		for ch in raw:
			if ch == " ":
				pending_space += ch
				continue
			var candidate := line + pending_space + ch
			if not line.is_empty() and f.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x > max_width:
				# 拉丁文案优先在空格处断行：行尾空格直接丢弃。
				out.append(line)
				line = ch
			else:
				line = candidate
			pending_space = ""
		out.append(line + pending_space)
	return out


func _align_factor() -> float:
	match horizontal_alignment:
		HORIZONTAL_ALIGNMENT_LEFT:
			return 0.0
		HORIZONTAL_ALIGNMENT_RIGHT:
			return 1.0
		_:
			# CENTER，以及 FILL（组件不支持拉伸，按居中处理）。
			return 0.5


func _is_blank(ch: String) -> bool:
	return BLANK_CHARS.contains(ch)


func _push_reveal_params() -> void:
	var transition := ease_transition
	var easing := Tween.EASE_IN_OUT
	match ease_type:
		EaseType.LINEAR:
			transition = Tween.TRANS_LINEAR
		EaseType.EASE_IN:
			easing = Tween.EASE_IN
		EaseType.EASE_OUT:
			easing = Tween.EASE_OUT
		EaseType.EASE_IN_OUT:
			easing = Tween.EASE_IN_OUT
	var tint := get_theme_color("font_color")
	for view in _glyphs:
		view.color = tint
		view.ease_curve = ease_curve
		view.ease_transition = transition
		view.ease_easing = easing
		view.texture_filter = (CanvasItem.TEXTURE_FILTER_NEAREST if pixel_font else CanvasItem.TEXTURE_FILTER_LINEAR)
		view.refresh()


func _apply_time(check_finish: bool = true) -> void:
	if _glyphs.is_empty():
		return
	var settled := true
	var appear_done := true
	for i in _glyphs.size():
		var view := _glyphs[i]
		var t := _elapsed - _starts[i]
		if _appear_only:
			# 只推进到「淡入 + 保持」结束：每个字符各自停住，不进入滚动。
			var head := view.fade_duration + view.hold_duration
			if t < head:
				appear_done = false
			t = minf(t, head)
		else:
			if not view.closed and t > 0.0:
				_ensure_plan(view, _rngs[i], t)
			if t < view.get_total_duration():
				settled = false
		view.local_time = t
	if not check_finish:
		return
	if _appear_only:
		if appear_done and is_playing:
			# 淡入结束：停住，不发 finished。
			is_playing = false
			_appear_only = false
	elif settled:
		_finish()


func _finish() -> void:
	if _finished_emitted:
		return
	_finished_emitted = true
	is_playing = false
	finished.emit()
