extends Control

# -- 노드 레퍼런스 --
@onready var loading_screen = $LoadingScreen
@onready var gameplay_ui = $GameplayUI
@onready var pause_menu = $PauseMenu
@onready var note_manager = $NoteManager
@onready var music_player = $MusicPlayer
@onready var loading_timer = $Timers/LoadingTimer
@onready var start_delay_timer = $Timers/StartDelayTimer
@onready var result_timer = $Timers/ResultTimer

# -- 게임 상태 --
enum GameState { LOADING, COUNTDOWN, PLAYING, PAUSED, SHOW_RESULT, TRANSITIONING }
var current_state = GameState.LOADING

# -- 게임 설정 변수 --
@export var note_speed_pixels_per_sec: float = 1000.0 # 노트 낙하 속도 (초당 픽셀)
@export var judge_line_y: float = 880.0 # 모바일 UI 이미지에 맞게 Y좌표 수정 (임시)

# -- 노트 관리 변수 --
var note_spawn_index: int = 0
var current_song_time_ms: float = 0.0
# NoteObject가 class_name으로 등록되었으므로 타입 힌트 사용 가능
var active_notes: Array[NoteObject] = []
var game_gear_node: Control # GameGear 씬 인스턴스 저장

# -- 게임 데이터 변수 --
var selected_song_data: Dictionary
var selected_difficulty_data: Dictionary
var chart_data: Dictionary # 파싱 전 원본 채보 데이터

# -- 노트 스폰/관리용 변수 --
var parsed_note_list: Array[Dictionary] = [] # NoteManager가 파싱한 노트 데이터 (Dictionary 배열)
var note_object_scene = preload("res://scenes/gameplay/ingame/NoteObject.tscn")
var lane_nodes: Array[Node2D] = [] # GameGear의 Position2D 레인 노드들 저장


#region Godot Lifecycle Functions
#------------------------------------

func _ready():
	# 초기 상태 설정 및 로딩 시작
	pause_menu.hide()
	gameplay_ui.hide()
	loading_screen.show() # 로딩 화면 표시

	_start_loading_process()


func _physics_process(delta):
	# 게임 상태에 따라 매 프레임 실행되는 로직
	match current_state:
		GameState.PLAYING:
			_update_gameplay(delta)
		_:
			pass # 다른 상태에서는 아무것도 안 함


#endregion

#region Loading and Initialization
#------------------------------------

# 데이터 로딩 및 파싱 프로세스 시작
func _start_loading_process():
	print("데이터 로딩 시작...")
	# 1. 전역 데이터 가져오기 (GameplayData 싱글톤)
	if not _load_data_from_globals():
		return # 필수 데이터 없으면 중단

	# 2. 채보 파일 로드 및 파싱 (NoteManager 사용)
	if not _load_chart_data():
		return # 채보 로드 실패 시 중단

	# 3. GameGear 노드 레퍼런스 설정
	game_gear_node = gameplay_ui.get_node_or_null("GameGear")
	if game_gear_node == null:
		printerr("[ERROR] GameplayUI에 GameGear 씬이 인스턴스화되지 않았습니다.")
		return

	# 4. 레인 노드(Position2D) 레퍼런스 저장
	var lane_container = game_gear_node.get_node_or_null("LaneContainer")
	if lane_container == null:
		printerr("[ERROR] GameGear.tscn에 'LaneContainer'가 없습니다.")
		return
	for i in range(GlobalEnums.Lane.SIDE_R + 1): # 0부터 6까지 (7개 레인)
		var lane_node = lane_container.get_child(i)
		if lane_node is Node2D: # Position2D는 Node2D를 상속함
			lane_nodes.append(lane_node)
		else:
			printerr("[ERROR] LaneContainer의 자식 노드가 Node2D 타입이 아닙니다: ", i)
			return # 레인 설정 실패 시 중단

	# 5. 로딩 완료 대기 및 게임 시작 카운트다운 전환
	loading_timer.start(2.0) # 최소 로딩 시간 2초 설정
	await loading_timer.timeout
	_transition_to_countdown()


# GameplayData 싱글톤에서 선택된 곡/난이도 정보 가져오기
func _load_data_from_globals() -> bool:
	selected_song_data = GameplayData.selected_song_data
	selected_difficulty_data = GameplayData.selected_difficulty_data

	if selected_song_data.is_empty() or selected_difficulty_data.is_empty():
		printerr("[ERROR] GameplayData에 곡 또는 난이도 정보가 없습니다.")
		get_tree().change_scene_to_file("res://scenes/gameplay/select_song/select_song.tscn") # 선택 화면으로 복귀
		return false
	return true


# 채보 파일(.json) 로드 및 NoteManager를 통해 파싱
func _load_chart_data() -> bool:
	var chart_path = selected_difficulty_data.get("path")
	if chart_path == null or not FileAccess.file_exists(chart_path):
		printerr("[ERROR] 채보 파일을 찾을 수 없습니다: ", chart_path)
		get_tree().change_scene_to_file("res://scenes/gameplay/select_song/select_song.tscn")
		return false

	var file = FileAccess.open(chart_path, FileAccess.READ)
	var content = file.get_as_text()
	file.close()

	var parse_result = JSON.parse_string(content)
	if parse_result == null:
		printerr("[ERROR] 채보 JSON 파싱 실패: ", chart_path)
		get_tree().change_scene_to_file("res://scenes/gameplay/select_song/select_song.tscn")
		return false

	chart_data = parse_result # 원본 데이터 저장
	note_manager.parse_chart(chart_data) # NoteManager에게 파싱 요청
	parsed_note_list = note_manager.parsed_note_list # 파싱된 결과(Dictionary 배열) 저장

	if parsed_note_list.is_empty():
		print("[WARNING] 파싱된 노트가 없습니다. 빈 채보일 수 있습니다.")
		# 빈 채보라도 게임은 진행 가능하도록 일단 true 반환

	print("채보 로딩 및 파싱 완료. 노트 수: ", parsed_note_list.size())
	return true


# 로딩 완료 후 게임 시작 전 카운트다운 상태로 전환
func _transition_to_countdown():
	print("로딩 완료. 게임 시작 카운트다운으로 전환합니다.")
	loading_screen.hide()
	gameplay_ui.show()
	current_state = GameState.COUNTDOWN

	# 음악 로드 (재생은 아직 안 함)
	var audio_path = selected_song_data.get("audio_path")
	if audio_path and FileAccess.file_exists(audio_path):
		music_player.stream = load(audio_path)
	else:
		printerr("[ERROR] 음악 파일을 찾을 수 없습니다: ", audio_path)
		# 음악 없이 진행하거나, 선택 화면으로 복귀하는 로직 추가 가능

	# 2초 후 게임 시작
	start_delay_timer.start(2.0)
	await start_delay_timer.timeout
	_start_game()


#endregion

#region Gameplay Logic
#------------------------------------

# 실제 게임 시작 (음악 재생, 노트 스폰 시작)
func _start_game():
	print("게임 시작!")
	current_state = GameState.PLAYING
	current_song_time_ms = 0.0 # 시간 초기화
	note_spawn_index = 0 # 스폰 인덱스 초기화
	active_notes.clear() # 활성 노트 배열 초기화

	if music_player.stream:
		music_player.play()
	else:
		print("[WARNING] 음악 스트림이 없어 재생할 수 없습니다.")


# 매 프레임 게임플레이 업데이트 (음악 시간 동기화, 노트 스폰/이동)
func _update_gameplay(delta):
	# 1. 음악 재생 시간 업데이트
	if music_player.is_playing():
		current_song_time_ms = music_player.get_playback_position() * 1000.0
	else:
		# 음악이 아직 시작 안 했거나 끝났을 경우 (오차 보정 필요 시 delta 사용)
		# current_song_time_ms += delta * 1000.0
		# 혹은 게임 종료 로직 추가 (마지막 노트 시간 기준)
		# if current_state == GameState.PLAYING and not _check_game_end_condition():
		#     _show_result_screen() # 예시: 게임 종료 조건 확인 후 결과 표시
		pass

	# 2. 노트 스폰 확인
	# parsed_note_list는 시간순으로 정렬되어 있다고 가정
	while note_spawn_index < parsed_note_list.size():
		var next_note_data = parsed_note_list[note_spawn_index]
		# 현재 시간 + 노트가 판정선까지 오는 시간 >= 노트의 시간 이면 스폰
		# 즉, 노트가 화면에 보여야 할 시점보다 약간 미리 스폰
		var time_to_judge_sec = judge_line_y / note_speed_pixels_per_sec
		if current_song_time_ms / 1000.0 + time_to_judge_sec >= next_note_data.time_ms / 1000.0:
			_spawn_note_object(next_note_data)
			note_spawn_index += 1
		else:
			break # 다음 노트는 아직 스폰할 시간 아님

	# [FIX] 안전한 노트 제거 로직 적용
	# 3. 활성 노트 위치 업데이트 및 제거할 노트 기록
	var notes_to_remove: Array = [] # 제거할 노드를 임시 저장할 배열 (타입 Array로 변경)
	for note_obj in active_notes:
		# is_instance_valid() 체크 필수!
		if is_instance_valid(note_obj):
			# NoteObject 타입으로 캐스팅하여 함수 호출
			(note_obj as NoteObject).update_position(current_song_time_ms, judge_line_y)

			# 화면 밖으로 완전히 나갔는지 확인하여 제거 목록에 추가
			# NoteObject 내부의 queue_free() 호출 시점과 충돌하지 않도록
			# 충분히 큰 여유 공간(예: 200px)을 줍니다.
			if note_obj.position.y > get_viewport_rect().size.y + 200:
				notes_to_remove.append(note_obj)
				# 여기서 queue_free()를 직접 호출하지 않습니다!
		else:
			# 이미 제거된 노드가 배열에 남아있는 경우, 제거 목록에 추가
			notes_to_remove.append(note_obj) # null 인스턴스도 제거 대상

	# 4. 순회가 끝난 후 안전하게 노트 제거
	if not notes_to_remove.is_empty():
		for note_to_remove in notes_to_remove:
			active_notes.erase(note_to_remove) # 배열에서만 제거
			# 실제 노드 제거는 NoteObject가 스스로 하거나,
			# 아래처럼 is_instance_valid 체크 후 여기서 할 수도 있습니다.
			if is_instance_valid(note_to_remove):
				print("[DEBUG] Safely freeing note from ingame.gd: ", (note_to_remove as NoteObject).note_data.time_ms)
				note_to_remove.queue_free() # 여기서 제거하기로 결정


# 노트 객체(씬) 생성 및 초기화
func _spawn_note_object(note_data: Dictionary):
	# 1. 레인 노드(Position2D) 가져오기
	var lane_container = game_gear_node.get_node_or_null("LaneContainer")
	if lane_container == null:
		printerr("[ERROR] GameGear.tscn에 'LaneContainer'가 없습니다.")
		return

	# note_data.lane은 GlobalEnums.Lane 열거형 (정수 0~6)입니다.
	if note_data.lane < 0 or note_data.lane >= lane_nodes.size():
		printerr("[ERROR] 유효하지 않은 레인 인덱스입니다: ", note_data.lane)
		return
	var lane_node: Node2D = lane_nodes[note_data.lane] # 저장된 레퍼런스 사용

	# 2. 노트 객체(NoteObject 씬) 생성
	var note_obj = note_object_scene.instantiate() as NoteObject # 타입 캐스팅

	# 3. 노트 초기 위치 설정 (레인의 X 좌표, Y는 0 또는 화면 상단 밖)
	note_obj.position = Vector2(lane_node.position.x, -100) # 화면 상단 밖에서 시작 (-100)

	# 4. 노트 객체 초기화 (데이터 전달)
	note_obj.init(note_data, note_speed_pixels_per_sec, judge_line_y)

	# 5. 게임 기어 노드(GameGear)의 자식으로 추가하여 화면에 표시
	game_gear_node.add_child(note_obj)

	# 6. 활성 노트 목록에 추가하여 관리 시작
	active_notes.push_back(note_obj)


#endregion

#region Placeholder Functions (To be implemented)
#------------------------------------

# 게임 종료 조건 확인 (예시: 마지막 노트 시간 기준)
# func _check_game_end_condition() -> bool:
#	 if parsed_note_list.is_empty(): return false # 노트 없으면 안 끝남
#	 var last_note_time_ms = parsed_note_list.back().time_ms
#	 var game_end_time_ms = last_note_time_ms + 1000.0 # 마지막 노트 1초 후
#	 return current_song_time_ms <= game_end_time_ms

func _show_result_screen():
	print("결과 화면 표시 (구현 필요)")
	current_state = GameState.SHOW_RESULT
	# 음악 페이드 아웃, 결과 계산/표시, 3초 후 씬 전환 로직...

func _handle_input(event):
	print("입력 처리 (구현 필요)")
	# 판정 로직...

func _pause_game():
	print("게임 일시정지 (구현 필요)")
	current_state = GameState.PAUSED
	get_tree().paused = true
	pause_menu.show()

func _resume_game():
	print("게임 재개 (구현 필요)")
	pause_menu.hide()
	# 3초 카운트다운 후 current_state = GameState.PLAYING, get_tree().paused = false
	# 입력 방지 타이머 시작...

func _restart_game():
	print("게임 다시 시작 (구현 필요)")
	get_tree().paused = false # 일시정지 상태였다면 해제
	get_tree().reload_current_scene()

#endregion
