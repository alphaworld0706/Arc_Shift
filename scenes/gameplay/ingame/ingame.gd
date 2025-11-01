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
# [DEPRECATED] @export var judge_line_y: float = 880.0 # LanePath가 이 정보를 가짐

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
# [MODIFIED] Node2D 대신 LanePath 배열을 사용합니다.
var lane_paths: Array[LanePath] = []


#region Godot Lifecycle Functions
#------------------------------------

func _ready():
	pause_menu.hide()
	gameplay_ui.hide()
	loading_screen.show() 

	_start_loading_process()


func _physics_process(delta):
	match current_state:
		GameState.PLAYING:
			_update_gameplay(delta)
		_:
			pass 


#endregion

#region Loading and Initialization
#------------------------------------

func _start_loading_process():
	print("데이터 로딩 시작...")
	if not _load_data_from_globals():
		return 

	if not _load_chart_data():
		return 

	game_gear_node = gameplay_ui.get_node_or_null("GameGear")
	if game_gear_node == null:
		printerr("[ERROR] GameplayUI에 GameGear 씬이 인스턴스화되지 않았습니다.")
		return

	# [MODIFIED] 레인 노드(LanePath) 레퍼런스 저장
	var lane_container = game_gear_node.get_node_or_null("LanePathsContainer")
	if lane_container == null:
		printerr("[ERROR] GameGear.tscn에 'LanePathsContainer'가 없습니다.")
		return
		
	# LanePath_L, LanePath_1, ... LanePath_R 순서대로 가져옵니다.
	for i in range(GlobalEnums.Lane.SIDE_R + 1): # 0부터 6까지 (7개 레인)
		var lane_node = lane_container.get_child(i)
		if lane_node is LanePath: # LanePath 타입인지 확인
			lane_paths.append(lane_node)
		else:
			printerr("[ERROR] LanePathsContainer의 자식 노드가 LanePath 타입이 아닙니다: ", i)
			return 

	loading_timer.start(2.0) # 최소 로딩 시간 2초 설정
	await loading_timer.timeout
	_transition_to_countdown()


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
	parsed_note_list = note_manager.parsed_note_list 

	if parsed_note_list.is_empty():
		print("[WARNING] 파싱된 노트가 없습니다. 빈 채보일 수 있습니다.")

	print("채보 로딩 및 파싱 완료. 노트 수: ", parsed_note_list.size())
	return true


func _transition_to_countdown():
	print("로딩 완료. 게임 시작 카운트다운으로 전환합니다.")
	loading_screen.hide()
	gameplay_ui.show()
	current_state = GameState.COUNTDOWN

	var audio_path = selected_song_data.get("audio_path")
	if audio_path and FileAccess.file_exists(audio_path):
		music_player.stream = load(audio_path)
	else:
		printerr("[ERROR] 음악 파일을 찾을 수 없습니다: ", audio_path)

	start_delay_timer.start(2.0)
	await start_delay_timer.timeout
	_start_game()


#endregion

#region Gameplay Logic
#------------------------------------

func _start_game():
	print("게임 시작!")
	current_state = GameState.PLAYING
	current_song_time_ms = 0.0 
	note_spawn_index = 0 
	active_notes.clear() 

	if music_player.stream:
		music_player.play()
	else:
		print("[WARNING] 음악 스트림이 없어 재생할 수 없습니다.")


func _update_gameplay(delta):
	if music_player.is_playing():
		current_song_time_ms = music_player.get_playback_position() * 1000.0
	else:
		pass

	# 2. 노트 스폰 확인
	while note_spawn_index < parsed_note_list.size():
		var next_note_data = parsed_note_list[note_spawn_index]
		
		# [MODIFIED] 스폰 타이밍 계산
		# LanePath가 여러 개일 수 있으므로, 첫 번째 레인(0)의 정보를 기준으로 스폰 타이밍을 계산합니다.
		# (모든 레인의 낙하 시간이 동일하다고 가정)
		if lane_paths.is_empty(): break # 레인 없으면 스폰 중지
		var reference_path = lane_paths[0]
		var time_to_judge_sec = (reference_path.judge_y - reference_path.top_y) / note_speed_pixels_per_sec
		
		if current_song_time_ms / 1000.0 + time_to_judge_sec >= next_note_data.time_ms / 1000.0:
			_spawn_note_object(next_note_data)
			note_spawn_index += 1
		else:
			break 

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
			if is_instance_valid(note_to_remove):
				# NoteObject.gd 내부에서 queue_free()를 호출하므로, 
				# 여기서는 배열에서만 제거합니다.
				# (NoteObject.gd의 로직이 변경되어 여기서 queue_free()를 호출해야 할 수도 있음)
				pass


# 노트 객체(씬) 생성 및 초기화
func _spawn_note_object(note_data: Dictionary):
	# 1. 레인 경로(LanePath) 가져오기
	if note_data.lane < 0 or note_data.lane >= lane_paths.size():
		printerr("[ERROR] 유효하지 않은 레인 인덱스입니다: ", note_data.lane)
		return
	var lane_path: LanePath = lane_paths[note_data.lane] # 저장된 레퍼런스 사용

	# 2. 노트 객체(NoteObject 씬) 생성
	var note_obj = note_object_scene.instantiate() as NoteObject 

	# 3. [DEPRECATED] 노트 초기 위치 설정 (NoteObject.gd가 스스로 함)
	# note_obj.position = ... 

	# 4. [MODIFIED] 노트 객체 초기화 (새로운 init 함수 호출)
	note_obj.init(note_data, lane_path, note_speed_pixels_per_sec)

	# 5. 게임 기어 노드(GameGear)의 자식으로 추가하여 화면에 표시
	#    노트가 스스로 올바른 위치를 잡을 것입니다.
	game_gear_node.add_child(note_obj)

	# 6. 활성 노트 목록에 추가하여 관리 시작
	active_notes.push_back(note_obj)


#endregion

#region Placeholder Functions (To be implemented)
#------------------------------------

func _show_result_screen():
	print("결과 화면 표시 (구현 필요)")
	current_state = GameState.SHOW_RESULT

func _handle_input(event):
	print("입력 처리 (구현 필요)")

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
	print("게임 다시 시작 (구현 필요)")
	get_tree().paused = false
	get_tree().reload_current_scene()

#endregion
