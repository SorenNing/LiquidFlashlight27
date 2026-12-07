from pathlib import Path
import json,struct,re
from capstone import *
src=Path('/var/minis/workspace/flashlight18-106-audit/annotate_ui.py')
ns={'__file__':str(src)}
exec(compile(src.read_text().split("(P/'objc-stubs.json')")[0],str(src),'exec'),ns)
rd,ptr,cs=ns['rd'],ns['ptr'],ns['cs'];md=ns['md'];labels=ns['labels'];stubs=ns['stubs']
ranges=[(0xba94,0xbbd0),(0xc0e0,0xc394),(0xc394,0xc4e4),(0xc6b8,0xc7d8),(0xcbd0,0xd438),(0xd438,0xd7f4),(0xd814,0xd9ec),(0xd9ec,0xdb18),(0xdd88,0xe25c),(0xe540,0xe79c)]
lines=[]
for start,end in ranges:
 lines.append('\nFUNCTION '+hex(start));known={}
 for i in md.disasm(rd(start,end-start),start):
  note='';parts=i.op_str.split(', ')
  if i.mnemonic=='adrp':known[parts[0]]=int(parts[1].lstrip('#'),0)
  elif i.mnemonic=='add' and len(parts)==3 and parts[1] in known and parts[2].startswith('#'):
   known[parts[0]]=known[parts[1]]+int(parts[2][1:],0);v=known[parts[0]];note=labels.get(v,'')
   if not note:
    try:
     txt=cs(v)
     if txt and all(c.isprintable() for c in txt):note=repr(txt[:150])
    except ValueError:pass
  elif i.mnemonic in ('bl','b') and i.op_str.startswith('#'):
   note=stubs.get(int(i.op_str.lstrip('#'),0),'')
   if i.mnemonic=='bl':known={k:v for k,v in known.items() if k not in ['x'+str(j) for j in range(19)]}
  elif i.mnemonic=='ldr':
   m=re.fullmatch(r'(x\d+), \[(x\d+)(?:, #(0x[0-9a-f]+|[0-9]+))?\]',i.op_str)
   if m and m[2] in known:note=labels.get(known[m[2]]+int(m[3] or '0',0),'')
  lines.append(f'{i.address:#010x} {i.mnemonic:8} {i.op_str:45} ; {note}')
Path('/var/minis/workspace/LiquidFlashlight27/integration/reference-targeted.txt').write_text('\n'.join(lines))
# Recover type encodings for original class method lists using chained-fixup pointers.
result=[]
for a in range(ns['sects']['__objc_classlist'][0],sum(ns['sects']['__objc_classlist'][:2]),8):
 c=ptr(a);ro=ptr(c+32)&~7;name=cs(ptr(ro+24));ml=ptr(ro+32)
 if not ml:continue
 entsize,count=struct.unpack('<II',rd(ml,8));rows=[]
 for j in range(count):
  e=ml+8+j*(entsize&0xfffc)
  if entsize&0x80000000:
   n,t,i=struct.unpack('<iii',rd(e,12));na=e+n
   if not entsize&0x40000000:na=ptr(na)
   selector,types,imp=cs(na),cs(e+4+t),e+8+i
  else:selector,types,imp=cs(ptr(e)),cs(ptr(e+8)),ptr(e+16)
  rows.append({'selector':selector,'types':types,'imp':hex(imp)})
 result.append({'class':name,'methods':rows})
Path('/var/minis/workspace/LiquidFlashlight27/integration/reference-types.json').write_text(json.dumps(result,indent=2))
print('lines',len(lines),'classes',len(result))
