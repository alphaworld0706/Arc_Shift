extends ColorRect
# [FIX] class_name 선언을 추가하여 전역에서 NoteObject 타입을 사용할 수 있도록 합니다.
class_name NoteObject

var note_data: Dictionary
var note_speed: float = 1000.0 # 초당 픽셀

var time_to_judge_line: float = 0.0

# init 함수가 Dictionary를 받도록 유지합니다.
func init(data: Dictionary, speed: float, judge_line_y: float):
	note_data = data
	note_speed = speed

	# 판정선까지 도달하는 데 걸리는 시간 (초)
	time_to_judge_line = judge_line_y / note_speed

	# GlobalEnums를 통해 전역 열거형에 접근하여 노트 색상 설정
	match note_data.note_type:
		GlobalEnums.NoteType.TAP:
			color = Color.YELLOW
		GlobalEnums.NoteType.LONG:
			# 롱노트 길이를 시각적으로 표현하기 위해 size.y 조정
			var duration_sec = note_data.get("duration_ms", 0.0) / 1000.0
			size.y = duration_sec * note_speed
			color = Color.GREEN
		GlobalEnums.NoteType.SWIPE:
			color = Color.CYAN


# 현재 게임 시간에 맞춰 노트의 Y 위치를 업데이트합니다.
func update_position(current_song_time_ms: float, judge_line_y: float):
	# 노트의 정확한 시간과 현재 게임 시간의 차이 (밀리초)
	var time_diff_ms = note_data.time_ms - current_song_time_ms
	# 판정선까지 남은 시간 (초)
	var time_remaining_sec = time_diff_ms / 1000.0

	# Y 위치 계산: 판정선 Y 좌표 - (남은 시간 * 노트 속도)
	position.y = judge_line_y - (time_remaining_sec * note_speed)

	# 판정선을 지나 너무 멀리 간 노트는 자동으로 제거 (Miss 처리 로직 추가 필요)
	# 예: 판정 시간보다 150ms 이상 늦게 지나간 경우
	if time_diff_ms < -150.0: # Miss 판정 범위보다 약간 여유롭게 설정
		print("[DEBUG] Note missed and removed: ", note_data.time_ms)
		queue_free() # 노드를 씬 트리에서 제거
