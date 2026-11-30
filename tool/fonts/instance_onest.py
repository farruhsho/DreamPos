# Builds static Onest weights (400/500/600/700) from the Google Fonts variable
# font. Needs fontTools:  python tool/fonts/instance_onest.py <Onest[wght].ttf> assets/fonts
import sys
sys.stdout.reconfigure(encoding='utf-8')
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont, OverlapMode
src, out = sys.argv[1], sys.argv[2]
names = {400:'Regular',500:'Medium',600:'SemiBold',700:'Bold'}
for w, n in names.items():
    f = TTFont(src)
    inst = instantiateVariableFont(f, {'wght': w}, updateFontNames=True)
    inst['OS/2'].usWeightClass = w
    p = f'{out}/Onest-{n}.ttf'; inst.save(p)
    print(p, w)
