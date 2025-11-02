extends Panel # ColorRect에서 Panel로 변경
class_name NoteObject

var note_data: Dictionary
var note_speed: float = 1000.0 # 초당 픽셀

# 노트가 따라갈 왼쪽/오른쪽 레일
var left_rail: Rail
var right_rail: Rail

# 노트의 시각적 여유(padding)
const LANE_PADDING = 10.0

# 노트의 기본 높이 (단타 노트)
const NOTE_HEIGHT = 30.0

# init 함수가 두 개의 Rail을 받도록 수정
func init(data: Dictionary, p_left_rail: Rail, p_right_rail: Rail, speed: float):
	note_data = data
	left_rail = p_left_rail
	right_rail = p_right_rail
	note_speed = speed

	if not is_instance_valid(left_rail) or not is_instance_valid(right_rail):
		printerr("NoteObject: 유효하지 않은 Rail이 전달되었습니다.")
		queue_free() # 레일 없으면 즉시 제거
		return

	# StyleBox를 가져와서 색상 변경 (Panel이므로 color 속성 대신 사용)
	# duplicate()를 사용하여 원본 테마 리소스를 수정하지 않도록 합니다.
	var stylebox: StyleBoxFlat = get_theme_stylebox("panel").duplicate()
	
	match note_data.note_type:
		GlobalEnums.NoteType.TAP:
			stylebox.bg_color = Color.YELLOW
		GlobalEnums.NoteType.LONG:
			stylebox.bg_color = Color.GREEN
		GlobalEnums.NoteType.SWIPE:
			stylebox.bg_color = Color.CYAN
	
	set("theme_override_styles/panel", stylebox)
	
	# 초기 위치를 화면 밖으로 설정 (update_position에서 즉시 갱신됨)
	global_position = Vector2(-1000, -1000)


# 현재 게임 시간에 맞춰 노트의 위치, 폭, (롱노트의 경우) 길이를 업데이트합니다.
func update_position(current_song_time_ms: float):
	if not is_instance_valid(left_rail) or not is_instance_valid(right_rail):
		return # 레일이 유효하지 않으면 중단

	# 1. 노트의 현재 Y 좌표 계산
	# (이전 방식과 동일하게 시간차 기반으로 계산)
	var judge_y = left_rail.global_position.y + left_rail.judge_y # 기준 판정선 Y
	var top_y = left_rail.global_position.y + left_rail.top_y # 기준 시작 Y
	
	# 낙하 시간 (0으로 나누기 방지)
	var time_to_judge_sec = 0.0
	if (judge_y - top_y) != 0:
		time_to_judge_sec = (judge_y - top_y) / note_speed
	
	if time_to_judge_sec == 0:
		printerr("Note speed or rail height is zero, cannot calculate time_to_judge_sec.")
		return
		
	var time_diff_ms = note_data.time_ms - current_song_time_ms
	var time_remaining_sec = time_diff_ms / 1000.0
	
	# 현재 Y 위치 (글로벌 좌표)
	var current_global_y = judge_y - (time_remaining_sec * note_speed)

	# 2. 현재 Y 좌표를 기준으로 왼쪽/오른쪽 레일의 X 좌표 가져오기
	var left_x = left_rail.get_global_x_at_y(current_global_y)
	var right_x = right_rail.get_global_x_at_y(current_global_y)

	# 3. 노트의 폭과 X 위치 계산 (원근감/스케일링 자동 적용)
	var current_width = (right_x - left_x) - LANE_PADDING
	var current_global_x = (left_x + right_x) / 2.0 # 두 레일의 중앙

	# 4. 롱노트/스와이프 노트의 끝 지점 및 길이 계산
	var current_height = NOTE_HEIGHT
	if note_data.note_type == GlobalEnums.NoteType.LONG:
		var duration_ms = note_data.get("duration_ms", 0.0)
		var end_time_ms = note_data.time_ms + duration_ms
		
		var end_time_diff_ms = end_time_ms - current_song_time_ms
		var end_time_remaining_sec = end_time_diff_ms / 1000.0
		
		# 롱노트 끝 지점의 Y 좌표 (글로벌)
		var end_global_y = judge_y - (end_time_remaining_sec * note_speed)
		
		# 롱노트의 길이는 끝 지점의 Y와 현재 지점의 Y 차이
		current_height = end_global_y - current_global_y

	# 5. 계산된 위치와 크기 적용
	# Panel은 중심축(pivot) 기준으로 크기가 조절되므로 size를 먼저 설정
	size = Vector2(current_width, current_height)
	# 그 다음 글로벌 위치 설정 (Panel의 중심 기준)
	global_position = Vector2(current_global_x, current_global_y + (current_height / 2.0))


	# 6. 판정선을 지나 너무 멀리 간 노트는 자동으로 제거 (Miss 처리 로직 추가 필요)
	if time_diff_ms < -150.0: # Miss 판정 범위보다 약간 여유롭게 설정
		print("[DEBUG] Note missed and removed: ", note_data.time_ms)
		queue_free()
