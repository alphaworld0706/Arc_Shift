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
@onready var judgement_label = $GameplayUI/JudgementLabel # (임시) 판정 표시용 레이블

# -- 게임 상태 --
enum GameState { LOADING, READY, COUNTDOWN, PLAYING, PAUSED, SHOW_RESULT, TRANSITIONING }
var current_state = GameState.LOADING

# -- 게임 설정 변수 --
@export var note_speed_pixels_per_sec: float = 1000.0 # 노트 낙하 속도

# -- 판정 타이밍 (밀리초) --
const PERFECT_MS = 30
const GREAT_MS = 60
const GOOD_MS = 100
const MISS_MS = 150 # 이 시간 이후에 치면 Miss, 이 시간 전에 치면 Fast

# -- 노트 관리 변수 --
var note_spawn_index: int = 0
var current_song_time_ms: float = 0.0
var active_notes_by_lane: Array = [] # Array[Array[NoteObject]]
var notes_to_remove: Array[NoteObject] = [] 
var game_gear_node: Control 

# -- 게임 데이터 변수 --
var selected_song_data: Dictionary
var selected_difficulty_data: Dictionary
var chart_data: Dictionary 

# -- 노트 스폰/관리용 변수 --
var parsed_note_list: Array[Dictionary] = [] 
var note_object_scene = preload("res://scenes/gameplay/ingame/NoteObject.tscn")
var rails: Array[Rail] = []

# GameGear의 역변환 행렬을 저장할 변수
var game_gear_transform_inv: Transform2D

#region Godot Lifecycle Functions
#------------------------------------

func _ready():
	pause_menu.hide()
	gameplay_ui.hide()
	loading_screen.show() 
	
	if judgement_label == null:
		judgement_label = Label.new()
		judgement_label.text = "JUDGEMENT"
		judgement_label.set_anchors_preset(Control.PRESET_CENTER)
		gameplay_ui.add_child(judgement_label)

	start_delay_timer.timeout.connect(_on_start_delay_timer_timeout)
	start_delay_timer.one_shot = true
	
	await _start_loading_process()

# [MODIFIED] 1번 문제: 입력 처리를 _input (이벤트 기반)으로 변경
func _input(event):
	# F5 재시작 (정확한 타이밍을 위해 "just pressed" 사용)
	if event.is_action_pressed("debug_restart", true):
		print("DEBUG: Restarting game state...")
		_restart_game()
		return
		
	# 게임 플레이 중이 아니면 입력 무시
	if current_state != GameState.PLAYING:
		return
		
	# 마우스 이동 등 불필요한 이벤트 무시
	if not (event is InputEventKey or event is InputEventScreenTouch or event is InputEventJoypadButton):
		return

	# [MODIFIED] 올바른 이벤트 함수 사용 및 'if'로 동시입력 처리
	# 두 번째 'true' 인자가 'just_pressed'와 동일하게 작동합니다.
	if event.is_action_pressed("lane_1", true):
		_process_lane_input(GlobalEnums.Lane.SIDE_L)
	if event.is_action_pressed("lane_2", true):
		_process_lane_input(GlobalEnums.Lane.MID_1)
	if event.is_action_pressed("lane_3", true):
		_process_lane_input(GlobalEnums.Lane.MID_2)
	if event.is_action_pressed("lane_4", true):
		_process_lane_input(GlobalEnums.Lane.MID_3)
	if event.is_action_pressed("lane_5", true):
		_process_lane_input(GlobalEnums.Lane.MID_4)
	if event.is_action_pressed("lane_6", true):
		_process_lane_input(GlobalEnums.Lane.MID_5)
	if event.is_action_pressed("lane_7", true):
		_process_lane_input(GlobalEnums.Lane.SIDE_R)


# [MODIFIED] _physics_process -> _process로 변경 (판정 Jitter 해결)
func _process(delta):
	match current_state:
		GameState.PLAYING:
			_update_gameplay(delta)
		GameState.READY:
			pass
		_:
			pass 


#endregion

#region Loading and Initialization
#------------------------------------

func _start_loading_process():
	print("데이터 로딩 시작...")
	
	_clear_all_notes() 
	for i in 7: 
		active_notes_by_lane.append([]) 
	
	if GameplayData.selected_song_data == null or GameplayData.selected_difficulty_data == null:
		print("[WARNING] GameplayData is empty. Using DEBUG data.")
		if not _load_debug_data(): 
			printerr("[ERROR] Failed to load debug data.")
			return
	
	if not _load_data_from_globals(): return
	if not _load_chart_data(): return

	game_gear_node = gameplay_ui.get_node_or_null("GameGear")
	if game_gear_node == null:
		printerr("[ERROR] GameplayUI에 GameGear 씬이 인스턴스화되지 않았습니다.")
		return

	game_gear_transform_inv = game_gear_node.get_global_transform_with_canvas().affine_inverse()

	var rail_container = game_gear_node.get_node_or_null("RailContainer")
	if rail_container == null:
		printerr("[ERROR] GameGear.tscn에 'RailContainer'가 없습니다.")
		return
		
	var expected_rail_count = 8
	if rail_container.get_child_count() != expected_rail_count:
		printerr("[CRITICAL ERROR] 'RailContainer'의 자식 노드 수가 잘못되었습니다. (기대: %d, 실제: %d)" % [expected_rail_count, rail_container.get_child_count()])
		return

	rails.clear() 
	for i in range(expected_rail_count): 
		var rail_node = rail_container.get_child(i)
		if rail_node is Rail:
			rails.append(rail_node)
		else:
			printerr("[ERROR] RailContainer의 자식 노드가 Rail 타입이 아닙니다: ", i)
			return 

	loading_timer.start(2.0) 
	await loading_timer.timeout
	
	_transition_to_ready()


func _load_debug_data() -> bool:
	var song_id = "example_no_commercial"
	var category_path = "res://song/Original/" 
	
	GameplayData.selected_song_data = {
		"title": "Debug Song",
		"artist": "Debug Artist",
		"bpm_string": "150",
		"audio_path": category_path + "example_no_commercial.ogg"
	}
	
	GameplayData.selected_difficulty_data = {
		"difficulty": "EZ", 
		"level": 2, 
		"file": "Chart/example_Chart_EZ.json",
		"path": category_path + "Chart/example_Chart_EZ.json"
	}
	
	if not FileAccess.file_exists(GameplayData.selected_song_data.audio_path) or \
	   not FileAccess.file_exists(GameplayData.selected_difficulty_data.path):
		printerr("[ERROR] Debug data files not found. Check paths.")
		printerr("Audio path: %s" % GameplayData.selected_song_data.audio_path)
		printerr("Chart path: %s" % GameplayData.selected_difficulty_data.path)
		return false
		
	return true


func _load_data_from_globals() -> bool:
	selected_song_data = GameplayData.selected_song_data
	selected_difficulty_data = GameplayData.selected_difficulty_data

	if selected_song_data.is_empty() or selected_difficulty_data.is_empty():
		printerr("[ERROR] GameplayData에 곡 또는 난이도 정보가 없습니다.")
		get_tree().change_scene_to_file("res://scenes/gameplay/select_song/select_song.tscn")
		return false
	return true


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

	chart_data = parse_result 
	note_manager.parse_chart(chart_data) 
	
	note_manager.parsed_note_list.sort_custom(func(a, b): return a.time_ms < b.time_ms)
	parsed_note_list = note_manager.parsed_note_list 

	if parsed_note_list.is_empty():
		print("[WARNING] 파싱된 노트가 없습니다.")

	print("채보 로딩 및 파싱 완료. 노트 수: ", parsed_note_list.size())
	return true


func _transition_to_ready():
	print("로딩 완료. READY 상태로 전환합니다.")
	loading_screen.hide()
	gameplay_ui.show()
	current_state = GameState.READY
	current_song_time_ms = 0.0 
	note_spawn_index = 0 

	var audio_path = selected_song_data.get("audio_path")
	if audio_path and FileAccess.file_exists(audio_path):
		music_player.stream = load(audio_path)
	else:
		printerr("[ERROR] 음악 파일을 찾을 수 없습니다: ", audio_path)

	_update_gameplay(0.0) 

	start_delay_timer.wait_time = 1.0
	start_delay_timer.start()


func _on_start_delay_timer_timeout():
	_start_game()


#endregion

#region Gameplay Logic
#------------------------------------

func _start_game():
	print("게임 시작!")
	current_state = GameState.PLAYING
	
	if music_player.stream:
		music_player.play()
	else:
		print("[WARNING] 음악 스트림이 없어 재생할 수 없습니다.")

# [REMOVED] _handle_input_polling() 함수는 _input()으로 대체됨


func _update_gameplay(delta):
	if current_state == GameState.PLAYING:
		if music_player.is_playing():
			current_song_time_ms = music_player.get_playback_position() * 1000.0
		else:
			pass 
	
	# ---
	# 1. 노트 스폰 확인
	# ---
	while note_spawn_index < parsed_note_list.size():
		var next_note_data = parsed_note_list[note_spawn_index]
		
		if rails.is_empty(): break 
		
		var reference_rail = rails[0]
		var local_top_y = (game_gear_transform_inv * Vector2(0, reference_rail.get_global_top_y())).y
		var local_judge_y = (game_gear_transform_inv * Vector2(0, reference_rail.get_global_judge_y())).y
		
		var time_to_judge_sec = 0.0
		var distance = local_judge_y - local_top_y
		
		if distance > 0 and note_speed_pixels_per_sec > 0:
			time_to_judge_sec = distance / note_speed_pixels_per_sec
		if time_to_judge_sec <= 0: time_to_judge_sec = 1.0 
		
		var time_to_judge_ms = time_to_judge_sec * 1000.0
		
		var spawn_time_ms = next_note_data.time_ms - time_to_judge_ms
		
		if current_song_time_ms >= spawn_time_ms:
			_spawn_note_object(next_note_data)
			note_spawn_index += 1
		else:
			break 

	# ---
	# 2. 활성 노트 업데이트
	# ---
	notes_to_remove.clear() 
	
	for lane_array in active_notes_by_lane:
		for note_obj in lane_array:
			if is_instance_valid(note_obj):
				var wants_to_die = note_obj.update_position(current_song_time_ms)
				
				if current_state == GameState.PLAYING:
					if wants_to_die:
						if not notes_to_remove.has(note_obj): 
							notes_to_remove.append(note_obj)
							_show_judgement("Miss (Off-screen)") 
						continue 
					
					var time_diff = note_obj.note_data.time_ms - current_song_time_ms
					if time_diff < -MISS_MS: 
						if not notes_to_remove.has(note_obj): 
							notes_to_remove.append(note_obj)
							_show_judgement("Miss (Late)") 
			else:
				if not notes_to_remove.has(note_obj):
					notes_to_remove.append(note_obj) 

	# ---
	# 3. 순회가 끝난 후 안전하게 노트 제거
	# ---
	if not notes_to_remove.is_empty():
		for note_to_remove in notes_to_remove:
			if is_instance_valid(note_to_remove):
				var lane_index = note_to_remove.note_data.lane
				active_notes_by_lane[lane_index].erase(note_to_remove) 
				note_to_remove.queue_free()
			else:
				for lane_array in active_notes_by_lane:
					if lane_array.has(note_to_remove):
						lane_array.erase(note_to_remove)
						break


func _spawn_note_object(note_data: Dictionary):
	var lane_index = note_data.lane # 0~6
	
	if lane_index < 0 or (lane_index + 1) >= rails.size():
		printerr("[ERROR] 유효하지 않은 레인 인덱스이거나 레일이 부족합니다: ", lane_index)
		return
	
	var left_rail: Rail = rails[lane_index]
	var right_rail: Rail = rails[lane_index + 1]

	var note_obj = note_object_scene.instantiate() as NoteObject 
	
	note_obj.init(note_data, left_rail, right_rail, note_speed_pixels_per_sec, game_gear_node)
	
	game_gear_node.add_child(note_obj)
	active_notes_by_lane[lane_index].push_back(note_obj)


func _process_lane_input(lane_index: int):
	var lane_array: Array = active_notes_by_lane[lane_index]
	
	if lane_array.is_empty():
		return 
		
	var target_note: NoteObject = lane_array[0]

	if target_note.note_data.note_type != GlobalEnums.NoteType.TAP:
		return

	var time_diff = target_note.note_data.time_ms - current_song_time_ms
		
	# 2번 문제: GOOD 판정 범위(GOOD_MS)를 벗어난 입력은 무시
	if abs(time_diff) > GOOD_MS:
		return

	if abs(time_diff) <= PERFECT_MS:
		_show_judgement("PERFECT")
	elif abs(time_diff) <= GREAT_MS:
		_show_judgement("GREAT")
	elif abs(time_diff) <= GOOD_MS:
		_show_judgement("GOOD")
	
	active_notes_by_lane[lane_index].pop_front() 
	target_note.queue_free()

func _show_judgement(judgement_text: String):
	if is_instance_valid(judgement_label):
		judgement_label.text = judgement_text
	print(judgement_text)

#endregion

#region Placeholder Functions (To be implemented)
#------------------------------------

func _show_result_screen():
	print("결과 화면 표시 (구현 필요)")
	current_state = GameState.SHOW_RESULT

func _pause_game():
	print("게임 일시정지 (구현 필요)")
	current_state = GameState.PAUSED
	get_tree().paused = true
	pause_menu.show()

func _resume_game():
	print("게임 재개 (구현 필요)")
	pause_menu.hide()
	current_state = GameState.PLAYING
	get_tree().paused = false

func _restart_game():
	print("게임 상태 초기화 및 1초 후 재시작...")
	get_tree().paused = false
	music_player.stop()
	
	start_delay_timer.stop()
	
	current_state = GameState.LOADING 
	
	_clear_all_notes()
	
	note_spawn_index = 0
	current_song_time_ms = 0.0
	
	_transition_to_ready()

func _clear_all_notes():
	for lane_array in active_notes_by_lane:
		for note_obj in lane_array:
			if is_instance_valid(note_obj):
				note_obj.queue_free()
		lane_array.clear()

#endregion
