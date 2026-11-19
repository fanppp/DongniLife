#!/usr/bin/env python3
# 真机走查助手：dumpLayout → 按文本找元素中心 → uinput 点击
import subprocess, json, sys, os, time

SERIAL = "4DV0224B07017774"
HDC = r"D:\soft_installed\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe"

def sh(args, timeout=60):
    return subprocess.run([HDC, "-t", SERIAL] + args, capture_output=True, text=True, timeout=timeout)

def dump():
    sh(["shell", "uitest", "dumpLayout", "-p", "/data/local/tmp/l.json"])
    local = os.path.join(os.environ.get("TEMP", "/tmp"), "l.json")
    r = sh(["file", "recv", "/data/local/tmp/l.json", local])
    if r.returncode != 0:
        # file recv localPath 会按 cwd 拼，改绝对 Windows 路径
        r = sh(["file", "recv", "/data/local/tmp/l.json", local.replace("/", os.sep)])
    return json.load(open(local, encoding="utf-8"))

def nodes(doc):
    out = []
    def walk(n):
        a = n.get("attributes", {})
        out.append(a)
        for c in n.get("children", []):
            walk(c)
    walk(doc)
    return out

def find(text, contains=True):
    doc = dump()
    res = []
    for a in nodes(doc):
        t = a.get("text", "")
        if not t: continue
        hit = (text in t) if contains else (t == text)
        if hit:
            b = a.get("bounds", "")  # "[x1,y1][x2,y2]"
            res.append((t, b))
    return res

def center(bounds):
    # "[33,120][367,168]"
    import re
    nums = re.findall(r"-?\d+", bounds)
    if len(nums) < 4: return None
    x1,y1,x2,y2 = map(int, nums[:4])
    return ((x1+x2)//2, (y1+y2)//2)

def tap(x, y):
    return sh(["shell", "uitest", "uiInput", "click", str(x), str(y)])

def tap_text(text, contains=True):
    hits = find(text, contains)
    if not hits:
        print("NOT FOUND:", text)
        return False
    if len(hits) > 1:
        print("MULTI HITS:", [(t,b) for t,b in hits])
    # 精确模式下优先取完全相等的；否则取最靠上的（内容区在 tab bar 上方）
    exacts = [h for h in hits if h[0] == text]
    hit = exacts[0] if exacts else hits[0]
    if len(exacts) > 1:
        # 多个完全相等：排除 tab bar 区域（y>2400）
        non_tab = [h for h in exacts if center(h[1]) and center(h[1])[1] < 2400]
        if non_tab: hit = non_tab[0]
    c = center(hit[1])
    if not c:
        print("NO BOUNDS:", hits[0])
        return False
    print("TAP", text, "->", hit[1], c)
    tap(*c)
    time.sleep(1.5)
    return True

def texts():
    doc = dump()
    seen = []
    for a in nodes(doc):
        t = a.get("text","").strip()
        if t and t not in seen:
            seen.append(t)
    return seen

if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv)>1 else "texts"
    if cmd == "texts":
        print("\n".join(texts()))
    elif cmd == "find":
        for t,b in find(sys.argv[2], len(sys.argv)<4 or sys.argv[3]!="exact"):
            print(repr(t), b)
    elif cmd == "tap":
        tap_text(sys.argv[2], len(sys.argv)<4 or sys.argv[3]!="exact")
    elif cmd == "xy":
        tap(int(sys.argv[2]), int(sys.argv[3]))
