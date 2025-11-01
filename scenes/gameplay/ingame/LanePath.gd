@tool # 에디터에서 레인을 시각적으로 그리기 위해 @tool을 사용합니다.
extends Node2D
class_name LanePath

# 레인의 시작(상단) Y 좌표
@export var top_y: float = 0.0
# 레인의 시작(상단) 폭
@export var top_width: float = 50.0
# 레인의 끝(판정선) Y 좌표
@export var judge_y: float = 880.0
# 레인의 끝(판정선) 폭
@export var judge_width: float = 120.0

# 에디터에서만 실행되어 레인 영역을 시각적으로 보여줍니다.
func _draw():
	if Engine.is_editor_hint():
		var top_left = Vector2(-top_width / 2.0, top_y)
		var top_right = Vector2(top_width / 2.0, top_y)
		var judge_left = Vector2(-judge_width / 2.0, judge_y)
		var judge_right = Vector2(judge_width / 2.0, judge_y)
		
		var line_color = Color.WHITE.lerp(Color.BLACK, 0.5)
		draw_line(top_left, judge_left, line_color)
		draw_line(top_right, judge_right, line_color)
		draw_line(judge_left, judge_right, Color.WHITE)

# 진행도(progress, 0.0~1.0)에 따라 해당 위치의 Y좌표와 폭을 반환합니다.
func get_path_properties(progress: float) -> Dictionary:
	# Y 좌표를 선형 보간
	var current_y = lerp(top_y, judge_y, progress)
	# 폭을 선형 보간
	var current_width = lerp(top_width, judge_width, progress)
	return {
		"position_y": current_y,
		"width": current_width
	}
