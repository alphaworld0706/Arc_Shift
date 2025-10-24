extends Node # Autoload 스크립트는 Node를 상속해야 합니다.

# 노트 종류 열거형
enum NoteType { TAP, LONG, SWIPE }

# 7개 라인 열거형 (인덱스 0~6에 해당)
enum Lane { SIDE_L, MID_1, MID_2, MID_3, MID_4, MID_5, SIDE_R }
