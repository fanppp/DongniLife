# 扫描 DongniLife 已复制的 ets 树，列出所有解析不到的相对 import（悬空依赖）
import os, re
SRC = r"D:\000agent\DongniLife\entry\src\main\ets"
files = set()
for root,_,fns in os.walk(SRC):
    for fn in fns:
        if fn.endswith((".ets",".ts")):
            files.add(os.path.relpath(os.path.join(root,fn),SRC).replace("\\","/"))
imp_re = re.compile(r"""from\s+['"]([^'"]+)['"]""")
def resolve(importer, spec):
    if not spec.startswith("."): return None
    base = os.path.normpath(os.path.join(os.path.dirname(importer),spec)).replace("\\","/")
    for c in (base+".ets", base+".ts", base+"/Index.ets"):
        if c in files: return c
    return ("MISSING", base)
dangling = {}
for f in sorted(files):
    text=open(os.path.join(SRC,f),encoding="utf-8").read()
    for m in imp_re.finditer(text):
        r=resolve(f,m.group(1))
        if isinstance(r,tuple):
            dangling.setdefault(r[1],set()).add(f)
print("== 悬空 import 目标 -> 引用者 ==")
for tgt in sorted(dangling):
    print(f"  {tgt}")
    for u in sorted(dangling[tgt]): print(f"      <- {u}")
print(f"\n共 {len(dangling)} 个缺失模块")
