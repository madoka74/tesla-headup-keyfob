# 물방울 그림 뽑기용 소스 모으기: 앱 파일 중 캐릭터 그리기에 필요한 것만 복사하고,
# 차(CarStore)·메인 화면에 묶인 부분만 떼어 냄. 앱 코드는 안 바꿈.
# 사용: python3 tools/droprender/prep.py <앱 App 폴더> <출력 폴더> [바꿔 볼 파일 폴더]
# 세 번째 폴더(tools/droprender/try)에 같은 이름 파일이 있으면 그것을 씀 → 앱을 안 바꾸고 고친 그림을 먼저 봄
import sys, os, re
src, dst = sys.argv[1], sys.argv[2]
trial = sys.argv[3] if len(sys.argv) > 3 else None
os.makedirs(dst, exist_ok=True)
FILES = ["Drop.swift", "DropLibrary.swift", "DropWorld.swift", "Face.swift", "FaceLibrary.swift",
         "FacePreview.swift", "FaceDrive.swift", "DriveLog.swift", "Orientation.swift"]

def cut_block(text, start):
    """start 문자열로 시작하는 블록을 짝 맞는 } 까지 지움"""
    i = text.find(start)
    if i < 0:
        raise SystemExit("못 찾음: " + start)
    j = text.find("{", i)
    d = 0
    for k in range(j, len(text)):
        if text[k] == "{": d += 1
        elif text[k] == "}":
            d -= 1
            if d == 0:
                return text[:i] + text[k + 1:]
    raise SystemExit("짝 안 맞음: " + start)

def stub_body(text, start, body):
    """함수 몸통을 body로 바꿈 (왕눈이 눈 그리기처럼 물방울에 안 쓰는 것: 시뮬레이터용 따로 컴파일 시 타입 검사 시간이 넘침)"""
    i = text.find(start)
    if i < 0:
        raise SystemExit("못 찾음: " + start)
    j = text.find("{", i)
    d = 0
    for k in range(j, len(text)):
        if text[k] == "{": d += 1
        elif text[k] == "}":
            d -= 1
            if d == 0:
                return text[:j] + "{ " + body + " }" + text[k + 1:]

def grab_block(text, start):
    i = text.find(start)
    j = text.find("{", i)
    d = 0
    for k in range(j, len(text)):
        if text[k] == "{": d += 1
        elif text[k] == "}":
            d -= 1
            if d == 0:
                return text[i:k + 1]

for f in FILES:
    path = os.path.join(src, f)
    if trial and os.path.exists(os.path.join(trial, f)):
        path = os.path.join(trial, f)
        print("바꿔 봄:", f)
    t = open(path, encoding="utf-8").read()
    if f == "Face.swift":
        t = cut_block(t, "extension FaceInput {\n    init(_ s: CarStore")
        t = cut_block(t, "struct FaceView: View {")
        t = stub_body(t, "private static func drawEye(", "return 0")
        t = stub_body(t, "private static func drawMouth(", "")
        t = stub_body(t, "private static func drawFX(", "")
    open(os.path.join(dst, f), "w", encoding="utf-8").write(t)
main = open(os.path.join(src, "MainView.swift"), encoding="utf-8").read()
cw = re.search(r"struct CameraCard: View \{\s*(?:[^\n]*\n)*?\s*static let width: CGFloat = ([0-9.]+)", main).group(1)
open(os.path.join(dst, "Palette.swift"), "w", encoding="utf-8").write(
    "import SwiftUI\n\n" + grab_block(main, "enum Palette {") + "\n\nenum CameraCard { static let width: CGFloat = " + cw + " }\n")
print("ok", len(FILES) + 1, "files")
