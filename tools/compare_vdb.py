from PIL import Image,ImageDraw,ImageFont
from pathlib import Path
import subprocess as sp
import os
os.chdir(Path(__file__).resolve().parents[1])
Path('logs/vdb').mkdir(exist_ok=True,parents=True)
def font(n,b=False):return ImageFont.truetype('C:/Windows/Fonts/msyh'+('bd' if b else '')+'.ttc',n)
panel=Image.new('RGB',(1920,140),'#101620')
g=ImageDraw.Draw(panel)
for x,headline,desc,c in [(40,'程序化体积','224 × 192 × 224     /     288 步每体积宽度','#FFC380'),(1000,'OpenVDB 序列','352 × 352 × 352     /     448 步每体积宽度','#72E9CA')]:
 g.rounded_rectangle((x,34,x+9,107),4,c)
 g.text((x+27,48),headline,font=font(34,True),fill='#FAFAFF',anchor='lm')
 g.text((x+27,94),desc,font=font(24),fill='#BBCCDB',anchor='lm')
g.text((1874,48),'Raffo VFX',font=font(25,True),fill='#72E9CA',anchor='rm')
g.text((1874,94),'300 帧',font=font(22),fill='#BBCCDB',anchor='rm')
panel.save('logs/vdb/ab_header.png')
base=Image.new('RGB',(1920,70),'#101620')
g=ImageDraw.Draw(base)
g.text((40,34),'Godot RDG    /    RTX 5070    ·    两版均使用 1080p 精细档，按演示时间对齐',font=font(23),fill='#C2CAD8',anchor='lm')
g.text((1874,34),'播放区间    2.0 – 14.0 秒',font=font(23),fill='#C2CAD8',anchor='rm')
base.save('logs/vdb/ab_footer.png')
args=['ffmpeg','-y','-loglevel','error','-ss','2','-i','docs/blast/blast.mp4','-ss','2','-i','docs/vdb/blast.mp4',
      '-i','logs/vdb/ab_header.png','-i','logs/vdb/ab_footer.png','-filter_complex',
      '[0:v]crop=1152:1080,scale=928:870,pad=960:870:16:0:color=0x101620[a];[1:v]crop=1152:1080,scale=928:870,pad=960:870:16:0:color=0x101620[b];[a][b]hstack,pad=1920:1080:0:140:color=0x101620[body];[body][2:v]overlay=0:0[head];[head][3:v]overlay=0:1010',
      '-frames:v','360','-threads','4','-vcodec','libx264','-crf','15','-preset','veryfast','-pix_fmt','yuv420p','-movflags','+faststart','docs/vdb/compare.mp4']
sp.run(args,check=True)
