extends ColorRect
class_name NoteObject

var note_data: Dictionary
var note_speed: float = 1000.0 # 초당 픽셀

# 노트가 속한 레인의 경로 정보
var lane_path: LanePath 
# 판정선까지 도달하는 총 시간 (초)
var time_to_judge_line: float = 0.0
# 판정선의 Y 좌표
var judge_line_y: float = 880.0

# init 함수를 수정하여 LanePath를 받도록 합니다.
func init(data: Dictionary, path: LanePath, speed: float):
	note_data = data
	lane_path = path
	note_speed = speed
	
	if not is_instance_valid(lane_path):
		printerr("NoteObject: 유효하지 않은 LanePath가 전달되었습니다.")
		queue_free() # 경로 없으면 즉시 제거
		return

	# LanePath로부터 판정선 Y좌표를 가져옵니다.
	judge_line_y = lane_path.judge_y
	
	# 판정선까지 도달하는 데 걸리는 시간 (초)
	# (목표 Y - 시작 Y) / 속도
	time_to_judge_line = (lane_path.judge_y - lane_path.top_y) / note_speed

	# GlobalEnums를 통해 전역 열거형에 접근하여 노트 색상 설정
	match note_data.note_type:
		GlobalEnums.NoteType.TAP:
			color = Color.YELLOW
		GlobalEnums.NoteType.LONG:
			color = Color.GREEN
			# 롱노트 길이는 update_position에서 매 프레임 계산됩니다.
		GlobalEnums.NoteType.SWIPE:
			color = Color.CYAN

# 현재 게임 시간에 맞춰 노트의 위치, 폭, (롱노트의 경우) 길이를 업데이트합니다.
func update_position(current_song_time_ms: float):
	if not is_instance_valid(lane_path):
		return # 경로가 유효하지 않으면 아무것도 하지 않음

	# 1. 노트의 현재 진행도(progress) 계산
	var time_diff_ms = note_data.time_ms - current_song_time_ms
	var time_remaining_sec = time_diff_ms / 1000.0
	
	# 진행도 (0.0 = top_y, 1.0 = judge_y)
	# (총 시간 - 남은 시간) / 총 시간
	var progress = (time_to_judge_line - time_remaining_sec) / time_to_judge_line
	# progress를 0~1 범위로 제한하여 노트가 스폰 지점 이전이나 판정선 이후로 과도하게 보간되는 것을 방지
	progress = clampf(progress, 0.0, 1.0) 

	# 2. 경로 속성 가져오기
	var path_data = lane_path.get_path_properties(progress)
	var current_y = path_data.position_y
	var current_width = path_data.width

	# 3. 위치 및 크기(폭) 설정
	size.x = current_width
	# LanePath의 로컬 Y좌표 + LanePath의 전역 X좌표 - (현재 폭 / 2)
	position = Vector2(
		lane_path.global_position.x - (current_width / 2.0),
		lane_path.global_position.y + current_y
	)

	# 4. 롱노트/스와이프 노트의 끝 지점 및 길이 계산
	if note_data.note_type == GlobalEnums.NoteType.LONG:
		var duration_ms = note_data.get("duration_ms", 0.0)
		var end_time_ms = note_data.time_ms + duration_ms
		
		var end_time_diff_ms = end_time_ms - current_song_time_ms
		var end_time_remaining_sec = end_time_diff_ms / 1000.0
		
		var end_progress = (time_to_judge_line - end_time_remaining_sec) / time_to_judge_line
		# 끝 지점도 0~1 범위로 제한
		end_progress = clampf(end_progress, 0.0, 1.0) 

		var end_path_data = lane_path.get_path_properties(end_progress)
		var end_y = end_path_data.position_y
		
		# 롱노트의 길이는 끝 지점의 Y와 현재 지점의 Y 차이
		size.y = (lane_path.global_position.y + end_y) - position.y

	# 5. 판정선을 지나 너무 멀리 간 노트는 자동으로 제거 (Miss 처리 로직 추가 필요)
	if time_diff_ms < -150.0: # Miss 판정 범위보다 약간 여유롭게 설정
		print("[DEBUG] Note missed and removed: ", note_data.time_ms)
		queue_free()
