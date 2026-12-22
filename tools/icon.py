"""Pack the original ICO images and group descriptor into a Win32 .res file."""
from pathlib import Path
from struct import pack, unpack_from

root = Path(__file__).resolve().parents[1]
ico = (root/'windows/Amber.ico').read_bytes()

def resource(kind, ident, body):
    flags = 0x1030 if kind else 0
    header = pack('<IIHHHHIHHII',len(body),32,65535,kind,65535,ident,0,flags,0,0,0)
    return header + body + bytes((-len(body))%4)

output = resource(0,0,b'')
group = ico[:6]
for index in range(unpack_from('<H',ico,4)[0]):
    start = 6 + 16*index
    size,offset = unpack_from('<II',ico,start+8)
    output += resource(3,index+1,ico[offset:offset+size])
    group += ico[start:start+12] + pack('<H',index+1)
output += resource(14,101,group)
(root/'build/icon.res').write_bytes(output)
