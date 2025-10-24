extends Node

# Note: 이 스크립트는 더 이상 'class_name'을 사용하지 않습니다.
# 모든 노트 데이터는 Dictionary로 처리됩니다.

# 파싱된 노트 데이터가 저장될 배열
var parsed_note_list: Array[Dictionary] = []

# 채보 JSON 데이터를 받아 파싱하는 메인 함수
func parse_chart(chart_data: Dictionary):
	parsed_note_list.clear()

	var charts = chart_data.get("charts", [])
	if charts.is_empty():
		printerr("[NoteManager] 'charts' 배열이 비어있거나 없습니다.")
		return

	# 첫 번째 차트만 사용 (Beatrice 기본 구조)
	var chart = charts[0]

	# 1. 단타 노트 처리
	var notes = chart.get("notes", [])
	for note in notes:
		var parsed_note = _create_parsed_note(note)
		# [FIX] null 대신 빈 Dictionary를 반환하므로, is_empty()로 체크
		if not parsed_note.is_empty():
			parsed_note_list.push_back(parsed_note)

	# 2. 연결 노트 (롱노트/스와이프) 처리
	var links = chart.get("links", [])
	for link in links:
		# 연결 정보에서 startNote와 endNote의 lane 값을 직접 비교
		var start_note_data = link.get("startNote")
		var end_note_data = link.get("endNote")

		if start_note_data == null or end_note_data == null:
			printerr("[NoteManager] 'link' 객체에 startNote/endNote가 없습니다.")
			continue

		var start_lane_raw = start_note_data.get("lane")
		var end_lane_raw = end_note_data.get("lane")

		# beatrice_lane을 7-lane enum으로 변환 (GlobalEnums 사용)
		var start_lane_enum = _map_beatrice_lane_to_7(start_lane_raw)
		var end_lane_enum = _map_beatrice_lane_to_7(end_lane_raw)

		# GlobalEnums.Lane.MID_3은 유효하지만, 매핑 실패 시 -1 반환하도록 수정
		if start_lane_enum == -1 or end_lane_enum == -1:
			printerr("[NoteManager] 유효하지 않은 lane 값으로 link를 건너뜁니다: ", start_lane_raw, " 또는 ", end_lane_raw)
			continue

		var start_time_ms = float(start_note_data.get("songPos", 0.0))
		var end_time_ms = float(end_note_data.get("songPos", 0.0))
		var duration_ms = end_time_ms - start_time_ms

		if duration_ms <= 0:
			printerr("[NoteManager] 유효하지 않은 롱노트/스와이프 지속 시간입니다 (<= 0).")
			continue

		var note_dict = {
			"time_ms": start_time_ms,
			"lane": start_lane_enum, # GlobalEnums.Lane 값 (정수)
			"duration_ms": duration_ms,
		}

		# 레인이 같으면 롱노트, 다르면 스와이프 노트로 자동 판별
		if start_lane_enum == end_lane_enum:
			note_dict["note_type"] = GlobalEnums.NoteType.LONG
			# 수동으로 추가한 tick_count 값을 읽어옴
			note_dict["tick_count"] = int(link.get("tick_count", 1)) # 기본값 1
			note_dict["end_lane"] = start_lane_enum # GlobalEnums.Lane 값 (정수)
		else:
			note_dict["note_type"] = GlobalEnums.NoteType.SWIPE
			note_dict["tick_count"] = 0 # 스와이프는 틱 카운트 사용 안 함
			note_dict["end_lane"] = end_lane_enum # GlobalEnums.Lane 값 (정수)

			# 스와이프 노트의 중간 노드를 생성
			_create_swipe_mid_notes(note_dict)

		parsed_note_list.push_back(note_dict)


# 단타 노트(Dictionary) 생성
func _create_parsed_note(note_data: Dictionary) -> Dictionary:
	var lane_raw = note_data.get("lane")
	var lane_enum = _map_beatrice_lane_to_7(lane_raw)

	# [FIX] 매핑 실패 시 null 대신 빈 Dictionary 반환
	if lane_enum == -1:
		printerr("[NoteManager] 유효하지 않은 lane 값으로 노트를 건너뜁니다: ", lane_raw)
		return {} # 빈 Dictionary 반환

	return {
		"time_ms": float(note_data.get("songPos", 0.0)),
		"lane": lane_enum, # GlobalEnums.Lane 값 (정수)
		"note_type": GlobalEnums.NoteType.TAP,
		"duration_ms": 0.0,
		"tick_count": 0,
		"end_lane": lane_enum # GlobalEnums.Lane 값 (정수)
	}


# 스와이프 노트의 중간 노드들을 생성 (기획 15번, 1:1 연결 한계 극복)
func _create_swipe_mid_notes(swipe_note_dict: Dictionary):
	var start_lane = swipe_note_dict.lane # GlobalEnums.Lane 값 (정수)
	var end_lane = swipe_note_dict.end_lane # GlobalEnums.Lane 값 (정수)
	var start_time = swipe_note_dict.time_ms
	var duration = swipe_note_dict.duration_ms

	var lane_diff = end_lane - start_lane # 정수 간의 차이
	var steps = abs(lane_diff)

	if steps <= 1: # 바로 옆 레인으로 가는 경우는 중간 노트 없음
		return

	var time_step = duration / steps
	var lane_direction = 1 if lane_diff > 0 else -1

	for i in range(1, steps):
		var mid_note_dict = {
			"time_ms": start_time + (time_step * i),
			"lane": start_lane + (lane_direction * i), # GlobalEnums.Lane 값 (정수)
			"note_type": GlobalEnums.NoteType.SWIPE, # 중간 노트도 스와이프 타입
			"duration_ms": 0.0,
			"tick_count": 0,
			"end_lane": end_lane # GlobalEnums.Lane 값 (정수)
		}
		parsed_note_list.push_back(mid_note_dict)


# Beatrice 12-line -> 7-Lane 매핑 (기획 4번)
# [FIX] 반환 타입을 int로 변경하고, 실패 시 -1 반환
func _map_beatrice_lane_to_7(beatrice_lane: int) -> int:
	match beatrice_lane:
		1: return GlobalEnums.Lane.SIDE_L
		2, 3: return GlobalEnums.Lane.MID_1
		4, 5: return GlobalEnums.Lane.MID_2
		6, 7: return GlobalEnums.Lane.MID_3
		8, 9: return GlobalEnums.Lane.MID_4
		10, 11: return GlobalEnums.Lane.MID_5
		12: return GlobalEnums.Lane.SIDE_R
		_:
			printerr("[NoteManager] 알 수 없는 beatrice_lane 값입니다: ", beatrice_lane)
			return -1 # 실패 시 -1 반환
