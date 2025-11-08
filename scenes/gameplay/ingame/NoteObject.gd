extends Panel
class_name NoteObject

var note_data: Dictionary
var left_rail: Rail
var right_rail: Rail
var note_speed: float

var top_y: float
var judge_y: float
var time_to_judge_ms: float

const VISUAL_MARGIN = 10.0

func init(data: Dictionary, l_rail: Rail, r_rail: Rail, speed: float, game_gear_node: Control):
	note_data = data
	left_rail = l_rail
	right_rail = r_rail
	note_speed = speed

	var game_gear_transform_inv = game_gear_node.get_global_transform_with_canvas().affine_inverse()

	# 1. 레일의 전역 X좌표를 가져옵니다.
	var global_left_x = left_rail.global_position.x
	var global_right_x = right_rail.global_position.x
	
	# 2. 전역 X좌표를 GameGear의 로컬 X좌표로 변환합니다.
	var local_left_x = (game_gear_transform_inv * Vector2(global_left_x, 0)).x
	var local_right_x = (game_gear_transform_inv * Vector2(global_right_x, 0)).x
	
	# 3. [MODIFIED] 'Top Left' 앵커에 맞게 X위치와 너비를 설정합니다.
	
	# 노트의 최종 너비를 계산합니다.
	var target_width = (local_right_x - local_left_x) - VISUAL_MARGIN
	size.x = target_width
	
	# 'Top Left' 앵커이므로, position.x는 노트의 왼쪽 상단 X좌표가 되어야 합니다.
	# 이는 (왼쪽 레일 X) + (여백의 절반) 입니다.
	position.x = local_left_x + (VISUAL_MARGIN / 2.0)
	
	# 4. 레일의 전역 Y좌표(시작, 끝)를 가져옵니다.
	var global_top_y = l_rail.get_global_top_y()
	var global_judge_y = l_rail.get_global_judge_y()

	# 5. 전역 Y좌표를 GameGear의 로컬 Y좌표로 변환하여 저장합니다.
	top_y = (game_gear_transform_inv * Vector2(0, global_top_y)).y
	judge_y = (game_gear_transform_inv * Vector2(0, global_judge_y)).y
	
	# 6. 낙하 시간을 올바르게 계산합니다.
	var distance_y = judge_y - top_y
	var time_to_judge_sec = 0.0
	if note_speed > 0 and distance_y > 0:
		time_to_judge_sec = distance_y / note_speed
	
	time_to_judge_ms = time_to_judge_sec * 1000.0
	
	if time_to_judge_ms <= 0:
		time_to_judge_ms = 1000.0 
		printerr("NoteObject.init: Invalid time_to_judge_ms, forcing 1000ms.")

	# 7. 롱노트 길이 설정
	if data.note_type == GlobalEnums.NoteType.LONG:
		var duration_sec = data.get("duration_ms", 0.0) / 1000.0
		size.y = duration_sec * note_speed
	
	# 8. 노트 색상 설정
	var stylebox = get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	match note_data.note_type:
		GlobalEnums.NoteType.TAP:
			stylebox.bg_color = Color.YELLOW
		GlobalEnums.NoteType.LONG:
			stylebox.bg_color = Color.GREEN
		GlobalEnums.NoteType.SWIPE:
			stylebox.bg_color = Color.CYAN
	add_theme_stylebox_override("panel", stylebox)


func update_position(current_song_time_ms: float) -> bool:
	var time_diff_ms = note_data.time_ms - current_song_time_ms
	var progress = 1.0 - (time_diff_ms / time_to_judge_ms) 
	
	# 'Top Left' 앵커이므로, position.y는 노트의 왼쪽 상단 Y좌표가 됩니다.
	position.y = lerp(top_y, judge_y, progress)

	var out_of_bounds_y = judge_y + 200.0 
	if position.y > out_of_bounds_y:
		return true # 제거 요청

	return false # 유지
