import sys, json, glob, os
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
from fontTools import subset
src, outdir, repo = sys.argv[1:4]
chars = set()
for lo, hi in [(0x20,0x7E),(0xA0,0x24F),(0x2000,0x206F),(0x20A0,0x20BF),(0x2100,0x214F),(0x2190,0x21FF),(0x2460,0x24FF),(0x25A0,0x25FF),(0x2600,0x26FF),(0x3000,0x30FF),(0x3200,0x32FF),(0xFE30,0xFE4F),(0xFF00,0xFFEF)]:
    chars.update(range(lo, hi+1))
# GB2312 全部汉字与符号
for b1 in range(0xA1, 0xF8):
    for b2 in range(0xA1, 0xFF):
        try: chars.add(ord(bytes([b1,b2]).decode('gb2312')))
        except Exception: pass
# Big5 常用字（第一字面 A440–C67E）
for b1 in range(0xA4, 0xC7):
    for b2 in list(range(0x40,0x7F))+list(range(0xA1,0xFF)):
        try: chars.add(ord(bytes([b1,b2]).decode('big5')))
        except Exception: pass
# 界面文案里出现的所有字
for p in glob.glob(os.path.join(repo,'assets/lang/*.json')):
    chars.update(ord(c) for c in open(p,encoding='utf-8').read())
print('chars', len(chars))
for w, name in [(400,'Regular'),(500,'Medium'),(600,'SemiBold'),(700,'Bold')]:
    f = TTFont(src)
    inst = instancer.instantiateVariableFont(f, {'wght': w})
    opts = subset.Options(); opts.layout_features=['*']; opts.name_IDs=['*']; opts.name_languages=['*']; opts.notdef_outline=True; opts.hinting=False; opts.desubroutinize=False
    s = subset.Subsetter(opts); s.populate(unicodes=chars); s.subset(inst)
    os2 = inst['OS/2']; os2.usWeightClass = w
    nt = inst['name']
    fam = 'Muselo Sans'
    for rec in list(nt.names):
        if rec.nameID in (1,2,3,4,6,16,17,21,22,25): nt.removeNames(nameID=rec.nameID)
    for pid, eid, lid in [(3,1,0x409),(1,0,0)]:
        nt.setName(fam, 1, pid, eid, lid)
        nt.setName('Regular' if w==400 else ('Bold' if w==700 else 'Regular'), 2, pid, eid, lid)
        nt.setName(f'{fam} {name};Noto Sans SC subset', 3, pid, eid, lid)
        nt.setName(f'{fam} {name}', 4, pid, eid, lid)
        nt.setName(f'MuseloSans-{name}', 6, pid, eid, lid)
        nt.setName(fam, 16, pid, eid, lid)
        nt.setName(name, 17, pid, eid, lid)
    if 'STAT' in inst: del inst['STAT']
    # 垂直度量：让「中」(-79..840) 与大写拉丁字母 (0..733) 的视觉中心落在行框正中。
    # 行高 1.30em，中心 0.375em → 上 1025、下 275；hhea 与 typo 一致并打开 USE_TYPO_METRICS，
    # FreeType / CoreText / DirectWrite 读到同一套行度量；win 度量保持原值，只用于裁剪。
    h = inst['hhea']; h.ascent, h.descent, h.lineGap = 1025, -275, 0
    os2.sTypoAscender, os2.sTypoDescender, os2.sTypoLineGap = 1025, -275, 0
    os2.fsSelection |= 1 << 7
    out = os.path.join(outdir, f'MuseloSans-{name}.otf'); inst.save(out)
    print(name, os.path.getsize(out))
