# -*- coding: utf-8 -*-
import io, re
p = r"D:\000agent\DongniLife\entry\src\main\ets\pages\gallery\GalleryPage.ets"
t = io.open(p, encoding="utf-8").read()
subs = [
("    if (this.originalLoading || this.originalReader !== null) { showToastSafely('请等待原图读取结束', 1400); return; }\n", ""),
("    if (session && (!this.hdcBatch || this.scanTotal > 0)) {", "    if (session && this.scanTotal > 0) {"),
("    this.hdcBatch = session.source === 'hdc';\n", ""),
("    if (this.analyzing || this.hdcStarting) {", "    if (this.analyzing) {"),
("    this.hdcStatus = '';\n    this.hdcError = '';\n", ""),
("    if (this.originalReader !== null) { this.originalReader.pause(); }\n", ""),
]
for old, new in subs:
    if old not in t: raise SystemExit("NOT FOUND: " + old[:60])
    t = t.replace(old, new)
io.open(p, "w", encoding="utf-8", newline="\n").write(t)
left = [(n,l.rstrip()) for n,l in enumerate(t.splitlines(),1)
        if re.search(r"hdcReader|hdcStarting|hdcSheetOpen|hdcBatch|GalleryHdcReader|GalleryHdcBatchOptions|SelfHdcSetupGuard|autoActionTitle|originalReader|hdcStatus|hdcError", l)]
print("残留:", left)
