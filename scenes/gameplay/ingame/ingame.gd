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

# -- 노트 관리 변수 --
var note_spawn_index: int = 0
var current_song_time_ms: float = 0.0
var active_notes: Array[NoteObject] = []
var game_gear_node: Control # GameGear 씬 인스턴스 저장

# -- 게임 데이터 변수 --
var selected_song_data: Dictionary
var selected_difficulty_data: Dictionary
var chart_data: Dictionary # 파싱 전 원본 채보 데이터

# -- 노트 스폰/관리용 변수 --
var parsed_note_list: Array[Dictionary] = [] # NoteManager가 파싱한 노트 데이터 (Dictionary 배열)
var note_object_scene = preload("res://scenes/gameplay/ingame/NoteObject.tscn")
# [MODIFIED] Rail 배열을 사용합니다.
var rails: Array[Rail] = []


#region Godot Lifecycle Functions
#------------------------------------

# [MODIFIED] _ready 함수가 _start_loading_process의 완료를 기다리도록 await 추가
func _ready():
	# 초기 상태 설정 및 로딩 시작
	pause_menu.hide()
	gameplay_ui.hide()
	loading_screen.show() # 로딩 화면 표시

	# _start_loading_process 함수가 코루틴이므로
	# 함수 실행이 완료될 때까지 'await'로 기다립니다.
	await _start_loading_process()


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

	# [MODIFIED] 레일 노드(Rail) 레퍼런스 저장
	var rail_container = game_gear_node.get_node_or_null("RailContainer")
	if rail_container == null:
		printerr("[ERROR] GameGear.tscn에 'RailContainer'가 없습니다.")
		return
		
	# [MODIFIED] 8개의 레일을 가져옵니다.
	var expected_rail_count = 8
	if rail_container.get_child_count() != expected_rail_count:
		printerr("[CRITICAL ERROR] GameGear.tscn의 'RailContainer'에 설정된 자식 노드 수가 잘못되었습니다.")
		printerr("  > 기대 값: %d 개 (레일 8개)" % expected_rail_count)
		printerr("  > 실제 값: %d 개" % rail_container.get_child_count())
		return

	# Rail_0 부터 Rail_7 까지 순서대로 배열에 추가
	for i in range(expected_rail_count): # 0부터 7까지
		var rail_node = rail_container.get_child(i)
		if rail_node is Rail: # Rail 타입인지 확인
			rails.append(rail_node)
		else:
			printerr("[ERROR] RailContainer의 자식 노드가 Rail 타입이 아닙니다: ", i)
			return 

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
# [FIX] 매개변수가 사용되지 않으므로 underscore(_)를 붙여 경고를 제거합니다.
func _update_gameplay(_delta):
	# 1. 음악 재생 시간 업데이트
	if music_player.is_playing():
		current_song_time_ms = music_player.get_playback_position() * 1000.0
	else:
		# 음악이 아직 시작 안 했거나 끝났을 경우 (오차 보정 필요 시 delta 사용)
		# current_song_time_ms += delta * 1000.0
		pass

	# 2. 노트 스폰 확인
	# parsed_note_list는 시간순으로 정렬되어 있다고 가정
	while note_spawn_index < parsed_note_list.size():
		var next_note_data = parsed_note_list[note_spawn_index]
		
		# [MODIFIED] 스폰 타이밍 계산 (기준 레일 0번 사용)
		if rails.is_empty(): break # 레일 없으면 스폰 중지
		var reference_rail = rails[0]
		var judge_y = reference_rail.global_position.y + reference_rail.judge_y
		var top_y = reference_rail.global_position.y + reference_rail.top_y
		
		var time_to_judge_sec = 0.0
		if (judge_y - top_y) != 0:
			time_to_judge_sec = (judge_y - top_y) / note_speed_pixels_per_sec

		if time_to_judge_sec == 0:
			print("[WARNING] Rail height is 0, cannot calculate spawn time. Using 1s fallback.")
			time_to_judge_sec = 1.0 # 예외 처리
		
		if current_song_time_ms / 1000.0 + time_to_judge_sec >= next_note_data.time_ms / 1000.0:
			_spawn_note_object(next_note_data)
			note_spawn_index += 1
		else:
			break # 다음 노트는 아직 스폰할 시간 아님

	# 3. 활성 노트 위치 업데이트 및 안전한 제거
	var notes_to_remove: Array = [] 
	for note_obj in active_notes:
		if is_instance_valid(note_obj):
			# [MODIFIED] NoteObject.gd가 스스로 위치를 계산합니다.
			note_obj.update_position(current_song_time_ms)
		else:
			notes_to_remove.append(note_obj)

	# 4. 순회가 끝난 후 안전하게 노트 제거
	if not notes_to_remove.is_empty():
		for note_to_remove in notes_to_remove:
			active_notes.erase(note_to_remove) 
			# NoteObject.gd 내부에서 queue_free()를 호출하므로, 
			# 여기서는 배열에서만 제거합니다.


# 노트 객체(씬) 생성 및 초기화
func _spawn_note_object(note_data: Dictionary):
	# 1. [MODIFIED] 레인(Rail) 두 개 가져오기
	var lane_index = note_data.lane # 0~6
	
	# 레인 인덱스(0~6)는 레일 배열(0~7)에서 (i) 와 (i+1) 에 해당
	if lane_index < 0 or (lane_index + 1) >= rails.size():
		printerr("[ERROR] 유효하지 않은 레인 인덱스이거나 레일이 부족합니다: ", lane_index)
		return
	
	var left_rail: Rail = rails[lane_index]
	var right_rail: Rail = rails[lane_index + 1]

	# 2. 노트 객체(NoteObject 씬) 생성
	var note_obj = note_object_scene.instantiate() as NoteObject 

	# 3. [MODIFIED] 노트 객체 초기화 (새로운 init 함수 호출)
	note_obj.init(note_data, left_rail, right_rail, note_speed_pixels_per_sec)

	# 4. 게임 기어 노드(GameGear)의 자식으로 추가하여 화면에 표시
	game_gear_node.add_child(note_obj)

	# 5. 활성 노트 목록에 추가하여 관리 시작
	active_notes.push_back(note_obj)


#endregion

#region Placeholder Functions (To be implemented)
#------------------------------------

func _show_result_screen():
	print("결과 화면 표시 (구현 필요)")
	current_state = GameState.SHOW_RESULT
	# 음악 페이드 아웃, 결과 계산/표시, 3초 후 씬 전환 로직...

# [FIX] 매개변수가 사용되지 않으므로 underscore(_)를 붙여 경고를 제거합니다.
func _handle_input(_event):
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
	current_state = GameState.PLAYING
	get_tree().paused = false

func _restart_game():
	print("게임 다시 시작 (구현 필요)")
	get_tree().paused = false # 일시정지 상태였다면 해제
	get_tree().reload_current_scene()

#endregion
