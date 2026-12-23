class_name DuelHud
extends DuelStageHud

var pose_picker := DuelPosePicker.new()
var drop_zone := DuelDropZone.new()
var _tutorial_tap := false


func _ready() -> void:
	super()
	pose_slot().add_child(pose_picker)
	pose_picker.expanded_changed.connect(_show_pose_strip)
	pose_picker.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	pose_picker.set_layout(pose_anchor_rect(), safe_rect())
	drop_zone_slot().add_child(drop_zone)
	drop_zone.set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func bind_audio(audio: DuelAudioDirector) -> void:
	set_muted(audio.is_muted())
	mute_toggled.connect(audio.set_muted)
	vs_cue.connect(audio.on_vs_cue)
	tutorial_advanced.connect(audio.on_tutorial_advance.unbind(1))
	ui_tapped.connect(
		func() -> void:
			if not _tutorial_tap:
				audio.on_ui_tap(),
	)


func _show_pose_strip(expanded: bool) -> void:
	# 展开时借用出场提示的区域，不改变拖动控制器保存的提示状态。
	drop_zone_slot().modulate.a = 0.0 if expanded else 1.0


func _build() -> void:
	super()
	pose_picker.set_layout(pose_anchor_rect(), safe_rect())
	drop_zone.bottom_inset = maxf(16, safe_insets.w)


# 手动教学同时发出点击和翻页信号，由翻页事件独占这次点击音。
func _pressed(key: String) -> void:
	_tutorial_tap = key == "tutorial"
	super(key)
	_tutorial_tap = false
