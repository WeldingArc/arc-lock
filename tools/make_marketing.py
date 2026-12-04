"""App Store screenshots with a caption: 1320x2868 (6.9" iPhone) or, with --ipad, 2064x2752 (13" iPad); RGB, no alpha.
Usage: python3 tools/make_marketing.py <raw-shots-dir> <out-dir> [ko] [--ipad] [--set 120] [--sky <image>]
Raw shots come from the simulator in demo mode (see README: -demo YES -shot <name>). `--set 120`: the 1.2.0 captions
and shots; `--sky <image>`: that sky photo, blurred and darkened, as the page instead of the navy gradient. The 6.3"
slot takes the 6.9" pages resized to 1206x2622."""
import os
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONT = lambda w, size: ImageFont.truetype(os.path.join(ROOT, "App", "Fonts", f"Pretendard-{w}.otf"), size)

SHOTS = [
    # No price words anywhere in screenshots (App Review 2.3.7): the "paywall" half of the slogan lives in the
    # description and the README only.
    ("home", "Focus is a human right.", "Schedules, daily limits and time-outs\nfor apps and websites. Nothing held back."),
    ("place", "Locks where you are.", "Pick places on the map. Apps lock when\nyou arrive and open when you leave."),
    ("timeout", "Take a breather.", "After a stretch of use, a short break.\nIt starts over at the time you pick."),
    ("limits", "Limits that stick.", "See the minutes left. Used up means\nlocked until the limit resets."),
    ("editor", "No early exit.", "With Strict lock, a running block\ncan't be stopped or deleted."),
    ("appearance", "Make it yours.", "Five themes, each with\na matching app icon."),
    ("lockin", "Lock in for days.", "Freeze every rule. No loosening,\nno deleting apps."),
]
# Korean captions (filled in from the reviewed translation): name -> (title, subtitle)
SHOTS_KO = {
    "home": (
        "집중은 모두의 권리",
        "앱과 웹사이트 일정 설정\n스크린 타임을 직접 관리"
    ),
    "place": (
        "도착하면 잠깁니다",
        "지도에서 장소 선택\n도착하면 잠기고 떠나면 해제"
    ),
    "timeout": (
        "잠시 쉬어 가세요",
        "한동안 사용하면 잠시 쉬고\n정한 시각에 다시 시작"
    ),
    "limits": (
        "한도는 지켜집니다",
        "남은 시간 확인\n한도를 다 쓰면 초기화될 때까지 잠금"
    ),
    "editor": (
        "중간에 해제할 수 없어요",
        "강제 잠금 사용 시 실행 중인 차단을\n중지하거나 삭제할 수 없습니다."
    ),
    "appearance": (
        "내 취향대로",
        "다섯 가지 테마와\n어울리는 앱 아이콘"
    ),
    "lockin": (
        "며칠 동안 규칙 고정",
        "모든 규칙을 고정\n완화 및 앱 삭제 불가"
    )
}

# 1.2.0 (Sky, rings, widgets; `--set 120`): DRAFT captions for Josh's approval (build/release-check/appstore-1.2.0-
# drafts.md). Raw shots: Debug Arc Lock, `-demo YES -shot <name>`; "widgets" is composed from the widget gallery.
SHOTS_120 = [
    ("home", "Focus is a human right.", "Your day on one dial. Schedules, limits\nand time-outs for apps and websites."),
    ("newblock", "A ring for every kind.", "Schedules, daily limits, time-outs\nand places, each with its own face."),
    ("widgets", "On your Home Screen.", "What's blocked, what's left, and\ntoday against yesterday."),
    ("limit", "Limits that stick.", "See the minutes left. Used up means\nlocked until the limit resets."),
    ("timeout", "Take a breather.", "After a stretch of use, a short break.\nThen the apps open again."),
    ("place", "Locks where you are.", "Pick places on the map. Apps lock when\nyou arrive and open when you leave."),
    ("editor", "No early exit.", "With Strict lock, a running block\ncan't be stopped or deleted."),
    ("lockin", "Lock in for days.", "Freeze every rule. Only stricter\nchanges, no deleting apps."),
]
SHOTS_120_KO = {
    "home": ("집중은 모두의 권리", "하루를 한눈에 보는 다이얼\n앱과 웹사이트를 일정, 한도, 시간 제한으로"),
    "newblock": ("차단마다 다른 링", "일정, 일일 한도, 시간 제한,\n장소 기반 차단마다 다른 모양"),
    "widgets": ("홈 화면에서 바로", "차단 중인 것과 남은 시간,\n어제와 비교한 오늘"),
    "limit": ("한도는 지켜집니다", "남은 시간 확인\n다 쓰면 초기화될 때까지 잠금"),
    "timeout": ("잠시 쉬어 가세요", "한동안 사용하면 잠시 쉬고\n다시 열립니다"),
    "place": ("도착하면 잠깁니다", "지도에서 장소 선택\n도착하면 잠기고 떠나면 해제"),
    "editor": ("중간에 해제할 수 없어요", "강제 잠금 사용 시 실행 중인 차단을\n중지하거나 삭제할 수 없습니다"),
    "lockin": ("며칠 동안 잠금", "모든 규칙을 잠금\n더 엄격한 변경만 가능, 앱 삭제 불가"),
}

W, H = 1320, 2868
# sizes for the iPhone page; --ipad switches to the 13" iPad page (raw shots from the iPad Pro 13-inch simulator)
P = dict(title=104, sub=46, shot_w=990, radius=64, title_y=210, bottom=96, glow=900)
IPAD = dict(W=2064, H=2752, title=112, sub=50, shot_w=1560, radius=40, title_y=180, bottom=110, glow=1300)
INK, MUTED, BRASS = (233, 230, 223), (154, 161, 177), (200, 169, 106)


SKY = None      # `--sky <image>`: the page behind the shot is that sky photo, blurred and darkened (1.2.0 option)


def background():
    if SKY:
        sky = Image.open(SKY).convert("RGB")
        scale = max(W / sky.width, H / sky.height)
        sky = sky.resize((round(sky.width * scale), round(sky.height * scale)), Image.LANCZOS)
        left, top = (sky.width - W) // 2, (sky.height - H) // 2
        sky = sky.crop((left, top, left + W, top + H)).filter(ImageFilter.GaussianBlur(28))
        # darkened, more at the top where the caption sits, so the light text keeps well over 4.5:1
        shade = Image.new("L", (W, H))
        d = ImageDraw.Draw(shade)
        for y in range(H):
            d.line([(0, y), (W, y)], fill=int(175 - 75 * min(1, y / (H * 0.45))))
        return Image.composite(Image.new("RGB", (W, H), (8, 12, 24)), sky, shade)
    img = Image.new("RGB", (W, H))
    top, bottom = (17, 25, 48), (10, 15, 28)
    d = ImageDraw.Draw(img)
    for y in range(H):
        t = y / H
        d.line([(0, y), (W, y)], fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    glow = Image.new("L", (W, H), 0)
    ImageDraw.Draw(glow).ellipse([W / 2 - P["glow"], -1100, W / 2 + P["glow"], 700], fill=60)
    glow = glow.filter(ImageFilter.GaussianBlur(220))
    img = Image.composite(Image.new("RGB", (W, H), BRASS), img, glow.point(lambda v: int(v * 0.55)))
    return img


def centered(d, y, text, font, fill, spacing):
    for line in text.split("\n"):
        w = d.textlength(line, font=font)
        d.text(((W - w) / 2, y), line, font=font, fill=fill)
        y += font.size + spacing
    return y


def compose(raw, title, sub):
    img = background()
    d = ImageDraw.Draw(img)
    size = P["title"]
    while d.textlength(title, font=FONT("Light", size)) > W - 140:
        size -= 2
    y = centered(d, P["title_y"] + (P["title"] - size) // 2, title, FONT("Light", size), INK, 0)
    centered(d, y + 42, sub, FONT("Regular", P["sub"]), MUTED, 18)

    shot = Image.open(raw).convert("RGB")
    sw = P["shot_w"]
    sh = round(shot.height * sw / shot.width)
    shot = shot.resize((sw, sh), Image.LANCZOS)
    x, top = (W - sw) // 2, H - sh - P["bottom"]
    radius = P["radius"]
    mask = Image.new("L", (sw, sh), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, sw - 1, sh - 1], radius=radius, fill=255)
    shadow = Image.new("L", (W, H), 0)
    ImageDraw.Draw(shadow).rounded_rectangle([x, top + 24, x + sw, top + sh + 24], radius=radius, fill=150)
    shadow = shadow.filter(ImageFilter.GaussianBlur(40))
    img = Image.composite(Image.new("RGB", (W, H), (0, 0, 0)), img, shadow)
    img.paste(shot, (x, top), mask)
    ImageDraw.Draw(img).rounded_rectangle([x - 2, top - 2, x + sw + 1, top + sh + 1], radius=radius + 2,
                                          outline=(92, 82, 62), width=3)
    return img


def main():
    global W, H, SKY
    argv = sys.argv[1:]
    shots, shots_ko = SHOTS, SHOTS_KO
    if "--set" in argv:                     # `--set 120`: the 1.2.0 captions
        i = argv.index("--set")
        if argv[i + 1] != "120":
            sys.exit("make_marketing: --set takes 120")
        shots, shots_ko = SHOTS_120, SHOTS_120_KO
        del argv[i:i + 2]
    if "--sky" in argv:
        i = argv.index("--sky")
        SKY = argv[i + 1]
        del argv[i:i + 2]
    args = [a for a in argv if a != "--ipad"]
    if "--ipad" in argv:
        W, H = IPAD["W"], IPAD["H"]
        P.update({k: v for k, v in IPAD.items() if k not in ("W", "H")})
    raw_dir, out_dir = args[0], args[1]
    korean = len(args) > 2 and args[2] == "ko"
    os.makedirs(out_dir, exist_ok=True)
    for i, (name, title, sub) in enumerate(shots, 1):
        if korean:
            if name not in shots_ko:
                print("no Korean caption for", name); continue
            title, sub = shots_ko[name]
        out = os.path.join(out_dir, f"{i:02d}-{name}.png")
        compose(os.path.join(raw_dir, f"{name}.png"), title, sub).save(out, optimize=True)
        print("wrote", out)


if __name__ == "__main__":
    main()
