@tool # 에디터에서 레일을 시각적으로 그리기 위해 @tool을 사용합니다.
extends Node2D
class_name Rail

# 레일의 시작점(상단) Y 좌표 (로컬 좌표 기준)
@export var top_y: float = 0.0
# 레일의 끝점(판정선) Y 좌표 (로컬 좌표 기준)
@export var judge_y: float = 880.0

# _draw 함수는 에디터에서 이 노드의 모양을 시각화합니다.
func _draw():
	if Engine.is_editor_hint():
		var p1 = Vector2(0, top_y)
		var p2 = Vector2(0, judge_y)
		draw_line(p1, p2, Color.RED, 2.0) # 눈에 잘 띄게 빨간색 2px 선으로 그립니다.

# 특정 Y좌표(글로벌)가 주어졌을 때, 이 레일의 글로벌 X좌표를 반환합니다.
func get_global_x_at_y(target_y: float) -> float:
	# 이 레일의 글로벌 Y 좌표 범위
	var global_top_y = global_position.y + top_y
	var global_judge_y = global_position.y + judge_y
	
	# Y 좌표가 0이 되는 지점을 피하기 위해 max() 사용
	if (global_judge_y - global_top_y) == 0:
		return global_position.x # 수직 Y 거리가 0이면 현재 X 반환
	
	# Y 좌표 범위를 기준으로 진행도(progress) 계산 (0.0 = top, 1.0 = judge)
	# [FIX] 변수가 사용되지 않으므로 underscore(_)를 붙여 경고를 제거합니다.
	var _progress = inverse_lerp(global_top_y, global_judge_y, target_y)
	
	# 이 레일의 X좌표는 항상 global_position.x로 고정 (수직선)
	# (추후 기울어진 레일을 위해 이 부분만 수정하면 됨)
	var current_global_x = global_position.x 
	
	return current_global_x
